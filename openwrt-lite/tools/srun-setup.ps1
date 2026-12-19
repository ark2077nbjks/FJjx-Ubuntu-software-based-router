<#
  GrayRouter OpenWrt Lite · 电脑侧深澜(srun)认证填写助手
  ------------------------------------------------------------
  作用：
    1) 自动探测路由器地址（默认尝试 192.168.60.2 与 192.168.168.1，按本机网段优先）
    2) 读取并显示：路由器模式(AP/router)、WAN 接口 IPv4、是否已在线(HTTP 204 探测)、
       深澜配置是否已填写、自动认证开关、最近一次认证结果
    3) 交互式填写 学校门户(domain)、学号/账号(username)、运营商(user_type)、密码(不回显)
    4) 通过 SSH 调用路由器上的 `grayrouter-owrt srun set` 写入配置（密码经 stdin，不进命令行）
    5) router 模式下可立即测试登录（失败可再用 --auto 自动探测 acid/enc 重试），成功后询问开启自动认证

  用法（Windows PowerShell 5.1+，需要 Windows 自带 OpenSSH 客户端）：
    powershell -NoProfile -ExecutionPolicy Bypass -File srun-setup.ps1 -Key "D:\path\to\id_rsa_r4ac"

  可选参数：
    -Router 192.168.60.2     指定路由器地址（默认自动探测）
    -Key    <私钥路径>        SSH 私钥（不填则用 ssh-agent / 默认密钥）
    -User   root            SSH 用户名，默认 root
    -Port   22              SSH 端口，默认 22
    -Domain / -Username / -UserType   预先给出字段（未给出的才交互询问）
    -Password <明文>          非交互用（会留在命令行历史，日常请交互输入不回显）
    -Yes                      非交互：全部采用参数值，测试登录并开启自动认证
    -NoTest                   不执行登录测试

  说明：
    * 不会自动切 router 模式（切换会改 LAN 为 192.168.168.1 并可能失联），只在 AP 模式下提示。
    * 不保存任何本地临时文件，密码不回显、不打印。
    * 仅适用于已安装 OpenWrt Lite 0.2.0+ 的 R4AC（需要路由器端支持 srun set / srun check）。
#>
[CmdletBinding()]
param(
    [string]$Router = "",
    [string]$Key = "",
    [string]$User = "root",
    [int]$Port = 22,
    [string]$Domain = "",
    [string]$Username = "",
    [string]$UserType = "",
    [string]$Password = "",
    [switch]$Yes,
    [switch]$NoTest
)

# 注意：Windows PowerShell 5.1 下对原生命令用 2>&1 时，若 ErrorActionPreference=Stop 会把
# ssh 的 stderr 当成终止错误抛出，因此这里用 Continue，失败与否由退出码判断。
$ErrorActionPreference = "Continue"
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
try { $OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

$script:Router = ""
$script:SshArgs = @(
    "-o", "BatchMode=yes",
    "-o", "ConnectTimeout=6",
    "-o", "StrictHostKeyChecking=accept-new",
    "-o", "LogLevel=ERROR",
    "-p", "$Port"
)
if ($Key) { $script:SshArgs += @("-i", $Key) }

function Invoke-Remote {
    param([string]$Command, [string]$Stdin = $null)
    $target = "$User@$($script:Router)"
    $lines = $null
    if ($null -ne $Stdin) {
        $lines = $Stdin | & ssh @script:SshArgs $target $Command 2>&1
    } else {
        $lines = & ssh @script:SshArgs $target $Command 2>&1
    }
    $code = $LASTEXITCODE
    $clean = @()
    foreach ($l in $lines) {
        $t = "$l"
        if ($t -match '^Warning: Permanently added') { continue }
        if ($t -match '^\*\* ') { continue }
        if ($t -match '^PLINK|^@@@') { continue }
        $clean += $t
    }
    return [pscustomobject]@{ Out = ($clean -join "`n"); Code = $code }
}

function Parse-Check {
    param([string]$Text)
    $map = @{}
    $line = $null
    foreach ($l in ($Text -split "`n")) {
        if ($l -match '^CHECK\s+') { $line = $l.Trim(); break }
    }
    if (-not $line) { return $map }
    $body = $line -replace '^CHECK\s+', ''
    foreach ($tok in ($body -split '\s+')) {
        $i = $tok.IndexOf('=')
        if ($i -gt 0) {
            $map[$tok.Substring(0, $i)] = $tok.Substring($i + 1)
        }
    }
    return $map
}

function Find-Router {
    $candidates = @()
    if ($Router) {
        $candidates = @($Router)
    } else {
        $candidates = @("192.168.60.2", "192.168.168.1")
        $localIps = @()
        try {
            $localIps = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
                Select-Object -ExpandProperty IPAddress)
        } catch { }
        $ordered = @()
        foreach ($c in $candidates) {
            $prefix = ($c -split '\.')[0..2] -join '.'
            foreach ($ip in $localIps) {
                if ($ip.StartsWith($prefix + ".")) { $ordered += $c; break }
            }
        }
        foreach ($c in $candidates) { if ($ordered -notcontains $c) { $ordered += $c } }
        $candidates = $ordered
    }
    foreach ($h in $candidates) {
        $script:Router = $h
        $r = Invoke-Remote "grayrouter-owrt srun check"
        if ($r.Code -eq 0 -and $r.Out -match '(?m)^CHECK\s+') {
            return [pscustomobject]@{ Router = $h; Text = $r.Out }
        }
    }
    return $null
}

function Quote-Remote {
    param([string]$s)
    return "'" + ($s -replace "'", "'\''") + "'"
}

function Read-Default {
    param([string]$Prompt, [string]$Default = "")
    if ($Default) { $v = Read-Host "$Prompt [$Default]" }
    else { $v = Read-Host "$Prompt" }
    if ([string]::IsNullOrWhiteSpace($v)) { return $Default }
    return $v.Trim()
}

function Read-Secret {
    param([string]$Prompt)
    $sec = Read-Host $Prompt -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Show-Check {
    param([string]$Text)
    foreach ($l in ($Text -split "`n")) {
        if ($l -match '^CHECK\s+') { continue }
        if ($l.Trim()) { Write-Host $l }
    }
}

Write-Host ""
Write-Host "=== 深澜(srun)认证填写助手 · GrayRouter OpenWrt Lite ===" -ForegroundColor Cyan
Write-Host ""

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    Write-Host "错误：本机没有找到 ssh 命令（需要 Windows 10/11 自带的 OpenSSH 客户端）。" -ForegroundColor Red
    exit 1
}

Write-Host "正在探测路由器（192.168.60.2 / 192.168.168.1）..."
$found = Find-Router
if ($null -eq $found) {
    Write-Host ""
    Write-Host "错误：没有找到可管理的路由器。请检查：" -ForegroundColor Red
    Write-Host "  1) 电脑与路由器是否在同一网络（AP 模式应在 192.168.60.x，router 模式应在 192.168.168.x）"
    Write-Host "  2) SSH 密钥是否正确：本脚本应带 -Key 参数（R4AC 用 RSA 私钥，Dropbear 不接受 ed25519）"
    Write-Host "  3) 路由器是否在线，以及是否已安装 OpenWrt Lite 0.2.1+"
    exit 1
}
$script:Router = $found.Router
Write-Host "已检测到路由器: $($found.Router)" -ForegroundColor Green
Write-Host ""
$checkText = $found.Text
Show-Check $checkText
Write-Host ""
$st = Parse-Check $checkText
$mode = if ($st.ContainsKey('mode')) { $st['mode'] } else { "unknown" }
$cfgOk = ($st.ContainsKey('config') -and $st['config'] -eq 'ok')

if ($mode -eq 'ap') {
    Write-Host "提示：当前是 AP 模式（桥接），配置可以保存，但真正登录校园网需要 router 模式" -ForegroundColor Yellow
    Write-Host "      （现场把校园网线插到 R4AC 原 WAN 口，再执行 grayrouter-owrt router on）。" -ForegroundColor Yellow
    Write-Host ""
}

# ---------- 收集字段 ----------
$nonInteractive = $Yes.IsPresent
if ($nonInteractive) {
    if (-not $Domain -or -not $Username -or -not $UserType -or -not $Password) {
        Write-Host "错误：-Yes 非交互模式需要同时提供 -Domain -Username -UserType -Password" -ForegroundColor Red
        exit 2
    }
} else {
    Write-Host "---- 填写深澜账号信息（回车沿用方括号内的默认值）----"
    if (-not $Domain) {
        $Domain = Read-Default "学校深澜门户域名/IP (domain，全校相同)" $st['domain']
    }
    if (-not $Username) {
        $Username = Read-Default "学号 / 上网账号 (username)" $st['username']
    }
    if (-not $UserType) {
        $cur = ""
        if ($st.ContainsKey('usertype')) { $cur = $st['usertype'] }
        Write-Host "运营商 user_type:  1) cmcc 中国移动   2) cucc 中国联通   3) ctcc 中国电信   4) 其他"
        $defSel = "1"
        if ($cur -eq 'cucc') { $defSel = "2" }
        elseif ($cur -eq 'ctcc') { $defSel = "3" }
        elseif ($cur -and $cur -notin @('cmcc', 'cucc', 'ctcc')) { $defSel = "4" }
        $sel = Read-Default "请选择运营商" $defSel
        switch ($sel) {
            "1" { $UserType = "cmcc" }
            "2" { $UserType = "cucc" }
            "3" { $UserType = "ctcc" }
            "4" {
                $dt = ""
                if ($cur -and $cur -notin @('cmcc', 'cucc', 'ctcc')) { $dt = $cur }
                $UserType = Read-Default "请输入 user_type（按学校要求，如 cmcc / cucc / ctcc 或学校自定义值）" $dt
            }
            default { $UserType = $sel.Trim() }
        }
    }
    if (-not $Password) {
        $pw1 = Read-Secret "请输入校园网密码（不回显）"
        if ([string]::IsNullOrEmpty($pw1)) { Write-Host "密码为空，已取消（未改动路由器配置）。" -ForegroundColor Yellow; exit 1 }
        $pw2 = Read-Secret "请再输入一次确认"
        if ($pw1 -cne $pw2) { Write-Host "两次输入不一致，已取消（未改动路由器配置）。" -ForegroundColor Yellow; exit 1 }
        $Password = $pw1
        $pw1 = $null
        $pw2 = $null
    }
}

if ([string]::IsNullOrWhiteSpace($Domain) -or [string]::IsNullOrWhiteSpace($Username) -or
    [string]::IsNullOrWhiteSpace($UserType) -or [string]::IsNullOrEmpty($Password)) {
    Write-Host "错误：domain / username / user_type / password 都不能为空。" -ForegroundColor Red
    exit 2
}
if ($Password -match "[`r`n]") {
    Write-Host "错误：密码不能包含换行。" -ForegroundColor Red
    exit 2
}

Write-Host ""
Write-Host "即将写入：domain=$Domain  username=$Username  user_type=$UserType  password=******"
if (-not $nonInteractive) {
    $go = Read-Default "确认写入路由器？(Y/n)" "Y"
    if ($go -match '^(n|N|no|NO|否)$') { Write-Host "已取消，未改动配置。"; exit 0 }
}

Write-Host "正在写入配置（密码经 stdin 传输，不出现在命令行）..."
$remoteCmd = "grayrouter-owrt srun set --domain " + (Quote-Remote $Domain) +
             " --username " + (Quote-Remote $Username) +
             " --user-type " + (Quote-Remote $UserType) + " --password-stdin"
$res = Invoke-Remote $remoteCmd -Stdin $Password
$Password = $null
Write-Host $res.Out
if ($res.Code -ne 0) {
    Write-Host "错误：写入失败（返回码 $($res.Code)）。未改动路由器配置？请查看上面的输出。" -ForegroundColor Red
    exit 3
}
Write-Host ""

# 重新体检
$after = Invoke-Remote "grayrouter-owrt srun check"
Show-Check $after.Out
$st2 = Parse-Check $after.Out
$mode2 = if ($st2.ContainsKey('mode')) { $st2['mode'] } else { $mode }
Write-Host ""

function Enable-Auto {
    $r = Invoke-Remote "grayrouter-owrt srun auto on"
    Write-Host $r.Out
    return ($r.Code -eq 0)
}

function Try-Login {
    param([string]$Extra = "")
    Write-Host "正在测试登录（路由器执行 srun login$Extra --debug）..." -ForegroundColor Cyan
    $r = Invoke-Remote "grayrouter-owrt srun login --debug$Extra"
    Write-Host $r.Out
    return $r.Code
}

$loginOk = $false
$tested = $false
if ($mode2 -eq 'router' -and -not $NoTest.IsPresent) {
    $doTest = $true
    if (-not $nonInteractive) {
        $ans = Read-Default "现在用新配置测试登录一次？(Y/n)" "Y"
        if ($ans -match '^(n|N|no|NO|否)$') { $doTest = $false }
    }
    if ($doTest) {
        $tested = $true
        $rc = Try-Login ""
        if ($rc -eq 0) {
            $loginOk = $true
            Write-Host "登录成功！" -ForegroundColor Green
        } else {
            Write-Host "登录失败（返回码 $rc）。" -ForegroundColor Yellow
            Write-Host "常见原因：portal 域/运营商填错、密码错误、不在校园网内、或学校参数(acid/enc)不同。"
            Write-Host "详细输出在路由器 /tmp/grayrouter-srun.log（srun login --debug 会打印最近输出）。"
            $tryAuto = $true
            if (-not $nonInteractive) {
                $ans2 = Read-Default "要用自动探测 acid/enc 再试一次吗？(Y/n)" "Y"
                if ($ans2 -match '^(n|N|no|NO|否)$') { $tryAuto = $false }
            }
            if ($tryAuto) {
                $rc2 = Try-Login " --auto"
                if ($rc2 -eq 0) {
                    $loginOk = $true
                    Write-Host "用自动探测参数登录成功！" -ForegroundColor Green
                } else {
                    Write-Host "自动探测重试仍失败（返回码 $rc2）。配置已保存，可联系我排查。" -ForegroundColor Yellow
                }
            }
        }
    }
} elseif ($mode2 -eq 'router' -and $NoTest.IsPresent) {
    Write-Host "已按 -NoTest 跳过登录测试。可稍后在路由器执行：grayrouter-owrt srun login --debug" -ForegroundColor Yellow
} elseif ($mode2 -eq 'ap') {
    Write-Host "当前是 AP 模式：配置已保存，但不会也不能真正登录校园网。" -ForegroundColor Yellow
    Write-Host "真实验证需现场操作：校园网线插 R4AC 原 WAN 口 → grayrouter-owrt router on → 用 192.168.168.1 登录并 router confirm → srun login --debug"
} else {
    Write-Host "当前模式识别为 $mode2，跳过登录测试。" -ForegroundColor Yellow
}

# ---------- 询问开启自动认证 ----------
if ($mode2 -eq 'ap') {
    $autoAns = "Y"
    if (-not $nonInteractive) {
        $autoAns = Read-Default "是否先开启自动认证？（切到 router 模式并接入校园网后会自动登录；Y/n）" "Y"
    }
    if ($autoAns -notmatch '^(n|N|no|NO|否)$') {
        Write-Host ""
        [void](Enable-Auto)
    }
} elseif ($loginOk) {
    $autoAns = "Y"
    if (-not $nonInteractive) {
        $autoAns = Read-Default "登录成功。是否开启自动认证（开机自动登录 + 掉线重登，每 60 秒检查）？(Y/n)" "Y"
    }
    if ($autoAns -notmatch '^(n|N|no|NO|否)$') {
        Write-Host ""
        [void](Enable-Auto)
    }
} elseif ($tested -and -not $loginOk) {
    Write-Host "登录未成功，暂不开启自动认证。修好账号/参数后可随时：grayrouter-owrt srun auto on" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "===== 最终状态 =====" -ForegroundColor Cyan
$final = Invoke-Remote "grayrouter-owrt srun check"
Show-Check $final.Out
Write-Host ""
if ($mode2 -eq 'router' -and $tested -and $loginOk) {
    Write-Host "完成：已保存账号并登录成功。" -ForegroundColor Green
    exit 0
} elseif ($mode2 -eq 'ap') {
    Write-Host "完成：账号已保存（AP 模式下未做真实登录验证）。" -ForegroundColor Green
    exit 0
} elseif ($mode2 -eq 'router' -and $tested -and -not $loginOk) {
    Write-Host "配置已保存，但登录测试未成功，请按上面的提示排查。" -ForegroundColor Yellow
    exit 4
} else {
    Write-Host "完成：账号已保存。" -ForegroundColor Green
    exit 0
}
