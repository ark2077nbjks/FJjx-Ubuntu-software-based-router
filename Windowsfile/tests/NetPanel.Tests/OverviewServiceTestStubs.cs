namespace NetPanel.Services;

public sealed class Snapshot
{
    public bool MiniOnline;
    public string MiniDisk = string.Empty;
    public string MiniLoad = string.Empty;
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
    public static Func<CancellationToken, Task<Snapshot>> Collector { get; set; } =
        _ => Task.FromResult(new Snapshot());

    public static Task<Snapshot> CollectAsync(CancellationToken cancellationToken) =>
        Collector(cancellationToken);
}

public static class AppPaths
{
    public static string LastLog { get; private set; } = string.Empty;

    public static void Log(string message) => LastLog = message;
}
