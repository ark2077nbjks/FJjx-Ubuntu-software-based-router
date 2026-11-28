using NetPanel.Services;
using Xunit;

namespace NetPanel.Tests;

public sealed class DeviceAddressRulesTests
{
    [Fact]
    public void SplitCidrsTrimsSeparatorsAndRemovesDuplicates()
    {
        var cidrs = DeviceAddressRules.SplitCidrs(" 192.168.1.0/24,192.168.1.0/24； 192.168.2.0/24 ");

        Assert.Equal(new[] { "192.168.1.0/24", "192.168.2.0/24" }, cidrs);
    }

    [Fact]
    public void SameSubnet24RequiresMatchingFirstThreeOctets()
    {
        Assert.True(DeviceAddressRules.SameSubnet24("192.168.1.8", "192.168.1.200"));
        Assert.False(DeviceAddressRules.SameSubnet24("192.168.1.8", "192.168.2.8"));
        Assert.False(DeviceAddressRules.SameSubnet24("bad", "192.168.1.8"));
    }

    [Fact]
    public void SupportedCidrRejectsOutOfRangeOctets()
    {
        Assert.False(DeviceAddressRules.IsSupportedCidr("999.999.999.999/24"));
        Assert.True(DeviceAddressRules.IsSupportedCidr("192.168.1.0/24"));
    }
}
