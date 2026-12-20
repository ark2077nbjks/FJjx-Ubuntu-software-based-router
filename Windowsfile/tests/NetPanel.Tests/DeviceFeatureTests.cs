using NetPanel.Models;
using NetPanel.Services;
using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.Tests;

public sealed class DeviceFeatureTests
{
    private const string Mac = "02:00:5e:10:00:01";
    private static LanDevice Row(bool blocked = false) => new()
    {
        Ip = "192.0.2.10", Mac = "02-00-5E-10-00-01", Name = "测试设备", Blocked = blocked
    };

    private sealed class Fake : IDeviceService, IDeviceCsvService
    {
        public List<string> Calls { get; } = new();
        public Result<string> Reply = Result<string>.Success("完成");
        public Result<DeviceScanResult> Scan = Result<DeviceScanResult>.Success(new() { Devices = [Row(true)] });
        public TaskCompletionSource<Result<string>>? Pending;
        public int ConfigReads;
        public int Gates;
        public bool Busy;

        public DeviceViewModel Create(bool confirm = true)
        {
            var vm = new DeviceViewModel(this, () => { ConfigReads++; return new RemoteConfig(); },
                csvService: this, runNetwork: async (_, action, ct) =>
                {
                    Gates++;
                    if (Busy) return new(false, false, "正在执行：其他操作");
                    var result = await action(ct);
                    return new(true, result.Ok, result.Detail);
                });
            vm.ConfirmAction = (_, _) => confirm;
            return vm;
        }

        public Task<Result<IReadOnlyDictionary<string, string>>> LoadPinsAsync(RemoteConfig config, CancellationToken ct)
            => Task.FromResult(Result<IReadOnlyDictionary<string, string>>.Success(new Dictionary<string, string>()));

        public Task<Result<DeviceScanResult>> ScanAsync(string cidr, RemoteConfig config, bool deep,
            Action<string>? progress, CancellationToken ct)
        {
            Calls.Add("scan");
            return Task.FromResult(Scan);
        }

        private Task<Result<string>> Record(string action)
        {
            Calls.Add(action);
            return Pending?.Task ?? Task.FromResult(Reply);
        }

        public Task<Result<string>> BlockAsync(string mac, RemoteConfig config, CancellationToken ct) => Record("block:" + mac);
        public Task<Result<string>> UnblockAsync(string mac, RemoteConfig config, CancellationToken ct) => Record("unblock:" + mac);
        public Task<Result<string>> UnblockAllAsync(RemoteConfig config, CancellationToken ct) => Record("all");
        public Task<Result<string>> ExportAsync(IReadOnlyList<LanDevice> rows, CancellationToken ct) => Record("csv:" + rows.Single().Name);
    }

    [Theory]
    [InlineData(DeviceActionKind.Block, "block:" + Mac)]
    [InlineData(DeviceActionKind.Unblock, "unblock:" + Mac)]
    [InlineData(DeviceActionKind.UnblockAll, "all")]
    public async Task ConfirmBeforeMutationAndRefreshOnce(DeviceActionKind kind, string expected)
    {
        var fake = new Fake();
        var vm = fake.Create(false);
        var row = Row(kind == DeviceActionKind.Unblock);
        vm.Devices.Add(row);
        var request = new DeviceActionRequest(kind, kind == DeviceActionKind.UnblockAll ? null : row);
        await vm.ExecuteActionAsync(request);
        Assert.Empty(fake.Calls);
        Assert.Equal(0, fake.Gates);
        Assert.Equal(0, fake.ConfigReads);
        string? prompt = null;
        vm.ConfirmAction = (_, message) => { prompt = message; return true; };
        fake.Scan = Result<DeviceScanResult>.Success(new() { Devices = [Row(kind == DeviceActionKind.Block)] });
        await vm.ExecuteActionAsync(request);
        Assert.Contains(kind == DeviceActionKind.UnblockAll ? "全部" : Mac, prompt);
        Assert.Equal(new[] { expected, "scan" }, fake.Calls);
        Assert.Equal(kind == DeviceActionKind.Block, vm.Devices.Single().Blocked);
        Assert.True(vm.IsIdle);
        Assert.False(vm.HasError);
    }

    [Fact]
    public async Task NoConfirmationOrInvalidOrStaleRowNeverExecutes()
    {
        var fake = new Fake();
        var vm = fake.Create();
        var row = Row();
        Assert.False(vm.DeviceActionCommand.CanExecute(row));
        vm.Devices.Add(row);
        vm.ConfirmAction = null;
        await vm.ExecuteActionAsync(new(DeviceActionKind.Block, row));
        vm.ConfirmAction = (_, _) => true;
        row.Mac = "—";
        Assert.False(vm.DeviceActionCommand.CanExecute(row));
        await vm.ExecuteActionAsync(new(DeviceActionKind.Block, row));
        Assert.Empty(fake.Calls);
        Assert.Equal(0, fake.Gates);
    }

    [Fact]
    public async Task BusyAndFailureLeaveOldRowsAndShowDiagnostics()
    {
        var fake = new Fake { Busy = true, Reply = Result<string>.Failure("失败", "原因", "建议") };
        var vm = fake.Create();
        var row = Row();
        vm.Devices.Add(row);
        await vm.ExecuteActionAsync(new(DeviceActionKind.Block, row));
        Assert.Empty(fake.Calls);
        Assert.Contains("其他操作", vm.ErrorPossibleCause);
        fake.Busy = false;
        await vm.ExecuteActionAsync(new(DeviceActionKind.Block, row));
        Assert.Equal(new[] { "block:" + Mac }, fake.Calls);
        Assert.Equal(("失败", "原因", "建议"), (vm.ErrorReason, vm.ErrorPossibleCause, vm.ErrorSolution));
        Assert.Same(row, Assert.Single(vm.Devices));
        Assert.True(vm.IsIdle);
    }

    [Fact]
    public async Task ReentryRejectedAndRefreshFailureDoesNotClaimFreshData()
    {
        var fake = new Fake { Pending = new(), Scan = Result<DeviceScanResult>.Failure("扫描失败", "超时", "重试") };
        var vm = fake.Create();
        var row = Row();
        vm.Devices.Add(row);
        var request = new DeviceActionRequest(DeviceActionKind.Block, row);
        var first = vm.ExecuteActionAsync(request);
        Assert.False(vm.ScanCommand.CanExecute(null));
        Assert.False(vm.UnblockAllCommand.CanExecute(null));
        Assert.False(vm.ExportCsvCommand.CanExecute(null));
        await vm.ExecuteActionAsync(request);
        fake.Pending.SetResult(fake.Reply);
        await first;
        Assert.Equal(new[] { "block:" + Mac, "scan" }, fake.Calls);
        Assert.True(vm.IsStale);
        Assert.False(vm.DeviceActionCommand.CanExecute(row));
        Assert.Equal("扫描失败", vm.ErrorReason);
        Assert.True(vm.IsIdle);
    }

    [Fact]
    public async Task ExportUsesCurrentRowsWithoutNetworkAndReportsErrors()
    {
        var fake = new Fake { Reply = Result<string>.Failure("导出失败", "目录只读", "检查权限") };
        var vm = fake.Create();
        Assert.False(vm.ExportCsvCommand.CanExecute(null));
        vm.Devices.Add(Row());
        await vm.ExportCsvAsync();
        Assert.Equal("导出失败", vm.ErrorReason);
        Assert.False(vm.IsStale);
        fake.Reply = Result<string>.Success("测试.csv");
        await vm.ExportCsvAsync();
        Assert.Equal(new[] { "csv:测试设备", "csv:测试设备" }, fake.Calls);
        Assert.Equal(0, fake.ConfigReads);
        Assert.Equal(0, fake.Gates);
        Assert.False(vm.HasError);
        Assert.Contains("测试.csv", vm.ActionsHint);
    }

    [Fact]
    public async Task UnknownBlockStateKeepsRowsAndCsvButDisablesRowActions()
    {
        var fake = new Fake { Scan = Result<DeviceScanResult>.Success(new()
        {
            Devices = [Row()], BlockListWarning = "读取失败"
        }) };
        var vm = fake.Create();
        await vm.RefreshAsync();
        var row = Assert.Single(vm.Devices);
        Assert.False(vm.DeviceActionCommand.CanExecute(row));
        Assert.True(vm.ExportCsvCommand.CanExecute(null));
        Assert.Equal("读取失败", vm.BlockListWarning);
        Assert.Equal("未知", row.ActionText);
    }

    [Fact]
    public void RowCommandConfirmsTheClickedRowAndRejectsSelfAndGateway()
    {
        var fake = new Fake();
        var vm = fake.Create();
        var row = Row(true);
        vm.Devices.Add(row);
        string? title = null;
        vm.ConfirmAction = (action, _) => { title = action; return false; };
        vm.DeviceActionCommand.Execute(row);
        Assert.Equal("解除拉黑", title);
        Assert.Empty(fake.Calls);
        row.Conn = "本机";
        Assert.False(vm.DeviceActionCommand.CanExecute(row));
        row.Conn = "网关 · 本机直连";
        Assert.False(vm.DeviceActionCommand.CanExecute(row));
    }

    [Fact]
    public async Task CancelledRequestNeverEntersNetworkGate()
    {
        var fake = new Fake();
        var vm = fake.Create();
        using var cts = new CancellationTokenSource();
        cts.Cancel();
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() =>
            vm.ExecuteActionAsync(new(DeviceActionKind.UnblockAll, null), cts.Token));
        Assert.Empty(fake.Calls);
        Assert.Equal(0, fake.Gates);
    }

    [Fact]
    public void BlockListMatchesNormalizedMacAndRejectsMalformedData()
    {
        var row = Row();
        Assert.True(DeviceBlockList.TryApply("""{"devices":[{"mac":"02:00:5e:10:00:01","blocked":true}]}""", [row]));
        Assert.True(row.Blocked);
        Assert.False(DeviceBlockList.TryApply("not json", [row]));
        Assert.False(DeviceBlockList.TryApply("""{"devices":[{"mac":"02:00:5e:10:00:01"}]}""", [row]));
        Assert.True(row.Blocked);
        Assert.True(DeviceBlockList.TryApply("""{"devices":[]}""", [row]));
        Assert.False(row.Blocked);
    }

    [Fact]
    public async Task CsvQuotesCommasQuotesAndLineBreaksAndProtectsFormulaNames()
    {
        var row = Row();
        row.Name = "打印机,\"东区\"\r\n二楼";
        row.Conn = "有线\n本地";
        var other = Row();
        other.Name = "=1+2";
        var dir = Path.Combine(AppContext.BaseDirectory, "device46", Guid.NewGuid().ToString("N"));
        var result = await new DeviceCsvService(dir).ExportAsync([row, other], default);
        Assert.True(result.IsSuccess, result.DiagnosticText);
        var csv = await File.ReadAllTextAsync(result.Value!);
        Assert.Contains("\"打印机,\"\"东区\"\"\r\n二楼\"", csv);
        Assert.Contains("\"有线\n本地\"", csv);
        Assert.Contains("'=1+2", csv);
        Assert.Contains(row.Mac, csv);
        Assert.Contains(row.Ip, csv);
        var failure = await new DeviceCsvService(result.Value).ExportAsync([row], default);
        Assert.False(failure.IsSuccess);
        Assert.NotEmpty(failure.Solution);
        File.Delete(result.Value!);
        Directory.Delete(dir);
    }
}
