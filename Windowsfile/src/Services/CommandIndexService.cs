using NetPanel.Models;

namespace NetPanel.Services;

public enum CommandIndexKind { Page, Device, Setting }

public sealed record CommandIndexItem(
    CommandIndexKind Kind,
    string Label,
    string? Hint,
    string Target);

public sealed record CommandDevice(string Mac, string Name, string? Hint);

public interface ICommandIndexService
{
    Task<Result<IReadOnlyList<CommandIndexItem>>> ReadAsync(
        IReadOnlyList<CommandDevice> cachedDevices, CancellationToken cancellationToken);
}

public sealed class CommandIndexService : ICommandIndexService
{
    private static readonly CommandIndexItem[] StaticItems =
    {
        new(CommandIndexKind.Page, "总览", "网络状态", "总览"),
        new(CommandIndexKind.Page, "设备", "局域网设备", "设备"),
        new(CommandIndexKind.Page, "流量", "流量统计", "流量"),
        new(CommandIndexKind.Page, "校园网", "认证状态", "校园网"),
        new(CommandIndexKind.Page, "网卡", "网络接口", "网卡"),
        new(CommandIndexKind.Page, "无线", "无线网络", "无线"),
        new(CommandIndexKind.Page, "连接", "软路由连接配置", "连接"),
        new(CommandIndexKind.Page, "测速", "网络速度测试", "测速"),
        new(CommandIndexKind.Page, "诊断", "网络诊断", "诊断"),
        new(CommandIndexKind.Page, "日志", "运行记录", "日志"),
        new(CommandIndexKind.Page, "系统", "软路由守护与维护", "系统"),
        new(CommandIndexKind.Page, "关于", "版本信息", "关于"),
        new(CommandIndexKind.Setting, "软路由地址与账号", "连接配置", "connection.remote"),
        new(CommandIndexKind.Setting, "校园网账号", "校园网配置", "campus.credentials"),
    };

    public Task<Result<IReadOnlyList<CommandIndexItem>>> ReadAsync(
        IReadOnlyList<CommandDevice> cachedDevices,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var items = StaticItems.Concat(cachedDevices
            .Where(device => !string.IsNullOrWhiteSpace(device.Mac))
            .Select(device => new CommandIndexItem(
                CommandIndexKind.Device,
                string.IsNullOrWhiteSpace(device.Name) ? device.Mac : device.Name,
                device.Hint,
                device.Mac)))
            .ToArray();
        return Task.FromResult(Result<IReadOnlyList<CommandIndexItem>>.Success(items));
    }
}

#if DEBUG
public sealed class DesignTimeCommandIndexService : ICommandIndexService
{
    public Task<Result<IReadOnlyList<CommandIndexItem>>> ReadAsync(
        IReadOnlyList<CommandDevice> cachedDevices, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        IReadOnlyList<CommandIndexItem> items = new[]
        {
            new CommandIndexItem(CommandIndexKind.Page, "总览", "网络状态", "总览"),
            new CommandIndexItem(CommandIndexKind.Page, "设备", "局域网设备", "设备"),
            new CommandIndexItem(CommandIndexKind.Setting, "软路由地址与账号", "连接配置", "connection.remote"),
            new CommandIndexItem(CommandIndexKind.Device, "调试设备", "192.0.2.10", "02:00:5E:10:00:01"),
        };
        return Task.FromResult(Result<IReadOnlyList<CommandIndexItem>>.Success(items));
    }
}
#endif
