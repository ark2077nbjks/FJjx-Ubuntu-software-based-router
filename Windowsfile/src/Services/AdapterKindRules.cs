using System.Net.NetworkInformation;

namespace NetPanel.Services;

internal static class AdapterKindRules
{
    // Windows IF_TYPE_TUNNEL from NetioAPI, used by Get-NetAdapter.ifType.
    private const int WindowsIfTypeTunnel = 131;
    internal const string Physical = "物理";
    internal const string Virtual = "虚拟";
    internal const string Tunnel = "隧道";

    private static readonly string[] TunnelMarkers =
    {
        "wireguard", "wintun", "tunnel", "tun", "tailscale", "zerotier",
    };

    private static readonly string[] VirtualMarkers =
    {
        "flclash", "hyper-v", "hyperv", "vmware", "vmnet", "virtualbox", "vbox",
        "virtual", "tap", "docker", "wsl", "vpn", "npcap",
    };

    internal static string Classify(
        bool? hardwareInterface, int interfaceType, string name, string description)
    {
        if (hardwareInterface == true) return Physical;

        if (interfaceType == (int)NetworkInterfaceType.Tunnel || interfaceType == WindowsIfTypeTunnel)
            return Tunnel;

        if (ContainsMarker(name, TunnelMarkers) || ContainsMarker(description, TunnelMarkers))
            return Tunnel;

        if (hardwareInterface == false) return Virtual;

        return ContainsMarker(name, VirtualMarkers) || ContainsMarker(description, VirtualMarkers)
            ? Virtual : Physical;
    }

    private static bool ContainsMarker(string value, IEnumerable<string> markers)
    {
        var tokens = value.Split(new[] { ' ', '\\', '/', '-', '_', '(', ')', '[', ']', '.' },
            StringSplitOptions.RemoveEmptyEntries);
        return markers.Any(marker => marker.Length <= 3
            ? tokens.Any(token => token.Equals(marker, StringComparison.OrdinalIgnoreCase))
            : value.Contains(marker, StringComparison.OrdinalIgnoreCase));
    }
}
