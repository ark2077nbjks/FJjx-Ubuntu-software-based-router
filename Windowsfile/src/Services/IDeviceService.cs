using NetPanel.Models;

namespace NetPanel.Services;

public interface IDeviceService
{
    Task<Result<DeviceScanResult>> ScanAsync(
        string cidrText,
        RemoteConfig remoteConfig,
        bool deep,
        Action<string>? progress,
        CancellationToken cancellationToken);

    Task<Result<string>> BlockAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("拉黑", cancellationToken);

    Task<Result<string>> UnblockAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("解除拉黑", cancellationToken);

    Task<Result<string>> UnblockAllAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("解除全部拉黑", cancellationToken);

    Task<Result<string>> SetStaticIpAsync(
        string mac,
        string ip,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("固定 IP", cancellationToken);

    Task<Result<string>> ClearStaticIpAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("清除固定 IP", cancellationToken);

    /// <summary>下行和上行分别保存，值为 0 时仍是限速参数，不表示清除规则。</summary>
    Task<Result<string>> SetLimitAsync(
        string mac,
        int downKbps,
        int upKbps,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("设置双向限速", cancellationToken);

    Task<Result<string>> ClearLimitAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("清除限速", cancellationToken);

    Task<Result<string>> WakeAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignActionAsync("唤醒设备", cancellationToken);

    Task<Result<IReadOnlyDictionary<string, string>>> LoadLeasesAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => DesignLeasesAsync(cancellationToken);

    Task<Result<IReadOnlyDictionary<string, string>>> LoadPinsAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) => LoadLeasesAsync(remoteConfig, cancellationToken);

    Task<Result<string>> DetectScanSubnetAsync(
        CancellationToken cancellationToken) => DesignScanSubnetAsync(cancellationToken);

    private static Task<Result<string>> DesignActionAsync(string action, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
#if DEBUG
        return Task.FromResult(Result<string>.Success($"设计时假操作：{action} 示例设备 192.0.2.10"));
#else
        return NotImplementedAsync<string>(cancellationToken);
#endif
    }

    private static Task<Result<IReadOnlyDictionary<string, string>>> DesignLeasesAsync(
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
#if DEBUG
        IReadOnlyDictionary<string, string> leases = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            ["02:00:5E:10:00:01"] = "192.0.2.10",
        };
        return Task.FromResult(Result<IReadOnlyDictionary<string, string>>.Success(leases));
#else
        return NotImplementedAsync<IReadOnlyDictionary<string, string>>(cancellationToken);
#endif
    }

    private static Task<Result<string>> DesignScanSubnetAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
#if DEBUG
        return Task.FromResult(Result<string>.Success("192.0.2.0/24"));
#else
        return NotImplementedAsync<string>(cancellationToken);
#endif
    }

    private static Task<Result<T>> NotImplementedAsync<T>(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<T>.Failure(
            "设备动作尚不可用",
            "真实设备服务尚未接入",
            "等待 B4 服务实现后重试"));
    }
}
