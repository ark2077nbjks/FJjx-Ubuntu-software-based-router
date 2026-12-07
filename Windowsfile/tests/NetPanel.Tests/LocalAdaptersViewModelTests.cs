using NetPanel.Models;
using NetPanel.Services;
using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.Tests;

public sealed class LocalAdaptersViewModelTests
{
    [Fact]
    public async Task RefreshLoadsAdaptersAndUpdatesStatus()
    {
        var adapter = CreateAdapter("Ethernet", "Up");
        var service = new FakeLocalAdapterService();
        service.ReadResult = Result<IReadOnlyList<LocalAdapterInfo>>.Success([adapter]);
        var viewModel = CreateViewModel(service);

        await viewModel.RefreshAsync();

        Assert.Single(viewModel.Adapters);
        Assert.Equal(adapter, viewModel.Adapters[0]);
        Assert.Equal("已发现 1 块网卡", viewModel.StatusText);
        Assert.False(viewModel.HasError);
    }

    [Fact]
    public async Task EmptyStateAppearsAfterAnEmptyRefreshCompletes()
    {
        var completion = new TaskCompletionSource<Result<IReadOnlyList<LocalAdapterInfo>>>(
            TaskCreationOptions.RunContinuationsAsynchronously);
        var service = new FakeLocalAdapterService
        {
            ReadAction = _ => completion.Task,
        };
        var viewModel = CreateViewModel(service);

        var refresh = viewModel.RefreshAsync();

        Assert.True(viewModel.IsInitialLoading);
        Assert.False(viewModel.IsEmpty);

        completion.SetResult(Result<IReadOnlyList<LocalAdapterInfo>>.Success([]));
        await refresh;

        Assert.False(viewModel.IsInitialLoading);
        Assert.True(viewModel.IsEmpty);
    }

    [Fact]
    public async Task FirstLoadFailureShowsEmptyStateAlongsideThreePartError()
    {
        var service = new FakeLocalAdapterService
        {
            ReadResult = Result<IReadOnlyList<LocalAdapterInfo>>.Failure(
                "读取网卡失败", "系统查询被拒绝", "检查权限后重试"),
        };
        var viewModel = CreateViewModel(service);

        await viewModel.RefreshAsync();

        Assert.True(viewModel.IsEmpty);
        Assert.True(viewModel.HasError);
        Assert.Equal("读取网卡失败", viewModel.ErrorReason);
        Assert.Equal("系统查询被拒绝", viewModel.ErrorCause);
        Assert.Equal("检查权限后重试", viewModel.ErrorSolution);
    }

    [Fact]
    public async Task RefreshFailureRetainsExistingAdaptersAndShowsThreePartError()
    {
        var adapter = CreateAdapter("Ethernet", "Up");
        var service = new FakeLocalAdapterService();
        service.ReadResult = Result<IReadOnlyList<LocalAdapterInfo>>.Success([adapter]);
        var viewModel = CreateViewModel(service);
        await viewModel.RefreshAsync();

        service.ReadResult = Result<IReadOnlyList<LocalAdapterInfo>>.Failure(
            "读取网卡失败", "PowerShell 查询被拒绝", "检查权限后重试");
        await viewModel.RefreshAsync();

        Assert.Single(viewModel.Adapters);
        Assert.Equal(adapter, viewModel.Adapters[0]);
        Assert.True(viewModel.HasError);
        Assert.Equal("读取网卡失败", viewModel.ErrorReason);
        Assert.Equal("PowerShell 查询被拒绝", viewModel.ErrorCause);
        Assert.Equal("检查权限后重试", viewModel.ErrorSolution);
    }

    [Theory]
    [InlineData("虚拟")]
    [InlineData("隧道")]
    public async Task NonPhysicalAdaptersRemainVisibleAndCannotBeToggled(string kind)
    {
        var adapter = CreateAdapter("Adapter", "Up") with { Kind = kind };
        var service = new FakeLocalAdapterService();
        service.ReadResult = Result<IReadOnlyList<LocalAdapterInfo>>.Success([adapter]);
        var gateCalls = 0;
        var viewModel = CreateViewModel(service, gate: (_, _, _) =>
        {
            gateCalls++;
            return Task.FromResult(new NetworkGateOutcome(true, true, ""));
        });

        await viewModel.RefreshAsync();
        await viewModel.ToggleAdapterAsync(adapter, enable: false);

        Assert.Single(viewModel.Adapters);
        Assert.Equal(kind, viewModel.Adapters[0].Kind);
        Assert.False(adapter.CanDisable);
        Assert.Equal(0, gateCalls);
        Assert.Null(service.LastChangedName);
    }

    [Fact]
    public async Task DisableRequiresConfirmationAndRunsThroughGlobalGate()
    {
        var service = new FakeLocalAdapterService();
        var gateCalls = 0;
        var confirmed = false;
        var viewModel = CreateViewModel(service,
            confirm: (_, enable, _) =>
            {
                confirmed = !enable;
                return Task.FromResult(true);
            },
            gate: async (label, action, cancellationToken) =>
            {
                Assert.Equal("禁用网卡 Ethernet", label);
                gateCalls++;
                var result = await action(cancellationToken);
                return new NetworkGateOutcome(true, result.Ok, result.Detail);
            });

        await viewModel.ToggleAdapterAsync(CreateAdapter("Ethernet", "Up"), enable: false);

        Assert.True(confirmed);
        Assert.Equal(1, gateCalls);
        Assert.Equal("Ethernet", service.LastChangedName);
        Assert.False(service.LastEnabled);
        Assert.Equal("已禁用 Ethernet", viewModel.StatusText);
    }

    [Fact]
    public async Task DeclinedDisableDoesNotAcquireGlobalGateOrChangeAdapter()
    {
        var service = new FakeLocalAdapterService();
        var gateCalls = 0;
        var viewModel = CreateViewModel(service,
            confirm: (_, _, _) => Task.FromResult(false),
            gate: (_, _, _) =>
            {
                gateCalls++;
                return Task.FromResult(new NetworkGateOutcome(true, true, "unexpected"));
            });

        await viewModel.ToggleAdapterAsync(CreateAdapter("Ethernet", "Up"), enable: false);

        Assert.Equal(0, gateCalls);
        Assert.Null(service.LastChangedName);
        Assert.Equal("已取消禁用 Ethernet", viewModel.StatusText);
    }

    [Fact]
    public async Task RefreshCancellationIsHandledWithoutReplacingData()
    {
        var adapter = CreateAdapter("Ethernet", "Up");
        using var lifetime = new CancellationTokenSource();
        var service = new FakeLocalAdapterService
        {
            ReadResult = Result<IReadOnlyList<LocalAdapterInfo>>.Success([adapter]),
        };
        var viewModel = CreateViewModel(service, lifetime.Token);
        await viewModel.RefreshAsync();
        service.ReadAction = token =>
        {
            lifetime.Cancel();
            token.ThrowIfCancellationRequested();
            return Task.FromResult(service.ReadResult);
        };

        await viewModel.RefreshAsync();

        Assert.Single(viewModel.Adapters);
        Assert.Equal(adapter, viewModel.Adapters[0]);
        Assert.Equal("读取已取消", viewModel.StatusText);
    }

    private static LocalAdaptersViewModel CreateViewModel(
        FakeLocalAdapterService service,
        CancellationToken lifetime = default,
        Func<LocalAdapterInfo, bool, CancellationToken, Task<bool>>? confirm = null,
        Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>>? gate = null)
        => new(
            service,
            lifetime,
            confirm ?? ((_, _, _) => Task.FromResult(true)),
            gate ?? (async (_, action, cancellationToken) =>
            {
                var result = await action(cancellationToken);
                return new NetworkGateOutcome(true, result.Ok, result.Detail);
            }));

    private static LocalAdapterInfo CreateAdapter(string name, string status)
        => new(name, "Adapter description", status, "1 Gbps", "00-11-22-33-44-55", "192.0.2.10", "192.0.2.1", false);

    private sealed class FakeLocalAdapterService : ILocalAdapterService
    {
        public Result<IReadOnlyList<LocalAdapterInfo>> ReadResult { get; set; } =
            Result<IReadOnlyList<LocalAdapterInfo>>.Success([]);
        public Func<CancellationToken, Task<Result<IReadOnlyList<LocalAdapterInfo>>>>? ReadAction { get; set; }
        public string? LastChangedName { get; private set; }
        public bool LastEnabled { get; private set; }

        public Task<Result<IReadOnlyList<LocalAdapterInfo>>> CollectAsync(CancellationToken cancellationToken)
            => ReadAction?.Invoke(cancellationToken) ?? Task.FromResult(ReadResult);

        public Task<Result<string>> SetEnabledAsync(string name, bool enabled, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            LastChangedName = name;
            LastEnabled = enabled;
            return Task.FromResult(Result<string>.Success(enabled ? "已连接" : "已禁用"));
        }
    }
}
