using System.Globalization;
using NetPanel.Models;

namespace NetPanel.Services;

public sealed record CampusRecentStatus(DateTime? LastOkAt, DateTime? LastFailAt, string? FailReason);

public enum WatchdogActionResult { Ok, Failed, Skipped }

public sealed record WatchdogRecentStatus(
    bool Installed,
    bool Auto,
    DateTime? LastActionAt,
    WatchdogActionResult? LastActionResult);

public sealed record AuthWatchdogStatus(CampusRecentStatus Campus, WatchdogRecentStatus Watchdog);

public interface IAuthWatchdogStatusService
{
    Task<Result<AuthWatchdogStatus>> ReadAsync(CancellationToken cancellationToken);
}

public sealed class AuthWatchdogStatusService : IAuthWatchdogStatusService
{
    private readonly ILogService _logService;

    public AuthWatchdogStatusService(ILogService logService) =>
        _logService = logService ?? throw new ArgumentNullException(nameof(logService));

    public async Task<Result<AuthWatchdogStatus>> ReadAsync(CancellationToken cancellationToken)
    {
        try
        {
            var logResult = await _logService.ReadAsync(cancellationToken);
            if (!logResult.IsSuccess || logResult.Value is null)
                return Result<AuthWatchdogStatus>.Failure(
                    logResult.Reason, logResult.PossibleCause, logResult.Solution);

            var snapshot = await StatusGather.CollectAsync(cancellationToken);
            cancellationToken.ThrowIfCancellationRequested();
            var campus = ReadCampusStatus(logResult.Value.Entries);
            var watchdog = ReadWatchdogStatus(snapshot, logResult.Value.Entries);
            return Result<AuthWatchdogStatus>.Success(new AuthWatchdogStatus(campus, watchdog));
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested) { throw; }
        catch (Exception ex)
        {
            AppPaths.Log("[状态] 认证与看门狗读取失败：" + ex.GetType().Name);
            return Result<AuthWatchdogStatus>.Failure(
                "读取认证与看门狗状态失败", "本机日志或软路由状态无法读取", "检查日志目录和软路由连接后重试");
        }
    }

    private static CampusRecentStatus ReadCampusStatus(IReadOnlyList<LogEntry> entries)
    {
        DateTime? lastOk = null;
        DateTime? lastFail = null;
        string? failReason = null;
        foreach (var entry in entries)
        {
            if (!entry.Message.Contains("[校园网]", StringComparison.Ordinal)
                || !entry.Message.Contains("门户查询：online=", StringComparison.Ordinal)) continue;
            if (!TryTimestamp(entry.Time, out var timestamp)) continue;
            var success = entry.Message.EndsWith("online=True", StringComparison.OrdinalIgnoreCase);
            if (success) lastOk ??= timestamp;
            else
            {
                lastFail ??= timestamp;
                failReason ??= "门户未确认账号在线";
            }
        }
        return new CampusRecentStatus(lastOk, lastFail, failReason);
    }

    private static WatchdogRecentStatus ReadWatchdogStatus(Snapshot snapshot, IReadOnlyList<LogEntry> entries)
    {
        var value = snapshot.MiniSections.SelectMany(section => section.Rows)
            .FirstOrDefault(row => row.Label == "守护")?.Value ?? "";
        var installed = !string.IsNullOrWhiteSpace(value)
            && !value.Contains("没装看门狗", StringComparison.Ordinal);
        var auto = installed && StatusGather.LastWatchMode == "act";
        var action = entries.FirstOrDefault(entry =>
            entry.Message.Contains("[看门狗]", StringComparison.Ordinal)
            && entry.Message.Contains("重启 AP 请求", StringComparison.Ordinal));
        if (action is null || !TryTimestamp(action.Time, out var timestamp))
            return new WatchdogRecentStatus(installed, auto, null, null);

        var result = action.Message.Contains("失败", StringComparison.Ordinal)
            ? WatchdogActionResult.Failed
            : action.Message.Contains("跳过", StringComparison.Ordinal)
                ? WatchdogActionResult.Skipped
                : WatchdogActionResult.Ok;
        return new WatchdogRecentStatus(installed, auto, timestamp, result);
    }

    private static bool TryTimestamp(string text, out DateTime timestamp) =>
        DateTime.TryParseExact(text, "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeLocal, out timestamp);
}

#if DEBUG
public sealed class DesignTimeAuthWatchdogStatusService : IAuthWatchdogStatusService
{
    public Task<Result<AuthWatchdogStatus>> ReadAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var now = DateTime.Now;
        return Task.FromResult(Result<AuthWatchdogStatus>.Success(new AuthWatchdogStatus(
            new CampusRecentStatus(now.AddHours(-3), now.AddDays(-1), "门户未确认账号在线"),
            new WatchdogRecentStatus(true, false, now.AddMinutes(-20), WatchdogActionResult.Skipped))));
    }
}
#endif
