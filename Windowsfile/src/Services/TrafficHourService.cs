using NetPanel.Models;

namespace NetPanel.Services;

public sealed record HourlyTrafficPoint(int HourIndex, double DownMb, double UpMb, bool Partial, int ElapsedMin);

public interface ITrafficHourService
{
    Task<Result<IReadOnlyList<HourlyTrafficPoint>>> ReadTodayAsync(CancellationToken cancellationToken);
}

public sealed class TrafficHourService : ITrafficHourService
{
    public async Task<Result<IReadOnlyList<HourlyTrafficPoint>>> ReadTodayAsync(CancellationToken cancellationToken)
    {
        try
        {
            var points = await Task.Run<IReadOnlyList<HourlyTrafficPoint>>(() =>
            {
                cancellationToken.ThrowIfCancellationRequested();
                var now = DateTime.Now;
                var buckets = Traffic.HourlyBuckets(now.Date);
                return Enumerable.Range(0, 24).Select(hour => new HourlyTrafficPoint(
                    hour,
                    buckets[hour][0],
                    buckets[hour][1],
                    hour == now.Hour,
                    hour < now.Hour ? 60 : hour == now.Hour ? now.Minute : 0)).ToArray();
            }, cancellationToken);
            return Result<IReadOnlyList<HourlyTrafficPoint>>.Success(points);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { throw; }
        catch (Exception ex)
        {
            AppPaths.Log("[流量] 小时统计读取失败：" + ex.GetType().Name);
            return Result<IReadOnlyList<HourlyTrafficPoint>>.Failure(
                "读取小时流量失败", "本机流量记录无法读取", "检查数据目录权限后重试");
        }
    }
}

#if DEBUG
public sealed class DesignTimeTrafficHourService : ITrafficHourService
{
    public Task<Result<IReadOnlyList<HourlyTrafficPoint>>> ReadTodayAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var hourNow = DateTime.Now.Hour;
        IReadOnlyList<HourlyTrafficPoint> points = Enumerable.Range(0, 24)
            .Select(hour => new HourlyTrafficPoint(hour,
                hour is 8 or 12 or 18 ? 8.4 : 0.8,
                hour is 8 or 12 or 18 ? 3.2 : 0.3,
                hour == hourNow,
                hour < hourNow ? 60 : hour == hourNow ? DateTime.Now.Minute : 0))
            .ToArray();
        return Task.FromResult(Result<IReadOnlyList<HourlyTrafficPoint>>.Success(points));
    }
}
#endif
