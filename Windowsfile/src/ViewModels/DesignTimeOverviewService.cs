using NetPanel.Models;
using NetPanel.Services;

#if DEBUG
namespace NetPanel.ViewModels;

/// <summary>
/// 只读的设计时/演示用假实现：不连软路由，返回固定示例快照，让总览页能单独预览。
/// 地址用文档保留地址（192.0.2.x）。整份只在 DEBUG 编译，Release 不进程序集，避免假数据进生产。
/// </summary>
public sealed class DesignTimeOverviewService : IOverviewService
{
    public Task<Result<Snapshot>> CollectAsync(CancellationToken cancellationToken)
    {
        var snapshot = new Snapshot
        {
            MiniOnline = true,
            CampusOk = true,
            MiniGw = "192.0.2.10",
            MiniUptime = "12 天 3 小时",
            MiniClients = "3 台",
            MiniConn = "58",
            MiniLoad = "0.42 / 0.38 / 0.31",
            MiniMemText = "3.2 / 7.8 GB",
            MiniMemPct = 41,
            MiniTemp = "48 °C",
            MiniDisk = "12G / 64G (19%)",
            MiniRtt = "3 ms",
        };
        return Task.FromResult(Result<Snapshot>.Success(snapshot));
    }
}
#endif
