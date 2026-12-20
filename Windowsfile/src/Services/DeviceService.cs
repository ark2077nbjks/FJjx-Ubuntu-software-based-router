using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Text.Json;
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
        cancellationToken.ThrowIfCancellationRequested();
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
            // 本机邻居表没有拉黑信息；合并各网段后只读一次软路由设备表。
            string? blockListWarning = null;
            if (!remoteConfig.IsConfigured)
                blockListWarning = "未配置软路由连接，请先在连接页配置后重新扫描。";
            else
            {
                progress?.Invoke("正在读取拉黑状态…");
                var list = await RunCommandAsync("读取拉黑状态", "dev-list", remoteConfig, cancellationToken);
                if (!list.IsSuccess || list.Value is null || !DeviceBlockList.TryApply(list.Value, merged))
                    blockListWarning = "无法确认拉黑状态，请检查连接和设备管理脚本后重新扫描。";
            }
            return Result<DeviceScanResult>.Success(new DeviceScanResult
            {
                Devices = merged,
                BlockListWarning = blockListWarning,
                RequestedCidrs = cidrs,
                LocalCidrs = localCidrs,
                NetworkMismatch = mismatch,
            });
        }
        catch (OperationCanceledException)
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

    public Task<Result<string>> BlockAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) =>
        RunMacCommandAsync("拉黑设备", "dev-block", mac, remoteConfig, cancellationToken);

    public Task<Result<string>> UnblockAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) =>
        RunMacCommandAsync("解除设备拉黑", "dev-unblock", mac, remoteConfig, cancellationToken);

    public async Task<Result<string>> UnblockAllAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken) =>
        await RunCommandAsync("解除全部设备拉黑", "dev-unblock-all", remoteConfig, cancellationToken);

    public Task<Result<string>> SetStaticIpAsync(
        string mac,
        string ip,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!DeviceAddressRules.TryNormalizeMac(mac, out var normalizedMac))
            return Task.FromResult(InvalidInput("设置固定租约", "MAC 地址格式无效", "请输入完整的六组十六进制 MAC 地址"));
        if (!IPAddress.TryParse(ip, out var address) || address.AddressFamily != AddressFamily.InterNetwork)
            return Task.FromResult(InvalidInput("设置固定租约", "IPv4 地址格式无效", "请输入设备所在 LAN 网段中的 IPv4 地址"));

        return SaveAndApplyLeaseAsync(
            "设置固定租约",
            $"lease-set {normalizedMac} {address}",
            remoteConfig,
            cancellationToken);
    }

    public Task<Result<string>> ClearStaticIpAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!DeviceAddressRules.TryNormalizeMac(mac, out var normalizedMac))
            return Task.FromResult(InvalidInput("清除固定租约", "MAC 地址格式无效", "请输入完整的六组十六进制 MAC 地址"));

        return SaveAndApplyLeaseAsync(
            "清除固定租约",
            $"lease-del {normalizedMac}",
            remoteConfig,
            cancellationToken);
    }

    public async Task<Result<string>> SetLimitAsync(
        string mac,
        int downKbps,
        int upKbps,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!DeviceAddressRules.TryNormalizeMac(mac, out var normalizedMac))
            return InvalidInput("设置设备限速", "MAC 地址格式无效", "请输入完整的六组十六进制 MAC 地址");
        if (!IsSupportedLimit(downKbps) || !IsSupportedLimit(upKbps))
            return InvalidInput("设置设备限速", "限速值无效", "限速值需为 0 或 64 至 999999 Kbit/s");

        var ipResult = await FindDeviceIpAsync(normalizedMac, remoteConfig, cancellationToken);
        if (!ipResult.IsSuccess || ipResult.Value is null)
            return Result<string>.Failure(ipResult.Reason, ipResult.PossibleCause, ipResult.Solution);

        var down = downKbps.ToString(CultureInfo.InvariantCulture);
        var up = upKbps.ToString(CultureInfo.InvariantCulture);
        return await RunCommandAsync(
            "设置设备限速",
            $"limit-set {ipResult.Value} {down} {up}",
            remoteConfig,
            cancellationToken);
    }

    public async Task<Result<string>> ClearLimitAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!DeviceAddressRules.TryNormalizeMac(mac, out var normalizedMac))
            return InvalidInput("清除设备限速", "MAC 地址格式无效", "请输入完整的六组十六进制 MAC 地址");

        var ipResult = await FindDeviceIpAsync(normalizedMac, remoteConfig, cancellationToken);
        if (!ipResult.IsSuccess || ipResult.Value is null)
            return Result<string>.Failure(ipResult.Reason, ipResult.PossibleCause, ipResult.Solution);

        return await RunCommandAsync(
            "清除设备限速",
            $"limit-del {ipResult.Value}",
            remoteConfig,
            cancellationToken);
    }

    public async Task<Result<string>> WakeAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!DeviceAddressRules.TryNormalizeMac(mac, out var normalizedMac))
            return InvalidInput("唤醒设备", "MAC 地址格式无效", "请输入完整的六组十六进制 MAC 地址");

        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var result = await Task.Run(() => Wol.Send(normalizedMac), cancellationToken);
            cancellationToken.ThrowIfCancellationRequested();
            return result.Ok
                ? Result<string>.Success(result.Msg)
                : Result<string>.Failure("唤醒设备失败", result.Msg, "确认设备支持 Wake-on-LAN 并与本机处于可广播的网络中");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] WoL 异常：" + ex.GetType().Name);
            return Result<string>.Failure("唤醒设备失败", "发送 Wake-on-LAN 数据包时发生异常", "检查本机网络后重试");
        }
    }

    public async Task<Result<IReadOnlyDictionary<string, string>>> LoadLeasesAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        var command = await RunCommandAsync("读取固定租约", "lease-list", remoteConfig, cancellationToken);
        if (!command.IsSuccess || command.Value is null)
        {
            return Result<IReadOnlyDictionary<string, string>>.Failure(
                command.Reason,
                command.PossibleCause,
                command.Solution);
        }

        var leases = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var line in command.Value.Split('\n', StringSplitOptions.RemoveEmptyEntries))
        {
            cancellationToken.ThrowIfCancellationRequested();
            var parts = line.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 2 || !DeviceAddressRules.TryNormalizeMac(parts[0], out var mac)) continue;
            if (!IPAddress.TryParse(parts[1], out var address) || address.AddressFamily != AddressFamily.InterNetwork) continue;
            leases[mac] = address.ToString();
        }

        return Result<IReadOnlyDictionary<string, string>>.Success(leases);
    }

    public async Task<Result<string>> DetectScanSubnetAsync(CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var cidr = await Task.Run(() => LanScan.GuessLocalCidrAsync(cancellationToken), cancellationToken);
            cancellationToken.ThrowIfCancellationRequested();
            if (DeviceAddressRules.IsSupportedCidr(cidr))
                return Result<string>.Success(cidr);

            return Result<string>.Failure(
                "未检测到可扫描网段",
                string.IsNullOrWhiteSpace(cidr) ? "本机没有可用的 IPv4 网段" : $"检测到的网段「{cidr}」不是当前支持的 /24 格式",
                "连接到 IPv4 LAN 后重试，或手动输入 /24 网段");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 网段检测异常：" + ex.GetType().Name);
            return Result<string>.Failure("网段检测失败", "读取本机 IPv4 网卡信息时发生异常", "检查网卡状态后重试");
        }
    }

    private async Task<Result<string>> RunMacCommandAsync(
        string action,
        string command,
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!DeviceAddressRules.TryNormalizeMac(mac, out var normalizedMac))
            return InvalidInput(action, "MAC 地址格式无效", "请输入完整的六组十六进制 MAC 地址");

        return await RunCommandAsync(action, $"{command} {normalizedMac}", remoteConfig, cancellationToken);
    }

    private async Task<Result<string>> SaveAndApplyLeaseAsync(
        string action,
        string command,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        var saved = await RunCommandAsync(action, command, remoteConfig, cancellationToken);
        if (!saved.IsSuccess) return saved;

        var applied = await RunCommandAsync("应用固定租约", "lease-apply", remoteConfig, cancellationToken);
        if (!applied.IsSuccess)
        {
            return Result<string>.Failure(
                action + "已写入但立即生效失败",
                applied.PossibleCause,
                "确认软路由共享连接正常后重试，或手动运行 lease-apply");
        }

        return Result<string>.Success($"{saved.Value}{Environment.NewLine}{applied.Value}");
    }

    private async Task<Result<string>> RunCommandAsync(
        string action,
        string command,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var (ok, detail) = command == "lease-apply"
                ? await RouterCtl.RunAsync(remoteConfig, command, cancellationToken: cancellationToken)
                : await RouterCtl.RunDeviceAsync(remoteConfig, command, cancellationToken: cancellationToken);
            cancellationToken.ThrowIfCancellationRequested();
            return ok
                ? Result<string>.Success(detail)
                : Result<string>.Failure(action + "失败", detail, "检查软路由连接和遥控助手后重试");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log($"[设备] {action}异常：{ex.GetType().Name}");
            return Result<string>.Failure(action + "失败", "执行软路由命令时发生异常", "检查连接配置后重试");
        }
    }

    private async Task<Result<string>> FindDeviceIpAsync(
        string mac,
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken)
    {
        var result = await RunCommandAsync("读取设备地址", "dev-list", remoteConfig, cancellationToken);
        if (!result.IsSuccess || result.Value is null)
            return Result<string>.Failure(result.Reason, result.PossibleCause, result.Solution);

        try
        {
            using var document = JsonDocument.Parse(result.Value);
            if (document.RootElement.ValueKind == JsonValueKind.Object &&
                document.RootElement.TryGetProperty("devices", out var devices) &&
                devices.ValueKind == JsonValueKind.Array)
            {
                foreach (var device in devices.EnumerateArray())
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    if (device.ValueKind != JsonValueKind.Object) continue;
                    if (!device.TryGetProperty("mac", out var macElement) ||
                        macElement.ValueKind != JsonValueKind.String ||
                        !string.Equals(macElement.GetString(), mac, StringComparison.OrdinalIgnoreCase)) continue;
                    if (device.TryGetProperty("ip", out var ipElement) &&
                        ipElement.ValueKind == JsonValueKind.String &&
                        IPAddress.TryParse(ipElement.GetString(), out var address) &&
                        address.AddressFamily == AddressFamily.InterNetwork)
                        return Result<string>.Success(address.ToString());
                }
            }
        }
        catch (JsonException)
        {
            return Result<string>.Failure(
                "读取设备地址失败",
                "软路由返回的设备列表格式无效",
                "确认设备管理脚本已更新后重试");
        }

        var leases = await LoadLeasesAsync(remoteConfig, cancellationToken);
        if (leases.IsSuccess && leases.Value is not null && leases.Value.TryGetValue(mac, out var leasedIp))
            return Result<string>.Success(leasedIp);
        if (!leases.IsSuccess)
        {
            return Result<string>.Failure(
                "读取设备地址失败",
                "邻居表没有该设备的地址，读取固定租约也失败：" + leases.PossibleCause,
                leases.Solution);
        }

        return Result<string>.Failure(
            "读取设备地址失败",
            "邻居表、活动 DHCP 租约和固定租约中都没有该设备的 IPv4 地址",
            "刷新设备列表并确认设备已获得或预留 IPv4 地址后重试");
    }

    private static bool IsSupportedLimit(int value) => value == 0 || value is >= 64 and <= 999999;

    private static Result<string> InvalidInput(string action, string cause, string solution) =>
        Result<string>.Failure(action + "失败", cause, solution);
}
