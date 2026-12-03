using NetPanel.Models;

namespace NetPanel.Services;

public interface ILocalAdapterService
{
    Task<Result<IReadOnlyList<LocalAdapterInfo>>> CollectAsync(CancellationToken cancellationToken);
    Task<Result<string>> SetEnabledAsync(string name, bool enabled, CancellationToken cancellationToken);
}
