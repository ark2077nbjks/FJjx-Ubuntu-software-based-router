using System.Net;
using System.Net.Sockets;
using System.Text.RegularExpressions;

namespace NetPanel.Services;

public static class CampusNetworkRules
{
    private static readonly Regex InterfacePattern =
        new("^[A-Za-z0-9_.-]{1,64}$", RegexOptions.CultureInvariant);

    public static bool IsValidInterfaceName(string? name) =>
        !string.IsNullOrWhiteSpace(name) && InterfacePattern.IsMatch(name);

    public static IReadOnlyList<string> ParseNetworks(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return Array.Empty<string>();

        return text
            .Split(new[] { ',', ';', ' ', '\t', '\r', '\n' },
                StringSplitOptions.RemoveEmptyEntries)
            .Select(value => value.Trim())
            .Where(IsSupportedNetwork)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
    }

    public static bool IsCampusIp(string? ip, string? networks)
    {
        if (!IPAddress.TryParse(ip, out var address)
            || address.AddressFamily != AddressFamily.InterNetwork)
            return false;

        foreach (var network in ParseNetworks(networks))
        {
            var parts = network.Split('/', 2);
            if (!IPAddress.TryParse(parts[0], out var baseAddress)
                || baseAddress.AddressFamily != AddressFamily.InterNetwork
                || !int.TryParse(parts[1], out var prefixLength))
                continue;

            var addressBytes = address.GetAddressBytes();
            var baseBytes = baseAddress.GetAddressBytes();
            var fullBytes = prefixLength / 8;
            var remainingBits = prefixLength % 8;
            var matches = true;

            for (var i = 0; i < fullBytes; i++)
            {
                if (addressBytes[i] != baseBytes[i])
                {
                    matches = false;
                    break;
                }
            }

            if (matches && remainingBits > 0)
            {
                var mask = (byte)(0xff << (8 - remainingBits));
                matches = (addressBytes[fullBytes] & mask) == (baseBytes[fullBytes] & mask);
            }

            if (matches) return true;
        }

        return false;
    }

    public static bool IsSupportedNetwork(string value)
    {
        var parts = value.Split('/', 2);
        if (parts.Length != 2
            || !IPAddress.TryParse(parts[0], out var address)
            || address.AddressFamily != AddressFamily.InterNetwork
            || !int.TryParse(parts[1], out var prefixLength))
            return false;
        return prefixLength is >= 0 and <= 32;
    }
}
