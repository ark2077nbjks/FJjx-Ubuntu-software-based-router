using NetPanel.Models;

namespace NetPanel.Services;

public enum RescueKind
{
    Rescue,
    Panic,
    RestoreScripts,
}

public sealed record SystemVersions(
    string? PanelCurrent,
    string? PanelAvailable,
    string? ScriptPackCurrent,
    string? ScriptPackAvailable,
    string? DataSchemaCurrent,
    string? DataSchemaAvailable);

/// <summary>只有更新器进程已启动时，面板才能退出。设计态和已最新都不退出。</summary>
public sealed record PanelUpdateOutcome(bool UpdaterStarted, string Message);

public sealed record ScriptPackPreview(
    string? FromVersion,
    string? ToVersion,
    IReadOnlyList<string> ChangedFiles,
    bool RoutesAffected);

public interface ISystemUpdateService
{
    Task<Result<SystemVersions>> GetVersionsAsync(CancellationToken cancellationToken);
    Task<Result<PanelUpdateOutcome>> UpdatePanelAsync(CancellationToken cancellationToken);
    Task<Result<IReadOnlyList<string>>> ListPanelVersionsAsync(CancellationToken cancellationToken);
    Task<Result<PanelUpdateOutcome>> SwitchPanelVersionAsync(string version, CancellationToken cancellationToken);
    Task<Result<ScriptPackPreview>> PreviewScriptPackAsync(CancellationToken cancellationToken);
    Task<Result<string>> ApplyScriptPackAsync(CancellationToken cancellationToken);
    Task<Result<string>> RollbackScriptPackAsync(string targetVersion, CancellationToken cancellationToken);
    Task<Result<IReadOnlyList<string>>> ListDataBackupsAsync(CancellationToken cancellationToken);
    Task<Result<string>> RestoreDataBackupAsync(string backup, CancellationToken cancellationToken);
    Task<Result<string>> RunRescueAsync(RescueKind kind, CancellationToken cancellationToken);
}

public static class SystemUpdateServiceDefaults
{
    public static ISystemUpdateService Create() =>
#if DEBUG
        new DebugSystemUpdateService();
#else
        new NotConnectedSystemUpdateService();
#endif

    private sealed class DebugSystemUpdateService : ISystemUpdateService
    {
        public Task<Result<SystemVersions>> GetVersionsAsync(CancellationToken cancellationToken) => Complete(
            Result<SystemVersions>.Success(new SystemVersions(
                "1.51.9", "1.52.0", "1.51.9", "1.52.0", "2", "未知")), cancellationToken);

        public Task<Result<PanelUpdateOutcome>> UpdatePanelAsync(CancellationToken cancellationToken) => Complete(
            Result<PanelUpdateOutcome>.Success(new(false, "模拟面板更新到 1.52.0")), cancellationToken);

        public Task<Result<IReadOnlyList<string>>> ListPanelVersionsAsync(CancellationToken cancellationToken) => Complete(
            Result<IReadOnlyList<string>>.Success(new[] { "1.51.8", "1.51.7" }), cancellationToken);

        public Task<Result<PanelUpdateOutcome>> SwitchPanelVersionAsync(string version, CancellationToken cancellationToken) => Complete(
            Result<PanelUpdateOutcome>.Success(new(false, "模拟切换到面板目录 " + version)), cancellationToken);

        public Task<Result<ScriptPackPreview>> PreviewScriptPackAsync(CancellationToken cancellationToken) => Complete(
            Result<ScriptPackPreview>.Success(new ScriptPackPreview(
                "1.51.9",
                "1.52.0",
                new[] { "grayrouter-ctl.sh", "grayrouter-watch.sh" },
                true)), cancellationToken);

        public Task<Result<string>> ApplyScriptPackAsync(CancellationToken cancellationToken) => Complete(
            Result<string>.Success("脚本包已更新并通过校验"), cancellationToken);

        public Task<Result<string>> RollbackScriptPackAsync(string targetVersion, CancellationToken cancellationToken) => Complete(
            Result<string>.Success("脚本包已回退到 " + targetVersion), cancellationToken);

        public Task<Result<IReadOnlyList<string>>> ListDataBackupsAsync(CancellationToken cancellationToken) => Complete(
            Result<IReadOnlyList<string>>.Success(new[]
            {
                "data.bak-2026-12-03",
                "data.bak-2026-11-28",
            }), cancellationToken);

        public Task<Result<string>> RestoreDataBackupAsync(string backup, CancellationToken cancellationToken) => Complete(
            Result<string>.Success("已恢复 " + backup), cancellationToken);

        public Task<Result<string>> RunRescueAsync(RescueKind kind, CancellationToken cancellationToken) => Complete(
            Result<string>.Success("已在模拟路由 192.0.2.1 上完成 " + kind), cancellationToken);
    }

    private sealed class NotConnectedSystemUpdateService : ISystemUpdateService
    {
        public Task<Result<SystemVersions>> GetVersionsAsync(CancellationToken cancellationToken) => NotConnected<SystemVersions>(cancellationToken);
        public Task<Result<PanelUpdateOutcome>> UpdatePanelAsync(CancellationToken cancellationToken) => NotConnected<PanelUpdateOutcome>(cancellationToken);
        public Task<Result<IReadOnlyList<string>>> ListPanelVersionsAsync(CancellationToken cancellationToken) => NotConnected<IReadOnlyList<string>>(cancellationToken);
        public Task<Result<PanelUpdateOutcome>> SwitchPanelVersionAsync(string version, CancellationToken cancellationToken) => NotConnected<PanelUpdateOutcome>(cancellationToken);
        public Task<Result<ScriptPackPreview>> PreviewScriptPackAsync(CancellationToken cancellationToken) => NotConnected<ScriptPackPreview>(cancellationToken);
        public Task<Result<string>> ApplyScriptPackAsync(CancellationToken cancellationToken) => NotConnected<string>(cancellationToken);
        public Task<Result<string>> RollbackScriptPackAsync(string targetVersion, CancellationToken cancellationToken) => NotConnected<string>(cancellationToken);
        public Task<Result<IReadOnlyList<string>>> ListDataBackupsAsync(CancellationToken cancellationToken) => NotConnected<IReadOnlyList<string>>(cancellationToken);
        public Task<Result<string>> RestoreDataBackupAsync(string backup, CancellationToken cancellationToken) => NotConnected<string>(cancellationToken);
        public Task<Result<string>> RunRescueAsync(RescueKind kind, CancellationToken cancellationToken) => NotConnected<string>(cancellationToken);
    }

    private static Task<Result<T>> Complete<T>(Result<T> result, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(result);
    }

    private static Task<Result<T>> NotConnected<T>(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        return Task.FromResult(Result<T>.Failure(
            "系统更新服务未连接。",
            "当前运行环境尚未接入面板更新与软路由命令。",
            "检查软路由连接配置并重启程序后重试。"));
    }
}
