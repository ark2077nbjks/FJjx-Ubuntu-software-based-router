using System.IO;
using System.Globalization;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using NetPanel.Models;

namespace NetPanel.Services;

public sealed class SystemUpdateService : ISystemUpdateService
{
    private const string Unknown = "未知";
    private const string RemotePackageZip = "/tmp/grayrouter-m6-package.zip";
    private const string RemotePackageDirectory = "/tmp/grayrouter-m6";

    private sealed record ExtractedScriptPackage(string SourceDirectory, string TemporaryDirectory);

    public async Task<Result<SystemVersions>> GetVersionsAsync(CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var panelCurrent = Updater.CurrentVersion();
            var (release, _) = await Updater.CheckAsync(cancellationToken).ConfigureAwait(false);
            var panelAvailable = release is null ? Unknown : NormalizeVersion(release.Tag) ?? Unknown;
            var scriptAvailable = await ReadLocalScriptVersionAsync(cancellationToken).ConfigureAwait(false) ?? Unknown;
            var scriptCurrent = await ReadRemoteScriptVersionAsync(cancellationToken).ConfigureAwait(false);
            var schemaCurrent = await ReadDataSchemaVersionAsync(cancellationToken).ConfigureAwait(false);
            var schemaAvailable = DataMigration.CurrentVersion.ToString(CultureInfo.InvariantCulture);

            return Result<SystemVersions>.Success(new SystemVersions(
                panelCurrent,
                panelAvailable,
                scriptCurrent,
                scriptAvailable,
                schemaCurrent,
                schemaAvailable));
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<SystemVersions>(
                "读取系统版本失败。",
                exception.Message,
                "检查本地版本文件、数据目录和软路由连接后重试。");
        }
    }

    public async Task<Result<string>> UpdatePanelAsync(CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var (release, error) = await Updater.CheckAsync(cancellationToken).ConfigureAwait(false);
            if (release is null)
            {
                return Failure<string>("检查面板更新失败。", error, "检查网络连接后重试。");
            }

            if (!Updater.IsNewer(release.Tag))
            {
                return Result<string>.Success("当前面板已是最新版本。");
            }

            var availableVersion = NormalizeVersion(release.Tag);
            if (availableVersion is null)
            {
                return Failure<string>("面板版本号无效。", release.Tag, "检查更新源的版本标签后重试。");
            }

            var currentExe = Updater.CurrentExePath();
            var currentVersion = Updater.CurrentVersion();
            var download = await Updater.DownloadAsync(release, cancellationToken: cancellationToken)
                .ConfigureAwait(false);
            if (!download.Ok)
            {
                return Failure<string>("下载面板更新失败。", download.Msg, "检查网络和磁盘空间后重试。");
            }

            await PreservePanelVersionAsync(currentExe, currentVersion, cancellationToken).ConfigureAwait(false);
            await PreservePanelVersionAsync(download.Path, availableVersion, cancellationToken).ConfigureAwait(false);
            cancellationToken.ThrowIfCancellationRequested();

            var launch = await Task.Run(() =>
                Updater.LaunchUpdater(download.Path, currentExe, out var launchError)
                    ? (Ok: true, Error: string.Empty)
                    : (Ok: false, Error: launchError), cancellationToken).ConfigureAwait(false);
            if (!launch.Ok)
            {
                return Failure<string>("无法启动面板更新。", launch.Error, "关闭占用面板文件的程序后重试。");
            }

            return Result<string>.Success($"面板更新已准备到 {availableVersion}，程序退出后会自动替换并重启。");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<string>("面板更新失败。", exception.Message, "检查面板目录权限和磁盘空间后重试。");
        }
    }

    public async Task<Result<IReadOnlyList<string>>> ListPanelVersionsAsync(CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var versions = await Task.Run(() =>
            {
                var directory = PanelVersionsDirectory;
                if (!Directory.Exists(directory)) return (IReadOnlyList<string>)Array.Empty<string>();

                return Directory.EnumerateDirectories(directory)
                    .Select(Path.GetFileName)
                    .Where(name => name is not null && NormalizeVersion(name) is not null)
                    .Where(name => File.Exists(Path.Combine(directory, name!, "NetPanel.exe")))
                    .Select(name => NormalizeVersion(name!)!)
                    .Distinct(StringComparer.Ordinal)
                    .OrderByDescending(name => Version.Parse(name))
                    .ToArray();
            }, cancellationToken).ConfigureAwait(false);

            return Result<IReadOnlyList<string>>.Success(versions);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<IReadOnlyList<string>>(
                "读取已保留的面板版本失败。",
                exception.Message,
                "检查数据目录的访问权限后重试。");
        }
    }

    public async Task<Result<string>> SwitchPanelVersionAsync(string version, CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var normalizedVersion = NormalizeVersion(version);
            if (normalizedVersion is null)
            {
                return Failure<string>("面板版本号无效。", version, "从已保留的版本列表中选择版本。");
            }

            var versionExe = Path.Combine(PanelVersionsDirectory, normalizedVersion, "NetPanel.exe");
            if (!File.Exists(versionExe))
            {
                return Failure<string>("找不到要切换的面板版本。", normalizedVersion, "刷新版本列表后重试。");
            }

            cancellationToken.ThrowIfCancellationRequested();
            var currentExe = Updater.CurrentExePath();
            var launch = await Task.Run(() =>
                Updater.LaunchUpdater(versionExe, currentExe, out var launchError)
                    ? (Ok: true, Error: string.Empty)
                    : (Ok: false, Error: launchError), cancellationToken).ConfigureAwait(false);
            return launch.Ok
                ? Result<string>.Success($"已安排切换到面板版本 {normalizedVersion}。")
                : Failure<string>("无法切换面板版本。", launch.Error, "关闭占用面板文件的程序后重试。");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<string>("切换面板版本失败。", exception.Message, "检查面板目录权限后重试。");
        }
    }

    public async Task<Result<ScriptPackPreview>> PreviewScriptPackAsync(CancellationToken cancellationToken)
    {
        ExtractedScriptPackage? package = null;
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            package = await ExtractEmbeddedScriptPackageAsync(cancellationToken).ConfigureAwait(false);
            var sourceDirectory = package.SourceDirectory;

            var toVersion = await ReadVersionFileAsync(Path.Combine(sourceDirectory, "VERSION"), cancellationToken)
                .ConfigureAwait(false);
            if (NormalizeVersion(toVersion) is null)
            {
                return Failure<ScriptPackPreview>("软路由脚本包版本号无效。", toVersion, "检查 Ubuntuflie/VERSION 后重试。");
            }

            var config = RemoteConfig.Load();
            if (!IsRemoteConfigured(config))
            {
                return NotConnected<ScriptPackPreview>();
            }

            await StageScriptPackageAsync(sourceDirectory, config, cancellationToken).ConfigureAwait(false);

            var dryRun = await RouterCtl.RunSystemUpdateAsync(
                config, "script-update preview", cancellationToken: cancellationToken).ConfigureAwait(false);
            if (!dryRun.Ok)
            {
                return Failure<ScriptPackPreview>(
                    "软路由脚本包预演失败。",
                    dryRun.Detail,
                    "确认软路由遥控助手已更新，并检查安装脚本的预演输出。");
            }

            var fromVersion = await ReadRemoteScriptVersionAsync(config, cancellationToken).ConfigureAwait(false);
            var changedFiles = await FindChangedScriptFilesAsync(sourceDirectory, config, cancellationToken)
                .ConfigureAwait(false);
            var routesAffected = changedFiles.Any(IsRouteAffectingFile);

            return Result<ScriptPackPreview>.Success(new ScriptPackPreview(
                fromVersion,
                toVersion,
                changedFiles,
                routesAffected));
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<ScriptPackPreview>(
                "软路由脚本包预演失败。",
                exception.Message,
                "检查软路由连接、脚本包文件和磁盘空间后重试。");
        }
        finally
        {
            if (package is not null) DeleteTemporaryScriptPackage(package);
        }
    }

    public async Task<Result<string>> ApplyScriptPackAsync(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var preview = await PreviewScriptPackAsync(cancellationToken).ConfigureAwait(false);
        if (!preview.IsSuccess || preview.Value is null)
        {
            return Failure<string>("软路由脚本包更新未执行。", preview.DiagnosticText, "修复预演失败原因后重试。");
        }

        var config = RemoteConfig.Load();
        var targetVersion = NormalizeVersion(preview.Value.ToVersion);
        if (targetVersion is null)
        {
            return Failure<string>("软路由脚本包目标版本无效。", preview.Value.ToVersion ?? Unknown, "检查 Ubuntuflie/VERSION 后重试。");
        }

        try
        {
            var apply = await RunRouterCommandAsync(config, "script-update apply --dry-run", cancellationToken)
                .ConfigureAwait(false);
            if (!apply.IsSuccess)
            {
                return Failure<string>(
                    "软路由脚本包更新失败。",
                    apply.DiagnosticText,
                    "检查预演、安装、自检和自动回滚输出后重试。");
            }

            var marked = await RunRouterCommandAsync(
                config, "scriptpack-version-set " + targetVersion, cancellationToken).ConfigureAwait(false);
            if (!marked.IsSuccess)
            {
                return Failure<string>(
                    "脚本包已安装并通过校验，但版本标记未更新。",
                    marked.DiagnosticText,
                    "检查 /var/lib/grayrouter/VERSION 的写入权限。");
            }

            return Result<string>.Success($"软路由脚本包已更新到 {targetVersion} 并通过校验。");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<string>("软路由脚本包更新失败。", exception.Message, "检查软路由连接和脚本快照后重试。");
        }
    }

    public async Task<Result<string>> RollbackScriptPackAsync(string targetVersion, CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var normalizedVersion = targetVersion == "previous" ? "previous" : NormalizeVersion(targetVersion);
            if (normalizedVersion is null)
            {
                return Failure<string>("脚本包回退版本号无效。", targetVersion, "从已保留的脚本版本中选择版本。");
            }

            var config = RemoteConfig.Load();
            var rollback = await RunRouterCommandAsync(
                config, "script-rollback " + normalizedVersion, cancellationToken).ConfigureAwait(false);
            if (!rollback.IsSuccess)
            {
                return Failure<string>("软路由脚本包回退失败。", rollback.DiagnosticText, "检查对应版本的脚本快照后重试。");
            }

            var resolvedVersion = ReadRollbackVersion(rollback.Value ?? string.Empty);
            if (resolvedVersion is null)
            {
                return Failure<string>("软路由脚本已回退，但无法读取回退版本。", rollback.Value ?? string.Empty, "检查 grayrouter-rollback.sh 的结果行后重试。");
            }

            var displayVersion = resolvedVersion == "unknown" ? Unknown : resolvedVersion;
            var marked = await RunRouterCommandAsync(
                config, "scriptpack-version-set " + resolvedVersion, cancellationToken).ConfigureAwait(false);
            return marked.IsSuccess
                ? Result<string>.Success($"软路由脚本包已回退到 {displayVersion}。")
                : Failure<string>("脚本已回退，但版本标记未更新。", marked.DiagnosticText, "检查 /var/lib/grayrouter/VERSION 的写入权限。");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<string>("软路由脚本包回退失败。", exception.Message, "检查软路由连接和脚本快照后重试。");
        }
    }

    public async Task<Result<IReadOnlyList<string>>> ListDataBackupsAsync(CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var backups = await Task.Run(() =>
            {
                var dataDirectory = Path.GetFullPath(AppPaths.DataDir);
                var parent = Path.GetDirectoryName(dataDirectory);
                if (parent is null || !Directory.Exists(parent)) return (IReadOnlyList<string>)Array.Empty<string>();

                var prefix = Path.GetFileName(dataDirectory) + ".bak-";
                var pattern = @"^" + Regex.Escape(prefix) + @"[0-9]{8}-[0-9]{6}$";
                return Directory.EnumerateDirectories(parent)
                    .Select(Path.GetFileName)
                    .Where(name => name is not null && Regex.IsMatch(name, pattern))
                    .OrderByDescending(name => name, StringComparer.Ordinal)
                    .ToArray();
            }, cancellationToken).ConfigureAwait(false);

            return Result<IReadOnlyList<string>>.Success(backups);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<IReadOnlyList<string>>(
                "读取数据备份失败。",
                exception.Message,
                "检查数据目录的访问权限后重试。");
        }
    }

    public async Task<Result<string>> RestoreDataBackupAsync(string backup, CancellationToken cancellationToken)
    {
        string? safetyBackup = null;
        var currentMoved = false;
        var hadCurrentData = false;
        var dataDirectory = AppPaths.DataDir;

        try
        {
            dataDirectory = Path.GetFullPath(AppPaths.DataDir);
            hadCurrentData = Directory.Exists(dataDirectory);
            cancellationToken.ThrowIfCancellationRequested();
            var parent = Path.GetDirectoryName(dataDirectory);
            var prefix = Path.GetFileName(dataDirectory) + ".bak-";
            var pattern = @"^" + Regex.Escape(prefix) + @"[0-9]{8}-[0-9]{6}$";
            if (parent is null || Path.GetFileName(backup) != backup || !Regex.IsMatch(backup, pattern))
            {
                return Failure<string>("数据备份名称无效。", backup, "从数据备份列表中选择备份。");
            }

            var backupDirectory = Path.Combine(parent, backup);
            if (!Directory.Exists(backupDirectory))
            {
                return Failure<string>("找不到要恢复的数据备份。", backup, "刷新数据备份列表后重试。");
            }

            if (IsReparsePoint(backupDirectory) || (Directory.Exists(dataDirectory) && IsReparsePoint(dataDirectory)))
            {
                return Failure<string>(
                    "数据目录包含不安全的重解析点。",
                    "数据目录或备份目录不是普通文件夹。",
                    "修复数据目录后再恢复备份。");
            }

            cancellationToken.ThrowIfCancellationRequested();
            if (hadCurrentData)
            {
                safetyBackup = Path.Combine(parent, Path.GetFileName(dataDirectory) + ".bak-" +
                    DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture));
                if (Directory.Exists(safetyBackup) || File.Exists(safetyBackup))
                {
                    return Failure<string>("无法保留当前数据。", "同一秒内已存在同名数据备份。", "稍后重新恢复以生成新备份名称。");
                }

                await Task.Run(() => Directory.Move(dataDirectory, safetyBackup), cancellationToken)
                    .ConfigureAwait(false);
                currentMoved = true;
            }

            await CopyDirectoryAsync(backupDirectory, dataDirectory, cancellationToken).ConfigureAwait(false);
            cancellationToken.ThrowIfCancellationRequested();
            var safetyName = currentMoved ? Path.GetFileName(safetyBackup) : "无";
            return Result<string>.Success($"已恢复 {backup}，原数据保留在 {safetyName}。");
        }
        catch (OperationCanceledException)
        {
            await RestoreDataDirectoryAfterFailureAsync(dataDirectory, safetyBackup, currentMoved, hadCurrentData)
                .ConfigureAwait(false);
            throw;
        }
        catch (Exception exception)
        {
            var rollback = await RestoreDataDirectoryAfterFailureAsync(dataDirectory, safetyBackup, currentMoved, hadCurrentData)
                .ConfigureAwait(false);
            return rollback is null
                ? Failure<string>("恢复数据备份失败，原数据已保留。", exception.Message, "检查备份内容和磁盘空间后重试。")
                : Failure<string>(
                    "恢复数据备份失败，自动恢复原数据也未完成。",
                    exception.Message + " " + rollback.Message,
                    safetyBackup is null ? "检查数据目录后手动恢复。" : $"原数据备份仍位于 {safetyBackup}，请从该目录恢复。");
        }
    }

    public async Task<Result<string>> RunRescueAsync(RescueKind kind, CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var command = kind switch
            {
                RescueKind.Rescue => "rescue",
                RescueKind.Panic => "panic",
                RescueKind.RestoreScripts => "restore-scripts",
                _ => null,
            };
            if (command is null)
            {
                return Failure<string>("救援命令类型无效。", kind.ToString(), "选择已支持的救援操作。");
            }

            return await RunRouterCommandAsync(RemoteConfig.Load(), command, cancellationToken).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception exception)
        {
            return Failure<string>("救援命令失败。", exception.Message, "检查软路由连接和遥控助手状态后重试。");
        }
    }

    private static string PanelVersionsDirectory => Path.Combine(AppPaths.DataDir, "panel-versions");

    private static async Task PreservePanelVersionAsync(
        string sourceExe,
        string version,
        CancellationToken cancellationToken)
    {
        var normalizedVersion = NormalizeVersion(version)
            ?? throw new InvalidOperationException("面板版本号无效，无法保留旧版本。");
        var directory = Path.Combine(PanelVersionsDirectory, normalizedVersion);
        var destination = Path.Combine(directory, "NetPanel.exe");
        if (File.Exists(destination)) return;

        await Task.Run(() => Directory.CreateDirectory(directory), cancellationToken).ConfigureAwait(false);
        var temporaryFile = Path.Combine(directory, $".NetPanel-{Guid.NewGuid():N}.tmp");
        await using var source = new FileStream(sourceExe, FileMode.Open, FileAccess.Read, FileShare.Read,
            81920, FileOptions.Asynchronous | FileOptions.SequentialScan);
        try
        {
            await using (var target = new FileStream(temporaryFile, FileMode.CreateNew, FileAccess.Write,
                FileShare.None, 81920, FileOptions.Asynchronous | FileOptions.SequentialScan))
            {
                await source.CopyToAsync(target, cancellationToken).ConfigureAwait(false);
            }

            File.Move(temporaryFile, destination);
        }
        catch
        {
            try { if (File.Exists(temporaryFile)) File.Delete(temporaryFile); } catch { }
            throw;
        }
    }

    private static async Task<string?> ReadLocalScriptVersionAsync(CancellationToken cancellationToken)
    {
        var package = await ExtractEmbeddedScriptPackageAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            var version = await ReadVersionFileAsync(
                Path.Combine(package.SourceDirectory, "VERSION"), cancellationToken).ConfigureAwait(false);
            return NormalizeVersion(version);
        }
        finally
        {
            DeleteTemporaryScriptPackage(package);
        }
    }

    private static async Task<string> ReadRemoteScriptVersionAsync(CancellationToken cancellationToken)
    {
        var config = RemoteConfig.Load();
        if (!IsRemoteConfigured(config)) return Unknown;
        return await ReadRemoteScriptVersionAsync(config, cancellationToken).ConfigureAwait(false);
    }

    private static async Task<string> ReadRemoteScriptVersionAsync(
        RemoteConfig config,
        CancellationToken cancellationToken)
    {
        var result = await RunRemoteCommandAsync(
            config,
            "if [ -r /var/lib/grayrouter/VERSION ]; then cat /var/lib/grayrouter/VERSION; fi",
            cancellationToken).ConfigureAwait(false);
        if (result.Rc != 0) return Unknown;
        return NormalizeVersion(result.Out) ?? Unknown;
    }

    private static async Task<string> ReadDataSchemaVersionAsync(CancellationToken cancellationToken)
    {
        var versionFile = Path.Combine(AppPaths.DataDir, "schema.version");
        if (!File.Exists(versionFile)) return Unknown;
        var value = (await File.ReadAllTextAsync(versionFile, cancellationToken).ConfigureAwait(false)).Trim();
        return int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var version) && version >= 0
            ? version.ToString(CultureInfo.InvariantCulture)
            : Unknown;
    }

    private static async Task<string> ReadVersionFileAsync(string path, CancellationToken cancellationToken) =>
        (await File.ReadAllTextAsync(path, cancellationToken).ConfigureAwait(false)).Trim();

    private static Task<ExtractedScriptPackage> ExtractEmbeddedScriptPackageAsync(
        CancellationToken cancellationToken) => Task.Run(() =>
    {
        cancellationToken.ThrowIfCancellationRequested();
        Directory.CreateDirectory(AppPaths.TmpDir);
        var temporaryDirectory = Path.Combine(
            AppPaths.TmpDir, $"grayrouter-m6-source-{Guid.NewGuid():N}");
        Directory.CreateDirectory(temporaryDirectory);

        try
        {
            using var stream = typeof(SystemUpdateService).Assembly.GetManifestResourceStream("deploy.zip")
                ?? throw new FileNotFoundException("程序里没有内置软路由脚本包。");
            ZipFile.ExtractToDirectory(stream, temporaryDirectory);
            cancellationToken.ThrowIfCancellationRequested();

            var sourceDirectory = Directory.EnumerateDirectories(temporaryDirectory, "GrayRouter-*")
                .FirstOrDefault(directory => File.Exists(Path.Combine(directory, "VERSION"))
                    && File.Exists(Path.Combine(directory, "install.sh")));
            if (sourceDirectory is null)
                throw new InvalidDataException("内置软路由脚本包缺少版本文件或 install.sh。");

            return new ExtractedScriptPackage(sourceDirectory, temporaryDirectory);
        }
        catch
        {
            try { Directory.Delete(temporaryDirectory, recursive: true); } catch { }
            throw;
        }
    }, cancellationToken);

    private static void DeleteTemporaryScriptPackage(ExtractedScriptPackage package)
    {
        try { Directory.Delete(package.TemporaryDirectory, recursive: true); } catch { }
    }

    private static async Task StageScriptPackageAsync(
        string sourceDirectory,
        RemoteConfig config,
        CancellationToken cancellationToken)
    {
        var zipPath = Path.Combine(AppPaths.TmpDir, $"grayrouter-m6-{Guid.NewGuid():N}.zip");
        try
        {
            await CreateScriptPackageAsync(sourceDirectory, zipPath, cancellationToken).ConfigureAwait(false);

            var prepare = await RunRemoteCommandAsync(
                config,
                $"rm -rf {RemotePackageDirectory} && mkdir -m 700 {RemotePackageDirectory}",
                cancellationToken).ConfigureAwait(false);
            if (prepare.Rc != 0)
            {
                throw new IOException("无法准备软路由脚本包目录：" + RemoteError(prepare));
            }

            var scpArgs = $"-q -P {config.Port} -o ConnectTimeout=4 -o BatchMode=yes " +
                "-o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
                $"\"{zipPath}\" {config.Target}:{RemotePackageZip}";
            var upload = await Proc.RunAsync("scp.exe", scpArgs, 300, cancellationToken).ConfigureAwait(false);
            if (upload.Code != 0)
            {
                throw new IOException("上传软路由脚本包失败：" + upload.Output.Trim());
            }

            var extract = await RunRemoteCommandAsync(
                config,
                $"unzip -q -o {RemotePackageZip} -d {RemotePackageDirectory} && test -f {RemotePackageDirectory}/install.sh",
                cancellationToken).ConfigureAwait(false);
            if (extract.Rc != 0)
            {
                throw new IOException("解压软路由脚本包失败：" + RemoteError(extract));
            }
        }
        finally
        {
            try { if (File.Exists(zipPath)) File.Delete(zipPath); } catch { }
        }
    }

    private static async Task CreateScriptPackageAsync(
        string sourceDirectory,
        string zipPath,
        CancellationToken cancellationToken)
    {
        Directory.CreateDirectory(AppPaths.TmpDir);
        await using var output = new FileStream(zipPath, FileMode.CreateNew, FileAccess.Write, FileShare.None,
            81920, FileOptions.Asynchronous | FileOptions.SequentialScan);
        using var archive = new ZipArchive(output, ZipArchiveMode.Create, leaveOpen: true);

        foreach (var path in Directory.EnumerateFiles(sourceDirectory, "*", SearchOption.AllDirectories))
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (!IncludeInScriptPackage(path, sourceDirectory)) continue;

            var relativePath = Path.GetRelativePath(sourceDirectory, path).Replace(Path.DirectorySeparatorChar, '/');
            var entry = archive.CreateEntry(relativePath, CompressionLevel.Fastest);
            await using var source = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read,
                81920, FileOptions.Asynchronous | FileOptions.SequentialScan);
            await using var destination = entry.Open();
            await source.CopyToAsync(destination, cancellationToken).ConfigureAwait(false);
        }
    }

    private static bool IncludeInScriptPackage(string path, string sourceDirectory)
    {
        var relative = Path.GetRelativePath(sourceDirectory, path);
        if (Path.GetExtension(path).Equals(".zip", StringComparison.OrdinalIgnoreCase)) return false;

        return !relative.Split(Path.DirectorySeparatorChar).Any(part =>
            part.Contains(".bak", StringComparison.OrdinalIgnoreCase)
            || part.Equals(".git", StringComparison.OrdinalIgnoreCase));
    }

    private static async Task<IReadOnlyList<string>> FindChangedScriptFilesAsync(
        string sourceDirectory,
        RemoteConfig config,
        CancellationToken cancellationToken)
    {
        var expected = new Dictionary<string, string>(StringComparer.Ordinal);
        var binDirectory = Path.Combine(sourceDirectory, "bin");
        if (Directory.Exists(binDirectory))
        {
            foreach (var path in Directory.EnumerateFiles(binDirectory))
            {
                var extension = Path.GetExtension(path);
                if (!extension.Equals(".sh", StringComparison.OrdinalIgnoreCase)
                    && !extension.Equals(".py", StringComparison.OrdinalIgnoreCase)
                    && !Path.GetFileName(path).Equals("ua3f", StringComparison.OrdinalIgnoreCase))
                    continue;

                var hash = await HashFileAsync(path, cancellationToken).ConfigureAwait(false);
                var name = Path.GetFileName(path);
                expected[$"/opt/grayrouter/bin/{name}"] = hash;
                if (extension.Equals(".sh", StringComparison.OrdinalIgnoreCase)
                    || extension.Equals(".py", StringComparison.OrdinalIgnoreCase))
                    expected[$"/usr/local/bin/{name}"] = hash;
            }
        }

        var configSource = Path.Combine(sourceDirectory, "etc", "ua3f.yaml");
        if (File.Exists(configSource))
        {
            var hash = await HashFileAsync(configSource, cancellationToken).ConfigureAwait(false);
            expected["/opt/grayrouter/etc/ua3f.yaml"] = hash;
            expected["/etc/grayrouter/ua3f.yaml"] = hash;
        }

        const string hashCommand = "command -v sha256sum >/dev/null && command -v find >/dev/null || exit 127; " +
            "for f in /opt/grayrouter/bin /opt/grayrouter/etc; do " +
            "[ -d \"$f\" ] && find \"$f\" -maxdepth 1 -type f -exec sha256sum {} +; done; " +
            "for f in /usr/local/bin/grayrouter-*.sh /usr/local/bin/*.py; do " +
            "[ -f \"$f\" ] && sha256sum \"$f\"; done; " +
            "for f in /opt/grayrouter/etc/ua3f.yaml /etc/grayrouter/ua3f.yaml; do " +
            "[ -f \"$f\" ] && sha256sum \"$f\"; done; true";
        var remote = await RunRemoteCommandAsync(config, hashCommand, cancellationToken).ConfigureAwait(false);
        if (remote.Rc != 0)
        {
            throw new IOException("无法读取软路由脚本校验值：" + RemoteError(remote));
        }

        var actual = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var line in remote.Out.Split('\n', StringSplitOptions.RemoveEmptyEntries))
        {
            var separator = line.IndexOf("  ", StringComparison.Ordinal);
            if (separator != 64 || line.Length <= separator + 2) continue;
            actual[line[(separator + 2)..].TrimEnd('\r')] = line[..separator];
        }

        return expected
            .Where(entry => !actual.TryGetValue(entry.Key, out var hash)
                || !string.Equals(hash, entry.Value, StringComparison.OrdinalIgnoreCase))
            .Select(entry => entry.Key)
            .OrderBy(path => path, StringComparer.Ordinal)
            .ToArray();
    }

    private static async Task<string> HashFileAsync(string path, CancellationToken cancellationToken)
    {
        await using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read,
            81920, FileOptions.Asynchronous | FileOptions.SequentialScan);
        return Convert.ToHexString(await SHA256.HashDataAsync(stream, cancellationToken).ConfigureAwait(false));
    }

    private static bool IsRouteAffectingFile(string path)
    {
        var name = Path.GetFileName(path);
        return name is "router-up.sh" or "router-down.sh" or "grayrouter-roles.sh"
            or "grayrouter-wanfail.sh" or "grayrouter-rescue.sh";
    }

    private static string? ReadRollbackVersion(string output)
    {
        foreach (var line in output.Split('\n', StringSplitOptions.RemoveEmptyEntries))
        {
            var parts = line.TrimEnd('\r').Split('|');
            if (parts.Length == 3 && parts[0] == "ROLLBACK_OK")
            {
                if (parts[1] == "unknown") return "unknown";
                return NormalizeVersion(parts[1]);
            }
        }

        return null;
    }

    private static async Task<Result<string>> RunRouterCommandAsync(
        RemoteConfig config,
        string command,
        CancellationToken cancellationToken)
    {
        if (!IsRemoteConfigured(config)) return NotConnected<string>();
        var result = await RouterCtl.RunSystemUpdateAsync(
            config, command, cancellationToken: cancellationToken).ConfigureAwait(false);
        return result.Ok
            ? Result<string>.Success(result.Detail)
            : Failure<string>("软路由命令执行失败。", result.Detail, "检查遥控助手状态和命令输出后重试。");
    }

    private static Task<(int Rc, string Out, string Err)> RunRemoteCommandAsync(
        RemoteConfig config,
        string command,
        CancellationToken cancellationToken) =>
        Remote.RunAsync(
            "ssh.exe",
            Remote.BaseArgs(config, true) + config.Target + " \"" + command + "\"",
            cancellationToken: cancellationToken);

    private static string RemoteError((int Rc, string Out, string Err) result) =>
        (result.Err + " " + result.Out).Trim();

    private static string? NormalizeVersion(string? value)
    {
        var version = (value ?? string.Empty).Trim().TrimStart('v', 'V');
        return Regex.IsMatch(version, @"^[0-9]+\.[0-9]+\.[0-9]+$") && Version.TryParse(version, out _)
            ? version
            : null;
    }

    private static bool IsRemoteConfigured(RemoteConfig config) =>
        config.IsConfigured
        && Regex.IsMatch(config.Host, @"^[A-Za-z0-9_.:-]+$")
        && Regex.IsMatch(config.User, @"^[A-Za-z_][A-Za-z0-9_.-]*$")
        && config.Port is >= 1 and <= 65535;

    private static bool IsReparsePoint(string path) =>
        (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0;

    private static async Task CopyDirectoryAsync(
        string sourceDirectory,
        string destinationDirectory,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        Directory.CreateDirectory(destinationDirectory);

        foreach (var sourcePath in Directory.EnumerateFileSystemEntries(sourceDirectory))
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (IsReparsePoint(sourcePath)) throw new IOException("备份包含无法安全复制的重解析点。");

            var destinationPath = Path.Combine(destinationDirectory, Path.GetFileName(sourcePath));
            if (Directory.Exists(sourcePath))
            {
                await CopyDirectoryAsync(sourcePath, destinationPath, cancellationToken).ConfigureAwait(false);
                continue;
            }

            await using var source = new FileStream(sourcePath, FileMode.Open, FileAccess.Read, FileShare.Read,
                81920, FileOptions.Asynchronous | FileOptions.SequentialScan);
            await using var destination = new FileStream(destinationPath, FileMode.CreateNew, FileAccess.Write,
                FileShare.None, 81920, FileOptions.Asynchronous | FileOptions.SequentialScan);
            await source.CopyToAsync(destination, cancellationToken).ConfigureAwait(false);
        }
    }

    private static async Task<Exception?> RestoreDataDirectoryAfterFailureAsync(
        string dataDirectory,
        string? safetyBackup,
        bool currentMoved,
        bool hadCurrentData)
    {
        try
        {
            if (hadCurrentData && !currentMoved) return null;
            if (Directory.Exists(dataDirectory))
                await Task.Run(() => Directory.Delete(dataDirectory, recursive: true)).ConfigureAwait(false);
            if (currentMoved && safetyBackup is not null)
                await Task.Run(() => Directory.Move(safetyBackup, dataDirectory)).ConfigureAwait(false);
            return null;
        }
        catch (Exception exception)
        {
            return exception;
        }
    }

    private static Result<T> NotConnected<T>() => Failure<T>(
        "软路由未连接。",
        "远端地址或用户名尚未配置。",
        "在连接设置中填写软路由地址和用户名后重试。");

    private static Result<T> Failure<T>(string reason, string possibleCause, string solution) =>
        Result<T>.Failure(reason, possibleCause, solution);
}
