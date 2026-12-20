using NetPanel.Models;
using NetPanel.Services;
using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.Tests;

public sealed class SystemRecoveryTests
{
    private sealed class Fake : ISystemUpdateService, IAuthWatchdogStatusService
    {
        public Task<Result<AuthWatchdogStatus>> ReadAsync(CancellationToken ct) =>
            Task.FromResult(Result<AuthWatchdogStatus>.Success(new(
                new(null, null, null), new(false, false, null, null))));
        public int LaunchCalls, RollbackCalls;
        public string? Target;
        public string Current = "1.52.0";
        public Func<CancellationToken, Task<Result<PanelUpdateOutcome>>> Launch = _ =>
            Task.FromResult(Result<PanelUpdateOutcome>.Success(new(true, "等待退出")));
        public Func<CancellationToken, Task<Result<string>>> Restore = _ => throw new NotSupportedException();
        public bool FailPreview;
        public Task<Result<SystemVersions>> GetVersionsAsync(CancellationToken ct) =>
            Task.FromResult(Result<SystemVersions>.Success(new("1.0.0", "1.1.0", Current, "1.52.1", "2", "2")));
        public Task<Result<IReadOnlyList<string>>> ListPanelVersionsAsync(CancellationToken ct) =>
            Task.FromResult(Result<IReadOnlyList<string>>.Success(["0.9.0"]));
        public Task<Result<IReadOnlyList<string>>> ListDataBackupsAsync(CancellationToken ct) =>
            Task.FromResult(Result<IReadOnlyList<string>>.Success([]));
        public Task<Result<PanelUpdateOutcome>> UpdatePanelAsync(CancellationToken ct)
        {
            LaunchCalls++;
            return Launch(ct);
        }
        public Task<Result<PanelUpdateOutcome>> SwitchPanelVersionAsync(string version, CancellationToken ct) => UpdatePanelAsync(ct);
        public Task<Result<ScriptPackPreview>> PreviewScriptPackAsync(CancellationToken ct) => Task.FromResult(FailPreview
            ? Result<ScriptPackPreview>.Failure("预览失败", "缺件", "请检查")
            : Result<ScriptPackPreview>.Success(new(Current, "1.52.1", ["sample.sh"], false)));
        public Task<Result<string>> RollbackScriptPackAsync(string targetVersion, CancellationToken ct)
        {
            Target = targetVersion;
            RollbackCalls++;
            return Task.FromResult(Result<string>.Success("已回退"));
        }
        public Task<Result<string>> ApplyScriptPackAsync(CancellationToken ct) => throw new NotSupportedException();
        public Task<Result<string>> RestoreDataBackupAsync(string backup, CancellationToken ct) => Restore(ct);
        public Task<Result<string>> RunRescueAsync(RescueKind kind, CancellationToken ct) => throw new NotSupportedException();
    }

    private static SystemViewModel Create(Fake service) => new(service, authWatchdogStatusService: service)
    {
        ConfirmActionAsync = _ => Task.FromResult(true),
        ShutdownRequested = () => { },
    };

    [Fact]
    public async Task RepeatedPreviewAndReopenUsePreviousInsteadOfInstalledVersion()
    {
        var fake = new Fake();
        var vm = Create(fake);
        await vm.LoadAsync();
        vm.PreviewScriptPackCommand.Execute(null);
        vm.PreviewScriptPackCommand.Execute(null);
        Assert.Single(vm.ChangedFiles);
        Assert.Equal("previous", vm.ScriptPackRollbackTargetVersion);
        Assert.NotEqual(vm.ScriptPackPreviewFromVersion, vm.ScriptPackRollbackTargetVersion);
        fake.FailPreview = true;
        vm.PreviewScriptPackCommand.Execute(null);
        Assert.False(vm.IsPreviewVisible);
        Assert.Empty(vm.ChangedFiles);
        await vm.LoadAsync();
        vm.RollbackScriptPackCommand.Execute(fake.Current);
        vm.RollbackScriptPackCommand.Execute("未知");
        Assert.Equal(0, fake.RollbackCalls);
        vm.RollbackScriptPackCommand.Execute(vm.ScriptPackRollbackTargetVersion);
        Assert.Equal("previous", fake.Target);
        Assert.Equal(1, fake.RollbackCalls);
        Assert.False(vm.RollbackScriptPackCommand.CanExecute("previous"));
        fake.Current = "未知";
        await vm.LoadAsync();
        Assert.False(vm.RollbackScriptPackCommand.CanExecute("previous"));
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task OnlyLaunchedUpdaterRequestsShutdownOnce(bool update)
    {
        var fake = new Fake();
        var vm = Create(fake);
        var exits = 0;
        vm.ShutdownRequested = () => exits++;
        await vm.LoadAsync();
        if (update) vm.UpdatePanelCommand.Execute(null);
        else vm.SwitchPanelVersionCommand.Execute("0.9.0");
        await vm.LoadAsync();
        vm.SwitchPanelVersionCommand.Execute("0.9.0");
        vm.UpdatePanelCommand.Execute(null);
        Assert.Equal(1, fake.LaunchCalls);
        Assert.Equal(1, exits);
    }

    [Theory]
    [InlineData("latest")]
    [InlineData("failure")]
    [InlineData("throw")]
    [InlineData("cancel")]
    [InlineData("decline")]
    public async Task NoLaunchLeavesPanelOpenAndAllowsRetry(string scenario)
    {
        var fake = new Fake();
        var vm = Create(fake);
        var exits = 0;
        vm.ShutdownRequested = () => exits++;
        await vm.LoadAsync();
        vm.ConfirmActionAsync = _ => Task.FromResult(scenario != "decline");
        fake.Launch = ct =>
        {
            if (scenario == "cancel") vm.CancelCommand.Execute(null);
            ct.ThrowIfCancellationRequested();
            return Task.FromResult(scenario switch
            {
                "latest" => Result<PanelUpdateOutcome>.Success(new(false, "已是最新")),
                "failure" => Result<PanelUpdateOutcome>.Failure("启动失败", "拒绝访问", "请检查"),
                _ => throw new IOException("启动异常"),
            });
        };
        vm.UpdatePanelCommand.Execute(null);
        Assert.Equal(0, exits);
        Assert.Equal(scenario == "decline" ? 0 : 1, fake.LaunchCalls);
        Assert.Equal(scenario is "failure" or "throw", vm.HasError);
        if (scenario == "latest") Assert.Equal("已是最新", vm.StatusText);
        Assert.True(vm.UpdatePanelCommand.CanExecute(null));
        Assert.False(vm.IsBusy);
    }

    [Fact]
    public async Task ConfirmationGuardsAgainstCrossCommandReentryAndCancellation()
    {
        var fake = new Fake();
        var vm = Create(fake);
        await vm.LoadAsync();
        vm.ConfirmActionAsync = _ =>
        {
            vm.SwitchPanelVersionCommand.Execute("0.9.0");
            vm.CancelCommand.Execute(null);
            return Task.FromResult(true);
        };
        vm.UpdatePanelCommand.Execute(null);
        Assert.Equal(0, fake.LaunchCalls);
        Assert.Contains("取消", vm.StatusText);
        Assert.False(vm.IsBusy);
    }

    [Theory]
    [InlineData(false, "执行失败（exit 66）：找不到脚本：/usr/local/bin/grayrouter-rollback.sh", "缺少")]
    [InlineData(false, "执行失败（exit 5）：ROLLBACK_ERROR|restore helper unavailable", "缺少")]
    [InlineData(false, "远端不认识这条命令：不认识的命令：script-rollback", "不支持")]
    [InlineData(false, "执行失败（exit 3）：ROLLBACK_ERROR|rollback snapshot not found", "快照")]
    [InlineData(false, "执行失败（exit 5）：ROLLBACK_ERROR|restore failed; pre-rollback snapshot retained: x", "失败")]
    [InlineData(true, "完成", "无法确认")]
    [InlineData(true, "ROLLBACK_OK|unknown|scripts-20261216_120000_pre-rollback.tar.gz", "无法确认")]
    [InlineData(true, "ROLLBACK_OK|1.52.0|scripts-20261216_120000_pre-rollback.tar.gz", "无法确认")]
    [InlineData(true, "ROLLBACK_OK|1.51.4|invalid", "无法确认")]
    [InlineData(true, "ROLLBACK_ERROR|restore failed\nROLLBACK_OK|1.51.4|scripts-20261216_120000_pre-rollback.tar.gz", "无法确认")]
    public async Task CtlFailureOrMalformedResponseCannotReportSuccess(bool ok, string detail, string reason)
    {
        var result = await SystemRecovery.RollbackAsync("previous", "1.52.0", (command, _) =>
        {
            Assert.Equal("script-rollback previous", command);
            return Task.FromResult((ok, detail));
        }, default);
        Assert.False(result.IsSuccess);
        Assert.Contains(reason, result.Reason);
        Assert.Contains(detail, result.PossibleCause);
    }

    [Fact]
    public async Task CtlSuccessDoesNotRewriteVersionMarker()
    {
        var calls = new List<string>();
        var result = await SystemRecovery.RollbackAsync("previous", "1.52.0", (command, _) =>
        {
            calls.Add(command);
            return Task.FromResult((true, "ROLLBACK_OK|1.51.4|scripts-20261216_120000_pre-rollback.tar.gz\n"));
        }, default);
        Assert.True(result.IsSuccess);
        Assert.Contains("1.51.4", result.Value);
        Assert.Equal(["script-rollback previous"], calls);
    }

    [Theory]
    [InlineData("1.52.0", "1.52.0")]
    [InlineData("未知", "1.52.0")]
    [InlineData("previous", "未知")]
    public async Task NeverSendCurrentOrUnknownTarget(string target, string current)
    {
        var result = await SystemRecovery.RollbackAsync(target, current, (_, _) => throw new InvalidOperationException(), default);
        Assert.False(result.IsSuccess);
    }

    [Theory]
    [InlineData(true, false)]
    [InlineData(true, true)]
    [InlineData(false, false)]
    [InlineData(false, true)]
    public async Task RestoreReportsBackupAndRollbackErrorEvenWhenCancelled(bool cancel, bool rollbackFails)
    {
        using var cts = new CancellationTokenSource();
        var root = Path.Combine(AppContext.BaseDirectory, "test-restore-" + Guid.NewGuid().ToString("N"));
        var data = Path.Combine(root, "data");
        const string backup = "data.bak-20000101-000000";
        Directory.CreateDirectory(data);
        Directory.CreateDirectory(Path.Combine(root, backup));
        File.WriteAllText(Path.Combine(data, "original"), "test");
        try
        {
            Task Copy(string source, string destination, CancellationToken ct)
            {
                // 让原路径被普通文件占据，稳定模拟目录移回失败，不依赖 ACL 或文件锁。
                if (rollbackFails) File.WriteAllText(destination, "occupied");
                else Directory.CreateDirectory(destination);
                if (cancel) cts.Cancel();
                ct.ThrowIfCancellationRequested();
                throw new IOException("复制故障");
            }
            var task = SystemRecovery.RestoreAsync(data, backup, cts.Token, Copy);
            if (cancel && !rollbackFails) await Assert.ThrowsAnyAsync<OperationCanceledException>(() => task);
            else
            {
                var result = await task;
                Assert.False(result.IsSuccess);
                if (rollbackFails)
                {
                    var safety = Directory.EnumerateDirectories(root).Single(d => File.Exists(Path.Combine(d, "original")));
                    Assert.Contains(safety, result.Solution);
                    Assert.Contains("回滚", result.PossibleCause);
                }
                if (!cancel) Assert.Contains("复制故障", result.PossibleCause);
            }
            if (!rollbackFails) Assert.True(File.Exists(Path.Combine(data, "original")));
        }
        finally { Directory.Delete(root, recursive: true); }
    }

    [Fact]
    public async Task RollbackFailureRemainsVisibleAfterCancel()
    {
        var fake = new Fake();
        var vm = Create(fake);
        await vm.LoadAsync();
        fake.Restore = ct =>
        {
            vm.CancelCommand.Execute(null);
            Assert.True(ct.IsCancellationRequested);
            return Task.FromResult(Result<string>.Failure("恢复失败", "回滚错误", "检查 data.bak-20000101-000000"));
        };
        vm.RestoreDataBackupCommand.Execute("data.bak-20000101-000000");
        Assert.True(vm.HasError);
        Assert.Equal("失败", vm.StatusText);
        Assert.Equal("回滚错误", vm.ErrorCause);
        Assert.Contains("data.bak-20000101-000000", vm.ErrorSolution);
        Assert.False(vm.IsBusy);
    }

    [Fact]
    public async Task InFlightLaunchCannotBeRepeatedAndLateCancelDoesNotLoseShutdown()
    {
        var fake = new Fake();
        var vm = Create(fake);
        await vm.LoadAsync();
        var launch = new TaskCompletionSource<Result<PanelUpdateOutcome>>(TaskCreationOptions.RunContinuationsAsynchronously);
        var idle = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var exits = 0;
        vm.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(vm.IsBusy) && !vm.IsBusy) idle.TrySetResult();
        };
        vm.ShutdownRequested = () => exits++;
        fake.Launch = _ => launch.Task;
        vm.SwitchPanelVersionCommand.Execute("0.9.0");
        vm.UpdatePanelCommand.Execute(null);
        vm.CancelCommand.Execute(null);
        launch.SetResult(Result<PanelUpdateOutcome>.Success(new(true, "等待退出")));
        await idle.Task.WaitAsync(TimeSpan.FromSeconds(5)); // 只为防止测试死等。
        Assert.Equal(1, exits);
        Assert.Equal(1, fake.LaunchCalls);
    }

    [Fact]
    public async Task FreshPageCanRollbackWithoutAPreview()
    {
        var fake = new Fake();
        var vm = Create(fake);
        await vm.LoadAsync();
        vm.RollbackScriptPackCommand.Execute(vm.ScriptPackRollbackTargetVersion);
        Assert.Equal("previous", fake.Target);
        Assert.Equal(1, fake.RollbackCalls);
    }

    [Fact]
    public async Task RestoreCopiesSelectedBackupAndPreservesOriginal()
    {
        var root = Path.Combine(AppContext.BaseDirectory, "test-restore-" + Guid.NewGuid().ToString("N"));
        var data = Path.Combine(root, "data");
        const string backup = "data.bak-20000101-000000";
        Directory.CreateDirectory(data);
        Directory.CreateDirectory(Path.Combine(root, backup));
        try
        {
            File.WriteAllText(Path.Combine(data, "sample"), "before");
            File.WriteAllText(Path.Combine(root, backup, "sample"), "after");
            var result = await SystemRecovery.RestoreAsync(data, backup, default);
            Assert.True(result.IsSuccess);
            Assert.Equal("after", File.ReadAllText(Path.Combine(data, "sample")));
            var safety = Directory.EnumerateDirectories(root, "data.bak-*").Single(d => Path.GetFileName(d) != backup);
            Assert.Equal("before", File.ReadAllText(Path.Combine(safety, "sample")));
        }
        finally { Directory.Delete(root, recursive: true); }
    }
}
