using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.Tests;

public class NetworkGateCoreTests
{
    [Fact]
    public void TryEnter_SecondCallSucceeds_WhileBusyIsRejected()
    {
        var core = new NetworkGateCore();
        var at = new DateTime(2026, 12, 2, 10, 0, 0);

        Assert.True(core.TryEnter("恢复上网", at));
        Assert.True(core.IsBusy);
        Assert.Equal("恢复上网", core.Current);
        Assert.Equal(at, core.StartedAt);

        Assert.False(core.TryEnter("校园网注销", at.AddSeconds(1)));
        Assert.Equal("恢复上网", core.Current);   // 第二次不改写当前占用者
        Assert.Equal(at, core.StartedAt);
    }

    [Fact]
    public void Exit_ReleasesLock_SoNextEnterSucceeds()
    {
        var core = new NetworkGateCore();
        Assert.True(core.TryEnter("A", DateTime.Now));
        core.Exit();
        Assert.False(core.IsBusy);
        Assert.Null(core.Current);

        Assert.True(core.TryEnter("B", DateTime.Now));
        Assert.Equal("B", core.Current);
    }

    [Fact]
    public void TryEnter_BlankLabel_FallsBackToDefaultName()
    {
        var core = new NetworkGateCore();
        Assert.True(core.TryEnter("   ", DateTime.Now));
        Assert.Equal("网络操作", core.Current);
    }

    [Fact]
    public void ConcurrentTryEnter_OnlyOneWins()
    {
        var core = new NetworkGateCore();
        var winners = 0;
        var start = new ManualResetEventSlim(false);

        var workers = Enumerable.Range(0, 8).Select(i => new Thread(() =>
        {
            start.Wait();
            if (core.TryEnter("op" + i, DateTime.Now)) Interlocked.Increment(ref winners);
        })).ToList();

        foreach (var t in workers) t.Start();
        start.Set();
        foreach (var t in workers) t.Join();

        Assert.Equal(1, winners);
        Assert.True(core.IsBusy);
    }

    [Fact]
    public void RepeatedEnterExit_LeavesLockCleanEachRound()
    {
        var core = new NetworkGateCore();
        for (var i = 0; i < 100; i++)
        {
            Assert.True(core.TryEnter("round" + i, DateTime.Now));
            core.Exit();
            Assert.False(core.IsBusy);
        }
    }

    [Fact]
    public async Task RunAsync_ActionThrows_ReleasesLock()
    {
        var core = new NetworkGateCore();

        var outcome = await core.RunAsync(
            "boom", _ => throw new InvalidOperationException("boom"), DateTime.Now);

        Assert.True(outcome.Ran);
        Assert.False(outcome.Ok);
        Assert.Contains("boom", outcome.Detail);
        Assert.False(core.IsBusy);
        Assert.Null(core.Current);
    }

    [Fact]
    public async Task RunAsync_ActionCancelled_ReleasesLock()
    {
        var core = new NetworkGateCore();

        var outcome = await core.RunAsync(
            "cancel", _ => throw new OperationCanceledException(), DateTime.Now);

        Assert.True(outcome.Ran);
        Assert.False(outcome.Ok);
        Assert.Equal("已取消", outcome.Detail);
        Assert.False(core.IsBusy);
        Assert.Null(core.Current);
    }

    [Fact]
    public async Task RunAsync_SecondCallWhileBusy_IsRejected_AndFirstStillReleases()
    {
        var core = new NetworkGateCore();
        var gate = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);

        var first = core.RunAsync("first", async _ =>
        {
            await gate.Task;
            return (true, "ok");
        }, DateTime.Now);

        Assert.True(core.IsBusy);
        var second = await core.RunAsync("second", _ => Task.FromResult((true, "x")), DateTime.Now);
        Assert.False(second.Ran);
        Assert.True(core.IsBusy);   // 第二次被拒不影响第一次持锁

        gate.SetResult(true);
        var firstOutcome = await first;
        Assert.True(firstOutcome.Ok);
        Assert.False(core.IsBusy);
    }

    [Fact]
    public async Task RunAsync_OnEnteredThrows_ReleasesLock()
    {
        var core = new NetworkGateCore();

        var outcome = await core.RunAsync(
            "enter-boom",
            _ => Task.FromResult((true, "ok")),
            DateTime.Now,
            onEntered: (_, _) => throw new InvalidOperationException("enter callback boom"));

        Assert.True(outcome.Ran);
        Assert.False(outcome.Ok);
        Assert.Contains("enter callback boom", outcome.Detail);
        Assert.False(core.IsBusy);
        Assert.Null(core.Current);
    }

    [Fact]
    public async Task RunAsync_CancelCurrent_CancelsActiveOperationAndReleasesLock()
    {
        var core = new NetworkGateCore();
        var started = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);

        var running = core.RunAsync("正在执行", async cancellationToken =>
        {
            started.SetResult();
            await Task.Delay(Timeout.InfiniteTimeSpan, cancellationToken);
            return (true, "完成");
        }, DateTime.Now);

        await started.Task;

        Assert.True(core.CancelCurrent());

        var result = await running;
        Assert.True(result.Ran);
        Assert.False(result.Ok);
        Assert.Equal("已取消", result.Detail);
        Assert.False(core.IsBusy);
        Assert.False(core.CancelCurrent());
    }
}
