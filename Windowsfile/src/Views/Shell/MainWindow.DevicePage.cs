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
    // ---------------- 设备扫描 ----------------

    private CancellationTokenSource? _scanCts;
    private List<LanDevice> _devices = new();
    /// <summary>同一台设备 5 分钟内只提醒一次，避免反复上下线刷屏</summary>
    private readonly Dictionary<string, DateTime> _onlineNotifyAt = new();

    // 静态租约缓存：MAC → IP（每次扫描后后台刷一次，点「固定」时不用等）
    private readonly System.Collections.Generic.Dictionary<string, string> _pins =
        new(StringComparer.OrdinalIgnoreCase);


    private bool _cidrUserEdited;     // 用户手动改过网段就不再自动覆盖
    private bool _settingCidr;        // 程序自己写文本框时的护栏
    private bool _cidrHooked;
    private string _lastCidr = "";

    private int _devColWidth = -1;
    private int _ovCols = -1;


    /// <summary>设备表按可用宽度自适应：宽了就全显示，窄了收起「延迟」列，避免横向滚动条</summary>
    private void ApplyDeviceColumns(double w)
    {
        try
        {
            if (DgDevices.Columns.Count < 9 || double.IsNaN(w) || w <= 0) return;
            int iw = (int)Math.Round(w);
            if (iw == _devColWidth) return;
            _devColWidth = iw;
            bool wide = iw >= 1000;
            // 列顺序：0 图标 / 1 IP / 2 MAC / 3 名称 / 4 连接 / 5 状态 / 6 实时速率 / 7 延迟 / 8 固定 / 9 操作
            DgDevices.Columns[7].Visibility = wide ? Visibility.Visible : Visibility.Collapsed;   // 延迟
            DgDevices.Columns[3].MinWidth = wide ? 150 : 120;                                    // 名称
        }
        catch { }
    }

    private async void InitDeviceTab()
    {
        DeviceHost.Content = new NetPanel.Views.DeviceView(_deviceVm);
        DgDevices.SizeChanged += (_, e) => ApplyDeviceColumns(e.NewSize.Width);
        if (!_cidrHooked)
        {
            _cidrHooked = true;
            TxtScanCidr.TextChanged += (_, _) => { if (!_settingCidr) _cidrUserEdited = true; };
        }
        await RefreshScanCidrAsync(force: true);
    }

    /// <summary>按当前网络重新填扫描网段；用户手改过就只提示不改</summary>
    private async Task RefreshScanCidrAsync(bool force)
    {
        if (_cidrUserEdited && !force) return;
        var cidr = await Task.Run(LanScan.GuessLocalCidrAsync);
        if (cidr == _lastCidr && !force)
        {
            _deviceVm.SetDetectedScanCidr(cidr);
            return;
        }
        _lastCidr = cidr;
        _settingCidr = true;
        TxtScanCidr.Text = cidr;
        _settingCidr = false;
        _cidrUserEdited = false;
        _deviceVm.SetDetectedScanCidr(cidr);
    }

    private async void OnScanDevices(object sender, RoutedEventArgs e)
    {
        AppPaths.Log("[设备] 手动扫描（点按钮）");
        await ScanDevicesAsync(ChkDeep.IsChecked == true, false);
    }

    /// <summary>给设备行补类型图标（离线推断，不查库）</summary>
    private static void ApplyDeviceIcons(IEnumerable<LanDevice> list)
    {
        foreach (var d in list)
        {
            d.Name = DeviceType.DisplayName(d.Name, d.Ip, d.Mac);
            d.IconPath = DeviceType.IconFor(d.Mac, d.Name, d.Conn, d.Ip);
            d.TypeLabel = DeviceType.Label(d.Mac, d.Name, d.Conn, d.Ip);
        }
    }

    /// <summary>扫描完成后，把设备所在的网段也加进扫描框（覆盖无线 50 段 + 有线 60 段）</summary>
    private void AugmentCidrsWithDevices()
    {
        if (_cidrUserEdited) return;
        var set = SplitCidrs(TxtScanCidr.Text);
        bool added = false;
        foreach (var dv in _devices)
        {
            var p = (dv.Ip ?? "").Split('.');
            if (p.Length != 4 || !int.TryParse(p[1], out _)) continue;
            var c = $"{p[0]}.{p[1]}.{p[2]}.0/24";
            if (c.StartsWith("10.") || c.StartsWith("169.254") || c.StartsWith("172.") || c.StartsWith("127.")) continue;
            if (set.Contains(c, StringComparer.OrdinalIgnoreCase)) continue;
            set.Add(c); added = true;
        }
        if (!added) return;
        _settingCidr = true;
        TxtScanCidr.Text = string.Join(",", set);
        _settingCidr = false;
    }

    /// <summary>扫描设备（deep=深度扫描；quiet=true 时用于后台自动刷新）</summary>
    private static List<string> SplitCidrs(string text) => DeviceAddressRules.SplitCidrs(text);

    private async Task ScanDevicesAsync(bool deep, bool quiet)
    {
        if (_scanCts != null) return;                 // 已经在扫，别叠加
        BtnScan.IsEnabled = false;
        BtnScanStop.IsEnabled = true;
        _scanCts = new CancellationTokenSource();
        var cfg = RemoteConfig.Load();

        try
        {
            var scan = await _deviceService.ScanAsync(
                TxtScanCidr.Text,
                cfg,
                deep,
                message => Dispatcher.Invoke(() => TxtScanInfo.Text = message),
                _scanCts.Token);
            if (!scan.IsSuccess || scan.Value is null)
            {
                TxtScanInfo.Text = scan.DiagnosticText.Replace('\n', '：');
                return;
            }

            var scanData = scan.Value;
            var merged = scanData.Devices.ToList();
            if (cfg.IsConfigured)
            {
                var pins = await _deviceService.LoadPinsAsync(cfg, _scanCts.Token);
                if (pins.IsSuccess && pins.Value is not null)
                {
                    lock (_pins)
                    {
                        _pins.Clear();
                        foreach (var pin in pins.Value) _pins[pin.Key] = pin.Value;
                    }
                }
            }

            _devices = merged;
            ApplyDeviceIcons(merged);
            ApplyPinsToDevices();
            DgDevices.ItemsSource = merged;
            UpdateDevEmpty();

            var online = merged.Count(x => x.State == "在线");
            TxtScanInfo.Text = $"√ 共 {merged.Count} 台，{online} 台在线" +
                               (scanData.RequestedCidrs.Count > 1 ? $"（{scanData.RequestedCidrs.Count} 个网段）" : "") +
                               (deep ? "（深度扫描）" : "（快速，轻量发包）") +
                               (cfg.IsConfigured ? " + 软路由邻居表" : "（软路由未连接，只看本机 ARP）");
            if (merged.Count == 0 && scanData.NetworkMismatch)
                TxtScanInfo.Text += $"　← 本机在 {string.Join("、", scanData.LocalCidrs)}，网段是不是填错了";
            await RefreshDevStateAsync();
            AugmentCidrsWithDevices();
            TxtFoot.Text = $"√ 扫描完成：{merged.Count} 台设备";
            Toast($"扫描完成：{merged.Count} 台设备（{online} 在线）");
            AppPaths.Log($"[设备] 扫描汇总 {string.Join(",", scanData.RequestedCidrs)} → {merged.Count} 台，在线 {online}");
        }
        catch (OperationCanceledException)
        {
            TxtScanInfo.Text = "已停止";
        }
        catch (Exception ex)
        {
            TxtScanInfo.Text = "× 扫描出错：" + ex.Message;
            AppPaths.Log("[设备] 扫描出错：" + ex);
        }
        finally
        {
            BtnScan.IsEnabled = true;
            BtnScanStop.IsEnabled = false;
            _scanCts?.Dispose();
            _scanCts = null;
        }
    }

    private void OnStopScan(object sender, RoutedEventArgs e)
    {
        _scanCts?.Cancel();
        TxtScanInfo.Text = "正在停止 …";
    }

    /// <summary>把 _pins 里的固定标记刷到当前设备列表（本地操作，不发请求）</summary>
    private void ApplyPinsToDevices()
    {
        foreach (var dv in _devices)
        {
            if (!_pins.TryGetValue(dv.Mac, out var ip)) { dv.PinText = ""; continue; }
            // 网段不一致时 dnsmasq 会忽略这条固定，必须显式提醒
            var same = dv.Ip.Length == 0 || SameSubnet24(ip, dv.Ip);
            dv.PinText = same ? "✓ " + ip : "⚠ " + ip + " 异段";
        }
    }

    /// <summary>两个 IPv4 是否同一 /24</summary>
    private static bool SameSubnet24(string a, string b)
        => DeviceAddressRules.SameSubnet24(a, b);

    /// <summary>清空全部静态租约</summary>
    private async void OnDevPinsClear(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtScanInfo.Text = "× 「连接」页还没配远端地址"; return; }
        if (MessageBox.Show("清空所有静态租约？\n（不影响上网，点「生效」才会重连 AP）", "清空固定",
                MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes) return;

        BtnClearPins.IsEnabled = false;
        try
        {
            TxtScanInfo.Text = "正在清空…";
            var (ok, detail) = await RouterCtl.RunAsync(cfg, "lease-clear");
            TxtScanInfo.Text = ok ? "√ 已清空全部固定" : "× " + detail;
            if (ok)
            {
                _pins.Clear();
                foreach (var dv in _devices) dv.PinText = "";
                DgDevices.ItemsSource = null;
                DgDevices.ItemsSource = _devices;
                UpdateDevEmpty();
            }
        }
        finally { BtnClearPins.IsEnabled = true; }
    }

    /// <summary>固定某台设备的 IP（写 dnsmasq 静态租约）</summary>
    private async void OnDevPin(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not LanDevice d || string.IsNullOrWhiteSpace(d.Mac)) return;
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtScanInfo.Text = "× 「连接」页还没配远端地址"; return; }

        // 用扫描时缓存的固定表，不再先发一次遥控请求（否则要点下去等好几秒）
        var pinned = _pins.TryGetValue(d.Mac, out var p) ? p : null;

        var shown = string.IsNullOrWhiteSpace(d.Name) ? d.Ip : d.Name;
        var dlg = new IpPinDialog(d.Mac, shown, d.Ip, pinned) { Owner = this };
        if (dlg.ShowDialog() != true) return;

        if (dlg.Ip.Length == 0)
        {
            TxtScanInfo.Text = "正在取消固定…";
            var (dok, ddetail) = await RouterCtl.RunAsync(cfg, $"lease-del {d.Mac}");
            TxtScanInfo.Text = dok ? $"√ 已取消 {d.Mac} 的固定" : "× " + ddetail;
            if (dok)
            {
                _pins.Remove(d.Mac);
                d.PinText = "";
                var cur = DgDevices.ItemsSource; DgDevices.ItemsSource = null; DgDevices.ItemsSource = cur ?? _devices;
            }
            return;
        }

        if (!SameSubnet24(dlg.Ip, d.Ip))
        {
            MessageBox.Show(
                $"固定的 IP 要和设备现在同一网段。\n\n设备当前：{d.Ip}\n你输入：{dlg.Ip}\n\n" +
                "填错网段的话 dnsmasq 会静默忽略，不报错但不生效。",
                "固定 IP", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var name = new string(dlg.DeviceName.Where(c => !char.IsWhiteSpace(c) && c != ',' && c != '=').ToArray());
        var cmd = $"lease-set {d.Mac} {dlg.Ip}" + (name.Length > 0 ? $" {name}" : "");
        TxtScanInfo.Text = "正在写入静态租约…";
        var (ok, detail) = await RouterCtl.RunAsync(cfg, cmd);
        if (!ok)
        {
            MessageBox.Show("写入失败：\n" + detail, "固定 IP", MessageBoxButton.OK, MessageBoxImage.Warning);
            TxtScanInfo.Text = "× 写入失败";
            return;
        }
        _pins[d.Mac] = dlg.Ip;
        d.PinText = "✓ " + dlg.Ip;
        { var cur = DgDevices.ItemsSource; DgDevices.ItemsSource = null; DgDevices.ItemsSource = cur ?? _devices; }

        var ask = MessageBox.Show(
            $"已写入：{d.Mac} → {dlg.Ip}\n\n要现在生效吗？\n（会重启共享连接，无线会断 5~10 秒）",
            "固定 IP", MessageBoxButton.YesNo, MessageBoxImage.Question);
        if (ask != MessageBoxResult.Yes)
        {
            TxtScanInfo.Text = "√ 已写入，下次重连 AP 后生效";
            return;
        }

        TxtScanInfo.Text = "正在让静态租约生效…";
        var (aok, adetail) = await RouterCtl.RunAsync(cfg, "lease-apply");
        TxtScanInfo.Text = aok ? "√ 静态租约已生效" : "× 生效失败：" + adetail;
    }

    private async void OnDevAction(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not LanDevice d || string.IsNullOrWhiteSpace(d.Mac)) return;

        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtScanInfo.Text = "× 「连接」页还没配远端地址"; return; }

        var blocking = !d.Blocked;
        if (blocking)
        {
            var r = MessageBox.Show(
                $"拉黑这台设备？\n\n{d.Name}  {d.Ip}\n{d.Mac}\n\n" +
                "拉黑后它照样连着 WiFi，但完全上不了网。随时可以点「解除」。",
                "拉黑设备", MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No);
            if (r != MessageBoxResult.Yes) return;
        }

        TxtScanInfo.Text = (blocking ? "正在拉黑 " : "正在解除 ") + d.Mac + " …";
        var (ok, detail) = await RouterCtl.RunAsync(cfg, (blocking ? "dev-block " : "dev-unblock ") + d.Mac);
        TxtScanInfo.Text = (ok ? "√ " : "× ") + detail;
        AppPaths.Log($"[设备] {(blocking ? "拉黑" : "解除")} {d.Mac} → {detail}");

        if (ok) await RefreshDevStateAsync();
    }


    // ---------------- 定时备份（每天一次，写 /etc/cron.d/grayrouter-panel） ----------------



    // ---------------- 最后在线时间（对标 UniFi「Last Seen」） ----------------
    private static readonly Dictionary<string, DateTime> _lastSeen = new(StringComparer.OrdinalIgnoreCase);
    private static bool _lastSeenLoaded;
    private static DateTime _lastSeenSavedAt = DateTime.MinValue;
    private static string LastSeenFile => System.IO.Path.Combine(AppPaths.DataDir, "devlast.json");

    private static void EnsureLastSeen()
    {
        if (_lastSeenLoaded) return;
        _lastSeenLoaded = true;
        try
        {
            if (!System.IO.File.Exists(LastSeenFile)) return;
            var d = System.Text.Json.JsonSerializer.Deserialize<Dictionary<string, DateTime>>(System.IO.File.ReadAllText(LastSeenFile));
            if (d != null) foreach (var kv in d) _lastSeen[kv.Key] = kv.Value;
        }
        catch { }
    }

    private static void SaveLastSeen(bool force)
    {
        if (!force && (DateTime.Now - _lastSeenSavedAt).TotalSeconds < 60) return;
        _lastSeenSavedAt = DateTime.Now;
        try { System.IO.File.WriteAllText(LastSeenFile, System.Text.Json.JsonSerializer.Serialize(_lastSeen)); } catch { }
    }

    /// <summary>在线时记录时间；离线时给出「最后在线 X 分钟前」。</summary>
    private static string SeenNote(string mac, bool online)
    {
        if (string.IsNullOrEmpty(mac)) return "";
        EnsureLastSeen();
        if (online)
        {
            _lastSeen[mac] = DateTime.Now;
            SaveLastSeen(false);
            return "";
        }
        if (!_lastSeen.TryGetValue(mac, out var t)) return "";
        var s = DateTime.Now - t;
        if (s.TotalMinutes < 1) return "最后在线：刚刚";
        if (s.TotalHours < 1) return $"最后在线：{(int)s.TotalMinutes} 分钟前";
        if (s.TotalDays < 1) return $"最后在线：{(int)s.TotalHours} 小时前";
        return $"最后在线：{(int)s.TotalDays} 天前";
    }

    /// <summary>DHCP 租约窗口（数据来自 minipc 的 dnsmasq 租约文件，经 ctl 以 root 读取）。</summary>
    private void OnLeases(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { Toast("软路由没连上，先到「连接」页配置", false); return; }
        new LeasesWindow(async () =>
        {
            var (ok, msg) = await RouterCtl.RunAsync(cfg, "dhcp-leases");
            return (ok, msg);
        })
        { Owner = this }.ShowDialog();
    }

    /// <summary>双击设备行改名（存 devnames.json；清空则恢复自动识别名）。</summary>
    private void OnDevRename(object sender, System.Windows.Input.MouseButtonEventArgs e)
    {
        if (DgDevices.SelectedItem is not LanDevice dv) return;
        var dlg = new TextPromptDialog("设备改名",
            $"给 {dv.Ip} 起个名字",
            dv.Name,
            "留空 = 恢复自动识别（DHCP 主机名 / PTR 反查）") { Owner = this };
        if (dlg.ShowDialog() != true) return;

        var key = (dv.Mac ?? "").Trim().ToUpperInvariant();
        if (key.Length > 0)
        {
            if (string.IsNullOrWhiteSpace(dlg.Value)) _devNames.Remove(key);
            else _devNames[key] = dlg.Value;
            SaveDevNames();
        }

        dv.Name = string.IsNullOrWhiteSpace(dlg.Value) ? (dv.Mac ?? "") : dlg.Value;
        DgDevices.ItemsSource = null;
        DgDevices.ItemsSource = _devices;
        Toast("已改名：" + dv.Name);
        try { File.AppendAllText(System.IO.Path.Combine(AppPaths.DataDir, "app.log"),
            $"{DateTime.Now:yyyy-MM-dd HH:mm:ss}  [设备] 改名 {dv.Ip} → {dv.Name}\n"); } catch { }
    }

    private async void OnDevUnblockAll(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtScanInfo.Text = "× 「连接」页还没配远端地址"; return; }

        var r = MessageBox.Show("把所有拉黑的设备全部解除？", "全部解除",
            MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No);
        if (r != MessageBoxResult.Yes) return;

        TxtScanInfo.Text = "正在全部解除 …";
        var (ok, detail) = await RouterCtl.RunAsync(cfg, "dev-unblock-all");
        TxtScanInfo.Text = (ok ? "√ " : "× ") + detail;
        AppPaths.Log("[设备] 全部解除 → " + detail);
        if (ok) await RefreshDevStateAsync();
    }

    /// <summary>拉一次远端的黑名单/流量计数，刷进表格（不重新扫描）</summary>
    private async Task RefreshDevStateAsync(bool quiet = false)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured || _devices.Count == 0) return;

        var (ok, detail) = await RouterCtl.RunAsync(cfg, "dev-list");
        if (!ok)
        {
            if (detail.Contains("不认识") || detail.Contains("没接受"))
                TxtScanInfo.Text += "　（设备管理助手还没装到软路由）";
            AppPaths.Log("[设备] dev-list 失败：" + detail);
            return;
        }

        try
        {
            using var doc = System.Text.Json.JsonDocument.Parse(ExtractJson(detail));
            var map = new Dictionary<string, (bool Blocked, long Up, long Down, string Name, string Ip, string Kind, string Iface, bool Online)>(StringComparer.OrdinalIgnoreCase);
            foreach (var el in doc.RootElement.GetProperty("devices").EnumerateArray())
            {
                string S(string k) => el.TryGetProperty(k, out var v) && v.ValueKind == System.Text.Json.JsonValueKind.String ? (v.GetString() ?? "") : "";
                long L(string k) => el.TryGetProperty(k, out var v) && v.ValueKind == System.Text.Json.JsonValueKind.Number ? v.GetInt64() : 0;
                bool B(string k) => el.TryGetProperty(k, out var v) && v.ValueKind == System.Text.Json.JsonValueKind.True;
                var mac = S("mac").ToLowerInvariant();
                if (mac.Length == 0) continue;
                map[mac] = (B("blocked"), L("up"), L("down"), S("name"), S("ip"), S("kind"), S("iface"), B("online"));
            }

            foreach (var d in _devices)
            {
                var mac2 = (d.Mac ?? "").ToLowerInvariant();
                if (!map.TryGetValue(mac2, out var v)) { d.Rate = ""; continue; }
                d.Blocked = v.Blocked;
                d.Traffic = FmtShort(v.Up) + " / " + FmtShort(v.Down);
                if (string.IsNullOrWhiteSpace(d.Ip) && v.Ip.Length > 0) d.Ip = v.Ip;
                if (string.IsNullOrWhiteSpace(d.Name) && v.Name.Length > 0) d.Name = v.Name;
                if (string.IsNullOrWhiteSpace(d.Conn) || d.Conn == "同网段")
                    d.Conn = v.Kind == "wired" ? "有线 · " + (v.Iface.Length > 0 ? v.Iface : "以太网")
                            : v.Kind == "wifi" ? "无线 · " + (v.Iface.Length > 0 ? v.Iface : "WiFi") : d.Conn;
                d.State = v.Online ? "在线" : "不在线";
                d.LastNote = SeenNote(mac2, v.Online);
                d.Name = DeviceType.DisplayName(d.Name, d.Ip, d.Mac);
                d.IconPath = DeviceType.IconFor(d.Mac, d.Name, d.Conn, d.Ip);
                d.TypeLabel = DeviceType.Label(d.Mac, d.Name, d.Conn, d.Ip);

                // 实时速率：和上一次采样（≥0.8 秒）的计数差 / 秒
                if (_devRatePrev.TryGetValue(mac2, out var pv))
                {
                    double sec = (DateTime.UtcNow - pv.At).TotalSeconds;
                    if (sec >= 0.8)
                    {
                        long du = v.Up >= pv.Up ? v.Up - pv.Up : 0;
                        long dd = v.Down >= pv.Down ? v.Down - pv.Down : 0;
                        d.Rate = "↑" + FmtRate((long)(du / sec)) + "  ↓" + FmtRate((long)(dd / sec));
                    }
                }
                else d.Rate = "—";
                _devRatePrev[mac2] = (v.Up, v.Down, DateTime.UtcNow);
            }

            // 远端还看得见本机扫描网段之外的设备（比如有线 LAN 的 192.168.60.x）→ 补进表格
            var known = new HashSet<string>(_devices.Select(x => (x.Mac ?? "").ToLowerInvariant()), StringComparer.OrdinalIgnoreCase);
            foreach (var kv in map)
            {
                if (known.Contains(kv.Key)) continue;
                var v = kv.Value;
                if (!v.Online && !v.Blocked) continue;      // 历史残留不显示
                _devices.Add(new LanDevice
                {
                    Mac = kv.Key.ToUpperInvariant(),
                    Ip = v.Ip,
                    Name = v.Name,
                    Vendor = LanScan.Vendor(kv.Key.ToUpperInvariant()),
                    Conn = v.Kind == "wired" ? "有线 · " + (v.Iface.Length > 0 ? v.Iface : "以太网")
                         : v.Kind == "wifi" ? "无线 · " + (v.Iface.Length > 0 ? v.Iface : "WiFi") : "软路由",
                    State = v.Online ? "在线" : "不在线",
                    LastNote = SeenNote(kv.Key, v.Online),
                    IconPath = DeviceType.IconFor(kv.Key, v.Name, v.Kind == "wired" ? "有线" : "无线", v.Ip),
                    TypeLabel = DeviceType.Label(kv.Key, v.Name, v.Kind == "wired" ? "有线" : "无线", v.Ip),
                    Source = "软路由",
                    Blocked = v.Blocked,
                    Traffic = FmtShort(v.Up) + " / " + FmtShort(v.Down),
                });
                _devRatePrev[kv.Key] = (v.Up, v.Down, DateTime.UtcNow);   // 建基线：下一次采样直接出速率
            }

            if (quiet) DgDevices.Items.Refresh();
            else { DgDevices.ItemsSource = null; DgDevices.ItemsSource = _devices; }
            UpdateDevEmpty();

            var blocked = _devices.Count(x => x.Blocked);
            if (blocked > 0) TxtScanInfo.Text += $"　（已拉黑 {blocked} 台）";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[设备] 解析 dev-list 失败：" + ex.Message + " 原文=" + detail);
            TxtScanInfo.Text += "　（流量/黑名单读取失败，看日志）";
        }
        // —— 上下线事件（只记变化，不弹窗） ——
        foreach (var dv in _devices)
        {
            if (string.IsNullOrWhiteSpace(dv.Mac)) continue;
            var online = dv.State == "在线";
            if (_onlinePrev.TryGetValue(dv.Mac, out var was) && was != online)
            {
                DeviceEvents.Record(dv.Mac, string.IsNullOrWhiteSpace(dv.Name) ? dv.Ip : dv.Name, online);
                _eventDirty = true;
                if (online && _cfg.NotifyDeviceOnline) NotifyDeviceCameOnline(dv);
            }
            _onlinePrev[dv.Mac] = online;
        }
        if (_eventDirty)
        {
            DeviceEvents.TrimIfNeeded();
            _eventDirty = false;
        }

        ApplyPinsToDevices();
    }

    /// <summary>设备上线提醒（对标 UniFi 客户端上线通知）</summary>
    private void NotifyDeviceCameOnline(LanDevice dv)
    {
        var key = dv.Mac;
        if (_onlineNotifyAt.TryGetValue(key, out var t) && (DateTime.Now - t).TotalMinutes < 5) return;
        _onlineNotifyAt[key] = DateTime.Now;
        var name = string.IsNullOrWhiteSpace(dv.Name) ? dv.Ip : dv.Name;
        _tray?.Balloon("设备已上线", $"{name} · {dv.Ip}");
        AppPaths.Log($"[通知] 设备上线 {name} {dv.Ip}");
    }

    /// <summary>每设备下行限速（远端 HTB 按目的 IP）</summary>
    private async void OnDevLimit(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not LanDevice dv) return;
        if (string.IsNullOrWhiteSpace(dv.Ip) || dv.Ip == "—") { Toast("这台设备没有 IP，先扫描一次"); return; }
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { Toast("软路由没连上"); return; }

        var name = string.IsNullOrWhiteSpace(dv.Name) ? dv.Ip : dv.Name;

        // 先读远端当前规则，回显「已限速多少」，避免每次打开都显示不限速
        int current = 0;
        var (lok, lmsg) = await RouterCtl.RunAsync(cfg, "limit-list");
        if (lok)
            foreach (var line in lmsg.Split('\n'))
            {
                var parts = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
                if (parts.Length >= 2 && parts[0] == dv.Ip && int.TryParse(parts[1], out var kb)) { current = kb; break; }
            }

        var dlg = new LimitDialog(name, dv.Ip, dv.Mac, current) { Owner = this };
        if (dlg.ShowDialog() != true) return;

        var cmd = dlg.Kbit > 0 ? $"limit-set {dv.Ip} {dlg.Kbit}" : $"limit-del {dv.Ip}";
        var (ok, detail) = await RouterCtl.RunAsync(cfg, cmd);
        Toast(ok
            ? (dlg.Kbit > 0 ? $"已限速 {dlg.Kbit / 1000.0:F1} Mbit · {dv.Ip}" : $"已取消限速 · {dv.Ip}")
            : "限速失败：" + detail, ok);
        AppPaths.Log($"[限速] {cmd} -> {(ok ? "ok" : detail)}");
    }

    /// <summary>Wake-on-LAN：给选中的设备发魔术包</summary>
    private void OnDevWol(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not LanDevice dv) return;
        if (string.IsNullOrWhiteSpace(dv.Mac) || dv.Mac == "—")
        {
            Toast("这台设备没有 MAC，无法唤醒");
            return;
        }
        var (ok, msg) = Wol.Send(dv.Mac, dv.Ip);
        Toast(ok ? "已发送唤醒包 · " + dv.Ip : msg, ok);
        AppPaths.Log($"[WoL] {dv.Ip} {dv.Mac} -> {msg}");
    }

    /// <summary>进设备页先采两次（间隔 1.2 秒）：第一次建基线，第二次出速率</summary>
    private async Task PrimeDevRateAsync()
    {
        await PollDevRateAsync();          // 采样 1：建基线
        await Task.Delay(1200);
        await PollDevRateAsync();          // 采样 2：出速率
        await Task.Delay(1200);
        await PollDevRateAsync();          // 采样 3：稳住显示
    }

    /// <summary>窗口失焦/最小化：停掉所有会发 SSH 的轮询（本机流量采样保留，纯本地）</summary>
    private void PauseRemoteTicks()
    {
        _timer.Stop();
        _wanPoll.Stop();
        _devTick.Stop();
        _pageTick.Stop();
    }

    /// <summary>窗口恢复：只启动当前页真正需要的轮询</summary>
    private void ResumeTicksForPage()
    {
        var page = CurrentPage;
        if (page == "总览") { _timer.Interval = TimeSpan.FromSeconds(15); _timer.Start(); _ = RefreshAsync(); }
if (page == "网卡") { _wanPoll.Interval = TimeSpan.FromSeconds(10); _wanPoll.Start(); }
        if (page == "设备") _ = RefreshScanCidrAsync(false);
        _pageTick.Start();
    }

    /// <summary>设备页专用：3 秒一次拉计数，算实时速率（离开页面就停）</summary>
    private async Task PollDevRateAsync()
    {
        if (_devRateBusy) return;
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured || _devices.Count == 0) return;
        _devRateBusy = true;
        try { await RefreshDevStateAsync(quiet: true); }
        catch { }
        finally { _devRateBusy = false; }
    }

    private static string FmtRate(long bps)
    {
        const long K = 1024L, M = 1024L * 1024, G = 1024L * 1024 * 1024;
        if (bps >= G) return (bps / (double)G).ToString("F1") + "G";
        if (bps >= M) return (bps / (double)M).ToString("F1") + "M";
        if (bps >= K) return (bps / (double)K).ToString("F0") + "K";
        return Math.Max(0, bps).ToString();
    }

    private static string FmtShort(long b)
    {
        const long G = 1024L * 1024 * 1024, M = 1024L * 1024, K = 1024;
        if (b >= G) return (b / (double)G).ToString("F1") + "G";
        if (b >= M) return (b / (double)M).ToString("F0") + "M";
        if (b >= K) return (b / (double)K).ToString("F0") + "K";
        return b + "B";
    }

    private static string FmtBytes(long b)
    {
        if (b < 1024) return b + " B";
        if (b < 1024L * 1024) return (b / 1024.0).ToString("F0") + " KB";
        if (b < 1024L * 1024 * 1024) return (b / 1024.0 / 1024).ToString("F1") + " MB";
        return (b / 1024.0 / 1024 / 1024).ToString("F2") + " GB";
    }

private void OnExportDevices(object sender, RoutedEventArgs e)
    {
        if (_devices.Count == 0) { TxtScanInfo.Text = "× 先扫描一次再导出"; return; }

        try
        {
            var path = System.IO.Path.Combine(AppPaths.DataDir, $"devices-{DateTime.Now:yyyyMMdd_HHmmss}.csv");
            var sb = new System.Text.StringBuilder();
            sb.AppendLine("IP地址,MAC,厂商,名称,来源,状态,延迟");
            foreach (var d in _devices)
                sb.AppendLine($"{d.Ip},{d.Mac},{d.Vendor},{d.Name},{d.Source},{d.State},{d.Rtt}");
            System.IO.File.WriteAllText(path, sb.ToString(), new System.Text.UTF8Encoding(true));

            TxtScanInfo.Text = $"√ 已导出 {_devices.Count} 条：{System.IO.Path.GetFileName(path)}";
            AppPaths.Log("[设备] 导出 " + path);
        }
        catch (Exception ex)
        {
            TxtScanInfo.Text = "× 导出失败：" + ex.Message;
        }
    }
}
