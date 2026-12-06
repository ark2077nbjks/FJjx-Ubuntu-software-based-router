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
    // ---------------- 多 WAN 故障转移 ----------------

    private bool _wanFailEnabled;
    private bool _wanFailBusy;
    private bool _wanUiReady;
    private string _wanActive = "";
    private readonly List<string> _wanOrder = new();
    private readonly Dictionary<string, string> _wanCidr = new();

    private static readonly SolidColorBrush WanGray = new(Color.FromRgb(0x4B, 0x55, 0x63));
    private static readonly SolidColorBrush WanHint = new(Color.FromRgb(0x8A, 0x99, 0xB8));
    private static readonly SolidColorBrush WanOn = new(Color.FromRgb(0x18, 0xA0, 0x58));
    private static readonly SolidColorBrush WanOff = new(Color.FromRgb(0x9D, 0xAC, 0xC5));

    /// <summary>读远端多 WAN 状态，刷新线路表 + 策略卡</summary>
    private async Task LoadWanFailAsync()
    {
        if (_wanLoading) return;
        _wanLoading = true;
        try { await LoadWanFailCoreAsync(); }
        catch (Exception ex) { TxtWanFailInfo.Text = "× " + ex.Message; }
        finally { _wanLoading = false; }
    }

    private async Task LoadWanFailCoreAsync()
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtWanFailInfo.Text = "软路由没连上"; return; }
        var (ok, detail) = await RouterCtl.RunAsync(cfg, "wanfail-get");
        if (!ok) { TxtWanFailInfo.Text = "× " + detail; return; }

        _wanFailEnabled = false;
        string active = "", staticIp = "", staticGw = "";
        int failN = 3, okN = 2;
        var rows = new List<(string Iface, bool Up, string Lat, string Cidr, string Type, int Prio)>();

        foreach (var raw in detail.Split('\n'))
        {
            var line = raw.Trim();
            int eq = line.IndexOf('=');
            if (eq <= 0) continue;
            var k = line.Substring(0, eq); var v = line.Substring(eq + 1);
            if (k == "ENABLE") _wanFailEnabled = v == "1";
            else if (k == "ACTIVE") active = v;
            else if (k == "STATIC_IP") staticIp = v;
            else if (k == "STATIC_GW") staticGw = v;
            else if (k == "FAIL_N") int.TryParse(v, out failN);
            else if (k == "OK_N") int.TryParse(v, out okN);
            else if (k.StartsWith("WAN"))
            {
                var f = v.Split('|');
                if (f.Length >= 3)
                    rows.Add((f[0], f[1] == "1", f[2],
                              f.Length > 3 ? f[3] : "",
                              f.Length > 4 ? f[4] : "",
                              f.Length > 5 && int.TryParse(f[5], out var pr) ? pr : 0));
            }
        }

        _wanActive = active;
        _wanOrder.Clear(); foreach (var r in rows) _wanOrder.Add(r.Iface);
        _wanCidr.Clear(); foreach (var r in rows) _wanCidr[r.Iface] = r.Cidr;

        BtnWanFailToggle.Content = _wanFailEnabled ? "关闭自动切换" : "开启自动切换";
        if (TxtStaticIp.Text.Length == 0) TxtStaticIp.Text = staticIp;
        if (TxtStaticGw.Text.Length == 0) TxtStaticGw.Text = staticGw;

        _wanUiReady = false;
        if (CmbFailN.Items.Count == 0)
            foreach (var n in new[] { 2, 3, 4, 5 }) CmbFailN.Items.Add(new ComboBoxItem { Content = n + " 次", Tag = n.ToString() });
        if (CmbOkN.Items.Count == 0)
            foreach (var n in new[] { 1, 2, 3 }) CmbOkN.Items.Add(new ComboBoxItem { Content = n + " 次", Tag = n.ToString() });
        SelectComboTag(CmbFailN, failN.ToString());
        SelectComboTag(CmbOkN, okN.ToString());
        _wanUiReady = true;

        RenderWanRows(rows);
        TxtWanFailInfo.Text = _wanFailEnabled ? "自动切换已开启" : "自动切换未开启";
    }

    private void RenderWanRows(List<(string Iface, bool Up, string Lat, string Cidr, string Type, int Prio)> rows)
    {
        PanelWanRows.Children.Clear();
        TxtWanEmpty.Text = rows.Count == 0 ? "没发现能当出口的网口：有线没插线、手机没开 USB 共享、无线也没连。" : "";
        for (int i = 0; i < rows.Count; i++)
        {
            var r = rows[i];
            bool cur = r.Iface == _wanActive;
            var line = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 3, 0, 3) };
            line.Children.Add(new TextBlock { Width = 150, VerticalAlignment = VerticalAlignment.Center, FontSize = 12.5, FontWeight = cur ? FontWeights.SemiBold : FontWeights.Normal, Text = cur ? r.Iface + "  ← 当前出口" : r.Iface });
            line.Children.Add(new TextBlock { Width = 56, VerticalAlignment = VerticalAlignment.Center, FontSize = 12, Foreground = WanGray, Text = r.Type });
            line.Children.Add(new TextBlock { Width = 150, VerticalAlignment = VerticalAlignment.Center, FontSize = 12, Foreground = WanGray, Text = r.Cidr.Length > 0 ? r.Cidr : "无地址" });
            line.Children.Add(new TextBlock { Width = 56, VerticalAlignment = VerticalAlignment.Center, FontSize = 12, Foreground = r.Up ? WanOn : WanOff, Text = r.Up ? "● 通" : "○ 不通" });
            line.Children.Add(new TextBlock { Width = 56, VerticalAlignment = VerticalAlignment.Center, FontSize = 12, Foreground = WanGray, Text = r.Up ? r.Lat + " ms" : "-" });
            line.Children.Add(new TextBlock { Width = 48, VerticalAlignment = VerticalAlignment.Center, FontSize = 12, Foreground = WanHint, Text = (i + 1).ToString() });

            var up = new Button { Content = "↑", Width = 26, Height = 24, Padding = new Thickness(0), Margin = new Thickness(2, 0, 0, 0), Tag = r.Iface + "|up", IsEnabled = i > 0, ToolTip = "提高优先级" };
            up.Click += OnWanMove;
            var dn = new Button { Content = "↓", Width = 26, Height = 24, Padding = new Thickness(0), Margin = new Thickness(2, 0, 0, 0), Tag = r.Iface + "|down", IsEnabled = i < rows.Count - 1, ToolTip = "降低优先级" };
            dn.Click += OnWanMove;
            var sw = new Button { Content = "设为出口", Height = 24, Padding = new Thickness(10, 0, 10, 0), Margin = new Thickness(6, 0, 0, 0), Tag = r.Iface, ToolTip = "先探活，通才切；切后 3 秒复验，失败自动回滚", IsEnabled = r.Up && !_wanFailBusy };
            sw.Click += OnWanRowSwitch;
            var disable = new Button
            {
                Content = "禁用/启用",
                Width = 72,
                Height = 24,
                Padding = new Thickness(4, 0, 4, 0),
                Margin = new Thickness(6, 0, 0, 0),
                IsEnabled = false,
                ToolTip = "线路单接口禁用/启用暂不可用",
            };

            line.Children.Add(up); line.Children.Add(dn); line.Children.Add(sw); line.Children.Add(disable);
            line.Children.Add(new TextBlock
            {
                Margin = new Thickness(6, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                FontSize = 11,
                Foreground = WanHint,
                Text = "接口未接入",
            });
            PanelWanRows.Children.Add(line);
        }
    }

    private async void OnWanRowSwitch(object sender, RoutedEventArgs e)
    {
        if (sender is not Button b || b.Tag is not string iface || _wanFailBusy) return;
        var cfg = RemoteConfig.Load(); if (!cfg.IsConfigured) return;
        _wanFailBusy = true; TxtWanFailInfo.Text = "正在切到 " + iface + "…";
        try
        {
            var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this, "切换出口",
                $"把 {iface} 设为出口：先探活，通才切；切后 3 秒复验，失败自动回滚。\n" +
                "如果它是校园网口，还会自动认证一次。",
                "切换瞬间可能断网约几秒", "我知道这会切换出口",
                async ct =>
                {
                    var (ok, detail) = await RouterCtl.RunAsync(cfg, "wanfail-switch " + iface);
                    if (ok)
                    {
                        var cidr = _wanCidr.TryGetValue(iface, out var cv) ? cv : "";
                        if (cidr.StartsWith("10.149."))
                        {
                            TxtWanFailInfo.Text = "√ " + detail.Trim() + "  正在认证校园网…";
                            var (aok, ad) = await RouterCtl.RunAsync(cfg, "auth-now");
                            detail += aok ? "  认证：" + ad.Trim().Replace("\n", " ") : "  认证失败：" + ad.Trim();
                        }
                    }
                    return (ok, detail);
                });
            if (outcome is null) { TxtWanFailInfo.Text = "已取消"; return; }
            if (!outcome.Value.Ran) { TxtWanFailInfo.Text = "× " + outcome.Value.Detail; return; }
            TxtWanFailInfo.Text = (outcome.Value.Ok ? "√ " : "× ") + outcome.Value.Detail.Trim();
            AppPaths.Log("[多WAN] 切到 " + iface + " → " + (outcome.Value.Ok ? "成功" : outcome.Value.Detail));
            await LoadWanFailAsync();
        }
        finally { _wanFailBusy = false; }
    }

    private async void OnWanMove(object sender, RoutedEventArgs e)
    {
        if (sender is not Button b || b.Tag is not string tag) return;
        var parts = tag.Split('|');
        if (parts.Length < 2) return;
        int i = _wanOrder.IndexOf(parts[0]);
        int j = i + (parts[1] == "up" ? -1 : 1);
        if (i < 0 || j < 0 || j >= _wanOrder.Count) return;

        var order = new List<string>(_wanOrder);
        (order[i], order[j]) = (order[j], order[i]);
        var cfg = RemoteConfig.Load(); if (!cfg.IsConfigured) return;
        var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this, "调整 WAN 优先级",
            "新的优先级：" + string.Join(" > ", order) + "\n\n优先级决定自动切换时先走哪条线路。",
            "通常不断网；若触发切换可能短暂掉线", "我知道这会调整自动切换顺序",
            async ct =>
            {
                var (ok, d) = await RouterCtl.RunAsync(cfg, "wanfail-set prio " + string.Join(" ", order));
                return (ok, d);
            });
        if (outcome is null) return;
        if (!outcome.Value.Ran) { TxtWanFailInfo.Text = "× " + outcome.Value.Detail; return; }
        AppPaths.Log("[多WAN] 优先级 → " + string.Join(" ", order) + " · " + outcome.Value.Ok);
        if (!outcome.Value.Ok) { TxtWanFailInfo.Text = "× " + outcome.Value.Detail.Trim(); return; }
        await LoadWanFailAsync();
    }

    private async void OnWanThresholdChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!_wanUiReady) return;
        var cfg = RemoteConfig.Load(); if (!cfg.IsConfigured) return;
        var f = (CmbFailN.SelectedItem as ComboBoxItem)?.Tag as string;
        var o = (CmbOkN.SelectedItem as ComboBoxItem)?.Tag as string;
        if (f is not null) await RouterCtl.RunAsync(cfg, "wanfail-set failn " + f);
        if (o is not null) await RouterCtl.RunAsync(cfg, "wanfail-set okn " + o);
        AppPaths.Log("[多WAN] 阈值 失败" + f + " / 恢复" + o);
        await LoadWanFailAsync();
    }

    private static void SelectComboTag(ComboBox cb, string tag)
    {
        foreach (ComboBoxItem it in cb.Items)
            if ((string?)it.Tag == tag) { cb.SelectedItem = it; return; }
    }

    private async void OnUsbNow(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtWanFailInfo.Text = "软路由没连上"; return; }
        BtnUsbNow.IsEnabled = false; TxtWanFailInfo.Text = "正在激活 USB 网卡…";
        try
        {
            var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this, "立即激活 USB 网卡",
                "立即把 USB 网卡拉起并尝试作为上行，可能触发一次多 WAN 切换。",
                "可能短暂断网（估计 30 秒内）", "我知道这会改动网络",
                async ct =>
                {
                    var (ok, detail) = await RouterCtl.RunAsync(cfg, "usbnet-now", m => AppPaths.Log("[多WAN] " + m));
                    return (ok, detail);
                });
            if (outcome is null) { TxtWanFailInfo.Text = "已取消"; return; }
            if (!outcome.Value.Ran) { TxtWanFailInfo.Text = "× " + outcome.Value.Detail; return; }
            AppPaths.Log("[多WAN] 立即激活 USB：\n" + outcome.Value.Detail);
            MessageBox.Show(outcome.Value.Detail, outcome.Value.Ok ? "激活结果" : "激活失败", MessageBoxButton.OK,
                            outcome.Value.Ok ? MessageBoxImage.Information : MessageBoxImage.Warning);
            await LoadWanFailAsync();
        }
        finally { BtnUsbNow.IsEnabled = true; }
    }

    private async void OnStaticSave(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) return;
        var ip = TxtStaticIp.Text.Trim(); var gw = TxtStaticGw.Text.Trim();
        if (ip.Length == 0 || gw.Length == 0) { MessageBox.Show("IP 和网关都要填。", "静态兜底"); return; }
        BtnStaticSave.IsEnabled = false;
        var (ok1, d1) = await RouterCtl.RunAsync(cfg, "wanfail-set staticip " + ip);
        var (ok2, d2) = await RouterCtl.RunAsync(cfg, "wanfail-set staticgw " + gw);
        BtnStaticSave.IsEnabled = true;
        AppPaths.Log("[多WAN] 静态兜底 " + ip + " / " + gw + " → " + (ok1 && ok2));
        TxtWanFailInfo.Text = ok1 && ok2 ? "√ 已保存：" + ip + " / " + gw : "× " + d1 + " " + d2;
        await LoadWanFailAsync();
    }

    private async void OnWanFailToggle(object sender, RoutedEventArgs e)
    {
        if (_wanFailBusy) return;
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtWanFailInfo.Text = "软路由没连上"; return; }
        _wanFailBusy = true; BtnWanFailToggle.IsEnabled = false;
        try
        {
            var nowOff = _wanFailEnabled;
            var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this,
                nowOff ? "关闭自动切换" : "开启自动切换",
                nowOff
                    ? "关闭后，主线路断了不会自动切到备用线路。"
                    : "开启后，主线路断了会自动切到备用线路，切换瞬间可能短暂断网。",
                "开启时切换瞬间可能短暂断线（估计 10 秒内）", "我知道这会调整自动切换",
                async ct =>
                {
                    var (ok, detail) = await RouterCtl.RunAsync(cfg, nowOff ? "wanfail-set disable" : "wanfail-set enable");
                    return (ok, detail);
                });
            if (outcome is null) return;
            if (!outcome.Value.Ran) { TxtWanFailInfo.Text = "× " + outcome.Value.Detail; return; }
            if (!outcome.Value.Ok) { TxtWanFailInfo.Text = "× " + outcome.Value.Detail.Trim(); return; }
            AppPaths.Log("[多WAN] " + (nowOff ? "关闭" : "开启") + "自动切换");
            await LoadWanFailAsync();
        }
        finally { BtnWanFailToggle.IsEnabled = true; _wanFailBusy = false; }
    }

    private async void OnRestoreSystem(object sender, RoutedEventArgs e)
    {
        if (_wanFailBusy) return;
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) return;
        _wanFailBusy = true; BtnRestoreSystem.IsEnabled = false;
        try
        {
            var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this, "恢复系统路由",
                "删掉面板加的多 WAN 路由，交回系统默认路由（prefer auto + switch auto）。",
                "切换瞬间可能短暂断网", "我知道这会改动路由",
                async ct =>
                {
                    await RouterCtl.RunAsync(cfg, "wanfail-set prefer auto");
                    var (ok, detail) = await RouterCtl.RunAsync(cfg, "wanfail-switch auto");
                    return (ok, detail);
                });
            if (outcome is null) return;
            if (!outcome.Value.Ran) { TxtWanFailInfo.Text = "× " + outcome.Value.Detail; return; }
            TxtWanFailInfo.Text = outcome.Value.Ok ? "√ 已交回系统路由" : "× " + outcome.Value.Detail.Trim();
            AppPaths.Log("[多WAN] 恢复系统路由");
            await LoadWanFailAsync();
        }
        finally { BtnRestoreSystem.IsEnabled = true; _wanFailBusy = false; }
    }

    private static void SelectRole(ComboBox cb, string iface)
    {
        foreach (ComboBoxItem item in cb.Items)
            if ((string?)item.Tag == iface) { cb.SelectedItem = item; return; }
        if (cb.Items.Count > 0) cb.SelectedIndex = 0;
    }

    private async void OnRoleSave(object sender, RoutedEventArgs e)
    {
        if (_rolesLoading) return;
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtRoleInfo.Text = "软路由没连上"; return; }
        var wan = (CmbRoleWan.SelectedItem as ComboBoxItem)?.Tag as string;
        var lan = (CmbRoleLan.SelectedItem as ComboBoxItem)?.Tag as string;
        if (string.IsNullOrWhiteSpace(wan) || string.IsNullOrWhiteSpace(lan))
        { TxtRoleInfo.Text = "先选好两个网口"; return; }

        BtnRoleSave.IsEnabled = false;
        try
        {
            var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this, "保存 WAN/LAN 角色",
                $"手动指定 WAN={wan}，LAN={lan}。角色配反会导致上不了网，需要再改回来。",
                "保存后可能要重连才生效，期间可能短暂断网", "我知道这会改动网络角色",
                async ct =>
                {
                    var (ok, detail) = await RouterCtl.RunAsync(cfg, $"roles-set {wan} {lan}");
                    return (ok, detail);
                });
            if (outcome is null) { TxtRoleInfo.Text = "已取消"; return; }
            if (!outcome.Value.Ran) { TxtRoleInfo.Text = "× " + outcome.Value.Detail; return; }
            TxtRoleInfo.Text = outcome.Value.Ok ? "√ " + outcome.Value.Detail.Trim() : "× " + outcome.Value.Detail;
            AppPaths.Log($"[网口] 手动指定 WAN={wan} LAN={lan} → {(outcome.Value.Ok ? "成功" : outcome.Value.Detail)}");
            if (outcome.Value.Ok) await LoadRolesAsync();
        }
        finally { BtnRoleSave.IsEnabled = true; }
    }

    private async void OnRoleAuto(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtRoleInfo.Text = "软路由没连上"; return; }
        var outcome = await NetPanel.Views.DangerConfirm.RunAAsync(this, "恢复自动识别网口",
            "交回自动探测：按插线/网关情况重新判定 WAN 与 LAN，判定期间可能短暂断网。",
            "判定/应用期间可能短暂断网", "我知道这会改动网络角色",
            async ct =>
            {
                var (ok, detail) = await RouterCtl.RunAsync(cfg, "roles-set auto");
                return (ok, detail);
            });
        if (outcome is null) { TxtRoleInfo.Text = "已取消"; return; }
        if (!outcome.Value.Ran) { TxtRoleInfo.Text = "× " + outcome.Value.Detail; return; }
        TxtRoleInfo.Text = outcome.Value.Ok ? "√ 已恢复自动" : "× " + outcome.Value.Detail;
        AppPaths.Log("[网口] 恢复自动探测");
        if (outcome.Value.Ok) await LoadRolesAsync();
    }

    /// <summary>
    /// 远端命令的 stdout 可能混有人类可读前缀（例如「采样 2 个 IP…」），
    /// 这里从第一个 { 截到最后一个 }，只把 JSON 交给解析器。
    /// </summary>
    private static string ExtractJson(string s)
    {
        if (string.IsNullOrWhiteSpace(s)) return s ?? "";
        int a = s.IndexOf('{');
        int b = s.LastIndexOf('}');
        return (a >= 0 && b > a) ? s.Substring(a, b - a + 1) : s.Trim();
    }
}
