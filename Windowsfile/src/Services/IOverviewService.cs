using NetPanel.Models;

namespace NetPanel.Services;

public interface IOverviewService
{
    Task<Result<Snapshot>> CollectAsync(CancellationToken cancellationToken);
}
