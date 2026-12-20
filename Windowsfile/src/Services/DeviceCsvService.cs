using System.IO;
using System.Text;
using NetPanel.Models;

namespace NetPanel.Services;

public interface IDeviceCsvService
{
    Task<Result<string>> ExportAsync(IReadOnlyList<LanDevice> rows, CancellationToken cancellationToken);
}

public sealed class DeviceCsvService(string? directory = null) : IDeviceCsvService
{
    public async Task<Result<string>> ExportAsync(IReadOnlyList<LanDevice> rows, CancellationToken cancellationToken)
    {
        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var folder = directory ?? AppPaths.DataDir;
            Directory.CreateDirectory(folder);
            var path = Path.Combine(folder, $"设备-{DateTime.Now:yyyyMMdd-HHmmss-fffffff}.csv");
            await using var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None);
            await using var writer = new StreamWriter(file, new UTF8Encoding(true));
            await writer.WriteLineAsync("名称,IP 地址,MAC,连接,状态,实时速率,累计流量,延迟");
            foreach (var row in rows)
            {
                cancellationToken.ThrowIfCancellationRequested();
                string[] fields = [row.Name, row.Ip, row.Mac, row.Conn, row.State, row.Rate, row.Traffic, row.Rtt];
                await writer.WriteLineAsync(string.Join(',', fields.Select(Escape)));
            }
            return Result<string>.Success(path);
        }
        catch (OperationCanceledException) { throw; }
        catch (Exception)
        {
            return Result<string>.Failure("设备列表导出失败", "数据目录不可写或磁盘空间不足", "检查目录权限和剩余空间后重试");
        }
    }

    private static string Escape(string field)
    {
        // 设备名称由外部提供，避免表格软件将其作为公式执行。
        if (field.TrimStart().FirstOrDefault() is '=' or '+' or '-' or '@') field = "'" + field;
        return field.IndexOfAny([',', '"', '\r', '\n']) < 0 ? field : "\"" + field.Replace("\"", "\"\"") + "\"";
    }
}
