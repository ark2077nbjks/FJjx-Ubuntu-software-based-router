using System.Net;
using System.Net.NetworkInformation;

namespace NetPanel.Services;

internal sealed record LanScanSubnetCandidate(
    string Name,
    string Description,
    NetworkInterfaceType NetworkInterfaceType,
    OperationalStatus OperationalStatus,
    bool? HardwareInterface,
    bool HasDefaultGateway,
    long? DefaultRouteMetric,
    IPAddress Address,
    IPAddress SubnetMask);

internal static class LanScanSubnetSelector
{
    // PLAN 20.6：显式排除 Clash/TUN fake-ip 与链路本地地址。
    private const byte ClashFakeIpFirstOctet = 198;
    private const byte ClashFakeIpSecondOctetStart = 18;
    private const byte ClashFakeIpSecondOctetEnd = 19;
    private const byte LinkLocalFirstOctet = 169;
    private const byte LinkLocalSecondOctet = 254;

    // PLAN 20.6：只接受常见家用和小型网络的 /16 到 /30。
    private const int MinimumSupportedPrefixLength = 16;
    private const int MaximumSupportedPrefixLength = 30;

    internal static string Select(IEnumerable<LanScanSubnetCandidate> candidates)
    {
        var eligible = candidates.Where(IsEligible)
            .Select(candidate => (Candidate: candidate, Cidr: ToCidr(candidate)))
            .Where(item => item.Cidr is not null)
            .ToList();
        var multipleAdapters = eligible.Select(item => item.Candidate.Name)
            .Distinct(StringComparer.OrdinalIgnoreCase).Skip(1).Any();
        if (multipleAdapters && eligible.Any(item => !item.Candidate.DefaultRouteMetric.HasValue))
            return string.Empty;

        return eligible
            .OrderBy(item => item.Candidate.DefaultRouteMetric ?? long.MaxValue)
            .Select(item => item.Cidr)
            .FirstOrDefault() ?? string.Empty;
    }

    private static bool IsEligible(LanScanSubnetCandidate candidate)
    {
        if (candidate.OperationalStatus != OperationalStatus.Up || !candidate.HasDefaultGateway) return false;
        if (candidate.NetworkInterfaceType == NetworkInterfaceType.Loopback ||
            AdapterKindRules.Classify(candidate.HardwareInterface, (int)candidate.NetworkInterfaceType,
                candidate.Name, candidate.Description) != AdapterKindRules.Physical) return false;
        if (candidate.Address.AddressFamily != System.Net.Sockets.AddressFamily.InterNetwork ||
            candidate.SubnetMask.AddressFamily != System.Net.Sockets.AddressFamily.InterNetwork ||
            IPAddress.IsLoopback(candidate.Address)) return false;

        var bytes = candidate.Address.GetAddressBytes();
        if ((bytes[0] == ClashFakeIpFirstOctet &&
             bytes[1] is >= ClashFakeIpSecondOctetStart and <= ClashFakeIpSecondOctetEnd) ||
            (bytes[0] == LinkLocalFirstOctet && bytes[1] == LinkLocalSecondOctet)) return false;

        return bytes[0] == 10 ||
            (bytes[0] == 172 && bytes[1] is >= 16 and <= 31) ||
            (bytes[0] == 192 && bytes[1] == 168);
    }

    private static string? ToCidr(LanScanSubnetCandidate candidate)
    {
        var addressBytes = candidate.Address.GetAddressBytes();
        var maskBytes = candidate.SubnetMask.GetAddressBytes();
        var networkBytes = new byte[4];
        var prefixLength = 0;
        var foundZero = false;

        for (var index = 0; index < 4; index++)
        {
            networkBytes[index] = (byte)(addressBytes[index] & maskBytes[index]);
            for (var bit = 7; bit >= 0; bit--)
            {
                var isSet = (maskBytes[index] & (1 << bit)) != 0;
                if (isSet && foundZero) return null;
                if (isSet) prefixLength++;
                else foundZero = true;
            }
        }

        if (prefixLength is < MinimumSupportedPrefixLength or > MaximumSupportedPrefixLength)
            return null;
        return $"{new IPAddress(networkBytes)}/{prefixLength}";
    }
}
