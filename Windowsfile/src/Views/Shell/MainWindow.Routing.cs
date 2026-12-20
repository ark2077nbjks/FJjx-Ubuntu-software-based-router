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
    // ---------------- 多网卡路由（外网/内网分流） ----------------
    private static string RouteDivFile => System.IO.Path.Combine(AppPaths.DataDir, "routediv.json");
    private static RouteTransaction RouteChanges() => new(RouteDivFile, WindowsRouteAdapter.Read, WindowsRouteAdapter.Write);
    private static int _netBusy;

    private static string RunTool(string file, string args)
    {
        var (code, text) = Proc.RunAsync(file, args).GetAwaiter().GetResult();
        return code == 0 ? text : "";
    }

    // IP_UNICAST_IF 约束探测出口，探测本身不再增删主机路由。
    private static bool CanReachInternetVia(RouteNicRow nic)
    {
        if (nic.IfIndex <= 0 || !System.Net.IPAddress.TryParse(nic.Ip, out var source)) return false;
        try
        {
            using var c = new System.Net.Sockets.TcpClient(new System.Net.IPEndPoint(source, 0));
            const int unicastInterface = 31; // Windows SDK ws2ipdef.h: IP_UNICAST_IF
            c.Client.SetSocketOption(System.Net.Sockets.SocketOptionLevel.IP,
                (System.Net.Sockets.SocketOptionName)unicastInterface, System.Net.IPAddress.HostToNetworkOrder(nic.IfIndex));
            return c.ConnectAsync("223.5.5.5", 53).Wait(1500) && c.Connected;
        }
        catch { return false; }
    }

    /// <summary>
    /// 验证门⑥：外网是否真的还能上网。
    /// 前五道门全在保「内网别断、别泄漏」，没有一道验证「外网没被改坏」——
    /// 这是 glm 终审点出的缺口。这里查两样：DNS 真能解析 + 直连外网 IP 能通。
    /// </summary>
    private static bool ExternalOk()
    {
        // 分流刚做完时，路由收敛和 DNS 缓存刷新都需要时间。
        // 只测一次容易把「还没缓过来」误判成失败 → 白白触发回滚（glm 审查指出）。
        // 这里重试 3 次，每次间隔 800ms，最多多花 2.4 秒。
        for (int attempt = 0; attempt < 3; attempt++)
        {
            try
            {
                // 先测 TCP：路由通了就说明出口没问题
                var tcpOk = TcpReachable("223.5.5.5", 53) || TcpReachable("1.1.1.1", 53);
                if (tcpOk)
                {
                    // TCP 通了再验 DNS（DNS 泄漏才是必须拦的）
                    var dnsOk = false;
                    try { dnsOk = System.Net.Dns.GetHostAddresses("www.baidu.com").Length > 0; }
                    catch { dnsOk = false; }
                    if (dnsOk) return true;
                }
            }
            catch { }
            if (attempt < 2) System.Threading.Thread.Sleep(800);
        }
        return false;
    }

    /// <summary>
    /// 验证门：内网是否还可达。
    /// 软路由不回 ICMP（实测），所以不能靠 ping；这里三档降级：
    ///   TCP 22 → TCP 80 → ARP 表里有这个 IP（二层可达）
    /// 任一命中即算通，避免「SSH 端口没开」把正常状态误判成失败而回滚。
    /// </summary>
    private static bool InnerReachable(string ip)
    {
        if (string.IsNullOrWhiteSpace(ip)) return false;
        if (TcpReachable(ip, 22)) return true;
        if (TcpReachable(ip, 80)) return true;
        try
        {
            var arp = RunTool("arp", "-a");
            return arp.IndexOf(ip, StringComparison.Ordinal) >= 0;
        }
        catch { return false; }
    }

    /// <summary>TCP 探测（1.5 秒）。</summary>
    private static bool TcpReachable(string ip, int port)
    {
        try
        {
            using var c = new System.Net.Sockets.TcpClient();
            var t = c.ConnectAsync(ip, port);
            return t.Wait(1500) && c.Connected;
        }
        catch { return false; }
    }
    /// <summary>读 netsh 的网卡跃点数表（接口索引 → 跃点数）。读不到返回空表。</summary>
    private static Dictionary<int, int> ReadNicMetrics()
    {
        var d = new Dictionary<int, int>();
        var netsh = System.IO.Path.Combine(Environment.SystemDirectory, "netsh.exe");
        var txt = RunTool(netsh, "interface ipv4 show interfaces");
        foreach (var raw in txt.Split('\n'))
        {
            var line = raw.TrimEnd('\r');
            var m = System.Text.RegularExpressions.Regex.Match(
                line, @"^\s*(\d+)\s+(\d+)\s+\d+\s+(\S+)\s+(.+?)\s*$");
            if (!m.Success) continue;
            if (!int.TryParse(m.Groups[1].Value, out var idx)) continue;
            if (!int.TryParse(m.Groups[2].Value, out var met)) continue;
            d[idx] = met;
        }
        return d;
    }

    /// <summary>由 IP 与掩码算出网段前缀，如 192.168.60.0/24。</summary>
    private static string CalcPrefix(System.Net.IPAddress ip, System.Net.IPAddress mask)
    {
        try
        {
            var i = ip.GetAddressBytes();
            var m = mask.GetAddressBytes();
            var n = new byte[4];
            var bits = 0;
            for (var k = 0; k < 4; k++)
            {
                n[k] = (byte)(i[k] & m[k]);
                for (var b = 7; b >= 0; b--)
                    if ((m[k] & (1 << b)) != 0) bits++;
            }
            return $"{n[0]}.{n[1]}.{n[2]}.{n[3]}/{bits}";
        }
        catch { return ""; }
    }



    private List<RouteNicRow> _routeNics = new();

    /// <summary>
    /// 分流/恢复执行期间把路由区按钮置灰。
    /// 光靠 Interlocked 互斥的话，用户得点第二次才被告知「正在处理中」；
    /// 置灰能一眼看到状态（成熟 WPF 做法）。
    /// 必须在 UI 线程调用（调用点都在 async 方法里，await 前后都在 UI 上下文）。
    /// </summary>
    private void SetRouteButtonsBusy(bool busy)
    {
        try
        {
            BtnApplySplit.IsEnabled = !busy && _routeNics.Count >= 2;
            BtnResetRoute.IsEnabled = !busy && _routeNics.Count >= 1;
            BtnHeaderResetRoute.IsEnabled = !busy;
        }
        catch { }
    }

    private async Task RefreshRoutesAsync()
    {
        try
        {
            // ReadNicMetrics 内部要起 netsh 进程读 metric（约 100-300ms），
            // 放后台线程，别让「刷新」这一下也卡界面
            var metrics = await Task.Run(() => ReadNicMetrics());
            var inventory = await StatusGather.GetAdapterInventoryAsync();
            var adapterKinds = inventory.Adapters.ToDictionary(
                adapter => adapter.Name, adapter => adapter.Kind, StringComparer.OrdinalIgnoreCase);
            var list = new List<RouteNicRow>();
            foreach (var ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces())
            {
                var props = ni.GetIPProperties();
                var v4 = props.UnicastAddresses.FirstOrDefault(
                    a => a.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork);
                var ipStr = v4?.Address.ToString() ?? "";
                var gw = props.GatewayAddresses.FirstOrDefault(
                    a => a.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork);
                var ifIdx = -1;
                try { ifIdx = props.GetIPv4Properties()?.Index ?? -1; } catch { }
                list.Add(new RouteNicRow
                {
                    Name = ni.Name,
                    Ip = ipStr,
                    Gw = gw?.Address.ToString() ?? "",
                    Metric = metrics.TryGetValue(ifIdx, out var met) ? met : 0,
                    Prefix = v4 is null ? "" : CalcPrefix(v4.Address, v4.IPv4Mask),
                    State = ni.OperationalStatus == System.Net.NetworkInformation.OperationalStatus.Up
                        ? "已连接" : "未连接",
                    IfIndex = ifIdx,
                    Guid = ni.Id ?? "",
                    Kind = adapterKinds.TryGetValue(ni.Name, out var kind) ? kind :
                        AdapterKindRules.Classify(null, (int)ni.NetworkInterfaceType, ni.Name, ni.Description),
                });
            }
            _routeNics = list
                .OrderBy(x => x.Kind == AdapterKindRules.Physical ? 0 : 1)
                .ThenBy(x => x.Metric)
                .ToList();
            RenderRouteRows();
            FillRouteCombos();

            // 只有一块网卡时分流没有意义——按钮禁用 + 明确提示，别让用户点了才报错
            var canSplit = _routeNics.Count >= 2;
            BtnApplySplit.IsEnabled = canSplit;
            BtnResetRoute.IsEnabled = _routeNics.Count >= 1;
            BtnHeaderResetRoute.IsEnabled = System.Threading.Volatile.Read(ref _netBusy) == 0;

            TxtMultiRouteInfo.Text = _routeNics.Count == 0
                ? "读不到网卡（可能需要管理员权限）"
                : canSplit
                    ? $"共 {_routeNics.Count} 块网卡；跃点数越小越优先（分流含 DNS 防泄漏）"
                    : $"只有 {_routeNics.Count} 块网卡——接入第二个网络（热点或网线）后才能分流";
        }
        catch (Exception ex)
        {
            AppPaths.Log("[路由] 刷新异常: " + ex.Message);
            TxtMultiRouteInfo.Text = "读取失败：" + ex.Message;
        }
    }

    private void RenderRouteRows()
    {
        PanelRoutes.Children.Clear();
        if (_routeNics.Count == 0)
        {
            PanelRoutes.Children.Add(new TextBlock
            {
                Text = "没有可用的 IPv4 网卡",
                Foreground = new SolidColorBrush(Color.FromRgb(0x8A, 0x99, 0xB8)),
                Margin = new Thickness(0, 6, 0, 6),
                FontSize = 12.5,
            });
            return;
        }

        foreach (var n in _routeNics)
        {
            var g = new Grid { Margin = new Thickness(0, 3, 0, 3) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.2, GridUnitType.Star), MinWidth = 110 });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 100 });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star), MinWidth = 100 });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto, MinWidth = 60 });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto, MinWidth = 56 });

            void Add(int col, string text, Brush? fg = null, FontWeight? fw = null)
            {
                var tb = new TextBlock
                {
                    Text = text,
                    VerticalAlignment = VerticalAlignment.Center,
                    FontSize = 12.5,
                };
                if (fg != null) tb.Foreground = fg;
                if (fw != null) tb.FontWeight = fw.Value;
                Grid.SetColumn(tb, col);
                g.Children.Add(tb);
            }

            var name = string.IsNullOrEmpty(n.Kind) ? n.Name : $"{n.Name} · {n.Kind}";
            Add(0, name, null, FontWeights.SemiBold);
            if (n.Kind != AdapterKindRules.Physical && g.Children[0] is TextBlock nameText)
                nameText.SetResourceReference(TextBlock.ForegroundProperty, "TextSecondary");
            Add(1, n.Ip);
            Add(2, string.IsNullOrEmpty(n.Gw) ? "（无）" : n.Gw);
            Add(3, n.Metric.ToString());
            Add(4, n.State, n.State == "已连接"
                ? new SolidColorBrush(Color.FromRgb(0x04, 0x78, 0x57))
                : new SolidColorBrush(Color.FromRgb(0x8A, 0x99, 0xB8)));

            PanelRoutes.Children.Add(g);
        }
    }

    private void FillRouteCombos()
    {
        var names = _routeNics.Select(x => x.Name).ToList();
        var outCur = CmbOutNic.SelectedItem as string;
        var inCur = CmbInNic.SelectedItem as string;
        CmbOutNic.ItemsSource = null;
        CmbOutNic.ItemsSource = names;
        CmbInNic.ItemsSource = null;
        CmbInNic.ItemsSource = names;
        // 默认「外网」= 有默认网关的那块卡（连内网的卡没有网关，不能当外网）
        // 之前按 Metric 排序取第一个，会选中连软路由的以太网 → 一键分流把默认路由删光
        var gwNic = _routeNics.FirstOrDefault(x => !string.IsNullOrWhiteSpace(x.Gw))?.Name;
        if (outCur != null && names.Contains(outCur)) CmbOutNic.SelectedItem = outCur;
        else if (gwNic != null) CmbOutNic.SelectedItem = gwNic;
        else if (names.Count > 0) CmbOutNic.SelectedIndex = 0;

        if (inCur != null && names.Contains(inCur)) CmbInNic.SelectedItem = inCur;
        else
        {
            var outSel = CmbOutNic.SelectedItem as string;
            var other = names.FirstOrDefault(n => n != outSel);
            if (other != null) CmbInNic.SelectedItem = other;
        }
    }

    private async void OnRefreshRoutes(object sender, RoutedEventArgs e) => await RefreshRoutesAsync();

    private async void OnApplySplitRoute(object sender, RoutedEventArgs e)
    {
        // 防重入：按钮连点时只跑一次。两个 Task.Run 并发改路由会互相踩，
        // 第二次采集到的「原始状态」还可能是第一次改了一半的中间态。
        if (System.Threading.Interlocked.CompareExchange(ref _netBusy, 1, 0) != 0)
        {
            Toast("正在处理网络配置，请等这次跑完", false);
            return;
        }
        SetRouteButtonsBusy(true);
        try
        {

            var outName = CmbOutNic.SelectedItem as string;
            var inName = CmbInNic.SelectedItem as string;
            if (string.IsNullOrWhiteSpace(outName) || string.IsNullOrWhiteSpace(inName))
            { Toast("先选外网网卡和内网网卡", false); return; }
            if (outName == inName)
            { Toast("外网和内网不能是同一块网卡", false); return; }

            var outNic = _routeNics.FirstOrDefault(x => x.Name == outName);
            var inNic = _routeNics.FirstOrDefault(x => x.Name == inName);
            if (outNic == null || inNic == null) { Toast("网卡信息已过期，先点刷新", false); return; }

            if (await Task.Run(() => File.Exists(RouteDivFile)))
            { Toast("已有未恢复的分流记录，请先点「恢复自动」。", false); return; }

            // 外网必须真能上网（有默认网关）；没有网关的卡是连内网的
            if (string.IsNullOrWhiteSpace(outNic.Gw))
            { Toast($"{outNic.Name} 没有默认网关——它是内网卡，请把有网关的（热点/WiFi）选成外网", false); return; }
            if (!inNic.Prefix.Contains('/'))
            { Toast($"{inNic.Name} 读不到子网掩码", false); return; }

            // 选反检测：内网卡也有网关（软路由），所以「有网关」不足以证明它是外网卡。
            // 真正判据是「能不能出公网」——绑定源 IP 实测一次。
            var canReachInternet = await Task.Run(() => CanReachInternetVia(outNic));
            if (!canReachInternet)
            {
                var candidates = _routeNics.Where(x => x.Name != outNic.Name).ToArray();
                var alt = await Task.Run(() => candidates.FirstOrDefault(CanReachInternetVia));
                var hint = alt != null ? $"（{alt.Name} 能出公网，试试把它选成外网）" : "";
                Toast($"{outNic.Name} 出不了公网——它连的是内网，不是外网{hint}", false);
                return;
            }

            // 内网网卡可能没有网关（分流后的正常状态）：这时用 On-link（下一跳为 0.0.0.0）
            var inHasGw = !string.IsNullOrWhiteSpace(inNic.Gw);
            var gwIp = inHasGw ? inNic.Gw : "0.0.0.0";
            var gwLabel = inHasGw ? gwIp : $"{inNic.Ip}（On-link）";
            var netPrefix = inNic.Prefix;         // 真实网段，如 192.168.60.0/24

            if (!NetPanel.Views.DangerConfirm.AskA(this, "多网卡路由 · 一键分流",
                $"将执行四步：\n\n① {outNic.Name} 跃点数 {outNic.Metric} → 10（外网优先）\n" +
                $"② 删除 {inNic.Name} 上的默认路由（按接口删，不碰外网）\n" +
                $"③ 保留已有路由，按需添加 {netPrefix} → {gwLabel}\n" +
                $"④ DNS 防泄漏：{inNic.Name} 的 DNS 改指向 {outNic.Name}\n" +
                "   同时关闭内网 IPv6 绑定与 NetBIOS，DNS 使用外网当前地址列表。\n\n" +
                "原跃点数和 DNS 会被记录，出问题点「恢复自动」可精确还原。",
                "切换瞬间可能短暂断网，验证失败会自动回滚", "我知道这会改动网络路由")) return;

            var target = new RouteTarget(Guid.Parse(inNic.Guid), Guid.Parse(outNic.Guid), inNic.IfIndex,
                outNic.IfIndex, inNic.Ip, netPrefix, gwIp);
            Toast("正在分流，请稍候…", true);
            var result = await Task.Run(() => RouteChanges().Split(target,
                () => (!inHasGw || InnerReachable(gwIp)) && CanReachInternetVia(outNic) && ExternalOk()));
            AppPaths.Log("[路由] " + result.Message);
            Toast(result.Message, result.Ok);
            await RefreshRoutesAsync();
        }
        catch (Exception ex)
        {
            AppPaths.Log("[路由] 分流操作异常: " + ex.GetType().Name + ": " + ex.Message);
            MessageBox.Show(
                $"分流未完成：{ex.Message}\n\n可能原因：本机路由命令失败或系统权限不足。\n\n建议：检查网络状态，再点「恢复自动」检查路由。",
                "分流失败", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
        finally
        {
            System.Threading.Interlocked.Exchange(ref _netBusy, 0);
            SetRouteButtonsBusy(false);
        }
    }

    private async void OnResetRoutes(object sender, RoutedEventArgs e)
    {
        // 防重入：按钮连点时只跑一次。两个 Task.Run 并发改路由会互相踩，
        // 第二次采集到的「原始状态」还可能是第一次改了一半的中间态。
        if (System.Threading.Interlocked.CompareExchange(ref _netBusy, 1, 0) != 0)
        {
            Toast("正在处理网络配置，请等这次跑完", false);
            return;
        }
        SetRouteButtonsBusy(true);
        try
        {

            if (!NetPanel.Views.DangerConfirm.AskA(this, "多网卡路由 · 恢复自动",
                "按已保存的分流记录还原本次修改过的路由、跃点数、DNS 与网卡设置？",
                "恢复期间可能短暂断网", "我知道这会改动网络配置")) return;
            var result = await Task.Run(() => RouteChanges().Restore());
            AppPaths.Log("[路由] " + result.Message);
            Toast(result.Message, result.Ok);
            await RefreshRoutesAsync();
        }
        catch (Exception ex)
        {
            AppPaths.Log("[路由] 恢复操作异常: " + ex.GetType().Name + ": " + ex.Message);
            MessageBox.Show(
                $"恢复未完成：{ex.Message}\n\n可能原因：路由、快照或状态文件无法读取，或系统命令失败。\n\n建议：检查本机网络状态，保留恢复记录后重试。",
                "恢复路由失败", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
        finally
        {
            System.Threading.Interlocked.Exchange(ref _netBusy, 0);
            SetRouteButtonsBusy(false);
        }
    }
}
