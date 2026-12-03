using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace NetPanel.Services;

/// <summary>校园网账号信息（密码只在本机加密保存，不上传、不写日志）</summary>
public sealed class CampusCreds
{
    public string Username { get; set; } = "";
    public string PasswordEnc { get; set; } = "";     // DPAPI 密文（Base64）
    public string Interface { get; set; } = "";
    /// <summary>可选校园网段，多个用逗号、空格或换行分隔，例如 10.0.0.0/8</summary>
    public string CampusNetworks { get; set; } = "";
    /// <summary>只读连通性探测地址，必须返回 HTTP 204 才视为已直连外网</summary>
    public string ProbeUrl { get; set; } = CampusNetworkRules.DefaultProbeUrl;
    public string UserType { get; set; } = "unicom";   // unicom / cmcc / telecom / 空（校园网）
}

/// <summary>校园网（srun）登录/注销：写远端 Config.yaml + 调 bitsrun / 门户接口</summary>
public static class CampusLogin
{
    private static string CredFile => Path.Combine(AppPaths.DataDir, "campus.json");

    // ---------------- 本机凭据 ----------------
    public static CampusCreds LoadCreds()
    {
        try
        {
            if (File.Exists(CredFile))
                return JsonSerializer.Deserialize<CampusCreds>(File.ReadAllText(CredFile)) ?? new CampusCreds();
        }
        catch { }
        return new CampusCreds();
    }

    public static void SaveCreds(
        string user,
        string password,
        string iface,
        string userType = "unicom",
        string? campusNetworks = null,
        string? probeUrl = null)
    {
        var previous = LoadCreds();
        var c = new CampusCreds
        {
            Username = user.Trim(),
            Interface = iface.Trim(),
            CampusNetworks = campusNetworks ?? previous.CampusNetworks,
            ProbeUrl = probeUrl is null
                ? previous.ProbeUrl
                : string.IsNullOrWhiteSpace(probeUrl) ? CampusNetworkRules.DefaultProbeUrl : probeUrl.Trim(),
            UserType = userType,
            PasswordEnc = string.IsNullOrEmpty(password) ? "" : Dpapi.Protect(password),
        };
        try { File.WriteAllText(CredFile, JsonSerializer.Serialize(c, new JsonSerializerOptions { WriteIndented = true })); }
        catch (Exception ex) { AppPaths.Log("[校园网] 保存账号失败: " + ex.Message); }
    }

    public static string UnprotectPassword(CampusCreds c)
    {
        if (string.IsNullOrEmpty(c.PasswordEnc)) return "";
        try { return Dpapi.Unprotect(c.PasswordEnc); } catch { return ""; }
    }

    // ---------------- 远端 Config.yaml ----------------
    public static async Task<string> ReadRemoteConfigAsync(RemoteConfig rc, CancellationToken cancellationToken = default)
    {
        var (code, outp, _) = await Remote.RunAsync("ssh.exe",
            $"-o ConnectTimeout=4 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
            $"-p {rc.Port} {rc.Target} \"cat ~/Config.yaml 2>/dev/null\"", 15, cancellationToken);
        return code == 0 ? outp : "";
    }

    /// <summary>在原有 YAML 上只替换 username / password，其余字段（域名、enc、acid）原样保留</summary>
    public static string PatchYaml(string yaml, string user, string password, string userType = null)
    {
        if (string.IsNullOrWhiteSpace(yaml)) return yaml;

        var lines = yaml.Replace("\r\n", "\n").Split('\n').ToList();
        bool gotUser = false, gotPass = false, gotType = false;

        for (int i = 0; i < lines.Count; i++)
        {
            var m = Regex.Match(lines[i], @"^(\s*username\s*:\s*).*$");
            if (m.Success) { lines[i] = m.Groups[1].Value + "\"" + user + "\""; gotUser = true; continue; }

            var mp = Regex.Match(lines[i], @"^(\s*password\s*:\s*).*$");
            if (mp.Success) { lines[i] = mp.Groups[1].Value + "\"" + password + "\""; gotPass = true; continue; }

            if (userType != null)
            {
                var mt = Regex.Match(lines[i], @"^(\s*user_type\s*:\s*).*$");
                if (mt.Success) { lines[i] = mt.Groups[1].Value + (userType == "" ? "\"\"" : userType); gotType = true; }
            }
        }

        if (!gotUser) lines.Add($"    username: \"{user}\"");
        if (!gotPass) lines.Add($"    password: \"{password}\"");
        if (userType != null && !gotType) lines.Add($"    user_type: {(userType == "" ? "\"\"" : userType)}");
        return string.Join("\n", lines);
    }

    private static async Task<(bool Ok, string Msg)> WriteRemoteConfigAsync(
        RemoteConfig rc,
        string yaml,
        CancellationToken cancellationToken)
    {
        var (code, _, err) = await Remote.RunWithInputAsync("ssh.exe",
            $"-o ConnectTimeout=4 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
            $"-p {rc.Port} {rc.Target} \"cat > ~/Config.yaml && chmod 600 ~/Config.yaml\"", yaml, 20, cancellationToken);

        if (code == 0) return (true, "已写入远端 Config.yaml");
        return (false, string.IsNullOrWhiteSpace(err) ? "写远端配置失败" : err.Trim().Split('\n')[0]);
    }

    // ---------------- 登录 ----------------

    public static bool IsCampusIp(string ip) => IsCampusIp(ip, LoadCreds().CampusNetworks);

    public static bool IsCampusIp(string? ip, string? networks) =>
        CampusNetworkRules.IsCampusIp(ip, networks);

    /// <summary>预检：这个网卡现在是不是校园网环境。只读，不发认证、不改配置。</summary>
    public static async Task<(bool IsCampus, string Ip, string Reason, string Interface)> CheckCampusAsync(
        RemoteConfig rc,
        string? iface,
        CancellationToken cancellationToken = default)
    {
        static (bool IsCampus, string Ip, string Reason, string Interface) Failure(string eventText, string cause, string nextStep) =>
            (false, "", $"发生了什么：{eventText}\n可能原因：{cause}\n怎么解决：{nextStep}", "");

        if (!IsSafeRemoteConfig(rc))
            return Failure("远端连接配置不完整。", "地址、账号或端口无效。", "在连接页检查并保存软路由地址、账号和端口。");

        var route = await RunReadOnlyCommandAsync(rc, "ip -4 route show default", cancellationToken);
        if (route.Rc != 0)
            return Failure("无法读取软路由默认路由。", "SSH 连接失败或路由命令未成功。", "检查连接页中的软路由地址、账号和端口，并确认软路由已启动。");

        var defaultInterface = CampusNetworkRules.ParseDefaultRouteInterface(route.Out, iface);
        if (defaultInterface is null)
            return Failure("软路由没有可用的默认路由接口。", "当前没有配置 IPv4 默认路由。", "连接校园网出口并配置默认路由后重试。");

        var addressCommand = $"ip -4 -o addr show dev '{defaultInterface}' scope global";
        var addressResult = await RunReadOnlyCommandAsync(rc, addressCommand, cancellationToken);
        var addressMatch = Regex.Match(addressResult.Out, @"\binet\s+(\d{1,3}(?:\.\d{1,3}){3})/");
        var ip = addressMatch.Success ? addressMatch.Groups[1].Value : "";
        if (addressResult.Rc != 0 || !IPAddress.TryParse(ip, out var parsedIp)
            || parsedIp.AddressFamily != System.Net.Sockets.AddressFamily.InterNetwork)
            return Failure("默认路由接口没有可用的 IPv4 地址。", "网卡未连接或地址配置未完成。", "检查软路由的校园网网线、网卡状态和 DHCP 配置。");

        var credentials = LoadCreds();
        if (!CampusNetworkRules.IsValidNetworkList(credentials.CampusNetworks))
            return Failure("校园网段规则格式无效。", "campus.json 中含有不支持的网段。", "修正 CampusNetworks，或清空它以关闭可选网段过滤。");
        if (CampusNetworkRules.ParseNetworks(credentials.CampusNetworks).Count > 0
            && !CampusNetworkRules.IsCampusIp(ip, credentials.CampusNetworks))
            return Failure("默认路由接口地址不在已配置校园网段内。", "当前出口可能不是校园网，或 CampusNetworks 未覆盖该网段。", "确认接线和默认路由，必要时在 campus.json 更新 CampusNetworks。");

        var probeUrl = string.IsNullOrWhiteSpace(credentials.ProbeUrl)
            ? CampusNetworkRules.DefaultProbeUrl
            : credentials.ProbeUrl.Trim();
        if (!CampusNetworkRules.IsValidProbeUrl(probeUrl))
            return Failure("校园网连通性探测地址无效。", "ProbeUrl 必须是没有账号信息的 HTTP 或 HTTPS 地址。", "在 campus.json 设置可返回 HTTP 204 的 ProbeUrl 后重试。");

        var encodedProbeUrl = Convert.ToBase64String(Encoding.UTF8.GetBytes(probeUrl));
        var probeCommand = $"probe_url=$(printf %s {encodedProbeUrl} | base64 -d) && " +
            $"curl --silent --show-error --max-time 5 --interface '{defaultInterface}' " +
            $"--output /dev/null --write-out '%{{http_code}}\\n%{{redirect_url}}' " +
            "--location --max-redirs 0 -- \"$probe_url\"";
        var probeResult = await RunReadOnlyCommandAsync(rc, probeCommand, cancellationToken);
        var (statusCode, redirectUrl) = CampusNetworkRules.ParseProbeOutput(probeResult.Out);
        if (probeResult.Rc == 0 && statusCode == 204)
            return (false, ip, $"默认路由接口 {defaultInterface} 收到 HTTP 204，网络已直连。", defaultInterface);
        if (statusCode == 200)
            return (true, ip, $"检测到 HTTP 200 门户响应，默认路由接口为 {defaultInterface}。\n可能原因：校园网认证尚未完成。\n怎么解决：确认校园网账号后，使用校园网页面上的登录操作。", defaultInterface);
        if (statusCode >= 300 && statusCode < 400)
            return (true, ip, $"检测到 HTTP {statusCode} 门户重定向，门户地址：{redirectUrl}。\n可能原因：校园网认证尚未完成。\n怎么解决：确认校园网账号后，使用校园网页面上的登录操作。", defaultInterface);

        return Failure("连通性探测没有返回 HTTP 204 或门户响应。", "探测地址超时、软路由无法访问外网，或 HTTP 状态异常。", "检查 ProbeUrl、校园网线路和默认路由，再重新检测。");
    }

    private static bool IsSafeRemoteConfig(RemoteConfig rc) =>
        rc is not null
        && rc.IsConfigured
        && rc.Port is >= 1 and <= 65535
        && (Uri.CheckHostName(rc.Host) is UriHostNameType.Dns or UriHostNameType.IPv4)
        && Regex.IsMatch(rc.User, @"^[A-Za-z_][A-Za-z0-9_.-]{0,31}\$?$");

    private static Task<(int Rc, string Out, string Err)> RunReadOnlyCommandAsync(
        RemoteConfig rc,
        string command,
        CancellationToken cancellationToken) =>
        Remote.RunAsync("ssh.exe", $"{Remote.BaseArgs(rc, true)}{rc.Target} \"{command}\"", 15, cancellationToken);

    public static async Task<(bool Ok, string Msg)> LoginAsync(
        string user,
        string password,
        string iface,
        string userType = "unicom",
        CancellationToken cancellationToken = default)
    {
        var rc = RemoteConfig.Load();
        if (!rc.IsConfigured) return (false, "还没配置远端，去「连接」页填地址");
        if (string.IsNullOrWhiteSpace(user) || string.IsNullOrEmpty(password)) return (false, "账号或密码是空的");

        await Remote.ResolveAsync(rc, cancellationToken: cancellationToken);

        // 预检：不是校园网就直接返回，绝不写 Config.yaml
        var pre = await CheckCampusAsync(rc, iface, cancellationToken);
        if (!pre.IsCampus)
        {
            AppPaths.Log($"[校园网] 预检跳过：{pre.Reason}");
            return (false, $"当前不是校园网，已跳过（配置未改动）：{pre.Reason}");
        }

        iface = pre.Interface;

        var old = await ReadRemoteConfigAsync(rc, cancellationToken);
        if (string.IsNullOrWhiteSpace(old)) return (false, "远端读不到 ~/Config.yaml，先跑一次部署");

        var dm0 = Regex.Match(old, @"domain\s*:\s*([^\s""]+)").Groups[1].Value;

        var yaml = PatchYaml(old, user.Trim(), password, userType);
        var (wOk, wMsg) = await WriteRemoteConfigAsync(rc, yaml, cancellationToken);
        if (!wOk) return (false, wMsg);

        // bitsrun 一次 = 检查并登录一次；失败就等 3 秒再试一次（刚注销完门户可能还没腾出会话）
        int code = 0;
        bool online = false;
        string wanIp = "";

        for (int attempt = 1; attempt <= 2 && !online; attempt++)
        {
            var (c, _, _) = await Remote.RunAsync("ssh.exe",
                $"-o ConnectTimeout=5 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
                $"-p {rc.Port} {rc.Target} \"~/bitsrun -config ~/Config.yaml -interface {iface} 2>&1\"", 45, cancellationToken);

            code = c;
            AppPaths.Log($"[校园网] bitsrun 第 {attempt} 次 退出码={code}");

            // 不信文字，也不信被门户劫持的网页：问门户“这个 IP 上是不是我”
            (online, wanIp) = await QueryOnlineAsync(rc, dm0, user.Trim(), cancellationToken);
            AppPaths.Log($"[校园网] 门户查询：online={online}");

            if (!online && attempt == 1) await Task.Delay(3000, cancellationToken);
        }

        if (online)
            return (true, $"登录成功，门户确认在线（{wanIp}）");

        return (false, $"登录未成功，门户未确认账号在线（bitsrun 退出码 {code}）。");
    }

    /// <summary>权威判定：问门户 rad_user_info，看这个 IP 上是不是本账号在线</summary>
    private static async Task<(bool Online, string Ip)> QueryOnlineAsync(
        RemoteConfig rc,
        string domain,
        string user,
        CancellationToken cancellationToken)
    {
        var (c1, ipOut, _) = await Remote.RunAsync("ssh.exe",
            $"-o ConnectTimeout=4 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
            $"-p {rc.Port} {rc.Target} \"ip -4 route get 1.1.1.1 2>/dev/null\"", 12, cancellationToken);
        var ip = Regex.Match(ipOut, @"src\s+(\d+\.\d+\.\d+\.\d+)").Groups[1].Value;
        if (ip == "") return (false, "");

        if (string.IsNullOrWhiteSpace(domain)) return (false, ip);

        var (_, body, _) = await Remote.RunAsync("ssh.exe",
            $"-o ConnectTimeout=4 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
            $"-p {rc.Port} {rc.Target} \"curl -s -m 6 'http://{domain}/cgi-bin/rad_user_info?ip={ip}'\"", 15, cancellationToken);

        var t = body.Trim();
        // 在线会回 "账号,上线时间,...,IP,..."；不在线会回 login_error / not_online 之类
        var online = !t.StartsWith("login_error") && t.Split(',').Length > 3
                     && t.Split(',')[0].Trim() == user;
        return (online, ip);
    }

    // ---------------- 注销（门户同款签名：sha1(time+user+ip+1+time)） ----------------
    public static async Task<(bool Ok, string Msg)> LogoutAsync(
        string user,
        CancellationToken cancellationToken = default)
    {
        var rc = RemoteConfig.Load();
        if (!rc.IsConfigured) return (false, "还没配置远端");

        await Remote.ResolveAsync(rc, cancellationToken: cancellationToken);

        var yaml = await ReadRemoteConfigAsync(rc, cancellationToken);
        var domain = Regex.Match(yaml, @"domain\s*:\s*([^\s""]+)").Groups[1].Value;
        var userInCfg = Regex.Match(yaml, @"username\s*:\s*[""']?([^""'\s]+)").Groups[1].Value;
        if (string.IsNullOrWhiteSpace(domain)) return (false, "远端 Config.yaml 里没读到域名");

        var u = string.IsNullOrWhiteSpace(user) ? userInCfg : user.Trim();
        if (string.IsNullOrWhiteSpace(u)) return (false, "不知道账号，先在上面填账号");

        // 远端当前 WAN IP
        var (c2, ipOut, _) = await Remote.RunAsync("ssh.exe",
            $"-o ConnectTimeout=4 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
            $"-p {rc.Port} {rc.Target} \"ip -4 route get 1.1.1.1 2>/dev/null\"", 12, cancellationToken);
        var ip = Regex.Match(ipOut, @"src\s+(\d+\.\d+\.\d+\.\d+)").Groups[1].Value;
        if (string.IsNullOrEmpty(ip)) return (false, "读不到远端 WAN IP，可能没连上网");
        var campusNetworks = LoadCreds().CampusNetworks;
        if (!string.IsNullOrWhiteSpace(campusNetworks) && !IsCampusIp(ip, campusNetworks))
        {
            AppPaths.Log($"[校园网] 注销跳过：当前出口 {ip} 不是校园网");
            return (false, $"当前出口不在已配置校园网段（{ip}），未发送注销请求。");
        }

        // sign 在远端算（时间戳必须和请求一致，避免两台机器时差）
        long ts = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        var sign = Sha1Hex($"{ts}{u}{ip}1{ts}");
        var url = $"http://{domain}/cgi-bin/rad_user_dm?ip={ip}&username={Uri.EscapeDataString(u)}" +
                  $"&time={ts}&unbind=1&sign={sign}&callback=cb";

        var (c3, body, err3) = await Remote.RunAsync("ssh.exe",
            $"-o ConnectTimeout=4 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o NumberOfPasswordPrompts=0 " +
            $"-p {rc.Port} {rc.Target} \"curl -s -m 10 '{url}'\"", 20, cancellationToken);

        var text = (body + " " + err3).Trim();
        if (c3 != 0 && string.IsNullOrWhiteSpace(body))
            return (false, string.IsNullOrWhiteSpace(text) ? "注销请求发不出去" : text.Split('\n')[0]);

        var lower = text.ToLowerInvariant();
        if (lower.Contains("sign_error"))
            return (false, "门户拒绝签名（sign_error），这版的算法对不上");
        if (lower.Contains("\"ok\"") || lower.Contains("logout"))
            return (true, $"已注销（{ip}）");
        if (lower.Contains("not online"))
            return (true, $"本来就未在线（{ip}）");

        return (false, string.IsNullOrWhiteSpace(text) ? "门户没回内容" : text.Split('\n')[0]);
    }

    private static string Sha1Hex(string s)
    {
        var b = System.Security.Cryptography.SHA1.HashData(Encoding.UTF8.GetBytes(s));
        return Convert.ToHexString(b).ToLowerInvariant();
    }

    // ---------------- 状态（只读，安全） ----------------
    public static async Task<string> StatusAsync(CancellationToken cancellationToken = default)
    {
        var rc = RemoteConfig.Load();
        if (!rc.IsConfigured)
            return "发生了什么：无法检测校园网连通状态。\n可能原因：连接页没有配置软路由地址和账号。\n怎么解决：在连接页填写并保存软路由地址和账号。";

        var credentials = LoadCreds();
        var result = await CheckCampusAsync(rc, credentials.Interface, cancellationToken);
        return result.Reason;
    }
}

/// <summary>Windows DPAPI：只允许当前用户解密，不写明文到磁盘</summary>
internal static class Dpapi
{
    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CryptProtectData(ref DATA_BLOB pDataIn, string? szDataDescr,
        ref DATA_BLOB pOptionalEntropy, IntPtr pvReserved, IntPtr pPromptStruct, int dwFlags, out DATA_BLOB pDataOut);

    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern bool CryptUnprotectData(ref DATA_BLOB pDataIn, IntPtr ppszDataDescr,
        ref DATA_BLOB pOptionalEntropy, IntPtr pvReserved, IntPtr pPromptStruct, int dwFlags, out DATA_BLOB pDataOut);

    [DllImport("kernel32.dll")]
    private static extern IntPtr LocalFree(IntPtr hMem);

    [StructLayout(LayoutKind.Sequential)]
    private struct DATA_BLOB { public int cbData; public IntPtr pbData; }

    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("NetPanel.Campus.v1");

    public static string Protect(string plain)
    {
        var data = Encoding.UTF8.GetBytes(plain);
        var inBlob = new DATA_BLOB { cbData = data.Length, pbData = Marshal.AllocHGlobal(data.Length) };
        var entBlob = new DATA_BLOB { cbData = Entropy.Length, pbData = Marshal.AllocHGlobal(Entropy.Length) };
        try
        {
            Marshal.Copy(data, 0, inBlob.pbData, data.Length);
            Marshal.Copy(Entropy, 0, entBlob.pbData, Entropy.Length);
            if (!CryptProtectData(ref inBlob, "NetPanel", ref entBlob, IntPtr.Zero, IntPtr.Zero, 0, out var outBlob))
                return "";
            try
            {
                var buf = new byte[outBlob.cbData];
                Marshal.Copy(outBlob.pbData, buf, 0, outBlob.cbData);
                return Convert.ToBase64String(buf);
            }
            finally { LocalFree(outBlob.pbData); }
        }
        finally
        {
            Marshal.FreeHGlobal(inBlob.pbData);
            Marshal.FreeHGlobal(entBlob.pbData);
        }
    }

    public static string Unprotect(string b64)
    {
        var data = Convert.FromBase64String(b64);
        var inBlob = new DATA_BLOB { cbData = data.Length, pbData = Marshal.AllocHGlobal(data.Length) };
        var entBlob = new DATA_BLOB { cbData = Entropy.Length, pbData = Marshal.AllocHGlobal(Entropy.Length) };
        try
        {
            Marshal.Copy(data, 0, inBlob.pbData, data.Length);
            Marshal.Copy(Entropy, 0, entBlob.pbData, Entropy.Length);
            if (!CryptUnprotectData(ref inBlob, IntPtr.Zero, ref entBlob, IntPtr.Zero, IntPtr.Zero, 0, out var outBlob))
                return "";
            try
            {
                var buf = new byte[outBlob.cbData];
                Marshal.Copy(outBlob.pbData, buf, 0, outBlob.cbData);
                return Encoding.UTF8.GetString(buf);
            }
            finally { LocalFree(outBlob.pbData); }
        }
        finally
        {
            Marshal.FreeHGlobal(inBlob.pbData);
            Marshal.FreeHGlobal(entBlob.pbData);
        }
    }
}
