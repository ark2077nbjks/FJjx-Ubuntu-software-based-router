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

    Task<Result<IReadOnlyDictionary<string, string>>> LoadPinsAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken);
}
