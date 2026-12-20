using System.Globalization;
using System.IO;
using System.Text.RegularExpressions;
using NetPanel.Models;

namespace NetPanel.Services;

internal static class SystemRecovery
{
    internal static async Task<Result<string>> RollbackAsync(
        string target, string current, Func<string, CancellationToken, Task<(bool Ok, string Detail)>> run,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (!TryVersion(current, out var installed) ||
            (target != "previous" && (!TryVersion(target, out var requested) || requested == installed)))
            return Result<string>.Failure("脚本包回退未执行。", "当前版本未知或目标版本无效、与当前相同。", "检查版本后选择上一份快照。");

        var (ok, detail) = await run("script-rollback " + target, cancellationToken).ConfigureAwait(false);
        if (!ok)
        {
            if (detail.Contains("找不到脚本") || detail.Contains("restore helper unavailable"))
                return Result<string>.Failure("软路由缺少脚本回退组件。", detail,
                    "请检查 grayrouter-rollback.sh 和 grayrouter-restore-scripts.sh 是否已安装。");
            if (detail.Contains("不认识") || detail.Contains("不支持"))
                return Result<string>.Failure("当前遥控助手不支持脚本回退。", detail, "请检查遥控助手版本。");
            if (detail.Contains("snapshot not found") || detail.Contains("snapshot is invalid"))
                return Result<string>.Failure("未找到有效的脚本回退快照。", detail, "请检查已保留的脚本快照。");
            return Result<string>.Failure("软路由脚本包回退失败。", detail, "请核对当前脚本状态及操作前保留的快照。");
        }

        // grayrouter-rollback.sh 自行写入 VERSION，只有写入成功才会输出这一行。不要再写第二次。
        var match = Regex.Match(detail.Trim(),
            @"\AROLLBACK_OK\|([0-9]+\.[0-9]+\.[0-9]+)\|scripts-[0-9]{8}_[0-9]{6}_pre-rollback\.tar\.gz\z");
        if (!match.Success || !TryVersion(match.Groups[1].Value, out var resolved) || resolved == installed ||
            (target != "previous" && target != match.Groups[1].Value))
            return Result<string>.Failure("无法确认脚本回退结果。", detail,
                "请核对软路由 VERSION 和操作前快照，确认状态后再操作。");
        return Result<string>.Success($"软路由脚本包已回退到 {resolved}。");
    }

    private static bool TryVersion(string value, out Version? version)
    {
        version = null;
        return Regex.IsMatch(value, @"\A[0-9]+\.[0-9]+\.[0-9]+\z") && Version.TryParse(value, out version);
    }

    internal static async Task<Result<string>> RestoreAsync(
        string dataDirectory, string backup, CancellationToken cancellationToken,
        Func<string, string, CancellationToken, Task>? copy = null)
    {
        string? safetyBackup = null;
        var currentMoved = false;
        var copyStarted = false;

        try
        {
            dataDirectory = Path.GetFullPath(dataDirectory);
            var hadCurrentData = Directory.Exists(dataDirectory);
            cancellationToken.ThrowIfCancellationRequested();
            var parent = Path.GetDirectoryName(dataDirectory);
            var prefix = Path.GetFileName(dataDirectory) + ".bak-";
            var pattern = @"^" + Regex.Escape(prefix) + @"[0-9]{8}-[0-9]{6}$";
            if (parent is null || Path.GetFileName(backup) != backup || !Regex.IsMatch(backup, pattern))
            {
                return Result<string>.Failure("数据备份名称无效。", backup, "从数据备份列表中选择备份。");
            }

            var backupDirectory = Path.Combine(parent, backup);
            if (!Directory.Exists(backupDirectory))
            {
                return Result<string>.Failure("找不到要恢复的数据备份。", backup, "刷新数据备份列表后重试。");
            }

            if (IsReparsePoint(backupDirectory) || (Directory.Exists(dataDirectory) && IsReparsePoint(dataDirectory)))
            {
                return Result<string>.Failure(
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
                    return Result<string>.Failure("无法保留当前数据。", "同一秒内已存在同名数据备份。", "稍后重新恢复以生成新备份名称。");
                }

                await Task.Run(() => Directory.Move(dataDirectory, safetyBackup), cancellationToken)
                    .ConfigureAwait(false);
                currentMoved = true;
            }

            copyStarted = true;
            await (copy ?? CopyDirectoryAsync)(backupDirectory, dataDirectory, cancellationToken).ConfigureAwait(false);
            cancellationToken.ThrowIfCancellationRequested();
            var safetyName = currentMoved ? Path.GetFileName(safetyBackup) : "无";
            return Result<string>.Success($"已恢复 {backup}，原数据保留在 {safetyName}。");
        }
        catch (Exception exception)
        {
            // 一旦移动当前目录，取消也必须等回滚结束。预检阶段不清理未由本次操作创建的目录。
            var rollback = currentMoved || copyStarted
                ? await RestoreDataDirectoryAfterFailureAsync(dataDirectory, safetyBackup)
                    .ConfigureAwait(false)
                : null;
            if (rollback is not null)
                return Result<string>.Failure("恢复数据备份失败，自动恢复原数据也未完成。",
                    $"恢复错误：{exception.Message} 回滚错误：{rollback.Message}",
                    safetyBackup is null ? $"请检查 {dataDirectory} 后手动恢复。" : $"原数据备份路径为 {safetyBackup}，请从该目录恢复。");
            if (exception is OperationCanceledException) throw;
            return Result<string>.Failure("恢复数据备份失败，原数据已保留。", exception.Message, "检查备份内容和磁盘空间后重试。");
        }
    }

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
        string? safetyBackup)
    {
        try
        {
            if (Directory.Exists(dataDirectory))
                await Task.Run(() => Directory.Delete(dataDirectory, recursive: true)).ConfigureAwait(false);
            if (safetyBackup is not null)
                await Task.Run(() => Directory.Move(safetyBackup, dataDirectory)).ConfigureAwait(false);
            return null;
        }
        catch (Exception exception)
        {
            return exception;
        }
    }
}
