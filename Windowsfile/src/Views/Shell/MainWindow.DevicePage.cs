using System;
using System.Threading.Tasks;
using NetPanel.Services;

namespace NetPanel;

public partial class MainWindow
{
    // 设备页：新版 DeviceView / DeviceViewModel 在窗口构造时创建并注入；旧设备表与旧动作已清理。
    private async void InitDeviceTab()
    {
        DeviceHost.Content = new NetPanel.Views.DeviceView(_deviceVm);
        await RefreshScanCidrAsync();
    }

    /// <summary>按当前网络重新检测扫描网段，交给新版设备页（换网后校正，不写死网段）。</summary>
    private async Task RefreshScanCidrAsync()
    {
        var cidr = await Task.Run(() => LanScan.GuessLocalCidrAsync());
        _deviceVm.SetDetectedScanCidr(cidr);
    }

    /// <summary>窗口失焦/最小化：停掉所有会发 SSH 的轮询（本机流量采样保留，纯本地）</summary>
    private void PauseRemoteTicks()
    {
        _timer.Stop();
        _wanPoll.Stop();
        _pageTick.Stop();
    }

    /// <summary>窗口恢复：只启动当前页真正需要的轮询</summary>
    private void ResumeTicksForPage()
    {
        var page = CurrentPage;
        if (page == "总览") { _timer.Interval = TimeSpan.FromSeconds(15); _timer.Start(); _ = RefreshAsync(); }
        if (page == "网卡") { _wanPoll.Interval = TimeSpan.FromSeconds(10); _wanPoll.Start(); }
        if (page == "设备") _ = RefreshScanCidrAsync();
        _pageTick.Start();
    }
}
