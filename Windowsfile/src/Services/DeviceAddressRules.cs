using System.Net;
using System.Text.RegularExpressions;

namespace NetPanel.Services;

public static class DeviceAddressRules
{
    public static bool TryNormalizeMac(string? mac, out string normalized)
    {
        normalized = "";
        if (string.IsNullOrWhiteSpace(mac)) return false;
        var value = mac.Trim().Replace('-', ':').ToLowerInvariant();
        if (!Regex.IsMatch(value, @"^([0-9a-f]{2}:){5}[0-9a-f]{2}$")) return false;
        normalized = value;
        return true;
    }

    public static List<string> SplitCidrs(string text) => text
        .Split(new[] { ',', '，', ' ', ';', '；' }, StringSplitOptions.RemoveEmptyEntries)
        .Select(value => value.Trim())
        .Where(value => value.Length > 0)
        .Distinct(StringComparer.OrdinalIgnoreCase)
        .ToList();

    public static bool IsSupportedCidr(string cidr)
    {
        if (!Regex.IsMatch(cidr, @"^\d+\.\d+\.\d+\.\d+/24$")) return false;
        var address = cidr[..^3];
        return IPAddress.TryParse(address, out var parsed)
            && parsed.AddressFamily == System.Net.Sockets.AddressFamily.InterNetwork;
    }

    public static bool SameSubnet24(string a, string b)
    {
        var first = a.Split('.');
        var second = b.Split('.');
        return first.Length == 4 && second.Length == 4
            && first[0] == second[0]
            && first[1] == second[1]
            && first[2] == second[2];
    }
}
