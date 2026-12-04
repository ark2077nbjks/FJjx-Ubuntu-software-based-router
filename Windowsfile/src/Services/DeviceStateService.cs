using NetPanel.Models;

namespace NetPanel.Services;

public enum DerivedDeviceState { Online, Silent, Blocked, Offline, Self }

public sealed record DeviceStateInput(
    string Mac,
    bool IsOnline,
    bool IsBlocked,
    bool IsSelf,
    DateTime? ZeroTrafficSince);

public sealed record DerivedDeviceStatus(string Mac, DerivedDeviceState State, DateTime? SilentSince);

public interface IDeviceStateService
{
    Task<Result<IReadOnlyList<DerivedDeviceStatus>>> DeriveAsync(
        IReadOnlyList<DeviceStateInput> devices, CancellationToken cancellationToken);
}

public sealed class DeviceStateService : IDeviceStateService
{
    // grayrouter-watch.sh uses SPAN=180 seconds for its existing silent-client observation window.
    private static readonly TimeSpan SilentThreshold = TimeSpan.FromSeconds(180);

    public Task<Result<IReadOnlyList<DerivedDeviceStatus>>> DeriveAsync(
        IReadOnlyList<DeviceStateInput> devices,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var now = DateTime.Now;
        IReadOnlyList<DerivedDeviceStatus> statuses = devices.Select(device =>
        {
            if (device.IsSelf) return new DerivedDeviceStatus(device.Mac, DerivedDeviceState.Self, null);
            if (device.IsBlocked) return new DerivedDeviceStatus(device.Mac, DerivedDeviceState.Blocked, null);
            if (!device.IsOnline) return new DerivedDeviceStatus(device.Mac, DerivedDeviceState.Offline, null);
            if (device.ZeroTrafficSince is { } since && now - since >= SilentThreshold)
                return new DerivedDeviceStatus(device.Mac, DerivedDeviceState.Silent, since);
            return new DerivedDeviceStatus(device.Mac, DerivedDeviceState.Online, null);
        }).ToArray();
        return Task.FromResult(Result<IReadOnlyList<DerivedDeviceStatus>>.Success(statuses));
    }
}

#if DEBUG
public sealed class DesignTimeDeviceStateService : IDeviceStateService
{
    public Task<Result<IReadOnlyList<DerivedDeviceStatus>>> DeriveAsync(
        IReadOnlyList<DeviceStateInput> devices, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var now = DateTime.Now;
        IReadOnlyList<DerivedDeviceStatus> statuses = new[]
        {
            new DerivedDeviceStatus("02:00:5E:10:00:01", DerivedDeviceState.Online, null),
            new DerivedDeviceStatus("02:00:5E:10:00:02", DerivedDeviceState.Silent, now.AddMinutes(-4)),
            new DerivedDeviceStatus("02:00:5E:10:00:03", DerivedDeviceState.Offline, null),
        };
        return Task.FromResult(Result<IReadOnlyList<DerivedDeviceStatus>>.Success(statuses));
    }
}
#endif
