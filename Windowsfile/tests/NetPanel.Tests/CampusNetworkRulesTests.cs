using NetPanel.Services;
using Xunit;

namespace NetPanel.Tests;

public sealed class CampusNetworkRulesTests
{
    [Fact]
    public void EmptyNetworkListDoesNotMatchFormerHardcodedRanges()
    {
        Assert.False(CampusNetworkRules.IsCampusIp("10.149.1.1", ""));
        Assert.False(CampusNetworkRules.IsCampusIp("10.150.1.1", null));
        Assert.True(CampusNetworkRules.IsValidNetworkList(""));
    }

    [Theory]
    [InlineData("10.20.30.40", "10.0.0.0/8", true)]
    [InlineData("10.20.30.40", "10.20.0.0/16", true)]
    [InlineData("10.20.30.40", "10.21.0.0/16", false)]
    [InlineData("10.20.30.40", "10.20.30.40/32", true)]
    [InlineData("10.20.30.40", "192.168.0.0/16,10.20.30.40/32", true)]
    [InlineData("bad", "10.0.0.0/8", false)]
    public void CampusIpMatchesConfiguredCidrOnly(string ip, string networks, bool expected)
    {
        Assert.Equal(expected, CampusNetworkRules.IsCampusIp(ip, networks));
    }

    [Fact]
    public void ParseNetworksDropsUnsupportedEntriesAndDuplicates()
    {
        var networks = CampusNetworkRules.ParseNetworks("10.0.0.0/8; 10.0.0.0/8, 192.168.1.0/33, nope, 172.16.0.0/12");

        Assert.Equal(new[] { "10.0.0.0/8", "172.16.0.0/12" }, networks);
    }

    [Fact]
    public void InvalidNetworkListIsRejectedAsAWhole()
    {
        Assert.True(CampusNetworkRules.IsValidNetworkList("10.0.0.0/8 192.168.0.0/16"));
        Assert.False(CampusNetworkRules.IsValidNetworkList("10.0.0.0/8 192.168.0.0/33"));
        Assert.False(CampusNetworkRules.IsValidNetworkList("not-a-network"));
    }

    [Fact]
    public void DefaultRouteInterfacePrefersConfiguredInterfaceWhenPresent()
    {
        const string route = "default via 192.0.2.1 dev eno1 proto dhcp metric 100\n" +
                             "default via 192.0.2.2 dev wlp2s0 proto dhcp metric 600\n";

        Assert.Equal("wlp2s0", CampusNetworkRules.ParseDefaultRouteInterface(route, "wlp2s0"));
        Assert.Equal("eno1", CampusNetworkRules.ParseDefaultRouteInterface(route, "eth9"));
        Assert.Equal("eno1", CampusNetworkRules.ParseDefaultRouteInterface(route));
        Assert.Null(CampusNetworkRules.ParseDefaultRouteInterface(""));
    }

    [Fact]
    public void ProbeOutputSplitsStatusCodeAndRedirect()
    {
        Assert.Equal((204, ""), CampusNetworkRules.ParseProbeOutput("204\n"));
        Assert.Equal((302, "http://portal.example/login"), CampusNetworkRules.ParseProbeOutput("302\nhttp://portal.example/login"));
        Assert.Equal((0, ""), CampusNetworkRules.ParseProbeOutput(""));
        Assert.Equal((0, ""), CampusNetworkRules.ParseProbeOutput("not-an-http-code"));
    }

    [Theory]
    [InlineData("http://connect.rom.miui.com/generate_204", true)]
    [InlineData("https://portal.example/generate_204", true)]
    [InlineData("ftp://portal.example/generate_204", false)]
    [InlineData("http://user@portal.example/generate_204", false)]
    [InlineData("http://portal.example/generate_204'", false)]
    [InlineData("", false)]
    public void ProbeUrlAcceptsOnlyPlainHttpOrHttps(string url, bool expected)
    {
        Assert.Equal(expected, CampusNetworkRules.IsValidProbeUrl(url));
    }
}
