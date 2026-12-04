$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'RescueTargets.ps1')
Write-Host '此工具通过 SSH 连接软路由；软路由完全断网时不可用。请到小主机本地键盘和显示器，按 DEPLOY.md 第 5 节执行救援步骤。' -ForegroundColor Yellow

function Stop-WithGuidance {
    param([string]$Event, [string]$Cause, [string]$NextStep)
    Write-Host "发生了什么：$Event" -ForegroundColor Red
    Write-Host "可能原因：$Cause" -ForegroundColor Yellow
    Write-Host "怎么解决：$NextStep" -ForegroundColor Cyan
}

$dataDirectory = Get-ApplicationDataDirectory -ScriptDirectory $PSScriptRoot
$configuration = [pscustomobject]@{ Host = ''; Hosts = ''; User = ''; Port = 22 }
$configurationLoaded = $false
$configPath = if ($dataDirectory) { Join-Path $dataDirectory 'remote.json' } else { '' }
if ($configPath -and (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    try {
        $configuration = Read-RemoteConfiguration -Path $configPath
        $configurationLoaded = $true
    }
    catch { }
}

try {
    $localAddresses = @(Get-LocalIPv4Addresses)
    $gateways = @(Get-DefaultGatewayAddresses)
    $neighbors = @(Get-NeighborAddresses)
    $candidates = @(Get-RescueCandidates -Configuration $configuration -Gateways $gateways -Neighbors $neighbors -LocalAddresses $localAddresses)
}
catch {
    Stop-WithGuidance '读取本机网络候选失败。' '无法访问 IPv4 地址、默认路由或 ARP 邻居表。' '检查 Windows 网络组件后重试，或在 NetPanel 的连接页填写软路由地址。'
    exit 1
}
if ($candidates.Count -eq 0) {
    Stop-WithGuidance '没有找到可供选择的软路由地址。' '配置地址、默认网关和 ARP 邻居表中都没有可用候选。' '接好本机与软路由之间的网线或热点，再检查 NetPanel 的连接配置。'
    exit 1
}

Write-Host '候选地址（只读取本机配置、网关和邻居表，尚未连接）：' -ForegroundColor Cyan
for ($index = 0; $index -lt $candidates.Count; $index++) {
    Write-Host ("  {0}. {1}" -f ($index + 1), $candidates[$index])
}

$selection = 0
if (-not [int]::TryParse((Read-Host '选择一个目标编号（默认取消）'), [ref]$selection) -or
    $selection -lt 1 -or $selection -gt $candidates.Count) {
    Write-Host '已取消，未连接任何目标。' -ForegroundColor Yellow
    exit 2
}

$account = [string]$configuration.User
if ($account -notmatch '^[A-Za-z_][A-Za-z0-9_.-]{0,31}\$?$') {
    $account = [string](Read-Host '输入 SSH 用户名（remote.json 未提供有效账号）')
    $account = $account.Trim()
}
if ($account -notmatch '^[A-Za-z_][A-Za-z0-9_.-]{0,31}\$?$') {
    Stop-WithGuidance '没有有效的 SSH 用户名。' 'remote.json 缺少账号，或输入的账号格式无效。' '输入有效的 Linux 用户名后重试，或在 NetPanel 的连接页保存账号。'
    exit 1
}

$port = $configuration.Port
if (-not $configurationLoaded) {
    $portInput = [string](Read-Host 'SSH 端口（默认 22）')
    $portInput = $portInput.Trim()
    if ($portInput) {
        $parsedPort = 0
        if (-not [int]::TryParse($portInput, [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535) {
            Stop-WithGuidance 'SSH 端口无效。' '配置文件不可用，且输入的端口不在有效范围内。' '输入 1 到 65535 之间的端口，或直接回车使用默认端口 22。'
            exit 1
        }
        $port = $parsedPort
    }
}

$hostName = $candidates[$selection - 1]
$target = '{0}@{1}:{2}' -f $account, $hostName, $port
if ((Read-Host "确认目标 $target？输入 YES 继续（默认取消）") -cne 'YES') {
    Write-Host '已取消，未连接任何目标。' -ForegroundColor Yellow
    exit 2
}

Write-Host ''
Write-Host '1. 查看服务、优化状态和启动模式' 
Write-Host '2. 重启网络服务' 
Write-Host '3. 回滚优化配置' 
Write-Host '4. 切换到路由模式' 
Write-Host '5. 切换到热点模式' 
Write-Host ''
$choice = Read-Host '选择操作（默认取消）'
$commands = @{
    '1' = 'systemctl --failed --no-legend --plain; echo ---; /usr/local/bin/grayrouter-opt.sh verify; echo ---; cat /etc/grayrouter/boot-mode'
    '2' = 'sudo systemctl restart NetworkManager'
    '3' = 'sudo /usr/local/bin/grayrouter-opt.sh rollback'
    '4' = 'sudo /usr/local/bin/router-up.sh'
    '5' = 'sudo /usr/local/bin/router-down.sh'
}
if (-not $commands.ContainsKey($choice)) {
    Write-Host '已取消，未连接任何目标。' -ForegroundColor Yellow
    exit 2
}

if ($choice -ne '1' -and (Read-Host '此操作会更改软路由网络，输入 YES 确认（默认取消）') -cne 'YES') {
    Write-Host '已取消，未连接任何目标。' -ForegroundColor Yellow
    exit 2
}

if (-not (Get-Command ssh.exe -ErrorAction SilentlyContinue)) {
    Stop-WithGuidance '本机找不到 ssh.exe。' 'Windows OpenSSH 客户端未安装或不在 PATH 中。' '在 Windows 设置中安装 OpenSSH 客户端后重试。'
    exit 1
}

Write-Host ("正在连接已确认的目标 {0}。认证将由 SSH 交互提示处理，不会尝试其他地址。" -f $target) -ForegroundColor Cyan
& ssh.exe -t -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new -p $port `
    ('{0}@{1}' -f $account, $hostName) $commands[$choice]
if ($LASTEXITCODE -ne 0) {
    Stop-WithGuidance "SSH 命令退出码为 $LASTEXITCODE。" '认证失败、目标暂不可达或远端命令执行失败。' '核对已确认的地址和账号，检查 SSH 连接，再按需要重新运行。'
    exit 1
}
