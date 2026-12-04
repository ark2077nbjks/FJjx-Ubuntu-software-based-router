using System.IO;
using System.Text;
using NetPanel.Models;

namespace NetPanel.Services;

public sealed class LogService : ILogService
{
    public Task<Result<LogReadResult>> ReadAsync(CancellationToken cancellationToken)
        => Task.Run(() =>
        {
            cancellationToken.ThrowIfCancellationRequested();
            try
            {
                AppPaths.Ensure();
                var file = AppPaths.LogFile;
                var info = new FileInfo(file);
                if (!info.Exists) return Result<LogReadResult>.Success(new LogReadResult(Array.Empty<LogEntry>(), "暂无日志"));

                const int maxBytes = 300 * 1024;
                string text;
                using (var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                {
                    stream.Seek(Math.Max(0, stream.Length - maxBytes), SeekOrigin.Begin);
                    using var reader = new StreamReader(stream, Encoding.UTF8);
                    text = reader.ReadToEnd();
                }

                var raw = text.Replace("\r\n", "\n").Split('\n');
                const int maxRows = 300;
                var skipped = Math.Max(0, raw.Length - maxRows);
                var entries = raw.Skip(skipped)
                    .Where(line => !string.IsNullOrWhiteSpace(line))
                    .Select(Parse)
                    .Reverse()
                    .ToList();
                var rolls = Enumerable.Range(1, AppPaths.MaxLogFiles - 1)
                    .Count(index => File.Exists(AppPaths.RolledLogFile(index)));
                var summary = skipped > 0
                    ? $"{AppPaths.Human(info.Length)} · 最近 {entries.Count} 行（省略 {skipped} 行）· 历史 {rolls} 份"
                    : $"{AppPaths.Human(info.Length)} · {entries.Count} 行 · 历史 {rolls} 份";
                return Result<LogReadResult>.Success(new LogReadResult(entries, summary));
            }
            catch (OperationCanceledException) { throw; }
            catch (Exception ex)
            {
                return Result<LogReadResult>.Failure("读取日志失败", ex.Message, "请重试；若持续失败，请检查日志目录权限");
            }
        }, cancellationToken);

    public Task<Result<string>> ArchiveAsync(CancellationToken cancellationToken)
        => Task.Run(() =>
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (AppPaths.CurrentLogSize == 0)
                return Result<string>.Success("没有可归档的日志");

            return AppPaths.RotateNow()
                ? Result<string>.Success("已归档当前日志")
                : Result<string>.Failure("归档日志失败", "日志文件可能被占用", "请稍后重试");
        }, cancellationToken);

    public Task<Result<int>> DeleteAllAsync(CancellationToken cancellationToken)
        => Task.Run(() =>
        {
            cancellationToken.ThrowIfCancellationRequested();
            var result = AppPaths.DeleteAllLogs();
            return result.ok
                ? Result<int>.Success(result.deleted)
                : Result<int>.Failure("删除日志失败", "部分文件可能被占用", "请关闭占用日志文件的程序后重试");
        }, cancellationToken);

    public Task<string> BuildExportTextAsync(CancellationToken cancellationToken)
        => Task.Run(() =>
        {
            cancellationToken.ThrowIfCancellationRequested();
            return AppPaths.BuildExportText();
        }, cancellationToken);

    private static LogEntry Parse(string line)
    {
        var trimmed = line.TrimEnd();
        var time = "";
        var message = trimmed;
        if (trimmed.Length > 19 && trimmed[4] == '-' && trimmed[7] == '-' && trimmed[13] == ':')
        {
            time = trimmed[..19];
            message = trimmed[19..].Trim();
        }

        var lower = message.ToLowerInvariant();
        var level = lower.Contains("失败") || lower.Contains("错误") || lower.Contains("异常")
            || lower.Contains("error") || lower.Contains("fail") || lower.Contains("拒绝")
            ? "ERROR"
            : lower.Contains("警告") || lower.Contains("超时") || lower.Contains("warn")
                || lower.Contains("不稳定") || lower.Contains("跳过") || lower.Contains("未配置")
                ? "WARN"
                : "INFO";
        return new LogEntry(time, level, message);
    }
}
