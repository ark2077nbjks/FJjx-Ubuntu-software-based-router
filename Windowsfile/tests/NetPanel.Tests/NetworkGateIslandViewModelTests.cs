using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.Tests;

public sealed class NetworkGateIslandViewModelTests
{
    [Fact]
    public void StateChanges_UpdateBusyAndResultProperties()
    {
        var state = new NetworkGateState();
        using var viewModel = new NetworkGateIslandViewModel(
            state,
            () => "软路由在线 · AP 模式",
            () => true,
            () => Task.CompletedTask);

        state.Begin("恢复上网", new DateTime(2026, 12, 2, 10, 0, 0));

        Assert.True(viewModel.IsBusy);
        Assert.Equal("恢复上网", viewModel.OperationName);

        state.End("恢复上网", false, "无法连接");

        Assert.False(viewModel.IsBusy);
        Assert.True(viewModel.IsResultVisible);
        Assert.False(viewModel.LastOperationSucceeded);
        Assert.Equal("无法连接", viewModel.ResultDetail);
        Assert.Equal("软路由在线 · AP 模式", viewModel.ConnectionStatus);
        Assert.True(viewModel.ConnectionIsOnline);
    }

    [Fact]
    public async Task CancelAsync_InvokesCurrentOperationCancellation()
    {
        var cancelled = false;
        using var viewModel = new NetworkGateIslandViewModel(
            new NetworkGateState(),
            () => "状态未知",
            () => false,
            () =>
            {
                cancelled = true;
                return Task.CompletedTask;
            });

        await viewModel.CancelAsync();

        Assert.True(cancelled);
    }
}
