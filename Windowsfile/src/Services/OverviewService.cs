using NetPanel.Models;

namespace NetPanel.Services;

public sealed class OverviewService : IOverviewService
{
    public async Task<Result<Snapshot>> CollectAsync(CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var snapshot = await StatusGather.CollectAsync(cancellationToken);
            cancellationToken.ThrowIfCancellationRequested();
            return Result<Snapshot>.Success(snapshot);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            var detail = ex.Message;
            AppPaths.Log($"状态采集异常：{ex.GetType().Name}：{detail}");
            return Result<Snapshot>.Failure(
                "状态采集失败",
                $"采集异常：{detail}",
                "请检查连接页配置和网络状态后重试");
        }
    }
}
