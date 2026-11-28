namespace NetPanel.Services;

public sealed class Snapshot
{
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
