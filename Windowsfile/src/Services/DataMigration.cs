using System.IO;
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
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

            await SanitizeHistoricalBackupsAsync(dataDirectory, cancellationToken);

            if (version == CurrentVersion)
            {
                await MigrateLegacyCampusPasswordAsync(dataDirectory, cancellationToken);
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

            var temporaryBackupDirectory = backupDirectory + $".tmp-{Guid.NewGuid():N}";
            try
            {
                await CopyDirectoryAsync(dataDirectory, temporaryBackupDirectory, cancellationToken);
                await MigrateLegacyCampusPasswordAsync(temporaryBackupDirectory, cancellationToken);
                cancellationToken.ThrowIfCancellationRequested();
                Directory.Move(temporaryBackupDirectory, backupDirectory);
                backupComplete = true;
            }
            finally
            {
                DeletePartialBackup(temporaryBackupDirectory);
            }

            await MigrateLegacyCampusPasswordAsync(dataDirectory, cancellationToken);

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

    private static async Task MigrateLegacyCampusPasswordAsync(
        string dataDirectory,
        CancellationToken cancellationToken)
    {
        var campusFile = Path.Combine(dataDirectory, "campus.json");
        if (!File.Exists(campusFile))
        {
            return;
        }

        JsonObject campus;
        try
        {
            var text = await File.ReadAllTextAsync(campusFile, cancellationToken);
            campus = JsonNode.Parse(text) as JsonObject
                ?? throw new InvalidDataException("campus.json 必须是 JSON 对象。");
        }
        catch (JsonException exception)
        {
            throw new InvalidDataException("campus.json 格式无效。", exception);
        }

        var legacyPasswordNames = campus
            .Select(property => property.Key)
            .Where(property => string.Equals(property, "Password", StringComparison.OrdinalIgnoreCase))
            .ToArray();
        if (legacyPasswordNames.Length == 0)
        {
            return;
        }

        var legacyPassword = ReadLegacyPassword(campus, legacyPasswordNames[0]);
        foreach (var legacyPasswordName in legacyPasswordNames.Skip(1))
        {
            var duplicatePassword = ReadLegacyPassword(campus, legacyPasswordName);
            if (!string.Equals(legacyPassword, duplicatePassword, StringComparison.Ordinal))
            {
                throw new InvalidDataException("campus.json 包含值不一致的重复旧密码字段。");
            }
        }

        var passwordEncName = campus
            .Select(property => property.Key)
            .FirstOrDefault(property => string.Equals(property, "PasswordEnc", StringComparison.OrdinalIgnoreCase));
        if (passwordEncName is null)
        {
            passwordEncName = "PasswordEnc";
            campus[passwordEncName] = ProtectLegacyPassword(legacyPassword);
        }
        else if (!HasValidCiphertext(campus[passwordEncName], legacyPassword))
        {
            campus[passwordEncName] = ProtectLegacyPassword(legacyPassword);
        }

        foreach (var legacyPasswordName in legacyPasswordNames)
        {
            campus.Remove(legacyPasswordName);
        }
        await WriteJsonAtomicallyAsync(campusFile, campus, cancellationToken);
    }

    private static string ReadLegacyPassword(JsonObject campus, string propertyName)
    {
        var value = campus[propertyName];
        if (value is null)
        {
            return string.Empty;
        }

        if (value is JsonValue jsonValue
            && jsonValue.TryGetValue<string>(out var password)
            && password is not null)
        {
            return password;
        }

        throw new InvalidDataException("campus.json 的旧密码字段格式无效。");
    }

    private static bool HasValidCiphertext(JsonNode? value, string expectedPassword)
    {
        if (value is JsonValue jsonValue
            && jsonValue.TryGetValue<string>(out var ciphertext)
            && !string.IsNullOrWhiteSpace(ciphertext))
        {
            try
            {
                return string.Equals(Dpapi.Unprotect(ciphertext), expectedPassword, StringComparison.Ordinal);
            }
            catch
            {
            }
        }

        return false;
    }

    private static string ProtectLegacyPassword(string password)
    {
        if (string.IsNullOrEmpty(password))
        {
            return string.Empty;
        }

        var ciphertext = Dpapi.Protect(password);
        if (string.IsNullOrEmpty(ciphertext))
        {
            throw new InvalidOperationException("无法使用 Windows DPAPI 加密校园网密码。");
        }

        return ciphertext;
    }

    private static async Task WriteJsonAtomicallyAsync(
        string destinationPath,
        JsonObject value,
        CancellationToken cancellationToken)
    {
        var temporaryPath = destinationPath + $".dpapi-{Guid.NewGuid():N}.tmp";
        try
        {
            await using (var stream = new FileStream(
                temporaryPath,
                FileMode.CreateNew,
                FileAccess.Write,
                FileShare.None,
                bufferSize: 81920,
                useAsync: true))
            {
                await JsonSerializer.SerializeAsync(
                    stream,
                    value,
                    new JsonSerializerOptions { WriteIndented = true },
                    cancellationToken);
                await stream.FlushAsync(cancellationToken);
                stream.Flush(flushToDisk: true);
            }

            cancellationToken.ThrowIfCancellationRequested();
            File.Move(temporaryPath, destinationPath, overwrite: true);
        }
        finally
        {
            try { File.Delete(temporaryPath); }
            catch { }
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

    private static async Task SanitizeHistoricalBackupsAsync(
        string dataDirectory,
        CancellationToken cancellationToken)
    {
        var parentDirectory = Path.GetDirectoryName(dataDirectory);
        var directoryName = Path.GetFileName(dataDirectory);
        if (parentDirectory is null || !Directory.Exists(parentDirectory))
        {
            return;
        }

        var prefix = directoryName + ".bak-";
        foreach (var candidate in Directory.EnumerateDirectories(parentDirectory))
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (!Path.GetFileName(candidate).StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            if ((File.GetAttributes(candidate) & FileAttributes.ReparsePoint) != 0)
            {
                throw new IOException("历史数据备份包含无法安全处理的重解析点。");
            }

            await MigrateLegacyCampusPasswordAsync(candidate, cancellationToken);
        }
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
        var stagedDirectory = dataDirectory + $".rollback-{Guid.NewGuid():N}";
        var displacedDirectory = dataDirectory + $".rollback-old-{Guid.NewGuid():N}";
        var activeWasDisplaced = false;
        try
        {
            await CopyDirectoryAsync(backupDirectory, stagedDirectory, CancellationToken.None);

            if (Directory.Exists(dataDirectory))
            {
                Directory.Move(dataDirectory, displacedDirectory);
                activeWasDisplaced = true;
            }

            Directory.Move(stagedDirectory, dataDirectory);
            stagedDirectory = string.Empty;
            if (activeWasDisplaced)
            {
                DeletePartialBackup(displacedDirectory);
            }
        }
        catch
        {
            DeletePartialBackup(stagedDirectory);
            if (activeWasDisplaced
                && !Directory.Exists(dataDirectory)
                && Directory.Exists(displacedDirectory))
            {
                Directory.Move(displacedDirectory, dataDirectory);
            }

            throw;
        }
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
