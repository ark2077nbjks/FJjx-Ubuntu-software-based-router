using NetPanel.Models;

namespace NetPanel.Services;

public enum DeviceTypeSource { Name, Oui, Dhcp, Manual }

public sealed record DeviceIdentity(string Vendor, string Type, DeviceTypeSource TypeSource);

public interface IDeviceIdentityService
{
    Task<Result<DeviceIdentity>> ResolveAsync(
        string mac, string name, string connection, string ip, string? manualType, CancellationToken cancellationToken);
}

public sealed class DeviceIdentityService : IDeviceIdentityService
{
    public Task<Result<DeviceIdentity>> ResolveAsync(
        string mac,
        string name,
        string connection,
        string ip,
        string? manualType,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var vendor = LanScan.Vendor(mac);
        if (vendor is "—" or "随机 MAC") vendor = "未知厂商";
        var type = string.IsNullOrWhiteSpace(manualType)
            ? NetPanel.DeviceType.Label(mac, name, connection, ip)
            : manualType.Trim();
        var source = !string.IsNullOrWhiteSpace(manualType)
            ? DeviceTypeSource.Manual
            : !NetPanel.DeviceType.IsWeakName(name)
                ? DeviceTypeSource.Name
                : vendor != "未知厂商"
                    ? DeviceTypeSource.Oui
                    : DeviceTypeSource.Dhcp;
        return Task.FromResult(Result<DeviceIdentity>.Success(new DeviceIdentity(vendor, type, source)));
    }
}

#if DEBUG
public sealed class DesignTimeDeviceIdentityService : IDeviceIdentityService
{
    public Task<Result<DeviceIdentity>> ResolveAsync(
        string mac, string name, string connection, string ip, string? manualType,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<DeviceIdentity>.Success(
            new DeviceIdentity("Apple", "手机 / 平板", DeviceTypeSource.Oui)));
    }
}
#endif
