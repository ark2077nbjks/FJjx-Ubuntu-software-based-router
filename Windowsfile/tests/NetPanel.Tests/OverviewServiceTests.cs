using NetPanel.Services;
using Xunit;

namespace NetPanel.Tests;

public sealed class OverviewServiceTests
{
    [Fact]
    public async Task CollectAsyncMapsSnapshotAndForwardsCancellationToken()
    {
        var expected = new Snapshot();
        CancellationToken observed = default;
        StatusGather.Collector = token =>
        {
            observed = token;
            return Task.FromResult(expected);
        };

        using var source = new CancellationTokenSource();
        var result = await new OverviewService().CollectAsync(source.Token);

        Assert.True(result.IsSuccess);
        Assert.Same(expected, result.Value);
        Assert.Equal(source.Token, observed);
    }

    [Fact]
    public async Task CollectAsyncReturnsThreePartFailureAndLogsMessage()
    {
        StatusGather.Collector = _ =>
            Task.FromException<Snapshot>(new InvalidOperationException("远端采集失败"));

        var result = await new OverviewService().CollectAsync(CancellationToken.None);

        Assert.False(result.IsSuccess);
        Assert.Contains("状态采集失败", result.DiagnosticText);
        Assert.Contains("远端采集失败", result.DiagnosticText);
        Assert.Contains("请检查连接页配置和网络状态后重试", result.DiagnosticText);
        Assert.Contains("远端采集失败", AppPaths.LastLog);
    }
}
