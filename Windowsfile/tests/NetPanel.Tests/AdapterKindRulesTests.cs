using System.Net.NetworkInformation;
using NetPanel.Services;
using Xunit;

namespace NetPanel.Tests;

public sealed class AdapterKindRulesTests
{
    [Theory]
    [InlineData(true, NetworkInterfaceType.Wireless80211, "WLAN", "Intel Wireless", "物理")]
    [InlineData(true, NetworkInterfaceType.Ethernet, "Tunnelvision", "Intel Ethernet", "物理")]
    [InlineData(false, NetworkInterfaceType.Ethernet, "VMware", "VMware Virtual Ethernet", "虚拟")]
    [InlineData(false, NetworkInterfaceType.Ethernet, "Ethernet 2", "Intel Ethernet", "虚拟")]
    [InlineData(false, NetworkInterfaceType.Ethernet, "Tunnel Adapter", "Ethernet", "隧道")]
    [InlineData(false, NetworkInterfaceType.Tunnel, "WireGuard", "WireGuard Tunnel", "隧道")]
    [InlineData(false, (NetworkInterfaceType)131, "WireGuard", "WireGuard", "隧道")]
    [InlineData(null, NetworkInterfaceType.Ethernet, "FlClash", "FlClash TUN", "隧道")]
    [InlineData(null, NetworkInterfaceType.Ethernet, "Fortune", "Fortune Ethernet", "物理")]
    public void ClassifiesAdapterKind(
        bool? hardwareInterface, NetworkInterfaceType interfaceType,
        string name, string description, string expected)
    {
        Assert.Equal(expected,
            AdapterKindRules.Classify(hardwareInterface, (int)interfaceType, name, description));
    }
}
