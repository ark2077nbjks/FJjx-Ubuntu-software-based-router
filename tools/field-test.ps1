$ErrorActionPreference = 'Stop'

$apply = $false
foreach ($argument in $args) {
    if ($argument -eq '--apply') {
        $apply = $true
    }
    elseif ($argument -in @('--help', '-h')) {
        Write-Host '用法：powershell -NoProfile -File tools/field-test.ps1 [--apply]'
        Write-Host '默认只读；--apply 先验证救援通道，再逐项确认改动项。'
        exit 0
    }
    else {
        Write-Error '未知参数。仅支持 --apply 和 --help。'
        exit 2
    }
}

$script:Failures = 0
$script:Blocked = 0
$script:Skipped = 0
$script:Passed = 0
$script:RootDirectory = Split-Path -Path $PSScriptRoot -Parent
$script:RescueDirectory = Join-Path $script:RootDirectory 'Windowsfile/rescue'
$script:BatchFile = Join-Path $script:RescueDirectory '一键恢复网络.bat'
$script:RestoreFile = Join-Path $script:RescueDirectory '恢复网络默认.ps1'
$script:TargetHelpers = Join-Path $script:RescueDirectory 'RescueTargets.ps1'
$script:ResetSource = Join-Path $script:RootDirectory 'Windowsfile/src/MainWindow.xaml.cs'
$script:RescueFilesReady = (Test-Path -LiteralPath $script:BatchFile -PathType Leaf) -and
    (Test-Path -LiteralPath $script:RestoreFile -PathType Leaf) -and
    (Test-Path -LiteralPath $script:TargetHelpers -PathType Leaf)
$script:DataDirectory = $null
$script:RemoteConfiguration = $null
$script:RemoteHosts = @()
$script:SnapshotFile = $null

if (Test-Path -LiteralPath $script:TargetHelpers -PathType Leaf) {
    . $script:TargetHelpers
}

$dataCandidates = @(
    (Join-Path $script:RootDirectory 'data'),
    (Join-Path $script:RootDirectory 'Windowsfile/data'),
    (Join-Path $script:RootDirectory 'release-test/data'),
    (Join-Path $script:RootDirectory 'Windowsfile/release-test/data'),
    (Join-Path $script:RootDirectory 'Windowsfile/src/bin/Debug/data'),
    (Join-Path $script:RootDirectory 'Windowsfile/src/bin/Debug/net10.0-windows/data'),
    (Join-Path $script:RootDirectory 'Windowsfile/src/bin/Release/data'),
    (Join-Path $script:RootDirectory 'Windowsfile/src/bin/Release/net10.0-windows/data')
)
foreach ($candidate in $dataCandidates) {
    if (Test-Path -LiteralPath $candidate -PathType Container) {
        $script:DataDirectory = (Resolve-Path -LiteralPath $candidate).Path
        break
    }
}

if ($script:DataDirectory) {
    $remoteFile = Join-Path $script:DataDirectory 'remote.json'
    if (Test-Path -LiteralPath $remoteFile -PathType Leaf) {
        try {
            $script:RemoteConfiguration = Read-RemoteConfiguration -Path $remoteFile
            if ($script:RemoteConfiguration.User -match '^[A-Za-z_][A-Za-z0-9_.-]*$') {
                $script:RemoteHosts = @(Get-ConfiguredRemoteHosts -Configuration $script:RemoteConfiguration)
            }
        }
        catch {
            $script:RemoteConfiguration = $null
        }
    }
    $script:SnapshotFile = Join-Path $script:DataDirectory 'net-before-split.txt'
}

function Write-Result {
    param(
        [string]$Id,
        [string]$Name,
        [ValidateSet('通过', '失败', '跳过', '阻断')][string]$State,
        [string]$Evidence
    )

    Write-Host "| $Id | $Name | $State | $Evidence |"
    switch ($State) {
        '通过' { $script:Passed++ }
        '失败' { $script:Failures++ }
        '跳过' { $script:Skipped++ }
        '阻断' { $script:Blocked++ }
    }
}

function Confirm-Apply {
    param([string]$Prompt)

    $answer = Read-Host "$Prompt 输入 YES 执行，其他输入取消"
    return $answer -ceq 'YES'
}

function Test-InternetAndDns {
    $response = $null
    try {
        $addresses = [System.Net.Dns]::GetHostAddresses('www.baidu.com')
        if ($addresses.Count -eq 0) { return $false }

        $request = [System.Net.HttpWebRequest]::Create('https://www.baidu.com')
        $request.Timeout = 6000
        $request.AllowAutoRedirect = $true
        $response = $request.GetResponse()
        $statusCode = [int]$response.StatusCode
        return $statusCode -ge 200 -and $statusCode -lt 400
    }
    catch {
        return $false
    }
    finally {
        if ($response) { $response.Close() }
    }
}

function Test-RemoteRescueChannel {
    if (-not $script:RemoteConfiguration -or $script:RemoteHosts.Count -eq 0) { return $false }
    if ($script:RemoteConfiguration.Port -lt 1 -or $script:RemoteConfiguration.Port -gt 65535) { return $false }

    $ssh = Get-Command 'ssh.exe' -ErrorAction SilentlyContinue
    if (-not $ssh) { return $false }

    $remoteCommand = 'test -x /usr/local/bin/grayrouter-rescue.sh && test -x /usr/local/bin/grayrouter-panic.sh && test -x /usr/local/bin/grayrouter-restore-scripts.sh'
    foreach ($hostName in $script:RemoteHosts) {
        $arguments = @(
            '-o', 'BatchMode=yes',
            '-o', 'ConnectTimeout=4',
            '-o', 'NumberOfPasswordPrompts=0',
            '-o', 'StrictHostKeyChecking=yes',
            '-p', [string]$script:RemoteConfiguration.Port,
            "$($script:RemoteConfiguration.User)@$hostName",
            $remoteCommand
        )
        & $ssh.Source @arguments *> $null
        if ($LASTEXITCODE -eq 0) { return $true }
    }
    return $false
}

function Test-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-PostChangeConnectivity {
    if (Test-InternetAndDns) { return $true }
    Write-Host '发生了什么：改动后的外网或 DNS 检查失败。' -ForegroundColor Red
    Write-Host '可能原因：当前网络配置未恢复或上游暂不可用。' -ForegroundColor Yellow
    Write-Host '怎么解决：停止后续步骤，按屏幕给出的回滚路径恢复，再手动复查连通性。' -ForegroundColor Cyan
    return $false
}

function Invoke-ApplyResult {
    param([string]$Id, [string]$Name, [string]$Evidence, [scriptblock]$Action)

    if (Confirm-Apply $Name) {
        try {
            & $Action
            if ($LASTEXITCODE -ne 0 -and $null -ne $LASTEXITCODE) {
                throw "操作退出码为 $LASTEXITCODE。"
            }
            if (Test-PostChangeConnectivity) {
                Write-Result $Id $Name '通过' $Evidence
                return $true
            }
        }
        catch {
            Write-Host "执行失败：$($_.Exception.Message)" -ForegroundColor Red
        }
        Write-Result $Id $Name '失败' '操作失败或执行后外网/DNS 检查失败；已停止后续改动'
        return $false
    }

    Write-Result $Id $Name '跳过' '操作者取消'
    return $true
}

Write-Host '| ID | 验收项 | 状态 | 证据 |'
Write-Host '|---|---|---|---|'

$rescueChannelReady = $false
if ($script:RescueFilesReady) {
    $rescueChannelReady = Test-RemoteRescueChannel
}

$scheduledTask = Get-ScheduledTask -TaskName 'NetPanel-DnsLeakGuard' -ErrorAction SilentlyContinue
$snapshotExists = $script:SnapshotFile -and (Test-Path -LiteralPath $script:SnapshotFile -PathType Leaf)
$resetAvailable = $false
if (Test-Path -LiteralPath $script:ResetSource -PathType Leaf) {
    $resetAvailable = [bool](Select-String -LiteralPath $script:ResetSource -Pattern 'SoftResetNetwork' -Quiet)
}

$applyGateReady = $false
if ($apply) {
    $interactiveLocalSession = [Environment]::UserInteractive -and
        -not [Console]::IsInputRedirected -and
        -not (Test-Path variable:PSSenderInfo)
    $applyGateReady = $script:RescueFilesReady -and
        $rescueChannelReady -and
        $interactiveLocalSession -and
        (Test-Administrator) -and
        (Test-InternetAndDns)

    if ($applyGateReady) {
        Write-Host '# --apply 门槛：通过（管理员本机终端、救援工具、SSH rescue、外网与 DNS 均可用）'
    }
    else {
        Write-Host '# --apply 门槛：阻断（需本机管理员交互终端、完整救援工具、SSH rescue 和可用外网/DNS）'
    }
}

if (-not $script:RescueFilesReady) {
    Write-Result '4' '一键恢复网络与软路由 rescue 通道' '失败' '独立恢复工具、恢复脚本或救援目标探测文件缺失'
}
elseif (-not $rescueChannelReady) {
    if ($apply) {
        Write-Result '4' '一键恢复网络与软路由 rescue 通道' '阻断' 'StrictHostKeyChecking SSH 只读检查未能确认软路由救援入口'
    }
    else {
        Write-Result '4' '一键恢复网络与软路由 rescue 通道' '跳过' '本机工具存在；未配置可验证的 SSH rescue 通道'
    }
}
elseif (-not $apply) {
    Write-Result '4' '一键恢复网络与软路由 rescue 通道' '跳过' '独立恢复工具和 SSH rescue 可达；默认未执行'
}
elseif (-not $applyGateReady) {
    Write-Result '4' '一键恢复网络与软路由 rescue 通道' '阻断' '--apply 门槛未通过，未执行恢复工具'
}
else {
    $continueApply = Invoke-ApplyResult '4' '运行 Windows 一键恢复网络工具' '恢复工具退出码为 0，随后外网与 DNS 验证通过' {
        $process = Start-Process -FilePath $script:BatchFile -Wait -PassThru -ErrorAction Stop
        if ($process.ExitCode -ne 0) { throw "恢复工具退出码为 $($process.ExitCode)。" }
    }
}

if (-not $script:DataDirectory) {
    Write-Result '5' 'routediv.json 丢失后的 netsh 快照恢复' '阻断' '面板 data 目录不可定位'
}
elseif (-not $snapshotExists) {
    Write-Result '5' 'routediv.json 丢失后的 netsh 快照恢复' '跳过' '未发现待回放的分流前网络快照'
}
elseif (-not $apply) {
    Write-Result '5' 'routediv.json 丢失后的 netsh 快照恢复' '跳过' '快照存在；默认未回放网络配置'
}
elseif (-not $applyGateReady) {
    Write-Result '5' 'routediv.json 丢失后的 netsh 快照恢复' '阻断' '救援通道门槛未通过，未回放网络配置'
}
elseif ($continueApply -eq $false) {
    Write-Result '5' 'routediv.json 丢失后的 netsh 快照恢复' '阻断' '前项失败，为保护连接已停止后续改动'
}
else {
    $continueApply = Invoke-ApplyResult '5' '用 netsh 回放分流前全网配置快照' 'netsh 回放成功，随后外网与 DNS 验证通过' {
        & netsh.exe -f $script:SnapshotFile *> $null
        if ($LASTEXITCODE -ne 0) { throw "netsh 退出码为 $LASTEXITCODE。" }
    }
}

if (-not $resetAvailable) {
    Write-Result '5' '无恢复记录时的三级基础重置' '失败' '未找到 NetPanel 基础重置入口'
}
elseif (-not $apply) {
    Write-Result '5' '无恢复记录时的三级基础重置' '跳过' '源码包含基础重置入口；脚本无法安全代替面板确认流程'
}
else {
    Write-Result '5' '无恢复记录时的三级基础重置' '跳过' '基础重置须由 NetPanel 交互确认后执行，本脚本不代替面板触发'
}

if (-not $scheduledTask) {
    Write-Result '6' '计划任务自愈' '失败' 'NetPanel-DnsLeakGuard 未注册'
}
elseif ($scheduledTask.State -eq 'Disabled') {
    Write-Result '6' '计划任务自愈' '失败' 'NetPanel-DnsLeakGuard 已禁用'
}
elseif (-not $apply) {
    Write-Result '6' '计划任务自愈' '跳过' '任务已注册且未禁用；默认未触发'
}
elseif (-not $applyGateReady) {
    Write-Result '6' '计划任务自愈' '阻断' '救援通道门槛未通过，未触发计划任务'
}
elseif ($continueApply -eq $false) {
    Write-Result '6' '计划任务自愈' '阻断' '前项失败，为保护连接已停止后续改动'
}
else {
    $continueApply = Invoke-ApplyResult '6' '手动触发 NetPanel-DnsLeakGuard' '计划任务已启动，随后外网与 DNS 验证通过' {
        Start-ScheduledTask -InputObject $scheduledTask -ErrorAction Stop
    }
}

Write-Result '10' '新总览页真实数据显示' '跳过' '须在 NetPanel 中连接真机、目视核对实时数据；本脚本不启动面板'

Write-Host ''
Write-Host "通过：$script:Passed，失败：$script:Failures，跳过：$script:Skipped，阻断：$script:Blocked"
if ($script:Failures -gt 0 -or $script:Blocked -gt 0) { exit 1 }
exit 0
