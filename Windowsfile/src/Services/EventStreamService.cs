using System.IO;
using System.Globalization;
using NetPanel.Models;

namespace NetPanel.Services;

public enum RouterEventSeverity { Ok, Info, Warn, Bad }
public enum RouterEventSource { Campus, Device, Wifi, Router, System, Deploy, Watchdog }

public sealed record RouterEvent(
    DateTime Timestamp,
    RouterEventSeverity Severity,
    RouterEventSource Source,
    string Title,
    string Detail,
    string? Target);

public interface IEventStreamService
{
    Task<Result<IReadOnlyList<RouterEvent>>> ReadAsync(DateTime? lastSeen, CancellationToken cancellationToken);
}

public sealed class EventStreamService : IEventStreamService
{
    private const int MaximumEvents = 50;
    private readonly ILogService _logService;

    public EventStreamService(ILogService logService) =>
        _logService = logService ?? throw new ArgumentNullException(nameof(logService));

    public async Task<Result<IReadOnlyList<RouterEvent>>> ReadAsync(
        DateTime? lastSeen,
        CancellationToken cancellationToken)
    {
        try
        {
            var logResult = await _logService.ReadAsync(cancellationToken);
            if (!logResult.IsSuccess || logResult.Value is null)
                return Result<IReadOnlyList<RouterEvent>>.Failure(
                    logResult.Reason, logResult.PossibleCause, logResult.Solution);

            var events = new List<RouterEvent>();
            foreach (var entry in logResult.Value.Entries)
            {
                cancellationToken.ThrowIfCancellationRequested();
                if (!DateTime.TryParseExact(entry.Time, "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture,
                        DateTimeStyles.AssumeLocal, out var timestamp)) continue;
                var (source, target) = Classify(entry.Message);
                if (source is null) continue;
                var severity = entry.Level switch
                {
                    "ERROR" => RouterEventSeverity.Bad,
                    "WARN" => RouterEventSeverity.Warn,
                    _ => RouterEventSeverity.Info,
                };
                events.Add(new RouterEvent(timestamp, severity, source.Value,
                    Trim(entry.Message, 18), entry.Message, target));
            }

            events.AddRange(await ReadDeviceEventsAsync(cancellationToken));
            var result = events
                .Where(item => lastSeen is null || item.Timestamp > lastSeen.Value)
                .OrderByDescending(item => item.Timestamp)
                .Take(MaximumEvents)
                .ToArray();
            return Result<IReadOnlyList<RouterEvent>>.Success(result);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { throw; }
        catch (Exception ex)
        {
            AppPaths.Log("[事件流] 读取失败：" + ex.GetType().Name);
            return Result<IReadOnlyList<RouterEvent>>.Failure(
                "读取最近事件失败", "本机事件或日志无法读取", "检查数据目录权限后重试");
        }
    }

    private static Task<IReadOnlyList<RouterEvent>> ReadDeviceEventsAsync(CancellationToken cancellationToken) =>
        Task.Run<IReadOnlyList<RouterEvent>>(() =>
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (!File.Exists(DeviceEvents.FilePath)) return Array.Empty<RouterEvent>();
            var result = new List<RouterEvent>();
            foreach (var line in File.ReadLines(DeviceEvents.FilePath))
            {
                cancellationToken.ThrowIfCancellationRequested();
                var parts = line.Split(new[] { ',' }, 4, StringSplitOptions.None);
                if (parts.Length < 4 || !DateTime.TryParseExact(parts[0], "yyyy-MM-dd HH:mm:ss",
                        CultureInfo.InvariantCulture, DateTimeStyles.AssumeLocal, out var timestamp)) continue;
                var online = parts[3].Trim() == "上线";
                var name = parts[2] == "-" ? parts[1] : parts[2];
                var title = Trim(name + (online ? " 上线" : " 下线"), 18);
                result.Add(new RouterEvent(timestamp,
                    online ? RouterEventSeverity.Info : RouterEventSeverity.Warn,
                    RouterEventSource.Device, title, $"{parts[1]} · {parts[3].Trim()}", "device"));
            }
            return result;
        }, cancellationToken);

    private static (RouterEventSource? Source, string? Target) Classify(string message)
    {
        if (message.Contains("[校园网]", StringComparison.Ordinal)) return (RouterEventSource.Campus, "campus");
        if (message.Contains("[设备]", StringComparison.Ordinal)) return (RouterEventSource.Device, "device");
        if (message.Contains("[无线", StringComparison.Ordinal) || message.Contains("[WiFi]", StringComparison.Ordinal))
            return (RouterEventSource.Wifi, "wifi");
        if (message.Contains("[看门狗]", StringComparison.Ordinal)) return (RouterEventSource.Watchdog, "system");
        if (message.Contains("[部署]", StringComparison.Ordinal) || message.Contains("[遥控]", StringComparison.Ordinal))
            return (RouterEventSource.Deploy, "connection");
        if (message.Contains("[路由]", StringComparison.Ordinal)) return (RouterEventSource.Router, "nic");
        if (message.Contains("[系统]", StringComparison.Ordinal) || message.Contains("[状态]", StringComparison.Ordinal))
            return (RouterEventSource.System, "system");
        return (null, null);
    }

    private static string Trim(string value, int length) =>
        value.Length <= length ? value : value[..length];
}

#if DEBUG
public sealed class DesignTimeEventStreamService : IEventStreamService
{
    public Task<Result<IReadOnlyList<RouterEvent>>> ReadAsync(DateTime? lastSeen, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var now = DateTime.Now;
        IReadOnlyList<RouterEvent> items = new[]
        {
            new RouterEvent(now.AddMinutes(-2), RouterEventSeverity.Info, RouterEventSource.Device,
                "示例设备上线", "调试示例事件 · 02:00:5E:10:00:01", "device"),
            new RouterEvent(now.AddMinutes(-5), RouterEventSeverity.Ok, RouterEventSource.Campus,
                "认证状态正常", "调试示例事件", "campus"),
        };
        return Task.FromResult(Result<IReadOnlyList<RouterEvent>>.Success(
            items.Where(item => lastSeen is null || item.Timestamp > lastSeen.Value).ToArray()));
    }
}
#endif
