using NetPanel.Models;

namespace NetPanel.Services;

public sealed class DeviceService : IDeviceService
{
    public async Task<Result<DeviceScanResult>> ScanAsync(
        string cidrText,
        RemoteConfig remoteConfig,
        bool deep,
        Action<string>? progress,
        CancellationToken cancellationToken)
    {
        var cidrs = DeviceAddressRules.SplitCidrs(cidrText);
        if (cidrs.Count == 0)
        {
            return Result<DeviceScanResult>.Failure(
                "扫描参数无效",
                "没有提供可扫描的网段",
                "请输入例如 192.168.1.0/24 的网段后重试");
        }

        foreach (var cidr in cidrs)
        {
            if (DeviceAddressRules.IsSupportedCidr(cidr)) continue;
            return Result<DeviceScanResult>.Failure(
                "扫描参数无效",
                $"网段「{cidr}」不是当前支持的 /24 格式",
                "请使用例如 192.168.1.0/24 的网段");
        }

        try
        {
            var localCidrs = LanScan.LocalCidrs();
            var mismatch = localCidrs.Count > 0 && !cidrs.Any(localCidrs.Contains);
            var merged = new List<LanDevice>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            for (var index = 0; index < cidrs.Count; index++)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var cidr = cidrs[index];
                var prefix = cidrs.Count > 1 ? $"[{index + 1}/{cidrs.Count}] {cidr}　" : "";
                var part = await LanScan.ScanAsync(
                    cidr,
                    remoteConfig,
                    deep,
                    message => progress?.Invoke(prefix + message),
                    cancellationToken);

                foreach (var device in part)
                {
                    var key = !string.IsNullOrWhiteSpace(device.Mac) && device.Mac != "—"
                        ? device.Mac
                        : device.Ip;
                    if (string.IsNullOrWhiteSpace(key) || !seen.Add(key)) continue;
                    merged.Add(device);
                }
            }

            cancellationToken.ThrowIfCancellationRequested();
            return Result<DeviceScanResult>.Success(new DeviceScanResult
            {
                Devices = merged,
                RequestedCidrs = cidrs,
                LocalCidrs = localCidrs,
                NetworkMismatch = mismatch,
            });
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 扫描异常：" + ex.GetType().Name);
            return Result<DeviceScanResult>.Failure(
                "设备扫描失败",
                "本机邻居表或远端设备表读取未完成",
                "检查网段和连接配置后重试");
        }
    }

    public async Task<Result<IReadOnlyDictionary<string, string>>> LoadPinsAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var (ok, detail) = await RouterCtl.RunAsync(remoteConfig, "lease-list");
            cancellationToken.ThrowIfCancellationRequested();
            if (!ok)
            {
                return Result<IReadOnlyDictionary<string, string>>.Failure(
                    "读取固定租约失败",
                    "软路由没有返回租约列表",
                    "确认遥控助手已安装并重试");
            }

            var pins = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (var line in detail.Split('\n'))
            {
                var parts = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                if (parts.Length >= 2 && parts[0].Contains(':') && System.Net.IPAddress.TryParse(parts[1], out _))
                    pins[parts[0]] = parts[1];
            }

            return Result<IReadOnlyDictionary<string, string>>.Success(pins);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 固定租约读取异常：" + ex.GetType().Name);
            return Result<IReadOnlyDictionary<string, string>>.Failure(
                "读取固定租约失败",
                "读取软路由租约文件时发生异常",
                "检查连接配置后重试");
        }
    }
}
