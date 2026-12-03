using NetPanel.Models;

namespace NetPanel.Services;

public interface ILogService
{
    Task<Result<LogReadResult>> ReadAsync(CancellationToken cancellationToken);
    Task<Result<string>> ArchiveAsync(CancellationToken cancellationToken);
    Task<Result<int>> DeleteAllAsync(CancellationToken cancellationToken);
    Task<string> BuildExportTextAsync(CancellationToken cancellationToken);
}

public sealed record LogReadResult(IReadOnlyList<LogEntry> Entries, string Summary);
