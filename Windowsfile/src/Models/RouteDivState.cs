namespace NetPanel.Models;

internal sealed record RouteTarget(Guid Inner, Guid Outer, int Inside, int Outside, string Ip, string Prefix, string Hop);
internal sealed record RouteEntry(int Index, string Prefix, string Hop, int Metric, string Protocol, string Store)
{
    internal bool SameKey(RouteEntry other) => Index == other.Index && Prefix == other.Prefix && Hop == other.Hop && Store == other.Store;
}

// 由严格的 JSON 反序列化读取。缺少来源、空数组与读取失败不能混为一谈。
internal sealed record RouteSnapshot(int Metric, bool Automatic, bool Ipv6, int Netbios, bool Dhcp,
    string[] Dns, string[] OutDns, RouteEntry[] Routes)
{
    internal bool Same(RouteSnapshot s) => Metric == s.Metric && Automatic == s.Automatic && Ipv6 == s.Ipv6 &&
        Netbios == s.Netbios && Dhcp == s.Dhcp && Dns.SequenceEqual(s.Dns) && OutDns.SequenceEqual(s.OutDns) &&
        Routes.Length == s.Routes.Length && Routes.ToHashSet().SetEquals(s.Routes);
}

internal sealed record RouteDivState(RouteTarget Target, RouteSnapshot Before, int Attempted, DateTime CreatedAt);
