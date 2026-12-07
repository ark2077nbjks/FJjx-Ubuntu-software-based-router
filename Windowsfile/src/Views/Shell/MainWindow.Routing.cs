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

    /// <summary>调一条外部命令，返回 stdout（按 GBK 解码，中文系统）。失败返回空串。</summary>
    private static string RunTool(string file, string args)
    {
        try
        {
            var psi = new ProcessStartInfo(file, args)
            {
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.GetEncoding(936),
            };
            using var p = Process.Start(psi);
            if (p == null) return "";
            // 并行读 stdout/stderr：先读一个再读另一个的话，另一个写满管道缓冲
            // （4KB）会让子进程卡在写操作上不退出 → ReadToEnd 永久阻塞（qwen 审查指出）
            var outTask = p.StandardOutput.ReadToEndAsync();
            var errTask = p.StandardError.ReadToEndAsync();
            if (!p.WaitForExit(15000))
            {
                try { p.Kill(true); } catch { }
                AppPaths.Log($"[路由] {file} 超时 15 秒已强制结束");
            }
            var s = outTask.IsCompleted ? outTask.Result : "";
            if (errTask.IsCompleted) _ = errTask.Result;
            return s;
        }
        catch (Exception ex)
        {
            AppPaths.Log($"[路由] 调 {file} {args} 失败: {ex.Message}");
            return "";
        }
    }

    /// <summary>执行命令并检查退出码（0 才算成功）。</summary>
    private static bool RunToolOk(string file, string args)
    {
        try
        {
            var psi = new ProcessStartInfo(file, args)
            {
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.GetEncoding(936),
            };
            using var p = Process.Start(psi);
            if (p == null) return false;
            // 并行读 stdout/stderr：先读一个再读另一个，另一个写满管道缓冲（4KB）
            // 会让子进程卡在写操作上不退出 → 永久阻塞
            var outTask2 = p.StandardOutput.ReadToEndAsync();
            var errTask2 = p.StandardError.ReadToEndAsync();
            if (!p.WaitForExit(15000))
            {
                try { p.Kill(true); } catch { }
                AppPaths.Log($"[路由] {file} 超时 15 秒已强制结束");
                return false;
            }
            _ = outTask2.IsCompleted ? outTask2.Result : "";
            _ = errTask2.IsCompleted ? errTask2.Result : "";
            return p.ExitCode == 0;
        }
        catch (Exception ex)
        {
            AppPaths.Log($"[路由] 调 {file} {args} 失败: {ex.Message}");
            return false;
        }
    }

    /// <summary>分流前的原状态，用于「恢复自动」精确还原。</summary>


    private static string RouteDivFile =>
        System.IO.Path.Combine(AppPaths.DataDir, "routediv.json");

    private static void SaveRouteDivState(RouteDivState st)
    {
        try
        {
            System.IO.Directory.CreateDirectory(AppPaths.DataDir);
            st.CreatedAt = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss");
            System.IO.File.WriteAllText(RouteDivFile, JsonSerializer.Serialize(st));
            AppPaths.Log($"[路由] 记录原状态：{st.OutNic} metric={st.OrigMetric} 内网={st.InNic} " +
                         $"原DNS={st.OrigInDns} 原默认路由={st.InOrigDefaultGw} 原网段路由={st.InOrigNetNextHop} " +
                         $"原IPv6={st.InOrigIpV6} 原NetBIOS={st.OrigNetbios}");
        }
        catch (Exception ex) { AppPaths.Log("[路由] 记录原状态失败: " + ex.Message); }
    }

    /// <summary>
    /// 确保内网网段有「直连（On-link）」路由。
    /// 为什么需要：早期版本恢复自动时用 `route delete x.x.x.0 mask 255.255.255.0`
    /// 删整段，把 Windows 自己生成的 On-link 路由也删了 → 内网彻底失联（连软路由都不通）。
    /// 这里用「下一跳 = 本机 IP」把直连路由补回来。
    /// </summary>
    private static bool EnsureOnLinkRoute(string net, string localIp, int ifIdx)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(net) || string.IsNullOrWhiteSpace(localIp)) return false;
            var txt = RunTool("route", "print -4");
            // 粗判：网段地址在前 30 万字符里出现过就认为已有路由
            if (txt.IndexOf(net, StringComparison.Ordinal) >= 0) return true;
            var ifArg = ifIdx > 0 ? $" if {ifIdx}" : "";
            return RunToolOk("route", $"add {net} mask 255.255.255.0 {localIp}{ifArg} metric 281");
        }
        catch (Exception ex) { AppPaths.Log("[路由] 补 On-link 失败: " + ex.Message); return false; }
    }

    /// <summary>
    /// 按网卡 GUID 找「当前」的接口索引。
    /// 为什么要这样：接口索引在重启/换网卡后会漂移，状态文件里存的是当时的索引，
    /// 直接拿旧索引去删路由可能命中别的网卡（glm 审查指出的坑）。
    /// </summary>
    private static int ResolveIfIndex(string guid, int fallback)
    {
        try
        {
            if (!string.IsNullOrWhiteSpace(guid))
            {
                var hit = _routeNicsCache.FirstOrDefault(
                    x => string.Equals(x.Guid, guid, StringComparison.OrdinalIgnoreCase));
                if (hit != null && hit.IfIndex > 0) return hit.IfIndex;
            }
        }
        catch { }
        return fallback;
    }

    /// <summary>
    /// 验证门：默认路由是否只剩「指定网卡」这一条。
    /// 分流第①步之后必须为 true，否则说明删错了或没删掉。
    /// </summary>
    private static bool DefaultRouteOnlyOn(string nicName)
    {
        try
        {
            var cntTxt = RunTool("powershell.exe",
                "-NoProfile -Command \"@(Get-NetRoute -DestinationPrefix '0.0.0.0/0').Count\"");
            if (!int.TryParse(cntTxt.Trim(), out var cnt)) return false;
            if (cnt != 1) return false;
            var alias = RunTool("powershell.exe",
                "-NoProfile -Command \"(Get-NetRoute -DestinationPrefix '0.0.0.0/0').InterfaceAlias\"");
            return alias.IndexOf(nicName, StringComparison.Ordinal) >= 0;
        }
        catch { return false; }
    }

    /// <summary>
    /// 验证门：指定网段路由是否真的挂在指定网卡上（精确匹配）。
    /// 不用 route print + indexOf：那会匹配到「持久路由」段（加了没生效也列出）、
    /// 且裸子串无边界（192.168.1.0 会误中 192.168.10.0）。
    /// </summary>
    private static bool NetRouteOn(string netPrefix, int ifIdx)
    {
        try
        {
            if (ifIdx <= 0) return false;
            var txt = RunTool("powershell.exe",
                "-NoProfile -Command \"@(Get-NetRoute -DestinationPrefix '" + netPrefix +
                "' -InterfaceIndex " + ifIdx + " -ErrorAction SilentlyContinue).Count\"");
            return int.TryParse(txt.Trim(), out var c) && c > 0;
        }
        catch { return false; }
    }

    /// <summary>验证门：某网卡的 DNS 首项是否等于期望值。</summary>
    private static bool DnsIs(string nicName, string expected)
    {
        try
        {
            var dns = ReadNicDns(nicName);
            return dns.Count > 0 && string.Equals(dns[0], expected, StringComparison.OrdinalIgnoreCase);
        }
        catch { return false; }
    }

    /// <summary>验证门：IPv6 绑定是否已禁用。</summary>
    private static bool Ipv6OffOn(int ifIdx)
    {
        try
        {
            var txt = RunTool("powershell.exe",
                "-NoProfile -Command \"(Get-NetAdapter -InterfaceIndex " + ifIdx +
                " | Get-NetAdapterBinding -ComponentID ms_tcpip6).Enabled\"");
            return txt.Trim().Equals("False", StringComparison.OrdinalIgnoreCase);
        }
        catch { return false; }
    }

    /// <summary>验证门：NetBIOS 是否已禁用（2）。</summary>
    private static bool NetbiosOffOn(int ifIdx)
    {
        try
        {
            var txt = RunTool("powershell.exe",
                "-NoProfile -Command \"(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'InterfaceIndex=" +
                ifIdx + "').TcpipNetbiosOptions\"");
            return int.TryParse(txt.Trim(), out var v) && v == 2;
        }
        catch { return false; }
    }

    /// <summary>
    /// 测「这块网卡能不能真的出公网」。
    ///
    /// 为什么不能只用 Socket.Bind：Bind 只约束**源地址**，不约束**出接口**。
    /// 双默认路由环境下，路由表仍按 metric 选路，包可能从另一块网卡发出去
    /// （源地址和出接口对不上），结果要么被丢（假阴性）要么凑巧通了（假阳性）。
    ///
    /// 可靠做法（glm 终审给的）：先加一条到目标的临时主机路由，强制走这块网卡，
    /// 测完立刻删掉。这样才真正约束了出接口。
    /// </summary>
    private static bool CanReachInternetVia(RouteNicRow nic)
    {
        if (nic == null || string.IsNullOrWhiteSpace(nic.Ip)) return false;
        var added = false;
        var nh = "";   // 提到 try 外：finally 里删路由要用
        try
        {
            // 网卡 IP 必须还能解析（DHCP 变更后可能已失效）
            if (!System.Net.IPAddress.TryParse(nic.Ip, out _)) return false;

            // 下一跳：有网关用网关，没网关用网卡自身（On-link）
            nh = string.IsNullOrWhiteSpace(nic.Gw) ? nic.Ip : nic.Gw;
            var ifa = nic.IfIndex > 0 ? $" if {nic.IfIndex}" : "";
            added = RunToolOk("route", $"add 223.5.5.5 mask 255.255.255.255 {nh}{ifa} metric 1");
            if (!added) return false;   // 加不上路由就别测了，免得测出假结果

            return TcpReachable("223.5.5.5", 53);
        }
        catch { return false; }
        finally
        {
            // 无论成败都要删掉临时路由，绝不能在系统里留痕。
            // 删不掉会污染网络（所有到 223.5.5.5 的流量被钉死在这块网卡），所以要做验证 + 兜底。
            if (added)
            {
                RunTool("route", $"delete 223.5.5.5 mask 255.255.255.255 {nh}");
                var left = RunTool("route", "print -4");
                if (left.IndexOf("223.5.5.5", StringComparison.Ordinal) >= 0)
                {
                    // 兜底：用 netsh 再删一次（不同接口走不同实现）
                    RunTool("netsh", "interface ipv4 delete route 223.5.5.5/32");
                    left = RunTool("route", "print -4");
                    if (left.IndexOf("223.5.5.5", StringComparison.Ordinal) >= 0)
                        AppPaths.Log("[路由] 严重：临时测试路由 223.5.5.5 未能删除，请手动 route delete 223.5.5.5");
                }
            }
        }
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

    /// <summary>
    /// 按状态文件精确还原（回滚和「恢复自动」共用同一套逻辑）。
    /// glm 终审要求：不能再有第二份平行实现，否则两边迟早分叉。
    /// @return 失败项清单（空 = 全部成功）
    /// </summary>
    private static List<string> RestoreFromState(RouteDivState st)
    {
        var fails = new List<string>();
        if (st == null || string.IsNullOrWhiteSpace(st.OutNic))
        {
            SoftResetNetwork();
            return fails;
        }

        // ① 外网跃点数：原来是「自动」就恢复自动，原来手动才写数值
        //    （官方文档：设了 InterfaceMetric 会把 AutomaticMetric 自动禁用，
        //      所以恢复"自动"必须用 Set-NetIPInterface -AutomaticMetric Enabled）
        if (st.OutAutomaticMetric)
        {
            if (!RunToolOk("powershell.exe",
                "-NoProfile -Command \"Set-NetIPInterface -InterfaceAlias '" + st.OutNic +
                "' -AddressFamily IPv4 -AutomaticMetric Enabled -ErrorAction Stop\""))
                fails.Add($"恢复 {st.OutNic} 自动跃点");
        }
        else
        {
            if (!RunToolOk("netsh", $"interface ipv4 set interface \"{st.OutNic}\" metric={st.OrigMetric}"))
                fails.Add($"还原 {st.OutNic} 跃点数");
            // 手动值也要回读验证：命令返回 0 不代表真写进去了
            var curTxt = RunTool("powershell.exe",
                "-NoProfile -Command \"(Get-NetIPInterface -InterfaceAlias '" + st.OutNic +
                "' -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric\"");
            if (!int.TryParse(curTxt.Trim(), out var curMetric))
                fails.Add($"跃点读取失败：{st.OutNic}");
            else if (curMetric != st.OrigMetric)
                fails.Add($"跃点数值不对：{st.OutNic} 应为 {st.OrigMetric}，实际 {curMetric}");
        }
        // 回读验证：不能只看命令返回 0
        var chkTxt = RunTool("powershell.exe",
            "-NoProfile -Command \"(Get-NetIPInterface -InterfaceAlias '" + st.OutNic +
            "' -AddressFamily IPv4 -ErrorAction SilentlyContinue).AutomaticMetric\"");
        var chk = chkTxt.Trim();
        if (chk.Length == 0)
        {
            // 查不到就不能算成功——之前会把空串当成「自动」，掩盖真实失败
            fails.Add($"跃点验证失败：读不到 {st.OutNic} 的 AutomaticMetric");
        }
        else
        {
            var actualAuto = chk.IndexOf("Disabled", StringComparison.OrdinalIgnoreCase) < 0;
            if (actualAuto != st.OutAutomaticMetric)
                fails.Add($"跃点验证失败：{st.OutNic} 应为自动={st.OutAutomaticMetric}，实际={actualAuto}");
        }

        var inIfNow = ResolveIfIndex(st.InGuid, st.InIf);

        // ② 内网网段路由 + 默认路由（按原样重建）
        if (!string.IsNullOrWhiteSpace(st.InNet))
        {
            RunToolOk("route", $"delete {st.InNet} mask 255.255.255.0 {st.InGw}");

            if (st.InHadNetRoute)
            {
                var nh = string.IsNullOrWhiteSpace(st.InOrigNetNextHop) ? st.InIp : st.InOrigNetNextHop;
                var ifa = inIfNow > 0 ? $" if {inIfNow}" : "";
                if (!RunToolOk("route", $"add {st.InNet} mask 255.255.255.0 {nh}{ifa} metric 1 -p"))
                    fails.Add($"重建网段路由 {st.InNet}");
            }
            else if (!EnsureOnLinkRoute(st.InNet, st.InIp, inIfNow))
            {
                fails.Add($"补内网直连路由 {st.InNet}（请重启一次以太网卡）");
            }

            if (st.InHadDefaultGw && !string.IsNullOrWhiteSpace(st.InOrigDefaultGw))
            {
                var ifa2 = inIfNow > 0 ? $" if {inIfNow}" : "";
                if (!RunToolOk("route", $"add 0.0.0.0 mask 0.0.0.0 {st.InOrigDefaultGw}{ifa2} metric 1 -p"))
                    fails.Add($"重建内网默认路由 {st.InOrigDefaultGw}");
            }
        }
        else
        {
            // 老状态文件没有网段信息：保守清理 192.168.50/60 段「带网关」的分流路由，
            // 再兜底把加固还原（不然 IPv6/NetBIOS 永远关着）
            foreach (var p in new[] { "192.168.50.0", "192.168.60.0" })
                RunToolOk("route", $"delete {p} mask 255.255.255.0 {inNicGwFallback(p)}");
            // 同上：无原值时不做宽清理，避免误改无关网卡的 IPv6/NetBIOS
            // 但 DNS 要还原：否则会卡在分流时指的外网 DNS（glm 终审指出）
            if (!string.IsNullOrWhiteSpace(st.InNic))
            {
                RunTool("netsh", $"interface ipv4 set dnsservers name=\"{st.InNic}\" source=dhcp");
                AppPaths.Log("[路由] 老状态文件无网段信息：内网 DNS 已交回 DHCP");
            }
            AppPaths.Log("[路由] 老状态文件无网段信息：跳过 IPv6/NetBIOS 还原（避免误改无关网卡）");
        }

        // ③ 内网 DNS
        if (!string.IsNullOrWhiteSpace(st.InNic))
        {
            if (st.InDnsIsDhcp || string.IsNullOrWhiteSpace(st.OrigInDns))
            {
                if (!RunToolOk("netsh", $"interface ipv4 set dnsservers name=\"{st.InNic}\" source=dhcp"))
                    fails.Add($"还原 {st.InNic} DNS 为 DHCP");
            }
            else
            {
                var firstDns = st.OrigInDns.Split(',')[0];
                if (!RunToolOk("netsh", $"interface ipv4 set dnsservers name=\"{st.InNic}\" static {firstDns} primary"))
                    fails.Add($"还原 {st.InNic} DNS 为 {firstDns}");
            }
            // ④ IPv6 / NetBIOS 按原值
            RestoreInnerNicByState(st.InNic, inIfNow, st.InOrigIpV6, st.OrigNetbios);
        }

        return fails;
    }

    /// <summary>
    /// 自动回滚：验证门失败时调用，直接复用 RestoreFromState（不再自己实现一套）。
    /// </summary>
    private static void RollbackSplit(string reason)
    {
        try
        {
            AppPaths.Log("[路由] 验证门失败，自动回滚：" + reason);
            var st = LoadRouteDivState();
            var fails = RestoreFromState(st);
            if (fails.Count > 0)
                AppPaths.Log("[路由] 回滚中有失败项：" + string.Join("；", fails));
            schtasksDeleteDnsGuard();
            // 回滚成功也清状态文件：残留会让下次「恢复自动」对旧状态再还原一次（幂等但脏）
            if (fails.Count == 0) DeleteRouteDivState();
            AppPaths.Log("[路由] 已自动回滚");
        }
        catch (Exception ex) { AppPaths.Log("[路由] 自动回滚失败: " + ex.Message); }
    }

    /// <summary>
    /// L2.5 注册表级快照：导出 Tcpip\Parameters\Interfaces 键（DNS/NetBIOS 等都在里面）。
    /// 比 netsh dump 更贴近「网卡属性」那一层。
    /// </summary>
    private static void SnapshotRegistryInterfaces()
    {
        try
        {
            var reg = System.IO.Path.Combine(AppPaths.DataDir, "reg-before-split.reg");
            RunTool("reg", $"export \"HKLM\\SYSTEM\\CurrentControlSet\\Services\\Tcpip\\Parameters\\Interfaces\" \"{reg}\" /y");
            if (System.IO.File.Exists(reg))
                AppPaths.Log("[路由] 已存注册表快照：" + reg);
        }
        catch (Exception ex) { AppPaths.Log("[路由] 注册表快照失败: " + ex.Message); }
    }

    /// <summary>删掉 DNS 守卫计划任务（恢复时用）。</summary>
    private static void schtasksDeleteDnsGuard()
    {
        try { RunTool("schtasks", "/Delete /TN \"NetPanel-DnsLeakGuard\" /F"); }
        catch (Exception ex) { AppPaths.Log("[路由] 删计划任务失败: " + ex.Message); }
    }

    /// <summary>
    /// 三级兜底：没有任何恢复依据时的「基础重置」（不重启网卡，不断网）。
    /// 只把会被分流改动的东西推回默认，不动 IP 配置本身。
    /// </summary>
    private static void SoftResetNetwork()
    {
        // ① 所有网卡跃点数 → 自动
        //    注意：netsh 的 metric=automatic 不保证把 AutomaticMetric 标志位真正置回 Enabled
        //    （Get-NetIPInterface 读到的那个），所以统一用 PowerShell 接口，和恢复路径保持一致
        var nics = NicsForFallback();
        foreach (var n in nics)
        {
            if (string.IsNullOrWhiteSpace(n.Name)) continue;
            RunTool("powershell.exe",
                "-NoProfile -Command \"Set-NetIPInterface -InterfaceAlias '" + n.Name +
                "' -AddressFamily IPv4 -AutomaticMetric Enabled -ErrorAction SilentlyContinue\"");
        }
        // ② 删分流用的持久路由
        //    ⚠️ 必须只删「带网关那条」再补 On-link：
        //    不带网关的 `route delete x.x.x.0 mask 255.255.255.0` 会连 Windows 的
        //    On-link 直连路由一起删掉 → 内网失联（这个坑实测踩过一次）
        foreach (var n in nics)
        {
            if (string.IsNullOrWhiteSpace(n.Prefix)) continue;
            var net = n.Prefix.Split('/')[0];
            if (!string.IsNullOrWhiteSpace(n.Gw))
                RunToolOk("route", $"delete {net} mask 255.255.255.0 {n.Gw}");
            // 删完确保直连路由还在，否则内网会断
            EnsureOnLinkRoute(net, n.Ip, n.IfIndex);
        }
        // ③ DNS → DHCP
        foreach (var n in nics)
        {
            if (!string.IsNullOrWhiteSpace(n.Name))
                RunTool("netsh", $"interface ipv4 set dnsservers name=\"{n.Name}\" source=dhcp");
        }
        // ④ IPv6/NetBIOS 不在这里盲改
        //    原因（qwen 审查指出）：状态文件已经丢了，不知道原来是什么值，
        //    遍历所有网卡去「启用 IPv6 / NetBIOS=0」会连无关网卡一起改，
        //    属于宽清理。要还原它请用独立的「一键恢复网络.bat」，那是用户明确意图。
        AppPaths.Log("[路由] 软重置：跳过 IPv6/NetBIOS（无原值，避免误改无关网卡；需要时用 一键恢复网络.bat）");
        schtasksDeleteDnsGuard();
        AppPaths.Log("[路由] 已做基础重置（SoftResetNetwork）");
    }

    /// <summary>最近一次刷新到的网卡列表（供静态兜底方法使用）。</summary>
    private static List<RouteNicRow> _routeNicsCache = new();

    // 防重入标志：0 = 空闲，1 = 正在跑（Interlocked 操作，别直接读写）
    // ⚠️ 分流和恢复必须共用同一把锁：两个 Task.Run 并发改 netsh/route 会互相踩。
    // 分开两把锁的话「先点分流再点恢复」会两路并行（qwen 审查指出）
    private static int _netBusy = 0;

    /// <summary>
    /// 实时枚举所有网卡（不依赖 GUI 刷新）。
    /// 为什么需要：`_routeNicsCache` 只在点「刷新」后才有值；
    /// 如果用户启动面板直接点恢复，cache 是空的，所有兜底循环会空转。
    /// </summary>
    private static List<RouteNicRow> GetAllNics()
    {
        var list = new List<RouteNicRow>();
        try
        {
            var adapterKinds = StatusGather.GetAdapterInventoryAsync().GetAwaiter().GetResult().Adapters
                .ToDictionary(adapter => adapter.Name, adapter => adapter.Kind, StringComparer.OrdinalIgnoreCase);
            foreach (var ni in System.Net.NetworkInformation.NetworkInterface.GetAllNetworkInterfaces())
            {
                var props = ni.GetIPProperties();
                var v4 = props.UnicastAddresses.FirstOrDefault(
                    a => a.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork);
                var gw = props.GatewayAddresses.FirstOrDefault(
                    a => a.Address.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork);
                var ifIdx = -1;
                try { ifIdx = props.GetIPv4Properties()?.Index ?? -1; } catch { }
                list.Add(new RouteNicRow
                {
                    Name = ni.Name,
                    Ip = v4?.Address.ToString() ?? "",
                    Gw = gw?.Address.ToString() ?? "",
                    IfIndex = ifIdx,
                    Guid = ni.Id ?? "",
                    Prefix = v4 is null ? "" : CalcPrefix(v4.Address, v4.IPv4Mask),
                    Kind = adapterKinds.TryGetValue(ni.Name, out var kind) ? kind :
                        AdapterKindRules.Classify(null, (int)ni.NetworkInterfaceType, ni.Name, ni.Description),
                });
            }
        }
        catch (Exception ex) { AppPaths.Log("[路由] 枚举网卡失败: " + ex.Message); }
        return list;
    }

    /// <summary>取网卡列表：优先用缓存（含 Metric 等信息），缓存空则实时枚举。</summary>
    private static List<RouteNicRow> NicsForFallback()
    {
        return _routeNicsCache != null && _routeNicsCache.Count > 0 ? _routeNicsCache : GetAllNics();
    }

    /// <summary>老状态文件没有网关时的兜底：按末位 .1 猜（只用于删除我们自己加的那种路由）。</summary>
    private static string inNicGwFallback(string net)
    {
        var parts = net.Split('.');
        if (parts.Length != 4) return net;
        return parts[0] + "." + parts[1] + "." + parts[2] + ".1";
    }

    /// <summary>
    /// 防泄漏加固：关掉内网网卡的 IPv6 绑定（防软路由发 RA 把 IPv6 流量引过去）
    /// 和 NetBIOS（防主机名广播被软路由看到）。
    /// </summary>
    private static void HardenInnerNic(string nicName, int ifIdx)
    {
        try
        {
            // 用接口索引而不是中文网卡名：PowerShell 命令行传中文可能按 GBK/UTF-8 打架
            var nicSel = ifIdx > 0 ? $"Get-NetAdapter -InterfaceIndex {ifIdx}" : $"Get-NetAdapter -Name '{nicName}'";
            RunTool("powershell.exe",
                "-NoProfile -Command \"" + nicSel +
                " | Disable-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue\"");
            if (ifIdx > 0)
            {
                RunTool("powershell.exe",
                    "-NoProfile -Command \"Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'InterfaceIndex=" +
                    ifIdx + "' | Invoke-CimMethod -MethodName SetTcpipNetbios -Arguments @{TcpipNetbiosOptions=2} | Out-Null\"");
            }
            AppPaths.Log($"[路由] 已加固内网网卡：{nicName} IPv6 关 / NetBIOS 关（NetBIOS 需重启网卡才完全生效）");
        }
        catch (Exception ex) { AppPaths.Log("[路由] 加固失败: " + ex.Message); }
    }

    /// <summary>
    /// 按「原值」还原内网网卡的 IPv6 绑定与 NetBIOS。
    /// 和 RestoreInnerNic 的区别：那个是硬编码「启用/0」，这个回到分流前的真实状态。
    /// </summary>
    private static void RestoreInnerNicByState(string nicName, int ifIdx, bool ipv6WasOn, int netbiosWas)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(nicName)) return;
            var sel = ifIdx > 0 ? $"Get-NetAdapter -InterfaceIndex {ifIdx}" : $"Get-NetAdapter -Name '{nicName}'";
            var verb = ipv6WasOn ? "Enable" : "Disable";
            RunTool("powershell.exe",
                "-NoProfile -Command \"" + sel + " | " + verb +
                "-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue\"");
            if (ifIdx > 0)
            {
                var nb = netbiosWas < 0 ? 0 : netbiosWas;
                RunTool("powershell.exe",
                    "-NoProfile -Command \"Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'InterfaceIndex=" +
                    ifIdx + "' | Invoke-CimMethod -MethodName SetTcpipNetbios -Arguments @{TcpipNetbiosOptions=" + nb +
                    "} | Out-Null\"");
            }
            AppPaths.Log($"[路由] 按原值还原 {nicName}：IPv6={ipv6WasOn} NetBIOS={netbiosWas}");
        }
        catch (Exception ex) { AppPaths.Log("[路由] 按原值还原失败: " + ex.Message); }
    }

    /// <summary>还原内网网卡的 IPv6 绑定和 NetBIOS。</summary>
    private static void RestoreInnerNic(string nicName, int ifIdx)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(nicName)) return;
            var nicSel2 = ifIdx > 0 ? $"Get-NetAdapter -InterfaceIndex {ifIdx}" : $"Get-NetAdapter -Name '{nicName}'";
            RunTool("powershell.exe",
                "-NoProfile -Command \"" + nicSel2 +
                " | Enable-NetAdapterBinding -ComponentID ms_tcpip6 -ErrorAction SilentlyContinue\"");
            if (ifIdx > 0)
            {
                RunTool("powershell.exe",
                    "-NoProfile -Command \"Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'InterfaceIndex=" +
                    ifIdx + "' | Invoke-CimMethod -MethodName SetTcpipNetbios -Arguments @{TcpipNetbiosOptions=0} | Out-Null\"");
            }
            AppPaths.Log($"[路由] 已还原内网网卡：{nicName}");
        }
        catch (Exception ex) { AppPaths.Log("[路由] 还原失败: " + ex.Message); }
    }

    /// <summary>读某块网卡当前的 IPv4 DNS 列表（静态和 DHCP 都能读）。读不到返回空表。</summary>
    private static List<string> ReadNicDns(string nicName)
    {
        var list = new List<string>();
        try
        {
            var netsh = System.IO.Path.Combine(Environment.SystemDirectory, "netsh.exe");
            var txt = RunTool(netsh, "interface ipv4 show dnsservers name=\"" + nicName + "\"");
            foreach (var raw in txt.Split('\n'))
            {
                // netsh 输出是「通过 DHCP 配置的 DNS 服务器:        192.168.60.1」这种带中文前缀的行，
                // 不能要求整行只有 IP，否则一行都匹配不到（这是初版写错的地方）
                var m = System.Text.RegularExpressions.Regex.Match(
                    raw, @"(\d{1,3}(?:\.\d{1,3}){3})");
                if (m.Success && !list.Contains(m.Groups[1].Value)) list.Add(m.Groups[1].Value);
            }
        }
        catch (Exception ex) { AppPaths.Log("[路由] 读 DNS 失败: " + ex.Message); }
        return list;
    }

    /// <summary>
    /// 「DNS 防泄漏」永久守卫：生成修复脚本，并注册登录时自动跑的计划任务。
    /// 为什么需要：DHCP 续约会把内网网卡的 DNS 改回软路由（=走校园网），
    /// 每次登录再修正一次，才能长期保持「解析也走外网」。
    /// 编码坑：routediv.json 是 .NET 写的 UTF-8 无 BOM，PowerShell 5.1 的 Get-Content
    /// 默认按 ANSI(GBK) 解析 → 中文网卡名（「以太网」）变乱码 → 找不到网卡而静默失败。
    /// 所以读 json 必须显式 -Encoding UTF8，写出来的 ps1 也带 BOM。
    /// </summary>
    private static void EnsureDnsLeakGuardTask()
    {
        try
        {
            System.IO.Directory.CreateDirectory(AppPaths.DataDir);
            var ps1 = System.IO.Path.Combine(AppPaths.DataDir, "fix-dns-leak.ps1");
            var body =
                "$p = '" + RouteDivFile + "'\n" +
                // 自愈：状态文件没了 = 分流已被恢复，这个任务也就没用了 → 自删，不留孤儿
                "if (-not (Test-Path $p)) { schtasks /Delete /TN 'NetPanel-DnsLeakGuard' /F 2>$null | Out-Null; exit 0 }\n" +
                "try { $s = Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json } catch { exit 0 }\n" +
                "if (-not $s.OutNic -or -not $s.InNic) { exit 0 }\n" +
                "$dns = @(Get-DnsClientServerAddress -InterfaceAlias $s.OutNic -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ServerAddresses)\n" +
                "if ($dns.Count -eq 0) { exit 0 }\n" +
                "Set-DnsClientServerAddress -InterfaceAlias $s.InNic -ServerAddresses $dns[0] -ErrorAction SilentlyContinue\n" +
                // 最大盲区补丁（glm 终审）：DHCP 续租/重连会把内网默认路由悄悄带回来，
                // 只守 DNS 不够，这里顺手把内网卡上的默认路由清掉。
                "$inIf = (Get-NetAdapter -Name $s.InNic -ErrorAction SilentlyContinue).ifIndex\n" +
                "if ($inIf) { Get-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex $inIf -ErrorAction SilentlyContinue | Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue }\n";
            System.IO.File.WriteAllText(ps1, body, new UTF8Encoding(true));   // 带 BOM：PS 5.1 才按 UTF-8 解析

            var tr = "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File \"" + ps1 + "\"";
            RunTool("schtasks", "/Create /TN \"NetPanel-DnsLeakGuard\" /TR \"" + tr + "\" /SC ONLOGON /RL HIGHEST /F");
            AppPaths.Log("[路由] DNS 守卫任务已注册（登录时自动修正）：" + ps1);
        }
        catch (Exception ex) { AppPaths.Log("[路由] DNS 守卫任务注册失败: " + ex.Message); }
    }

    private static RouteDivState? LoadRouteDivState()
    {
        try
        {
            if (!System.IO.File.Exists(RouteDivFile)) return null;
            return JsonSerializer.Deserialize<RouteDivState>(System.IO.File.ReadAllText(RouteDivFile));
        }
        catch { return null; }
    }

    private static void DeleteRouteDivState()
    {
        try { if (System.IO.File.Exists(RouteDivFile)) System.IO.File.Delete(RouteDivFile); } catch { }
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
            _routeNicsCache = _routeNics;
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

            // ⚠️ 分流前检查：上一轮如果没恢复干净（状态文件还在），
            // 这次采集到的「原始状态」会是「半分流态」，一旦覆盖掉 json，
            // 以后点恢复也只能恢复到半分流态，原始基线永久丢失。
            if (await Task.Run(() => System.IO.File.Exists(RouteDivFile)))
            {
                var r = MessageBox.Show(
                    "检测到上次分流的记录还没清除 —— 说明上一轮可能没恢复干净。\n\n"
                    + "如果现在直接分流，这次的「原始状态」会记成半分流态，\n"
                    + "以后点恢复也回不到干净状态。\n\n"
                    + "建议：先点「恢复自动」，确认网络正常后再分流。\n\n"
                    + "确定要忽略提醒、直接分流吗？",
                    "多网卡路由 · 上一轮未恢复干净", MessageBoxButton.OKCancel, MessageBoxImage.Warning);
                if (r != MessageBoxResult.OK) { Toast("已取消：请先点「恢复自动」", false); return; }
                AppPaths.Log("[路由] 用户选择忽略「上一轮未恢复」提醒，直接分流（基线将被覆盖）");
            }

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

            // 内网网卡可能没有网关（分流后的正常状态）：这时用 On-link（下一跳=本机 IP）
            var inHasGw = !string.IsNullOrWhiteSpace(inNic.Gw);
            var gwIp = inHasGw ? inNic.Gw : inNic.Ip;
            var gwLabel = inHasGw ? gwIp : $"{inNic.Ip}（On-link）";
            var netPrefix = inNic.Prefix;         // 真实网段，如 192.168.60.0/24
            var netAddr = netPrefix.Split('/')[0];

            if (!NetPanel.Views.DangerConfirm.AskA(this, "多网卡路由 · 一键分流",
                $"将执行四步：\n\n① {outNic.Name} 跃点数 {outNic.Metric} → 10（外网优先）\n" +
                $"② 删除 {inNic.Name} 上的默认路由（按接口删，不碰外网）\n" +
                $"③ 加持久路由 {netPrefix} → {gwIp}\n" +
                $"④ DNS 防泄漏：{inNic.Name} 的 DNS 改指向 {outNic.Name}\n" +
                "   （域名解析也走外网，校园网看不到你访问了哪些域名）\n\n" +
                "原跃点数和 DNS 会被记录，出问题点「恢复自动」可精确还原。",
                "切换瞬间可能短暂断网，验证失败会自动回滚", "我知道这会改动网络路由")) return;

            // ⚠️ 执行体放后台线程：里面有 20+ 次外部命令（netsh/PowerShell/route），
            // 同步跑在 UI 线程会让界面冻结 8-15 秒（用户实测反馈）。
            Toast("正在分流，请稍候…", true);
            var fails = new List<string>();
            try
            {
                fails = await Task.Run(() => ExecuteSplitSteps(outNic, inNic, gwIp, netPrefix, netAddr));
            }
            catch (Exception ex)
            {
                // async void 里的未处理异常会直接崩进程，必须兜住。
                // 走到这里说明执行体本身抛了（不是验证门失败），网络可能处于半改状态。
                AppPaths.Log("[路由] 分流执行异常: " + ex);
                Toast("分流出错：" + ex.Message + "；请点「恢复自动」检查网络状态", false);
                try { await RefreshRoutesAsync(); } catch { }
                return;
            }

            // ===== 任一验证门失败 → 自动回滚（成熟实践：没有测过的回滚就不许变更）=====
            if (fails.Count > 0)
            {
                // ⚠️ 回滚同样要放后台：RollbackSplit 内部跑 RestoreFromState（十几次外部命令，
                // 单次最长 8 秒），同步调在 UI 线程会让「验证门失败」这条路径界面冻结更久
                // （qwen 审查指出：只异步了成功路径，失败路径漏了）
                Toast("验证门失败，正在自动回滚…", false);
                await Task.Run(() => RollbackSplit(string.Join("；", fails)));
                AppPaths.Log($"[路由] 分流失败并已自动回滚：{string.Join("；", fails)}");
                Toast("分流失败，已自动回滚：" + fails[0], false);
                await RefreshRoutesAsync();
                return;
            }

            AppPaths.Log($"[路由] 分流：{outNic.Name}({outNic.Metric}→10) / 内网 {inNic.Name} / {netPrefix} via {gwIp} / 失败 {fails.Count} 项");
            Toast(fails.Count == 0 ? "分流已应用（NetBIOS 加固重启网卡后完全生效）" : "失败：" + string.Join("、", fails), fails.Count == 0);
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


    /// <summary>
    /// 分流执行体：存快照 → 采集基线 → 五步改动 → 六道验证门。
    /// 跑在后台线程（由 OnApplySplitRoute 用 Task.Run 调用），
    /// 所以里面不能直接碰 UI —— Toast 已改成线程安全（内部 Dispatcher.BeginInvoke 切回 UI 线程）。
    /// @return 失败项清单（空 = 全部通过）
    /// </summary>
    private List<string> ExecuteSplitSteps(RouteNicRow outNic, RouteNicRow inNic,
                                           string gwIp, string netPrefix, string netAddr)
    {
        // 分流前先存一份微软原生全量快照：万一 routediv.json 丢了，还能靠它回放（netsh -f）
        try
        {
            var dump = RunTool("netsh", "dump");
            if (!string.IsNullOrWhiteSpace(dump))
            {
                var dumpFile = System.IO.Path.Combine(AppPaths.DataDir, "net-before-split.txt");
                System.IO.File.WriteAllText(dumpFile, dump, Encoding.GetEncoding(936));
                AppPaths.Log("[路由] 已存分流前快照：" + dumpFile);
            }
        }
        catch (Exception ex) { AppPaths.Log("[路由] 快照失败: " + ex.Message); }

        SnapshotRegistryInterfaces();   // L2.5：注册表级快照（DNS/NetBIOS 都在里面）

        // ===== 采集内网「原有路由/加固状态」——回滚要按原样重建，不能全靠猜 =====
        var inDnsOrig = string.Join(",", ReadNicDns(inNic.Name));
        var stNew = new RouteDivState
        {
            OutNic = outNic.Name,
            OutGuid = outNic.Guid,
            OrigMetric = outNic.Metric,
            InNic = inNic.Name,
            InGuid = inNic.Guid,
            InIf = inNic.IfIndex,
            InIp = inNic.Ip,
            InNet = netAddr,
            InGw = gwIp,
            OrigInDns = inDnsOrig,
        };
        if (inNic.IfIndex > 0)
        {
            // 原有默认路由？
            var gwTxt = RunTool("powershell.exe",
                "-NoProfile -Command \"Get-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex " +
                inNic.IfIndex + " -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty NextHop\"");
            stNew.InOrigDefaultGw = (gwTxt ?? "").Trim();
            stNew.InHadDefaultGw = !string.IsNullOrWhiteSpace(stNew.InOrigDefaultGw);

            // 原有网段路由？
            var nhTxt = RunTool("powershell.exe",
                "-NoProfile -Command \"Get-NetRoute -DestinationPrefix '" + netPrefix + "' -InterfaceIndex " +
                inNic.IfIndex + " -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty NextHop\"");
            stNew.InOrigNetNextHop = (nhTxt ?? "").Trim();
            stNew.InHadNetRoute = !string.IsNullOrWhiteSpace(stNew.InOrigNetNextHop);

            // IPv6 绑定原状态
            var v6Txt = RunTool("powershell.exe",
                "-NoProfile -Command \"(Get-NetAdapter -InterfaceIndex " + inNic.IfIndex +
                " | Get-NetAdapterBinding -ComponentID ms_tcpip6).Enabled\"");
            stNew.InOrigIpV6 = !v6Txt.Trim().Equals("False", StringComparison.OrdinalIgnoreCase);

            // DNS 来源：DHCP 还是静态（不判断的话，改过的值会被当成"原值"写回，永远回不到 DHCP）
            var dnsInfo = RunTool("netsh", $"interface ipv4 show dnsservers name=\"{inNic.Name}\"");
            stNew.InDnsIsDhcp =
                dnsInfo.IndexOf("DHCP", StringComparison.OrdinalIgnoreCase) >= 0 ||
                dnsInfo.IndexOf("通过 DHCP", StringComparison.Ordinal) >= 0;

            // 外网卡是不是「自动跃点」——netsh 看不到这个标志，必须用 PowerShell；
            // 不记它的话，恢复只能写死数值，AutomaticMetric 会永远停在 Disabled（用户报的"回不到默认"）
            var autoTxt = RunTool("powershell.exe",
                "-NoProfile -Command \"(Get-NetIPInterface -InterfaceAlias '" + outNic.Name +
                "' -AddressFamily IPv4 -ErrorAction SilentlyContinue).AutomaticMetric\"");
            // 判断方式改「黑名单」：只有明确含 Disabled 才算手动，其余（Enabled/空/乱码）一律当自动。
            // 原因：PowerShell 输出经 GBK 解码时可能带 BOM/乱码前缀，Equals("Enabled") 会恒失败
            // → 存成 false → 恢复走 netsh 分支 → AutomaticMetric 永远回不到 Enabled（实测踩过）。
            var autoRaw = autoTxt ?? "";
            var autoVal = autoRaw.Trim().Trim('\uFEFF', '\0', ' ', '\r', '\n');
            stNew.OutAutomaticMetric = autoVal.IndexOf("Disabled", StringComparison.OrdinalIgnoreCase) < 0;
            AppPaths.Log($"[路由] 采集 AutomaticMetric：原始=[{autoRaw.Replace("\r", "").Replace("\n", "")}] " +
                         $"清洗后=[{autoVal}] → 判为自动={stNew.OutAutomaticMetric}");

            // NetBIOS 原值
            var nbTxt = RunTool("powershell.exe",
                "-NoProfile -Command \"(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'InterfaceIndex=" +
                inNic.IfIndex + "').TcpipNetbiosOptions\"");
            stNew.InOrigiNetbios = (nbTxt ?? "").Trim();
            int.TryParse(stNew.InOrigiNetbios, out var nbVal);
            stNew.OrigNetbios = nbVal;
        }
        SaveRouteDivState(stNew);

        var fails = new List<string>();
        if (!RunToolOk("netsh", $"interface ipv4 set interface \"{outNic.Name}\" metric=10"))
            fails.Add($"设 {outNic.Name} 跃点数");
        // 按接口索引删内网卡的默认路由：绝不可能误删外网那条（旧写法按网关删，选反了就删错）
        if (inNic.IfIndex > 0)
        {
            RunTool("powershell.exe",
                "-NoProfile -Command \"Get-NetRoute -DestinationPrefix '0.0.0.0/0' -InterfaceIndex " +
                inNic.IfIndex + " -ErrorAction SilentlyContinue | Remove-NetRoute -Confirm:$false -ErrorAction SilentlyContinue\"");
        }
        else
        {
            fails.Add($"{inNic.Name} 读不到接口索引，跳过删默认路由");
        }
        // ===== 验证门①：默认路由必须只剩外网那条（否则说明删错/没删掉）=====
        if (!DefaultRouteOnlyOn(outNic.Name))
            fails.Add($"验证门①：默认路由没有收敛到 {outNic.Name}");

        // 只删「指向本网关」的那条（早期版本删整段会把 Windows 的 On-link 也删掉 → 内网失联）
        RunToolOk("route", $"delete {netAddr} mask 255.255.255.0 {gwIp}");
        var ifArg = inNic.IfIndex > 0 ? $" if {inNic.IfIndex}" : "";
        if (!RunToolOk("route", $"add {netAddr} mask 255.255.255.0 {gwIp}{ifArg} metric 1 -p"))
            fails.Add($"加持久路由 {netPrefix}（接口 {inNic.IfIndex}）");

        // ===== 验证门②：内网网段路由必须真的挂在内网卡上（精确匹配网段+接口）=====
        if (!NetRouteOn(netPrefix, inNic.IfIndex))
            fails.Add($"验证门②：内网网段路由 {netPrefix} 没挂到接口 {inNic.IfIndex}");

        // ④ DNS 防泄漏：把内网网卡的 DNS 指到外网网卡当前用的 DNS。
        //    解析目标不在内网段 → 走外网默认路由 → 校园网看不到解析记录。
        var outDns = ReadNicDns(outNic.Name);
        if (outDns.Count > 0)
        {
            if (!RunToolOk("netsh", $"interface ipv4 set dnsservers name=\"{inNic.Name}\" static {outDns[0]} primary"))
                fails.Add($"设 {inNic.Name} DNS → {outDns[0]}");
        }
        else
        {
            fails.Add($"读不到 {outNic.Name} 的 DNS（防泄漏未生效）");
        }
        EnsureDnsLeakGuardTask();   // 永久生效：登录时自动修正

        // ⑤ 防泄漏加固：内网网卡关 IPv6（防 RA 把 IPv6 流量引到软路由）+ 关 NetBIOS（防主机名广播）
        HardenInnerNic(inNic.Name, inNic.IfIndex);

        // ===== 验证门③：内网必须还通（TCP 22，1.5 秒）=====
        if (!InnerReachable(gwIp) && !InnerReachable(inNic.Ip))
            fails.Add($"验证门③：内网 {gwIp} 不可达（TCP 22/80 与 ARP 都不通）");

        // ===== 验证门④：DNS 必须真的指向外网（否则解析还走校园网）=====
        if (outDns.Count > 0 && !DnsIs(inNic.Name, outDns[0]))
            fails.Add($"验证门④：{inNic.Name} 的 DNS 没改成 {outDns[0]}");

        // ===== 验证门⑤：加固必须真的生效（否则等于没做）=====
        if (inNic.IfIndex > 0)
        {
            if (!Ipv6OffOn(inNic.IfIndex))
                fails.Add("验证门⑤：IPv6 绑定没关掉");
            if (!NetbiosOffOn(inNic.IfIndex))
                fails.Add("验证门⑤：NetBIOS 没关掉");
        }

        // ===== 验证门⑥：外网必须还能上（前五门都没查外网有没有被改坏）=====
        if (!ExternalOk())
            fails.Add("验证门⑥：外网不通或 DNS 解析失败");

        return fails;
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

            var st = await Task.Run(LoadRouteDivState);

            // 二级保险：routediv.json 丢了，但有分流前的 netsh 全量快照 → 直接回放
            if (st == null)
            {
                var dumpFile = System.IO.Path.Combine(AppPaths.DataDir, "net-before-split.txt");
                if (await Task.Run(() => System.IO.File.Exists(dumpFile)))
                {
                    if (!NetPanel.Views.DangerConfirm.AskA(this, "多网卡路由 · 快照恢复",
                            "找不到分流状态记录（routediv.json），但发现了分流前的全网快照。\n\n" +
                            "将用 netsh 回放整份网络配置（IP/DNS/跃点数/路由全部按快照来）。",
                            "回放期间可能短暂断网", "我知道这会改动网络配置")) return;

                    var okDump = await Task.Run(() => RunToolOk("netsh", "-f \"" + dumpFile + "\""));
                    if (!okDump)
                    {
                        // 快照回放失败不能就这么算了：降级做基础重置，别把错状态留在系统里
                        await Task.Run(SoftResetNetwork);
                        await Task.Run(schtasksDeleteDnsGuard);
                        // 重置是否真生效，这里无法可靠断言 —— 如实说「已执行」，让用户自己看内外网，
                        // 不要像以前那样无条件宣布成功（虚报比不报更糟）
                        AppPaths.Log("[路由] L2 快照回放失败，已执行 L3 基础重置（结果未验证）");
                        Toast("快照回放失败，已执行基础重置；请检查内网/外网是否正常，仍异常请用 一键恢复网络.bat", false);
                        await RefreshRoutesAsync();
                        return;
                    }
                    await Task.Run(schtasksDeleteDnsGuard);
                    AppPaths.Log($"[路由] 快照回放恢复：{(okDump ? "成功" : "失败")}");
                    Toast(okDump ? "已用分流前快照恢复" : "快照回放失败，请用 一键恢复网络.bat", okDump);
                    await RefreshRoutesAsync();
                    return;
                }

                // 三级保险：什么都没有 → 提示用独立工具（它不依赖任何记录）
                if (!NetPanel.Views.DangerConfirm.AskA(this, "多网卡路由 · 兜底恢复",
                        "找不到任何恢复依据（状态文件和快照都没了）。\n\n" +
                        "建议运行「一键恢复网络.bat」（在 app 目录，会把网络全量推回默认）。\n" +
                        "现在先尝试一次基础重置（不重启网卡）？",
                        "重置期间可能短暂断网", "我知道这会重置网络")) return;

                await Task.Run(SoftResetNetwork);
                Toast("已做基础重置；如仍异常请运行 一键恢复网络.bat", true);
                await RefreshRoutesAsync();
                return;
            }
            // st 不为 null 是上面 if (st == null) 分支的必然结果 —— 那个分支所有路径都 return 了，
            // 这里的 null 三元永远走不到（qwen 审查指出的死代码）
            var tip = $"（{st!.OutNic} 跃点数还原为 {st.OrigMetric}）";
            if (!NetPanel.Views.DangerConfirm.AskA(this, "多网卡路由 · 恢复自动",
                "恢复网卡跃点数，并删除分流用的持久路由？\n\n" + tip,
                "恢复期间可能短暂断网", "我知道这会改动网络配置")) return;

            // ⚠️ 这里必须复用 RestoreFromState，不能自己再写一份。
            // 之前这里是一份独立实现，只执行 `netsh ... metric=原值`，不管 AutomaticMetric，
            // 结果「恢复自动」后 WLAN 的 AutomaticMetric 永远停在 Disabled（用户实测抓到的 bug）。

            // 先删守卫任务：否则它可能在恢复中途把 DNS 又改回去（竞争窗口）
            await Task.Run(schtasksDeleteDnsGuard);

            // 还原体放后台线程：里面有十几次外部命令，同步跑会让界面冻结
            Toast("正在恢复，请稍候…", true);
            var fails = new List<string>();
            try
            {
                fails = await Task.Run(() => RestoreFromState(st));
            }
            catch (Exception ex)
            {
                // 同上：async void 里必须兜住，否则崩进程
                AppPaths.Log("[路由] 恢复执行异常: " + ex);
                Toast("恢复出错：" + ex.Message + "；可重试，或用 app 目录下的一键恢复网络.bat", false);
                try { await RefreshRoutesAsync(); } catch { }
                return;
            }

            // 只有全部成功才删状态文件；失败保留，下次点「恢复」还能按原样精确重试，
            // 否则只剩破坏性更强的 SoftResetNetwork 可用
            if (fails.Count == 0) await Task.Run(DeleteRouteDivState);
            else AppPaths.Log("[路由] 恢复有失败项，保留 routediv.json 供重试：" + string.Join("；", fails));
            AppPaths.Log($"[路由] 恢复：失败 {fails.Count} 项");
            Toast(fails.Count == 0 ? "已恢复" : "部分失败：" + string.Join("、", fails), fails.Count == 0);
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
