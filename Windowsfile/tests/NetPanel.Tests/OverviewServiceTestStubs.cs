using NetPanel.Models;

namespace NetPanel.Services;

public sealed class Snapshot
{
    public bool MiniOnline;
    public bool CampusOk;
    public string MiniDisk = string.Empty;
    public string MiniLoad = string.Empty;
    public string MiniMemText = string.Empty;
    public int MiniMemPct;
    public string MiniClients = string.Empty;
    public string MiniRtt = string.Empty;
    public string MiniGw = string.Empty;
    public string MiniUptime = string.Empty;
    public string MiniConn = string.Empty;
    public string MiniTemp = string.Empty;
    public List<StatusSection> LocalSections = new();
    public List<StatusSection> CampusSections = new();
    public List<StatusSection> MiniSections = new();
}

public sealed class StatusSection
{
    public string Title = string.Empty;
    public List<StatusRow> Rows = new();
}

public sealed class StatusRow
{
    public string Label = string.Empty;
    public string Value = string.Empty;
}

public static class StatusGather
{
    public static string LastWatchMode { get; set; } = "observe";

    public static Func<CancellationToken, Task<Snapshot>> Collector { get; set; } =
        _ => Task.FromResult(new Snapshot());

    public static Task<Snapshot> CollectAsync(CancellationToken cancellationToken) =>
        Collector(cancellationToken);

    public static Task<AdapterInventory> GetAdapterInventoryAsync(CancellationToken cancellationToken = default) =>
        Task.FromResult(new AdapterInventory(false, new List<AdapterInfo>()));
}

public sealed record AdapterInventory(bool QuerySucceeded, List<AdapterInfo> Adapters);

public sealed class AdapterInfo
{
    public bool IsPhysical { get; set; }
    public string Name { get; set; } = string.Empty;
    public string Kind { get; set; } = string.Empty;
}

public static class AppPaths
{
    public static string LastLog { get; private set; } = string.Empty;
    public static string BaseDir => AppContext.BaseDirectory;
    public static string DataDir => System.IO.Path.Combine(BaseDir, "data");
    public static string LogDir => DataDir;
    public static string TmpDir => System.IO.Path.Combine(DataDir, "tmp");
    public static string RemoteFile => System.IO.Path.Combine(DataDir, "remote.json");

    public static void Ensure() => System.IO.Directory.CreateDirectory(DataDir);

    public static void Log(string message) => LastLog = message;
}

public sealed class LogService : ILogService
{
    public Task<Result<LogReadResult>> ReadAsync(CancellationToken cancellationToken) =>
        Task.FromResult(Result<LogReadResult>.Success(new LogReadResult(Array.Empty<LogEntry>(), string.Empty)));

    public Task<Result<string>> ArchiveAsync(CancellationToken cancellationToken) =>
        throw new NotSupportedException();

    public Task<Result<int>> DeleteAllAsync(CancellationToken cancellationToken) =>
        throw new NotSupportedException();

    public Task<string> BuildExportTextAsync(CancellationToken cancellationToken) =>
        throw new NotSupportedException();
}
