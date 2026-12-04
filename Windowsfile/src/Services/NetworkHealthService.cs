using NetPanel.Models;

namespace NetPanel.Services;

public enum NetworkHealthState { Ok, Warn, Bad, Unknown }

public sealed record NetworkHealthItem(
    string Id,
    string Label,
    NetworkHealthState State,
    string Summary,
    string Reason,
    string Action,
    string? Target,
    DateTime? CheckedAt);

public interface INetworkHealthService
{
    Task<Result<IReadOnlyList<NetworkHealthItem>>> ReadAsync(CancellationToken cancellationToken);
}

public sealed class NetworkHealthService : INetworkHealthService
{
    public async Task<Result<IReadOnlyList<NetworkHealthItem>>> ReadAsync(CancellationToken cancellationToken)
    {
        try
        {
            var snapshot = await StatusGather.CollectAsync(cancellationToken);
            cancellationToken.ThrowIfCancellationRequested();
            var now = DateTime.Now;
            IReadOnlyList<NetworkHealthItem> items = new[]
            {
                ReadSafely(() => ReadWan(snapshot, now), "wan", "外网", "检查校园网", "campus", cancellationToken),
                ReadSafely(() => ReadRouter(snapshot, now), "router", "软路由", "检查连接", "system", cancellationToken),
                ReadSafely(() => ReadWifi(snapshot, now), "wifi", "无线", "检查无线", "wifi", cancellationToken),
                ReadSafely(() => ReadMetric("storage", "存储", snapshot.MiniDisk, "检查系统存储", "system", now),
                    "storage", "存储", "检查系统存储", "system", cancellationToken),
                ReadSafely(() => ReadMetric("cpu", "负载", snapshot.MiniLoad, "查看系统负载", "system", now),
                    "cpu", "负载", "查看系统负载", "system", cancellationToken),
                ReadSafely(() => ReadWatchdog(snapshot, now), "watchdog", "守护", "查看远端守护", "system", cancellationToken),
            };
            return Result<IReadOnlyList<NetworkHealthItem>>.Success(items);
        }
        catch (OperationCanceledException) { throw; }
        catch (Exception ex)
        {
            AppPaths.Log("[健康] 读取失败：" + ex.GetType().Name);
            return Result<IReadOnlyList<NetworkHealthItem>>.Failure(
                "读取网络健康状态失败", "状态采集没有完成", "检查本机网络和软路由连接后重试");
        }
    }

    private static NetworkHealthItem ReadSafely(
        Func<NetworkHealthItem> read,
        string id,
        string label,
        string action,
        string? target,
        CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            return read();
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            AppPaths.Log($"[健康] {id} 读取失败：{exception.GetType().Name}");
            return Item(
                id,
                label,
                NetworkHealthState.Unknown,
                "暂不可知",
                "该项状态采集失败",
                action,
                target,
                null);
        }
    }

    private static NetworkHealthItem ReadWan(Snapshot snapshot, DateTime now)
    {
        var value = snapshot.CampusSections.SelectMany(section => section.Rows)
            .FirstOrDefault(row => row.Label == "连通测试")?.Value ?? "";
        if (value.StartsWith("204", StringComparison.Ordinal))
            return Item("wan", "外网", NetworkHealthState.Ok, "已认证", "204 连通性探测通过", "查看校园网", "campus", now);
        if (value.Contains("失败", StringComparison.Ordinal))
            return Item("wan", "外网", NetworkHealthState.Unknown, "暂不可知", "连通性探测未完成", "检查校园网", "campus", null);
        return Item("wan", "外网", NetworkHealthState.Bad, "无法连通", "204 连通性探测未通过", "检查校园网", "campus", now);
    }

    private static NetworkHealthItem ReadRouter(Snapshot snapshot, DateTime now)
    {
        var status = snapshot.MiniSections.SelectMany(section => section.Rows)
            .FirstOrDefault(row => row.Label == "状态")?.Value ?? "";
        if (snapshot.MiniOnline)
            return Item("router", "软路由", NetworkHealthState.Ok, "在线", "软路由状态采集成功", "查看系统", "system", now);
        if (status.Contains("还没配置", StringComparison.Ordinal))
            return Item("router", "软路由", NetworkHealthState.Unknown, "尚未配置", "连接信息尚未设置", "配置连接", "connection", null);
        if (status.Contains("连不上", StringComparison.Ordinal) || status.Contains("认证失败", StringComparison.Ordinal))
            return Item("router", "软路由", NetworkHealthState.Bad, "连接失败", "无法读取软路由状态", "检查连接", "system", now);
        return Item("router", "软路由", NetworkHealthState.Unknown, "暂不可知", "没有可用的软路由状态", "检查连接", "system", null);
    }

    private static NetworkHealthItem ReadWifi(Snapshot snapshot, DateTime now)
    {
        var rows = snapshot.LocalSections.FirstOrDefault(section => section.Title == "无线连接")?.Rows;
        var state = rows?.FirstOrDefault(row => row.Label == "状态")?.Value ?? "";
        var ssid = rows?.FirstOrDefault(row => row.Label == "SSID")?.Value ?? "";
        if (state.Contains("已连接", StringComparison.Ordinal) || !string.IsNullOrWhiteSpace(ssid))
            return Item("wifi", "无线", NetworkHealthState.Ok, "已连接",
                string.IsNullOrWhiteSpace(state) ? "已连接到无线网络" : state, "查看无线", "wifi", now);
        if (state.Contains("未连接", StringComparison.Ordinal) || state.Contains("已断开", StringComparison.Ordinal))
            return Item("wifi", "无线", NetworkHealthState.Warn, "未连接", state, "检查无线", "wifi", now);
        return Item("wifi", "无线", NetworkHealthState.Unknown, "暂不可知", "没有可用的无线状态", "检查无线", "wifi", null);
    }

    private static NetworkHealthItem ReadMetric(
        string id, string label, string value, string action, string target, DateTime now)
    {
        if (string.IsNullOrWhiteSpace(value) || value == "—")
            return Item(id, label, NetworkHealthState.Unknown, "暂不可知", "状态采集未返回该项", action, target, null);
        return Item(id, label, NetworkHealthState.Unknown, Trim(value, 14),
            "已采集；当前没有该指标的告警阈值", action, target, now);
    }

    private static NetworkHealthItem ReadWatchdog(Snapshot snapshot, DateTime now)
    {
        var value = snapshot.MiniSections.SelectMany(section => section.Rows)
            .FirstOrDefault(row => row.Label == "守护")?.Value ?? "";
        if (value.Contains("没装看门狗", StringComparison.Ordinal))
            return Item("watchdog", "守护", NetworkHealthState.Warn, "未安装", value, "查看远端守护", "system", now);
        if (value.Contains("正常", StringComparison.Ordinal))
            return Item("watchdog", "守护", NetworkHealthState.Ok, "正常", value, "查看远端守护", "system", now);
        if (value.Contains("假在线", StringComparison.Ordinal) || value.Contains("自动重启", StringComparison.Ordinal))
            return Item("watchdog", "守护", NetworkHealthState.Warn, "有异常记录", value, "查看远端守护", "system", now);
        return Item("watchdog", "守护", NetworkHealthState.Unknown, "暂不可知", "没有可用的看门狗状态", "查看远端守护", "system", null);
    }

    private static NetworkHealthItem Item(
        string id, string label, NetworkHealthState state, string summary, string reason,
        string action, string? target, DateTime? checkedAt) =>
        new(id, label, state, summary, reason, action, target, checkedAt);

    private static string Trim(string value, int length) =>
        value.Length <= length ? value : value[..length];
}

#if DEBUG
public sealed class DesignTimeNetworkHealthService : INetworkHealthService
{
    public Task<Result<IReadOnlyList<NetworkHealthItem>>> ReadAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var now = DateTime.Now;
        IReadOnlyList<NetworkHealthItem> items = new[]
        {
            new NetworkHealthItem("wan", "外网", NetworkHealthState.Ok, "已认证", "204 连通性探测通过", "查看校园网", "campus", now),
            new NetworkHealthItem("router", "软路由", NetworkHealthState.Ok, "在线", "状态采集成功", "查看系统", "system", now),
            new NetworkHealthItem("wifi", "无线", NetworkHealthState.Ok, "已连接", "调试示例无线", "查看无线", "wifi", now),
            new NetworkHealthItem("storage", "存储", NetworkHealthState.Unknown, "示例 42%", "调试示例指标", "查看系统", "system", now),
            new NetworkHealthItem("cpu", "负载", NetworkHealthState.Unknown, "示例 0.42", "调试示例指标", "查看系统", "system", now),
            new NetworkHealthItem("watchdog", "守护", NetworkHealthState.Ok, "正常", "调试示例看门狗", "查看远端守护", "system", now),
        };
        return Task.FromResult(Result<IReadOnlyList<NetworkHealthItem>>.Success(items));
    }
}
#endif
