namespace NetPanel.Services;

internal static class AppPaths
{
    internal static string? TestDirectory { private get; set; }

    public static string BaseDir => TestDirectory
        ?? throw new InvalidOperationException("The test data directory has not been initialized.");

    public static string DataDir => Path.Combine(BaseDir, "data");
    public static string TmpDir => Path.Combine(DataDir, "tmp");
    public static string RemoteFile => Path.Combine(DataDir, "remote.json");

    public static void Ensure() => Directory.CreateDirectory(TmpDir);

    public static void Log(string message) { }
}
