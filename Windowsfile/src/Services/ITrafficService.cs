using NetPanel.Models;

namespace NetPanel.Services;

public interface ITrafficService
{
    Task<Result<DeviceDailyTrafficResult>> GetDeviceDailyAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken,
        int days = 7);
}

public sealed record DeviceDailyTrafficResult(
    bool SupportsDays7,
    IReadOnlyList<DeviceDailyTraffic> Devices)
{
    public bool SupportsDaily => SupportsDays7;
}

public sealed record DeviceDailyTraffic(
    string Mac,
    IReadOnlyList<DailyTrafficPoint> Days7)
{
    public IReadOnlyList<DailyTrafficPoint> Daily => Days7;
}

public sealed record DailyTrafficPoint(
    DateOnly Date,
    long Down,
    long Up)
{
    public long Rx => Down;
    public long Tx => Up;
}
