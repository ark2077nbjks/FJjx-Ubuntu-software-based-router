using System.IO;
using System.Text;
using System.Text.Json;
using NetPanel.Models;

namespace NetPanel.Services;

internal static class WindowsRouteAdapter
{
    private static string Run(RouteTarget t, string script)
    {
        var body = $$"""
            $ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'
            [Console]::OutputEncoding=[Text.Encoding]::UTF8
            $i={{t.Inside}}; $o={{t.Outside}}
            $inner=Get-NetAdapter -InterfaceIndex $i
            $outer=Get-NetAdapter -InterfaceIndex $o
            if ([guid]$inner.InterfaceGuid -ne [guid]'{{t.Inner}}' -or [guid]$outer.InterfaceGuid -ne [guid]'{{t.Outer}}') {throw 'adapter changed'}
            {{script}}
            """;
        var args = "-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand " + Convert.ToBase64String(Encoding.Unicode.GetBytes(body));
        var (code, text) = Proc.RunAsync("powershell.exe", args).GetAwaiter().GetResult();
        if (code != 0) throw new IOException($"Windows 网络命令失败（{code}）：{text.Trim()}");
        return text;
    }

    internal static RouteSnapshot Read(RouteTarget t)
    {
        var text = Run(t, $$"""
            $ip=Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $i -IPAddress '{{t.Ip}}'
            if ($ip.PrefixLength -ne {{t.Prefix.Split('/')[1]}}) {throw 'prefix changed'}
            $metric=Get-NetIPInterface -InterfaceIndex $o -AddressFamily IPv4 -PolicyStore ActiveStore
            $v6=$inner | Get-NetAdapterBinding -ComponentID ms_tcpip6
            $nb=Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'InterfaceIndex={{t.Inside}}'
            $dns=Get-DnsClientServerAddress -InterfaceIndex $i -AddressFamily IPv4
            $out=Get-DnsClientServerAddress -InterfaceIndex $o -AddressFamily IPv4
            $key=Get-Item 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{{t.Inner:B}}'
            $static=$key.GetValue('NameServer','')
            if ($null -eq $v6.Enabled -or $null -eq $nb.TcpipNetbiosOptions -or $null -eq $dns -or $null -eq $out -or
                $metric.AutomaticMetric -notin @('Enabled','Disabled')) {throw 'incomplete baseline'}
            $routes=@(foreach($store in 'ActiveStore','PersistentStore') {
                Get-NetRoute -AddressFamily IPv4 -PolicyStore $store | Where-Object {
                    $_.DestinationPrefix -in @('0.0.0.0/0','{{t.Prefix}}')
                } | ForEach-Object {
                    if ($null -eq $_.RouteMetric) {throw 'missing metric'}
                    @{Index=$_.InterfaceIndex;Prefix=$_.DestinationPrefix;Hop=$_.NextHop;Metric=$_.RouteMetric;Protocol=$_.Protocol.ToString();Store=$store}
                }
            })
            @{Metric=$metric.InterfaceMetric;Automatic=($metric.AutomaticMetric -eq 'Enabled');Ipv6=$v6.Enabled;
              Netbios=$nb.TcpipNetbiosOptions;Dhcp=[string]::IsNullOrWhiteSpace($static);Dns=@($dns.ServerAddresses);
              OutDns=@($out.ServerAddresses);Routes=$routes} | ConvertTo-Json -Depth 5 -Compress
            """);
        return JsonSerializer.Deserialize<RouteSnapshot>(text, RouteTransaction.Strict) ?? throw new InvalidDataException("基线为空");
    }

    internal static void Write(RouteTarget t, RouteChange change)
    {
        string cmd;
        if ((change.Add ?? change.Remove) is { } route)
        {
            var key = $"-InterfaceIndex $i -DestinationPrefix '{route.Prefix}' -NextHop '{route.Hop}' -PolicyStore {route.Store}";
            cmd = change.Add != null ? $"New-NetRoute {key} -RouteMetric {route.Metric} -Protocol {route.Protocol}" :
                $"Get-NetRoute {key} | Where-Object {{ $_.RouteMetric -eq {route.Metric} -and $_.Protocol -eq '{route.Protocol}' }} | Remove-NetRoute -Confirm:$false";
        }
        else if (change.Metric is int metric)
            cmd = "Set-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $o -PolicyStore ActiveStore " +
                (change.Automatic ? "-AutomaticMetric Enabled" : $"-AutomaticMetric Disabled -InterfaceMetric {metric}");
        else if (change.Dns != null)
            cmd = "Get-DnsClientServerAddress -AddressFamily IPv4 -InterfaceIndex $i | Set-DnsClientServerAddress " +
                (change.Dhcp ? "-ResetServerAddresses" : "-ServerAddresses @('" + string.Join("','", change.Dns) + "')");
        else if (change.Ipv6 is bool enabled)
            cmd = "$inner | " + (enabled ? "Enable" : "Disable") + "-NetAdapterBinding -ComponentID ms_tcpip6 -NoRestart -Confirm:$false";
        else if (change.Netbios is int nb)
            cmd = $$"""
                $result=Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'InterfaceIndex={{t.Inside}}' |
                    Invoke-CimMethod -MethodName SetTcpipNetbios -Arguments @{TcpipNetbiosOptions=[uint32]{{nb}}}
                if ($result.ReturnValue -notin @(0,1)) {throw 'NetBIOS failed'}
                """;
        else throw new InvalidDataException("未知分流操作");
        Run(t, cmd);
    }
}
