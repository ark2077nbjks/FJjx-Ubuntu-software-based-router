using System.IO;
using System.Globalization;
using NetPanel.Models;

namespace NetPanel.Services;

public enum DeviceTimelineType { Join, Leave, Roam, Block, Unblock, Limit, Pin }
public enum DeviceTimelineActor { Auto, User }

public sealed record DeviceTimelineEvent(
    DateTime Timestamp,
    string Mac,
    DeviceTimelineType Type,
    string? Band,
    int? Signal,
    string? Reason,
    DeviceTimelineActor By);

public interface IDeviceTimelineService
{
    Task<Result<IReadOnlyList<DeviceTimelineEvent>>> ReadAsync(
        string mac, DateTime? since, CancellationToken cancellationToken);
}

public sealed class DeviceTimelineService : IDeviceTimelineService
{
    public async Task<Result<IReadOnlyList<DeviceTimelineEvent>>> ReadAsync(
        string mac,
        DateTime? since,
        CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(mac))
            return Result<IReadOnlyList<DeviceTimelineEvent>>.Failure(
                "读取设备时间线失败", "设备 MAC 地址为空", "选择一台设备后重试");

        try
        {
            var now = DateTime.Now;
            var oldest = now.AddHours(-24);
            var cutoff = since is not null && since.Value > oldest ? since.Value : oldest;
            var events = await Task.Run<IReadOnlyList<DeviceTimelineEvent>>(() =>
            {
                cancellationToken.ThrowIfCancellationRequested();
                if (!File.Exists(DeviceEvents.FilePath)) return Array.Empty<DeviceTimelineEvent>();
                var rows = new List<DeviceTimelineEvent>();
                foreach (var line in File.ReadLines(DeviceEvents.FilePath))
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    var fields = line.Split(new[] { ',' }, 4, StringSplitOptions.None);
                    if (fields.Length < 4 || !fields[1].Equals(mac, StringComparison.OrdinalIgnoreCase)) continue;
                    if (!DateTime.TryParseExact(fields[0], "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture,
                            DateTimeStyles.AssumeLocal, out var timestamp) || timestamp < cutoff) continue;
                    var type = fields[3].Trim() switch
                    {
                        "上线" => DeviceTimelineType.Join,
                        "下线" => DeviceTimelineType.Leave,
                        _ => (DeviceTimelineType?)null,
                    };
                    if (type is null) continue;
                    rows.Add(new DeviceTimelineEvent(timestamp, fields[1], type.Value,
                        null, null, null, DeviceTimelineActor.Auto));
                }
                return rows.OrderByDescending(item => item.Timestamp).ToArray();
            }, cancellationToken);
            return Result<IReadOnlyList<DeviceTimelineEvent>>.Success(events);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { throw; }
        catch (Exception ex)
        {
            AppPaths.Log("[设备时间线] 读取失败：" + ex.GetType().Name);
            return Result<IReadOnlyList<DeviceTimelineEvent>>.Failure(
                "读取设备时间线失败", "设备事件文件无法读取", "检查数据目录权限后重试");
        }
    }
}

#if DEBUG
public sealed class DesignTimeDeviceTimelineService : IDeviceTimelineService
{
    public Task<Result<IReadOnlyList<DeviceTimelineEvent>>> ReadAsync(
        string mac, DateTime? since, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var now = DateTime.Now;
        IReadOnlyList<DeviceTimelineEvent> events = new[]
        {
            new DeviceTimelineEvent(now.AddMinutes(-3), "02:00:5E:10:00:01", DeviceTimelineType.Join,
                "5G", -48, null, DeviceTimelineActor.Auto),
            new DeviceTimelineEvent(now.AddMinutes(-12), "02:00:5E:10:00:01", DeviceTimelineType.Leave,
                null, null, "timeout", DeviceTimelineActor.Auto),
        };
        return Task.FromResult(Result<IReadOnlyList<DeviceTimelineEvent>>.Success(
            events.Where(item => item.Timestamp >= (since ?? now.AddHours(-24))
                && item.Mac.Equals(mac, StringComparison.OrdinalIgnoreCase)).ToArray()));
    }
}
#endif
