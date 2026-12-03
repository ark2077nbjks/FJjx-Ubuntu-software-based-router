using System.Net;
using System.Net.Sockets;
using System.Text.RegularExpressions;

namespace NetPanel.Services;

public static class CampusNetworkRules
{
    public const string DefaultProbeUrl = "http://connect.rom.miui.com/generate_204";

    private static readonly Regex InterfacePattern =
        new("^[A-Za-z0-9_.-]{1,64}$", RegexOptions.CultureInvariant);

    public static bool IsValidInterfaceName(string? name) =>
        !string.IsNullOrWhiteSpace(name) && InterfacePattern.IsMatch(name);

    public static string? ParseDefaultRouteInterface(string? routeOutput, string? preferredInterface = null)
    {
        if (string.IsNullOrWhiteSpace(routeOutput)) return null;

        var interfaces = Regex.Matches(routeOutput,
                @"(?m)^default(?:[ \t]+\S+)*?[ \t]+dev[ \t]+(?<name>[A-Za-z0-9_.-]{1,64})(?=[ \t]|$)")
            .Cast<Match>()
            .Select(match => match.Groups["name"].Value)
            .Where(IsValidInterfaceName)
            .Distinct(StringComparer.Ordinal)
            .ToArray();

        if (IsValidInterfaceName(preferredInterface)
            && interfaces.Contains(preferredInterface, StringComparer.Ordinal))
            return preferredInterface;

        return interfaces.FirstOrDefault();
    }

    public static (int StatusCode, string RedirectUrl) ParseProbeOutput(string? output)
    {
        if (string.IsNullOrWhiteSpace(output)) return (0, "");

        var lines = output.Trim().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
        if (lines.Length == 0 || !int.TryParse(lines[0], out var statusCode)) return (0, "");
        return (statusCode, lines.Length > 1 ? lines[1].Trim() : "");
    }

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

    public static bool IsValidNetworkList(string? text) =>
        string.IsNullOrWhiteSpace(text) || text
            .Split(new[] { ',', ';', ' ', '\t', '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries)
            .All(IsSupportedNetwork);

    public static bool IsValidProbeUrl(string? value) =>
        !string.IsNullOrWhiteSpace(value)
        && !value.Contains('\'')
        && !value.Contains('"')
        && !value.Any(char.IsControl)
        && Uri.TryCreate(value, UriKind.Absolute, out var uri)
        && uri.Scheme is "http" or "https"
        && string.IsNullOrEmpty(uri.UserInfo);
}
