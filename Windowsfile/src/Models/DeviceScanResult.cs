using NetPanel.Services;

namespace NetPanel.Models;

public sealed class DeviceScanResult
{
    public IReadOnlyList<LanDevice> Devices { get; init; } = Array.Empty<LanDevice>();
    public IReadOnlyList<string> RequestedCidrs { get; init; } = Array.Empty<string>();
    public IReadOnlyList<string> LocalCidrs { get; init; } = Array.Empty<string>();
    public string? BlockListWarning { get; init; }
    public bool NetworkMismatch { get; init; }
}
