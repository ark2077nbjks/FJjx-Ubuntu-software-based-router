#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'RescueTargets.ps1')

function Stop-WithGuidance {
    param([string]$Event, [string]$Cause, [string]$NextStep)
    Write-Host "发生了什么：$Event" -ForegroundColor Red
    Write-Host "可能原因：$Cause" -ForegroundColor Yellow
    Write-Host "怎么解决：$NextStep" -ForegroundColor Cyan
}

function Invoke-NativeChecked {
    param([Parameter(Mandatory = $true)][string]$Executable, [string[]]$Arguments = @())

    $output = @(& $Executable @Arguments 2>&1)
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) { throw "$Executable 退出码为 $exitCode。" }
    return $output
}

function Invoke-RescueStep {
    param([int]$Number, [string]$Label, [scriptblock]$Action)

    try {
        & $Action
        Write-Host "√ 第 $Number 步：$Label" -ForegroundColor Green
    }
    catch {
        $script:FailedSteps.Add($Number)
        Write-Host "× 第 $Number 步：$($_.Exception.Message)" -ForegroundColor Red
    }
}

function Get-HttpStatusCode {
    param([Parameter(Mandatory = $true)][string]$Url)

    $request = [System.Net.HttpWebRequest]::Create($Url)
    $request.AllowAutoRedirect = $false
    $request.Timeout = 5000
    try {
        $response = $request.GetResponse()
        try { return [int]$response.StatusCode }
        finally { $response.Close() }
    }
    catch [System.Net.WebException] {
        if ($null -ne $_.Exception.Response) {
            try { return [int]$_.Exception.Response.StatusCode }
            finally { $_.Exception.Response.Close() }
        }
        throw
    }
}

function Resolve-RouterIPv4 {
    param([Parameter(Mandatory = $true)][string[]]$Hosts)

    foreach ($hostName in $Hosts) {
        try {
            $addresses = [System.Net.Dns]::GetHostAddresses($hostName)
            $address = $addresses | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | Select-Object -First 1
            if ($address) { return $address.ToString() }
        }
        catch { }
    }
    return $null
}

$dataDirectory = Get-ApplicationDataDirectory -ScriptDirectory $PSScriptRoot
if (-not $dataDirectory) {
    Stop-WithGuidance '没有找到面板数据目录。' 'remote.json 不在救援工具旁边的 data 目录中。' '将救援工具放回发布目录，或确认应用 data 目录存在。'
    exit 1
}

$configPath = Join-Path $dataDirectory 'remote.json'
if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    Stop-WithGuidance '没有找到远端连接配置。' 'remote.json 不存在，或应用尚未保存软路由地址。' '在 NetPanel 的连接页保存软路由地址和端口后，再运行救援工具。'
    exit 1
}

try { $configuration = Read-RemoteConfiguration -Path $configPath }
catch {
    Stop-WithGuidance '无法读取远端连接配置。' 'remote.json 格式错误或 SSH 端口无效。' '在 NetPanel 的连接页检查地址和端口并重新保存。'
    exit 1
}

$remoteHosts = @(Get-ConfiguredRemoteHosts -Configuration $configuration)
if ($remoteHosts.Count -eq 0) {
    Stop-WithGuidance '配置中没有可用的软路由地址。' 'remote.json 中的地址不是有效 IPv4 地址或主机名。' '在 NetPanel 的连接页填写软路由地址并保存。'
    exit 1
}

try { $routerAddress = Resolve-RouterIPv4 -Hosts $remoteHosts }
catch { $routerAddress = $null }
if (-not $routerAddress) {
    Stop-WithGuidance '无法解析配置的软路由地址。' '地址格式错误，或当前 DNS 不可用。' '在 NetPanel 的连接页检查地址；也可使用软路由当前 IPv4 地址。'
    exit 1
}

try {
    $route = Find-NetRoute -RemoteIPAddress $routerAddress -ErrorAction Stop | Select-Object -First 1
    if (-not $route) { throw '没有到配置软路由的本机路由。' }
    $adapter = Get-NetAdapter -InterfaceIndex $route.InterfaceIndex -ErrorAction Stop
    if ($adapter.Status -ne 'Up') { throw '到配置软路由的网卡当前未连接。' }
}
catch {
    Stop-WithGuidance '无法确定通往软路由的本机网卡。' '系统没有到配置地址的活动路由。' '连接软路由所在的网络，再确认 NetPanel 保存的地址。'
    exit 1
}

try {
    $routesToRemove = @(
        Get-NetRoute -AddressFamily IPv4 -PolicyStore PersistentStore -ErrorAction Stop |
            Where-Object { $_.NextHop -eq $routerAddress -and $_.DestinationPrefix -ne '0.0.0.0/0' }
    )
    $dataProbeUrl = Get-CampusProbeUrl -DataDirectory $dataDirectory
}
catch {
    Stop-WithGuidance '无法读取将要恢复的持久路由。' '当前 Windows 网络路由配置不可读。' '检查管理员权限和 Windows 网络组件后重试。'
    exit 1
}

Write-Host 'GrayRouter 本机网络恢复' -ForegroundColor Cyan
Write-Host ("目标网卡：{0}（接口 {1}）" -f $adapter.Name, $adapter.InterfaceIndex)
Write-Host '只会处理通往已配置软路由的网卡及其持久路由。'
Write-Host '将删除的持久路由（仅网关指向已配置软路由的条目）：'
if ($routesToRemove.Count -eq 0) { Write-Host '  无' }
else { $routesToRemove | Select-Object DestinationPrefix, NextHop, InterfaceIndex | Format-Table -AutoSize }
Write-Host '操作会重置该网卡的 IPv4 跃点、DNS、IPv6 绑定和 NetBIOS，并短暂断网。'
if ((Read-Host '输入 YES 开始（默认取消）') -cne 'YES') {
    Write-Host '已取消，未修改网络。' -ForegroundColor Yellow
    exit 2
}

$script:FailedSteps = [System.Collections.Generic.List[int]]::new()
$backupPath = Join-Path $dataDirectory ("net-before-restore_{0}.txt" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$script:BackupSucceeded = $false
Invoke-RescueStep -Number 0 -Label '备份当前 Windows 网络配置' -Action {
    $dump = @(Invoke-NativeChecked -Executable 'netsh.exe' -Arguments @('dump'))
    if ($dump.Count -eq 0) { throw 'netsh 没有返回可保存的网络配置。' }
    $dump | Set-Content -LiteralPath $backupPath -Encoding UTF8 -ErrorAction Stop
    Write-Host "回滚命令：netsh -f `"$backupPath`"" -ForegroundColor DarkGray
    $script:BackupSucceeded = $true
}

if (-not $script:BackupSucceeded) {
    Write-Host '因备份失败，已跳过所有网络修改。' -ForegroundColor Yellow
}
else {
    $null = Invoke-RescueStep -Number 1 -Label '将目标网卡 IPv4 跃点设为自动' -Action {
        $null = Invoke-NativeChecked -Executable 'netsh.exe' -Arguments @('interface', 'ipv4', 'set', 'interface', "$($adapter.InterfaceIndex)", 'metric=automatic')
    }

    $null = Invoke-RescueStep -Number 2 -Label '删除网关指向软路由的持久路由' -Action {
        foreach ($persistentRoute in $routesToRemove) {
            Remove-NetRoute -DestinationPrefix $persistentRoute.DestinationPrefix `
                -InterfaceIndex $persistentRoute.InterfaceIndex -NextHop $routerAddress `
                -PolicyStore PersistentStore -Confirm:$false -ErrorAction Stop
        }
    }

    $null = Invoke-RescueStep -Number 3 -Label '重置目标网卡 DNS' -Action {
        Set-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex `
            -ResetServerAddresses -ErrorAction Stop
    }

    $null = Invoke-RescueStep -Number 4 -Label '启用目标网卡 IPv6 绑定' -Action {
        Enable-NetAdapterBinding -Name $adapter.Name -ComponentID 'ms_tcpip6' -ErrorAction Stop | Out-Null
    }

    $null = Invoke-RescueStep -Number 5 -Label '将目标网卡 NetBIOS 设为默认' -Action {
        $adapterConfig = Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration `
            -Filter "InterfaceIndex = $($adapter.InterfaceIndex)" -ErrorAction Stop
        if (-not $adapterConfig -or -not $adapterConfig.IPEnabled) { throw '目标网卡没有启用 IPv4。' }
        $result = Invoke-CimMethod -InputObject $adapterConfig -MethodName SetTcpipNetbios `
            -Arguments @{ TcpipNetbiosOptions = 0 } -ErrorAction Stop
        if ($result.ReturnValue -ne 0) { throw "NetBIOS 设置返回码为 $($result.ReturnValue)。" }
    }

    $null = Invoke-RescueStep -Number 6 -Label '清除项目分流状态和 DNS 守卫' -Action {
        $task = Get-ScheduledTask -TaskName 'NetPanel-DnsLeakGuard' -ErrorAction SilentlyContinue
        if ($task) { Unregister-ScheduledTask -InputObject $task -Confirm:$false -ErrorAction Stop }
        foreach ($fileName in @('routediv.json', 'fix-dns-leak.ps1')) {
            $path = Join-Path $dataDirectory $fileName
            if (Test-Path -LiteralPath $path -PathType Leaf) {
                Remove-Item -LiteralPath $path -Force -ErrorAction Stop
            }
        }
    }

    Write-Host '重启目标网卡会短暂断网。'
    $null = Invoke-RescueStep -Number 7 -Label '重启并轮询目标网卡状态' -Action {
        Restart-NetAdapter -InterfaceIndex $adapter.InterfaceIndex -Confirm:$false -ErrorAction Stop
        # S1 审查指出原脚本固定等待 6 秒。保留原等待上限，在网卡提前恢复时立即结束。
        $deadline = (Get-Date).AddSeconds(6)
        $adapterUp = $false
        do {
            Start-Sleep -Seconds 1
            $currentAdapter = Get-NetAdapter -InterfaceIndex $adapter.InterfaceIndex -ErrorAction SilentlyContinue
            if ($currentAdapter -and $currentAdapter.Status -eq 'Up') {
                $adapterUp = $true
                break
            }
        } while ((Get-Date) -lt $deadline)
        if (-not $adapterUp) { throw '目标网卡在原恢复等待窗口内没有恢复连接。' }
    }
}

Write-Host ''
Write-Host '================ 恢复后状态 ================' -ForegroundColor Cyan
try {
    Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
        Select-Object InterfaceAlias, NextHop, RouteMetric | Format-Table -AutoSize
    Get-DnsClientServerAddress -InterfaceIndex $adapter.InterfaceIndex -AddressFamily IPv4 -ErrorAction Stop |
        Select-Object InterfaceAlias, ServerAddresses | Format-Table -AutoSize
}
catch {
    $script:FailedSteps.Add(8)
    Write-Host "× 恢复后网络配置读取失败：$($_.Exception.Message)" -ForegroundColor Red
}

$routerReachable = $false
$probeStatus = 0
try {
    $routerReachable = Test-NetConnection -ComputerName $routerAddress -Port $configuration.Port `
        -InformationLevel Quiet -WarningAction SilentlyContinue -ErrorAction Stop
}
catch { }
try { $probeStatus = Get-HttpStatusCode -Url $dataProbeUrl }
catch { }

Write-Host ("到软路由 TCP 端口可达：{0}" -f [bool]$routerReachable)
Write-Host ("公共连通性探测 HTTP 状态：{0}" -f $(if ($probeStatus) { $probeStatus } else { '未知' }))
if ($FailedSteps.Count -eq 0 -and $routerReachable -and $probeStatus -eq 204) {
    Write-Host '√ 本机恢复步骤完成，软路由与 HTTP 204 均可达。' -ForegroundColor Green
    exit 0
}

Write-Host '× 未确认网络恢复完成。检查上方失败步骤、目标网卡和 HTTP 探测状态。' -ForegroundColor Yellow
exit 1
