using System.IO;
using NetPanel.Models;
using System.Text.Json;
using System.Collections.Generic;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Threading;
using NetPanel.Services;
using NetPanel.Controls;
using NetPanel.Views;
using NetPanel.Views.Windows;
using NetPanel.Views.Dialogs;
using Microsoft.Win32;
using System.IO.Compression;

namespace NetPanel;

public partial class MainWindow
{
    // ---------------- 兜底恢复 ----------------

    private bool _rescuing;

    private async void OnRescue(object sender, RoutedEventArgs e)
    {
        if (_rescuing) return;
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { MessageBox.Show("还没配置软路由地址。", "恢复上网"); return; }

        if (!NetPanel.Views.DangerConfirm.AskA(this, "恢复上网（兜底重置）",
                "会做这些事：\n" +
                "① 关掉「自动切换」（免得边修边被切走）\n" +
                "② 删掉面板加的临时默认路由，交回系统\n" +
                "③ 主网口没路由就重连一次\n" +
                "④ 校园网重新认证一次\n\n" +
                "不会重启、不会断 Wi-Fi 热点，随时可以再开自动切换。",
                "可能断网约 1 分钟（估计）")) return;

        _rescuing = true;
        try
        {
            // 统一入口：拿全局网络锁，动作在锁内执行；被占用直接拒绝（不排队）。
            var outcome = await NetPanel.ViewModels.NetworkGate.RunAsync("恢复上网", async ct =>
            {
                var (ok, detail) = await RouterCtl.RunAsync(cfg, "rescue", m => AppPaths.Log("[恢复] " + m));
                return (ok, detail);
            });
            if (!outcome.Ran)
            {
                MessageBox.Show(outcome.Detail, "恢复上网", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
            AppPaths.Log($"[恢复] 结果：{(outcome.Ok ? "成功" : "失败")} · {outcome.Detail}");
            if (outcome.Ok)
            {
                await RefreshAsync(true);
                TxtHint.Text = "恢复完成";
            }
            else
            {
                MessageBox.Show("恢复没完全成功：\n" + outcome.Detail, "恢复上网", MessageBoxButton.OK, MessageBoxImage.Warning);
                TxtHint.Text = "恢复未完成（详见日志）";
            }
        }
        finally { _rescuing = false; }
    }

    // ---------------- 软路由模式（总览快捷动作，临时放页头；待运行模式卡落地后移入总览右栏） ----------------

    private async void OnWatchRestart(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { MessageBox.Show("先在「连接」页填好远端地址。", "重启 AP"); return; }
        // A 类：重启 AP 会断 WiFi，走三段确认 + 全局网络锁。
        var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this, "重启 AP",
            "重启软路由的共享连接（AP），连着的设备会断 WiFi 约 15–25 秒，之后自动重连。",
            "可能断网约 30 秒（估计）", "我知道这会断开 WiFi",
            async ct =>
            {
                var (ok, detail) = await Watchdog.RestartApAsync(cfg);
                AppPaths.Log("[看门狗] 重启 AP 请求：" + detail);
                return (ok, detail);
            });
        if (outcome is null) return;
        if (!outcome.Value.Ran) { MessageBox.Show(outcome.Value.Detail, "重启 AP", MessageBoxButton.OK, MessageBoxImage.Information); return; }
        MessageBox.Show(outcome.Value.Detail, "重启 AP", MessageBoxButton.OK,
            outcome.Value.Ok ? MessageBoxImage.Information : MessageBoxImage.Warning);
    }

    private async void OnSwitchRouter(object sender, RoutedEventArgs e) =>
        await RunModeAsync("mode-router", "切到软路由模式",
            "切到软路由模式前，请先确认：\n\n" +
            "① 主力机已经从校园网注销（一号一设备，不注销会互相挤断）\n" +
            "② 主力机的有线网卡已禁用 / 网线已拔\n" +
            "③ minipc 的有线口已经插上校园网网线\n\n" +
            "切过去之后，这台电脑要连软路由热点才能继续管理它。\n\n如果 5 分钟后连不上：接显示器 + 键盘，执行 sudo bash ~/router-down.sh 回滚。\n\n继续吗？");

    private async void OnSwitchHotspot(object sender, RoutedEventArgs e) =>
        await RunModeAsync("mode-hotspot", "回滚到热点模式",
            "回滚到热点模式前，请先确认：\n\n" +
            "① 主力机已经开好手机热点（名字要能对上）\n" +
            "② 回滚后 minipc 会去连那个热点\n\n" +
            "如果热点没开，minipc 会掉线，只能接显示器救回来。\n\n继续吗？");

    private async void OnHarden(object sender, RoutedEventArgs e) =>
        await RunModeAsync("harden", "加固伪装",
            "加固伪装会改：主机名随机化 / 关 mDNS / TTL 规则等。\n\n" +
            "不会断网，但相关服务会重启一下。\n\n继续吗？", dangerous: false);

    private bool _modeBusy;   // 模式切换防连点（审核 F3）

    private async Task RunModeAsync(string cmd, string title, string ask, bool dangerous = true)
    {
        if (_modeBusy) return;   // 连点只执行一次
        _modeBusy = true;
        try
        {
            var cfg = RemoteConfig.Load();
            if (!cfg.IsConfigured) return;

            if (!await RouterCtl.IsInstalledAsync(cfg))
            {
                var yes = MessageBox.Show(
                    "这个按钮需要在远端装一个权限助手（一次 sudo 密码，之后就不用再输）。\n\n现在就装吗？",
                    title, MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.Yes) == MessageBoxResult.Yes;
                if (!yes) return;

                var (iok, idetail) = await RouterCtl.InstallAsync(cfg);
                TxtHint.Text = idetail;
                AppPaths.Log("[遥控] 安装：" + idetail);
                if (!iok)
                {
                    MessageBox.Show(idetail, "安装助手", MessageBoxButton.OK, MessageBoxImage.Warning);
                    return;
                }
                MessageBox.Show("文件已传好，请在刚弹出的终端里输一次密码。\n装完再点一次这个按钮就行。",
                    title, MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }

            if (dangerous)
            {
                // A 类：切模式会短暂断连，用三段确认（默认「取消」）。
                if (!NetPanel.Views.DangerConfirm.AskA(this, title, ask,
                        "切模式会短暂掉线，本机可能要先改连软路由热点（估计 1–2 分钟）")) return;
            }
            else if (!NetPanel.Views.DangerConfirm.AskB(this, title, ask))
            {
                // B 类：不断网、影响面小，单步确认、默认「取消」。
                return;
            }

            TxtHint.Text = "正在执行…";
            var undoMode = cmd == "mode-router" ? "hotspot" : "router";
            var gokOuter = false;
            var outcome = await NetPanel.ViewModels.NetworkGate.RunAsync(title, async ct =>
            {
                var (gok, gdetail) = await RouterCtl.RunAsync(cfg, $"guard-arm 120 {undoMode}", p => TxtHint.Text = p);
                gokOuter = gok;
                AppPaths.Log("[守卫] 布防 " + (gok ? "OK" : "FAIL：" + gdetail));
                AppPaths.Log("[遥控] 发送 " + cmd);
                var (ok, detail) = await RouterCtl.RunAsync(cfg, cmd, p => TxtHint.Text = p);
                return (ok, detail);
            });
            if (!outcome.Ran) { TxtHint.Text = "× " + outcome.Detail; return; }
            TxtHint.Text = (outcome.Ok ? "√ " : "× ") + outcome.Detail;
            AppPaths.Log("[遥控] " + cmd + " → " + (outcome.Ok ? "OK" : "FAIL") + "：" + outcome.Detail);
            if (!outcome.Ok)
                MessageBox.Show(outcome.Detail, title, MessageBoxButton.OK, MessageBoxImage.Warning);
            else if (gokOuter)
            {
                var w = new GuardWindow(120, undoMode, "模式切换已下发。",
                    async () => { var (_, d) = await RouterCtl.RunAsync(cfg, "guard-ok", _ => { }); AppPaths.Log("[守卫] 保留：" + d); },
                    async () => { var (_, d) = await RouterCtl.RunAsync(cfg, "mode-" + undoMode, _ => { }); AppPaths.Log("[守卫] 立即还原：" + d); TxtHint.Text = d; });
                w.Show();
            }
            await Task.Delay(1500);
            await RefreshAsync();
        }
        catch (Exception ex)
        {
            TxtHint.Text = "× " + ex.Message;
            AppPaths.Log("[遥控] 模式切换异常: " + ex.Message);
        }
        finally { _modeBusy = false; }
    }
}
