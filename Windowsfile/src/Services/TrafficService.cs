using System.Globalization;
using System.Text.Json;
using NetPanel.Models;

namespace NetPanel.Services;

public sealed class TrafficService : ITrafficService
{
    public async Task<Result<DeviceDailyTrafficResult>> GetDeviceDailyAsync(
        RemoteConfig remoteConfig,
        CancellationToken cancellationToken,
        int days = 7)
    {
        if (days is < 1 or > 31)
        {
            return Result<DeviceDailyTrafficResult>.Failure(
                "流量统计范围无效",
                "统计天数超出脚本支持范围",
                "请使用 1 到 31 天的范围");
        }

        try
        {
            cancellationToken.ThrowIfCancellationRequested();
            var (ok, detail) = await RouterCtl.RunAsync(
                remoteConfig,
                "traffic-summary " + days.ToString(CultureInfo.InvariantCulture));
            cancellationToken.ThrowIfCancellationRequested();
            if (!ok)
            {
                return Result<DeviceDailyTrafficResult>.Failure(
                    "读取设备近 7 天流量失败",
                    detail,
                    "确认软路由遥控助手已安装并重试");
            }

            var jsonStart = detail.IndexOf('{');
            var jsonEnd = detail.LastIndexOf('}');
            if (jsonStart < 0 || jsonEnd <= jsonStart) throw new JsonException("流量结果中没有 JSON");
            using var document = JsonDocument.Parse(detail.Substring(jsonStart, jsonEnd - jsonStart + 1));
            var devices = new List<DeviceDailyTraffic>();
            var supportsDays7 = true;
            foreach (var device in document.RootElement.GetProperty("devices").EnumerateArray())
            {
                var mac = device.GetProperty("mac").GetString() ?? "";
                if (!device.TryGetProperty("days7", out var days7) || days7.ValueKind != JsonValueKind.Array)
                {
                    supportsDays7 = false;
                    devices.Add(new DeviceDailyTraffic(mac, Array.Empty<DailyTrafficPoint>()));
                    continue;
                }

                var points = new List<DailyTrafficPoint>();
                foreach (var point in days7.EnumerateArray())
                {
                    var date = DateOnly.ParseExact(
                        point.GetProperty("date").GetString() ?? "",
                        "yyyy-MM-dd",
                        CultureInfo.InvariantCulture);
                    points.Add(new DailyTrafficPoint(
                        date,
                        point.GetProperty("down").GetInt64(),
                        point.GetProperty("up").GetInt64()));
                }
                if (points.Count != 7) supportsDays7 = false;
                devices.Add(new DeviceDailyTraffic(mac, points));
            }

            return Result<DeviceDailyTrafficResult>.Success(
                new DeviceDailyTrafficResult(supportsDays7, devices));
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[流量] 设备按日统计读取异常：" + ex.GetType().Name);
            return Result<DeviceDailyTrafficResult>.Failure(
                "读取设备近 7 天流量失败",
                "软路由返回的流量统计无法解析",
                "确认流量脚本已更新后重试");
        }
    }
}
