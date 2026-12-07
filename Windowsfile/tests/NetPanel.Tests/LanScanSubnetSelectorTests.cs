using System.Net;
using System.Net.NetworkInformation;
using NetPanel.Services;
using Xunit;

namespace NetPanel.Tests;

public sealed class LanScanSubnetSelectorTests
{
    [Fact]
    public void SelectsPhysicalWlanInsteadOfFlClashFakeIp()
    {
        var candidates = new[]
        {
            Candidate("FlClash", "FlClash TUN", NetworkInterfaceType.Tunnel,
                "198.18.0.1", "255.255.255.252", hardwareInterface: false, metric: 1),
            Candidate("WLAN", "Intel Wireless", NetworkInterfaceType.Wireless80211,
                "192.168.50.4", "255.255.255.0", hardwareInterface: true, metric: 35),
        };

        Assert.Equal("192.168.50.0/24", LanScanSubnetSelector.Select(candidates));
    }

    [Fact]
    public void SkipsDisconnectedPhysicalEthernet()
    {
        var candidates = new[]
        {
            Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
                "10.20.1.3", "255.255.255.0", status: OperationalStatus.Down, metric: 1),
            Candidate("WLAN", "Intel Wireless", NetworkInterfaceType.Wireless80211,
                "192.168.50.4", "255.255.255.0", metric: 35),
        };

        Assert.Equal("192.168.50.0/24", LanScanSubnetSelector.Select(candidates));
    }

    [Fact]
    public void SelectsLowestTotalDefaultRouteMetricAcrossPhysicalAdapters()
    {
        var candidates = new[]
        {
            Candidate("WLAN", "Intel Wireless", NetworkInterfaceType.Wireless80211,
                "192.168.50.4", "255.255.255.0", metric: 45),
            Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
                "10.20.1.3", "255.255.255.0", metric: 15),
        };

        Assert.Equal("10.20.1.0/24", LanScanSubnetSelector.Select(candidates));
    }

    [Fact]
    public void FallsBackToDescriptionOnlyWhenPowerShellFailed()
    {
        var candidates = new[]
        {
            Candidate("VMware Network Adapter", "VMware Virtual Ethernet Adapter",
                NetworkInterfaceType.Ethernet, "192.168.100.2", "255.255.255.0",
                hardwareInterface: null, metric: 5),
            Candidate("WLAN", "Intel Wireless", NetworkInterfaceType.Wireless80211,
                "192.168.50.4", "255.255.255.0", hardwareInterface: null, metric: 35),
        };

        Assert.Equal("192.168.50.0/24", LanScanSubnetSelector.Select(candidates));
    }

    [Fact]
    public void DoesNotUseAnotherAddressWhenNoEligibleAdapterExists()
    {
        var candidates = new[]
        {
            Candidate("FlClash", "FlClash TUN", NetworkInterfaceType.Tunnel,
                "198.18.0.1", "255.255.255.252", hardwareInterface: false),
            Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
                "169.254.10.20", "255.255.0.0"),
            Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
                "192.168.10.3", "255.255.255.0", hasDefaultGateway: false),
        };

        Assert.Equal(string.Empty, LanScanSubnetSelector.Select(candidates));
    }

    [Fact]
    public void RequiresKnownMetricWhenMultiplePhysicalGatewaysExist()
    {
        var candidates = new[]
        {
            Candidate("WLAN", "Intel Wireless", NetworkInterfaceType.Wireless80211,
                "192.168.50.4", "255.255.255.0", metric: 45),
            Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
                "10.20.1.3", "255.255.255.0", metric: null),
        };

        Assert.Equal(string.Empty, LanScanSubnetSelector.Select(candidates));
    }

    [Theory]
    [InlineData("172.16.1.2", "255.255.0.0", "172.16.0.0/16")]
    [InlineData("172.31.254.2", "255.255.255.252", "172.31.254.0/30")]
    public void AcceptsPrivateAddressAndPrefixBoundaries(string address, string mask, string expected)
    {
        var candidate = Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
            address, mask);

        Assert.Equal(expected, LanScanSubnetSelector.Select(new[] { candidate }));
    }

    [Fact]
    public void RejectsLinkLocalAddressWhenItIsOnlyCandidate()
    {
        var candidate = Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
            "169.254.10.20", "255.255.0.0");

        Assert.Equal(string.Empty, LanScanSubnetSelector.Select(new[] { candidate }));
    }

    [Theory]
    [InlineData("0.0.0.0")]
    [InlineData("255.254.0.0")]
    [InlineData("255.255.255.254")]
    [InlineData("255.255.255.255")]
    public void RejectsUnsupportedPrefixLengths(string mask)
    {
        var candidate = Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
            "172.16.1.2", mask);

        Assert.Equal(string.Empty, LanScanSubnetSelector.Select(new[] { candidate }));
    }

    [Fact]
    public void CalculatesNetworkFromInterfaceMask()
    {
        var candidate = Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
            "192.168.20.77", "255.255.255.0");

        Assert.Equal("192.168.20.0/24", LanScanSubnetSelector.Select(new[] { candidate }));
    }

    [Theory]
    [InlineData("198.18.1.2")]
    [InlineData("198.19.0.1")]
    [InlineData("198.18.0.1")]
    [InlineData("100.64.1.2")]
    [InlineData("172.32.1.2")]
    [InlineData("127.0.0.1")]
    public void RejectsNonPrivateOrReservedAddresses(string address)
    {
        var candidate = Candidate("Ethernet", "Intel Ethernet", NetworkInterfaceType.Ethernet,
            address, "255.255.255.0");

        Assert.Equal(string.Empty, LanScanSubnetSelector.Select(new[] { candidate }));
    }

    private static LanScanSubnetCandidate Candidate(
        string name,
        string description,
        NetworkInterfaceType type,
        string address,
        string mask,
        bool? hardwareInterface = true,
        bool hasDefaultGateway = true,
        long? metric = 20,
        OperationalStatus status = OperationalStatus.Up) => new(
            name,
            description,
            type,
            status,
            hardwareInterface,
            hasDefaultGateway,
            metric,
            IPAddress.Parse(address),
            IPAddress.Parse(mask));
}
