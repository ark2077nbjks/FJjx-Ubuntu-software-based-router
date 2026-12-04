using System.IO;
using System.Globalization;
using System.Text;
using NetPanel.Models;

namespace NetPanel.Services;

/// <summary>Applies data directory migrations before the main window is shown.</summary>
public static class DataMigration
{
    public const int CurrentVersion = 1;

    public static async Task<Result<int>> MigrateAsync(CancellationToken cancellationToken = default)
    {
        var dataDirectory = Path.GetFullPath(AppPaths.DataDir);
        var versionFile = Path.Combine(dataDirectory, "schema.version");
        string? backupDirectory = null;
        var backupComplete = false;

        try
        {
            cancellationToken.ThrowIfCancellationRequested();

            if (File.Exists(dataDirectory))
            {
                return Result<int>.Failure(
                    "数据目录路径被同名文件占用。",
                    "程序的数据目录无法作为文件夹访问。",
                    "移走占用该路径的文件后重新启动程序。");
            }

            if (Directory.Exists(dataDirectory)
                && (File.GetAttributes(dataDirectory) & FileAttributes.ReparsePoint) != 0)
            {
                return Result<int>.Failure(
                    "无法安全备份数据目录。",
                    "数据目录本身是符号链接或其他重解析点。",
                    "将程序数据目录设为普通文件夹后重新启动程序。");
            }

            var version = await ReadVersionAsync(versionFile, cancellationToken);
            if (version < 0)
            {
                return Result<int>.Failure(
                    "数据版本号无效。",
                    "schema.version 必须包含非负整数。",
                    "修正数据目录中的 schema.version 后重新启动程序。");
            }

            if (version > CurrentVersion)
            {
                return Result<int>.Failure(
                    "数据目录版本高于当前程序支持的版本。",
                    "该数据目录可能由较新版本的 NetPanel 写入。",
                    "使用支持该数据版本的程序启动，避免降级迁移。");
            }

            if (version == CurrentVersion)
            {
                return Result<int>.Success(CurrentVersion);
            }

            backupDirectory = GetBackupDirectory(dataDirectory);
            if (Directory.Exists(backupDirectory) || File.Exists(backupDirectory))
            {
                return Result<int>.Failure(
                    "无法创建迁移前备份。",
                    "同一秒内已存在同名的数据备份。",
                    "稍后重新启动程序以使用新的备份名称。");
            }

            await CopyDirectoryAsync(dataDirectory, backupDirectory, cancellationToken);
            backupComplete = true;

            for (var fromVersion = version; fromVersion < CurrentVersion; fromVersion++)
            {
                cancellationToken.ThrowIfCancellationRequested();
                ApplyMigrationStep(fromVersion);
            }

            Directory.CreateDirectory(dataDirectory);
            await File.WriteAllTextAsync(
                versionFile,
                CurrentVersion.ToString(CultureInfo.InvariantCulture),
                new UTF8Encoding(false),
                cancellationToken);

            return Result<int>.Success(CurrentVersion);
        }
        catch (OperationCanceledException exception)
        {
            if (backupComplete && backupDirectory is not null)
            {
                try
                {
                    await RestoreDirectoryAsync(backupDirectory, dataDirectory);
                }
                catch (Exception rollbackException)
                {
                    exception.Data["DataMigration.RollbackFailure"] = rollbackException.Message;
                }
            }
            else if (backupDirectory is not null)
            {
                DeletePartialBackup(backupDirectory);
            }

            throw;
        }
        catch
        {
            if (backupComplete && backupDirectory is not null)
            {
                try
                {
                    await RestoreDirectoryAsync(backupDirectory, dataDirectory);
                }
                catch
                {
                    return Result<int>.Failure(
                        "迁移失败，自动回滚未能完成。",
                        "数据目录或备份中的文件无法读取、写入或删除。",
                        $"保留的备份位于 {Path.GetFileName(backupDirectory)}。请从该目录恢复数据后重试。");
                }

                return Result<int>.Failure(
                    "迁移失败，数据目录已从备份恢复。",
                    "数据目录中的文件可能被占用，或当前账户缺少写入权限。",
                    "检查数据目录权限和磁盘空间后重新启动程序。");
            }

            if (backupDirectory is not null)
            {
                DeletePartialBackup(backupDirectory);
            }

            return Result<int>.Failure(
                "读取数据版本或创建迁移前备份失败。",
                "数据目录中的文件可能被占用，或当前账户缺少访问权限。",
                "检查数据目录权限和磁盘空间后重新启动程序。");
        }
    }

    private static async Task<int> ReadVersionAsync(string versionFile, CancellationToken cancellationToken)
    {
        if (!File.Exists(versionFile))
        {
            return 0;
        }

        var text = await File.ReadAllTextAsync(versionFile, cancellationToken);
        return int.TryParse(text.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out var version)
            ? version
            : -1;
    }

    private static string GetBackupDirectory(string dataDirectory)
    {
        var parentDirectory = Path.GetDirectoryName(dataDirectory)!;
        var directoryName = Path.GetFileName(dataDirectory);
        var timestamp = DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
        return Path.Combine(parentDirectory, $"{directoryName}.bak-{timestamp}");
    }

    private static void ApplyMigrationStep(int fromVersion)
    {
        switch (fromVersion)
        {
            case 0:
                break;
            default:
                throw new InvalidOperationException("没有定义对应的数据迁移步骤。");
        }
    }

    private static async Task CopyDirectoryAsync(
        string sourceDirectory,
        string destinationDirectory,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        Directory.CreateDirectory(destinationDirectory);

        if (!Directory.Exists(sourceDirectory))
        {
            return;
        }

        foreach (var sourcePath in Directory.EnumerateFileSystemEntries(sourceDirectory))
        {
            cancellationToken.ThrowIfCancellationRequested();

            if ((File.GetAttributes(sourcePath) & FileAttributes.ReparsePoint) != 0)
            {
                throw new IOException("数据目录包含无法安全复制的重解析点。");
            }

            var destinationPath = Path.Combine(destinationDirectory, Path.GetFileName(sourcePath));
            if (Directory.Exists(sourcePath))
            {
                await CopyDirectoryAsync(sourcePath, destinationPath, cancellationToken);
                continue;
            }

            await using var source = new FileStream(
                sourcePath,
                FileMode.Open,
                FileAccess.Read,
                FileShare.Read,
                bufferSize: 81920,
                useAsync: true);
            await using var destination = new FileStream(
                destinationPath,
                FileMode.CreateNew,
                FileAccess.Write,
                FileShare.None,
                bufferSize: 81920,
                useAsync: true);
            await source.CopyToAsync(destination, cancellationToken);
        }
    }

    private static async Task RestoreDirectoryAsync(string backupDirectory, string dataDirectory)
    {
        if (Directory.Exists(dataDirectory))
        {
            Directory.Delete(dataDirectory, recursive: true);
        }

        await CopyDirectoryAsync(backupDirectory, dataDirectory, CancellationToken.None);
    }

    private static void DeletePartialBackup(string backupDirectory)
    {
        try
        {
            if (Directory.Exists(backupDirectory))
            {
                Directory.Delete(backupDirectory, recursive: true);
            }
        }
        catch
        {
        }
    }
}
