using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text.Json;
using NetPanel.Models;

namespace NetPanel.Services;

internal sealed record RouteChange(RouteEntry? Add = null, RouteEntry? Remove = null, int? Metric = null,
    bool Automatic = false, string[]? Dns = null, bool Dhcp = false, bool? Ipv6 = null, int? Netbios = null)
{
    internal RouteSnapshot Apply(RouteSnapshot s) => s with
    {
        Routes = Add != null ? [.. s.Routes, Add] : Remove != null ? s.Routes.Where(r => r != Remove).ToArray() : s.Routes,
        Metric = Metric ?? s.Metric,
        Automatic = Metric.HasValue ? Automatic : s.Automatic,
        Dns = Dns ?? s.Dns,
        Dhcp = Dns != null ? Dhcp : s.Dhcp,
        Ipv6 = Ipv6 ?? s.Ipv6,
        Netbios = Netbios ?? s.Netbios
    };

    internal RouteChange Undo(RouteSnapshot s) => new(Remove, Add, Metric.HasValue ? s.Metric : null, s.Automatic,
        Dns != null ? s.Dns : null, s.Dhcp, Ipv6.HasValue ? s.Ipv6 : null, Netbios.HasValue ? s.Netbios : null);

    // 只比较本步拥有的字段，防止撤销时覆盖其他人后加的路由或改过的 DNS。
    internal bool Matches(RouteSnapshot s) =>
        (Add == null || s.Routes.Contains(Add)) && (Remove == null || !s.Routes.Any(Remove.SameKey)) &&
        (Metric == null || (s.Metric == Metric && s.Automatic == Automatic)) &&
        (Dns == null || (s.Dhcp == Dhcp && s.Dns.SequenceEqual(Dns))) &&
        (Ipv6 == null || s.Ipv6 == Ipv6) && (Netbios == null || s.Netbios == Netbios);
}

internal sealed class RouteTransaction(string path, Func<RouteTarget, RouteSnapshot> read, Action<RouteTarget, RouteChange> write)
{
    internal static readonly JsonSerializerOptions Strict = new() { RespectRequiredConstructorParameters = true, RespectNullableAnnotations = true };
    const string Default = "0.0.0.0/0";
    static bool V4(string ip) => IPAddress.TryParse(ip, out var a) && a.AddressFamily == AddressFamily.InterNetwork && a.ToString() == ip;
    static void ValidateTarget(RouteTarget t)
    {
        if (t.Inner == Guid.Empty || t.Outer == Guid.Empty || t.Inner == t.Outer || t.Inside <= 0 || t.Outside <= 0 || t.Inside == t.Outside ||
            !V4(t.Ip) || !V4(t.Hop) || !System.Net.IPNetwork.TryParse(t.Prefix, out var net) || net.PrefixLength == 0 || net.ToString() != t.Prefix ||
            !net.Contains(IPAddress.Parse(t.Ip)) || (t.Hop != "0.0.0.0" && !net.Contains(IPAddress.Parse(t.Hop))))
            throw new InvalidDataException("网卡标识或网段无效");
    }

    static List<RouteChange> Plan(RouteTarget t, RouteSnapshot s)
    {
        ValidateTarget(t);
        if (s.Metric <= 0 || s.Netbios is < 0 or > 2 || s.OutDns.Length == 0 || (!s.Dhcp && s.Dns.Length == 0) ||
            !s.Dns.Concat(s.OutDns).All(V4) || !s.Routes.Any(r => r.Index == t.Outside && r.Prefix == Default && r.Store == "ActiveStore") ||
            s.Routes.Any(r => r.Index <= 0 || !V4(r.Hop) || r.Metric is < 0 or > 65535 || r.Store is not ("ActiveStore" or "PersistentStore") ||
                (r.Prefix != Default && r.Prefix != t.Prefix) || string.IsNullOrEmpty(r.Protocol) || !r.Protocol.All(char.IsAsciiLetterOrDigit)) ||
            s.Routes.GroupBy(r => (r.Index, r.Prefix, r.Hop, r.Store)).Any(g => g.Count() != 1))
            throw new InvalidDataException("网卡、路由或 DNS 基线不完整");
        var steps = new List<RouteChange>();
        // 沿用分流策略：外网接口度量 10，新增网段路由度量 1。仅改内网活动默认路由，不动持久默认路由。
        if (s.Automatic || s.Metric != 10) steps.Add(new(Metric: 10));
        foreach (var r in s.Routes.Where(r => r.Index == t.Inside && r.Prefix == Default && r.Store == "ActiveStore"))
        {
            if (r.Protocol is not ("NetMgmt" or "Dhcp")) throw new InvalidDataException("默认路由来源不支持精确恢复");
            steps.Add(new(Remove: r));
        }
        var route = new RouteEntry(t.Inside, t.Prefix, t.Hop, 1, "NetMgmt", "ActiveStore");
        if (!s.Routes.Any(route.SameKey))
        {
            steps.Add(new(Add: route));
            var persistent = route with { Store = "PersistentStore" };
            if (!s.Routes.Any(persistent.SameKey)) steps.Add(new(Add: persistent));
        }
        if (s.Dhcp || !s.Dns.SequenceEqual(s.OutDns)) steps.Add(new(Dns: s.OutDns));
        if (s.Ipv6) steps.Add(new(Ipv6: false));
        if (s.Netbios != 2) steps.Add(new(Netbios: 2));
        return steps;
    }

    void Save(RouteDivState state)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var tmp = path + "." + Guid.NewGuid().ToString("N");
        try
        {
            var bytes = JsonSerializer.SerializeToUtf8Bytes(state, Strict);
            using (var f = new FileStream(tmp, FileMode.CreateNew, FileAccess.Write, FileShare.None)) { f.Write(bytes); f.Flush(true); }
            File.Move(tmp, path, overwrite: state.Attempted > 0);
            if (!File.ReadAllBytes(path).SequenceEqual(bytes)) throw new IOException("分流记录回读不一致");
        }
        finally { File.Delete(tmp); }
    }

    internal (bool Ok, string Message) Split(RouteTarget target, Func<bool> check)
    {
        RouteDivState? state = null;
        try
        {
            ValidateTarget(target);
            var before = read(target);
            var plan = Plan(target, before);
            var initial = new RouteDivState(target, before, 0, DateTime.UtcNow);
            Save(initial);
            state = initial;
            var expected = before;
            foreach (var step in plan)
            {
                if (!expected.Same(read(target))) throw new IOException("分流期间网络状态发生变化");
                var pending = state with { Attempted = state.Attempted + 1 };
                Save(pending); // 命令超时也可能已经生效，先持久化意图，再按实际读数决定是否撤销。
                state = pending;
                write(target, step);
                expected = step.Apply(expected);
            }
            if (!expected.Same(read(target)) || !check()) throw new IOException("路由、DNS 或连通性验证失败");
            return (true, "分流已应用并验证");
        }
        catch (Exception ex)
        {
            if (state == null) return (false, $"未改动网络，无法确认或保存基线：{ex.Message}。请检查 {path}");
            var result = Rollback(state, verifyBaseline: true);
            return (false, $"分流失败：{ex.Message}。{result.Message}");
        }
    }

    internal (bool Ok, string Message) Restore()
    {
        try { return Rollback(JsonSerializer.Deserialize<RouteDivState>(File.ReadAllBytes(path), Strict)!); }
        catch (Exception ex) { return (false, $"未执行全网重置，恢复记录缺失、过旧或无效：{ex.Message}。请检查 {path}"); }
    }

    (bool Ok, string Message) Rollback(RouteDivState state, bool verifyBaseline = false)
    {
        var plan = Plan(state.Target, state.Before);
        if (state.Attempted < 0 || state.Attempted > plan.Count) throw new InvalidDataException("恢复记录步数无效");
        var errors = new List<string>();
        foreach (var step in plan.Take(state.Attempted).Reverse())
        {
            try
            {
                var undo = step.Undo(state.Before);
                var current = read(state.Target);
                if (undo.Matches(current)) continue;
                if (!step.Matches(current)) throw new IOException("检测到其他改动，已保留");
                write(state.Target, undo);
                if (!undo.Matches(read(state.Target))) throw new IOException("回读与基线不符");
            }
            catch (Exception ex) { errors.Add($"{step}：{ex.Message}"); }
        }
        if (errors.Count == 0)
        {
            try
            {
                var final = read(state.Target);
                if ((verifyBaseline && !state.Before.Same(final)) || plan.Take(state.Attempted).Any(s => !s.Undo(state.Before).Matches(final)))
                    throw new IOException("最终回读与记录不符，请核对网卡状态");
                File.Delete(path); return (true, "已按记录恢复本次改动");
            }
            catch (Exception ex) { errors.Add(ex.Message); }
        }
        return (false, $"回滚未完成，请保留 {path} 并重试恢复：" + string.Join("、", errors));
    }
}
