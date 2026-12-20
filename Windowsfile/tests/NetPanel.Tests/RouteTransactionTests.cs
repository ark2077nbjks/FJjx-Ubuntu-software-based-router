using NetPanel.Models;
using NetPanel.Services;
using Xunit;

public class RouteTransactionTests : IDisposable
{
    readonly string dir = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString());
    string FileName => Path.Combine(dir, "routediv.json");
    static readonly RouteTarget Target = new(Guid.NewGuid(), Guid.NewGuid(), 7, 9, "10.2.5.3", "10.2.4.0/22", "10.2.4.1");
    static readonly RouteEntry A = new(7, "0.0.0.0/0", "10.2.4.1", 21, "Dhcp", "ActiveStore");
    static readonly RouteEntry B = A with { Hop = "10.2.4.2", Metric = 42, Protocol = "NetMgmt" };
    static readonly RouteEntry Connected = A with { Prefix = Target.Prefix, Hop = "0.0.0.0", Protocol = "Local" };
    static readonly RouteEntry Other = A with { Index = 9, Hop = "192.0.2.1" };
    static readonly RouteSnapshot Before = new(37, true, true, 0, false, ["10.2.4.5", "10.2.4.6"], ["192.0.2.4", "192.0.2.5"], [A, B, Connected, Other, B with { Store = "PersistentStore" }]);
    RouteSnapshot now = Before;
    int writes;
    void Write(RouteTarget t, RouteChange c) { Assert.True(File.Exists(FileName)); writes++; now = c.Apply(now); }
    RouteTransaction Tx(Action<RouteTarget, RouteChange>? write = null) => new(FileName, _ => now, write ?? Write);
    public void Dispose() { if (Directory.Exists(dir)) Directory.Delete(dir, true); }

    [Fact]
    public void MissingOrUnwritableBaselineStopsAllWrites()
    {
        now = Before with { OutDns = [] };
        Assert.False(Tx().Split(Target, () => true).Ok);
        now = Before;
        Directory.CreateDirectory(FileName);
        Assert.False(Tx().Split(Target, () => true).Ok);
        Assert.Equal(0, writes);
    }
    [Fact]
    public void Non24AndAllDefaultsDnsAndSourcesRoundTrip()
    {
        var result = Tx().Split(Target, () => true); Assert.True(result.Ok, result.Message);
        Assert.Contains(Connected, now.Routes);
        Assert.Contains(now.Routes, r => r.Prefix == "10.2.4.0/22" && r.Hop == Target.Hop && r.Index == 7);
        Assert.Contains(B with { Store = "PersistentStore" }, now.Routes);
        Assert.Equal(Before.OutDns, now.Dns);
        var old = File.ReadAllBytes(FileName);
        Assert.False(Tx().Split(Target, () => true).Ok);
        Assert.Equal(old, File.ReadAllBytes(FileName));
        Assert.True(Tx().Restore().Ok);
        Assert.True(Before.Same(now)); Assert.False(File.Exists(FileName));
    }
    [Fact]
    public void WrongHopCannotPassOrBeDeleted()
    {
        var wrong = Connected with { Hop = "10.2.4.9" };
        var result = Tx((t, c) => { if (c.Add?.Prefix == Target.Prefix) now = now with { Routes = [.. now.Routes, wrong] }; else Write(t, c); }).Split(Target, () => true);
        Assert.False(result.Ok); Assert.Contains(wrong, now.Routes); Assert.Contains(A, now.Routes); Assert.Contains(B, now.Routes);
    }
    [Fact]
    public void FailedRollbackKeepsEvidenceAndManualRetryRestoresOnlyOurChanges()
    {
        bool fail = false;
        var result = Tx((t, c) => { if (fail && c.Add == A) throw new IOException("拒绝"); Write(t, c); }).Split(Target, () => { fail = true; return false; });
        Assert.False(result.Ok); Assert.Contains("回滚未完成", result.Message); Assert.True(File.Exists(FileName));
        var extra = A with { Hop = "10.2.4.8" }; now = now with { Routes = [.. now.Routes, extra] };
        Assert.True(Tx().Restore().Ok); Assert.Contains(extra, now.Routes); Assert.Contains(A, now.Routes);
    }
    [Fact]
    public void UnchangedPreexistingRouteAndDhcpAreNotReplaced()
    {
        var existing = Connected with { Hop = Target.Hop, Metric = 83, Protocol = "NetMgmt" };
        now = Before with { Routes = [.. Before.Routes, existing], Dhcp = true };
        var baseline = now;
        var result = Tx().Split(Target, () => false);
        Assert.False(result.Ok); Assert.True(baseline.Same(now)); Assert.False(File.Exists(FileName)); Assert.True(writes > 0);
    }
    [Fact]
    public void CorruptOrLegacyRecordNeverTriggersReset()
    {
        Directory.CreateDirectory(dir);
        File.WriteAllText(FileName, "{}");
        Assert.False(Tx().Restore().Ok);
        Assert.Equal("{}", File.ReadAllText(FileName));
        Assert.Equal(0, writes);
    }

    [Fact]
    public void ConcurrentDnsChangeIsPreservedAndReported()
    {
        Assert.True(Tx().Split(Target, () => true).Ok);
        now = now with { Dns = now.Dns.Reverse().ToArray() };
        var result = Tx().Restore();
        Assert.False(result.Ok);
        Assert.Equal(Before.OutDns.Reverse(), now.Dns);
        Assert.True(File.Exists(FileName));
        Assert.Contains(A, now.Routes);
    }

    [Fact]
    public void ThrowAfterWriteAlsoRollsBackPendingStep()
    {
        var result = Tx((t, c) => { Write(t, c); if (c.Remove == B) throw new TimeoutException(); }).Split(Target, () => true);
        Assert.False(result.Ok); Assert.True(Before.Same(now)); Assert.False(File.Exists(FileName));
    }
}
