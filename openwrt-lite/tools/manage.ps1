<#
  GrayRouter OpenWrt Lite · 电脑侧中文组件管理器（小米 R4AC）
  ------------------------------------------------------------
  双击桌面「组件管理器.cmd」即可使用；也可命令行运行：
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\manage.ps1 -Key <私钥路径>

  功能（全中文菜单）：
    自动探测路由器（AP: 192.168.60.2 / router: 192.168.168.1），并精确检测系统是否为 OpenWrt
      （要求 /etc/openwrt_release 中 DISTRIB_ID=OpenWrt；横幅显示系统版本/架构与程序版本，不是 OpenWrt 则拒绝操作）
    组件存在性预检：每个操作前先检测所需组件是否已安装、overlay 空间是否够；缺组件时直接中文提示，不会硬执行报错
    【伪装组件】 安装/修复、开启(camo on)、关闭(camo off)、卸载
    【深澜认证组件】 安装/修复、填写账号（门户/学号/运营商/密码）、测试登录、开启/关闭自动认证、卸载
    【查看与维护】 全部状态、深澜日志、诊断、配置体检（账号/模式/网口/空间/内存够不够）、
                   更新 OpenWrt Lite（把路由器端更新到本电脑安装包版本，保留账号与配置）

  非交互用法（供自动化/测试）：
    -Action status | components | install-camo | remove-camo | camo-on | camo-off
            | install-srun | remove-srun | srun-check | srun-fill | srun-login
            | srun-auto-on | srun-auto-off | logs | diag | check-config | update
    -Action srun-fill 需同时给出 -Domain -Username -UserType -Password（或已保存默认值）。
    -Action update 需加 -Yes 确认；版本一致时需再加 -Force 才会重装/修复。
    -Action remove-srun 时加 -PurgeConfig 会同时删除路由器上的 srun.yaml 账号密码。
    -Yes 非交互确认（跳过交互式询问）。

  说明：
    * 安装/更新组件时会把本地 openwrt-lite 目录打包上传到路由器 /tmp/gr-pkg 再安装，用完即删；
      卸载组件由路由器上的总控脚本直接完成，不上传安装包。
    * 不会自动切换 router 模式，也不会修改 IP/Wi-Fi 等网络配置。
    * 密码只经 SSH 标准输入传给路由器，不进入命令行、不写入本地文件、不回显。
#>
[CmdletBinding()]
param(
    [string]$Router = "",
    [string]$Key = "",
    [string]$User = "root",
    [int]$Port = 22,
    [string]$PkgDir = "",
    [string]$Action = "",
    [string]$Domain = "",
    [string]$Username = "",
    [string]$UserType = "",
    [string]$Password = "",
    [switch]$PurgeConfig,
    [switch]$Force,
    [switch]$Yes,
    [switch]$NoTest
)

$ErrorActionPreference = "Continue"
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
try { $OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

if (-not $PkgDir) { $PkgDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path }
if (-not (Test-Path (Join-Path $PkgDir "install.sh"))) {
    Write-Host "错误：找不到 openwrt-lite 安装包目录（缺少 install.sh）：$PkgDir" -ForegroundColor Red
    Write-Host "      请在仓库的 openwrt-lite\tools 下运行本脚本，或用 -PkgDir 指定 openwrt-lite 目录。" -ForegroundColor Yellow
    exit 1
}
$PkgLeaf = Split-Path $PkgDir -Leaf

$script:LocalVersion = "unknown"
$verFile = Join-Path $PkgDir "VERSION"
if (Test-Path $verFile) {
    $lvRaw = Get-Content $verFile -Raw -ErrorAction SilentlyContinue
    if ($lvRaw) { $script:LocalVersion = $lvRaw.Trim() }
}

$script:Router = ""
$script:OsInfo = ""
$script:ProbeNotOpenWrt = $false
$script:SshArgs = @(
    "-o", "BatchMode=yes",
    "-o", "ConnectTimeout=6",
    "-o", "StrictHostKeyChecking=accept-new",
    "-o", "LogLevel=ERROR",
    "-p", "$Port"
)
if ($Key) {
    if (-not (Test-Path $Key)) { Write-Host "错误：找不到 SSH 私钥文件：$Key" -ForegroundColor Red; exit 1 }
    $script:SshArgs += @("-i", $Key)
}

function Invoke-Remote {
    param([string]$Command, [string]$Stdin = $null)
    $target = "$User@$($script:Router)"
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
        if ($t -match '^Pseudo-terminal will not be allocated') { continue }
        $clean += $t
    }
    return [pscustomobject]@{ Out = ($clean -join "`n"); Code = $code }
}

function Parse-Kv {
    param([string]$Text, [string]$Prefix = "COMPONENTS")
    $map = @{}
    foreach ($l in ($Text -split "`n")) {
        $t = $l.Trim()
        if ($t.StartsWith($Prefix + " ")) {
            $body = $t.Substring($Prefix.Length + 1)
            foreach ($tok in ($body -split '\s+')) {
                $i = $tok.IndexOf('=')
                if ($i -gt 0) { $map[$tok.Substring(0, $i)] = $tok.Substring($i + 1) }
            }
            break
        }
    }
    return $map
}

function Find-Router {
    $candidates = @()
    if ($Router) {
        $candidates = @($Router)
    } else {
        $baseList = @("192.168.60.2", "192.168.168.1")
        $localIps = @()
        try {
            $localIps = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
                Select-Object -ExpandProperty IPAddress)
        } catch { }
        $ordered = @()
        foreach ($c in $baseList) {
            $prefix = ($c -split '\.')[0..2] -join '.'
            foreach ($ip in $localIps) {
                if ($ip.StartsWith($prefix + ".")) { $ordered += $c; break }
            }
        }
        foreach ($c in $baseList) { if ($ordered -notcontains $c) { $ordered += $c } }
        $candidates = $ordered
    }
    foreach ($h in $candidates) {
        $script:Router = $h
        # 精确检测：读取 /etc/openwrt_release，必须 DISTRIB_ID='OpenWrt' 才算 OpenWrt 系统；
        # 顺带带回 DISTRIB_RELEASE / DISTRIB_REVISION / DISTRIB_ARCH 供横幅显示。
        $probeCmd = "if [ -r /etc/openwrt_release ]; then . /etc/openwrt_release 2>/dev/null; fi; if [ x`$DISTRIB_ID = xOpenWrt ]; then echo GR_PROBE_OK; printf 'GR_OS=%s,%s,%s\n' `$DISTRIB_RELEASE `$DISTRIB_REVISION `$DISTRIB_ARCH; else echo GR_NOT_OPENWRT; fi"
        $r = Invoke-Remote $probeCmd
        if ($r.Out -match 'GR_PROBE_OK') {
            $rel = ""; $rev = ""; $arch = ""
            if ($r.Out -match '(?m)^GR_OS=([^,\r\n]*),([^,\r\n]*),([^\r\n]*)') {
                $rel = $Matches[1].Trim(); $rev = $Matches[2].Trim(); $arch = $Matches[3].Trim()
            }
            $suffix = ""
            $detail = @()
            if ($rev) { $detail += $rev }
            if ($arch) { $detail += $arch }
            if ($detail.Count -gt 0) { $suffix = "（" + ($detail -join "，") + "）" }
            if ($rel) { $script:OsInfo = "OpenWrt $rel$suffix" } else { $script:OsInfo = "OpenWrt$suffix" }
            return $h
        }
        if ($r.Out -match 'GR_NOT_OPENWRT') { $script:ProbeNotOpenWrt = $true }
    }
    return $null
}

function Get-State {
    $cmd = "if [ -x /usr/sbin/grayrouter-owrt ]; then grayrouter-owrt component status; else echo 'COMPONENTS base=no camo=no camo_run=no srun=no srun_cfg=na srun_auto=off watch=off mode=unknown iface=- has_ipv4=no online=unknown ver=na'; echo '组件状态: 路由器上尚未安装 OpenWrt Lite 基础组件（或已全部卸载）'; fi"
    $r = Invoke-Remote $cmd
    $map = Parse-Kv -Text $r.Out -Prefix "COMPONENTS"
    if ($map.Count -eq 0) {
        $map = @{ base = 'no'; camo = 'no'; camo_run = 'no'; srun = 'no'; srun_cfg = 'na'; srun_auto = 'off'; watch = 'off'; mode = 'unknown'; iface = '-'; has_ipv4 = 'no'; online = 'unknown'; ver = 'na' }
        $txt = "组件状态: 未检测到组件管理接口（路由器上是旧版总控，或尚未安装 OpenWrt Lite）。请用菜单 u 更新/安装 OpenWrt Lite，或选菜单 1 / 5 安装对应组件（会一并升级到 v$($script:LocalVersion)）。"
        return [pscustomobject]@{ Map = $map; Text = $txt }
    }
    return [pscustomobject]@{ Map = $map; Text = $r.Out }
}

function Get-ModeCn {
    param([string]$m)
    if ($m -eq 'router') { return "router 路由模式" }
    if ($m -eq 'ap') { return "AP 桥接模式" }
    return "$m"
}

function Show-Banner {
    param($State)
    $m = $State.Map
    $camoTxt = "未安装"
    if ($m['camo'] -eq 'on') {
        if ($m['camo_run'] -eq 'on') { $camoTxt = "已安装 · 运行中" } else { $camoTxt = "已安装 · 未开启" }
    }
    $srunTxt = "未安装"
    if ($m['srun'] -eq 'on') {
        if ($m['srun_cfg'] -eq 'ok') { $srunTxt = "已安装 · 账号已填" } else { $srunTxt = "已安装 · 账号未填" }
    }
    $autoTxt = "未开启"; if ($m['srun_auto'] -eq 'on') { $autoTxt = "已开启" }
    $onlineTxt = "无法探测"
    if ($m['online'] -eq 'yes') { $onlineTxt = "在线（HTTP 204）" }
    elseif ($m['online'] -eq 'no') { $onlineTxt = "未在线" }

    $rv = "unknown"
    if ($m.ContainsKey('ver')) { $rv = $m['ver'] }
    $lv = $script:LocalVersion
    $rvt = Get-VersionText $rv
    $lvt = Get-VersionText $lv
    $verTxt = "路由器端 $rvt / 电脑安装包 $lvt"
    if ($lv -eq 'unknown') {
        $verTxt = "路由器端 $rvt / 电脑安装包 未知"
    } elseif (-not (Test-HasComponent $m 'base')) {
        $verTxt = "路由器端 未安装 / 电脑安装包 $lvt（菜单 u 可安装）"
    } elseif ($rv -eq 'unknown' -or $rv -eq 'na') {
        $verTxt = "路由器端 旧版/未知 / 电脑安装包 $lvt（菜单 u 可更新）"
    } elseif ($rv -ne $lv) {
        $verTxt = "路由器端 $rvt / 电脑安装包 $lvt（版本不一致，菜单 u 可更新）"
    } elseif ($lv -ne 'unknown') {
        $verTxt = "路由器端 v$rv / 电脑安装包 v$lv"
    }

    Write-Host "============================================================" -ForegroundColor DarkCyan
    Write-Host "  GrayRouter OpenWrt Lite 组件管理器 · 小米路由器 4A 百兆版（R4AC）" -ForegroundColor Cyan
    Write-Host "  路由器: $($script:Router)    当前模式: $(Get-ModeCn $m['mode'])" -ForegroundColor Gray
    if ($script:OsInfo) { Write-Host "  系统: $($script:OsInfo)    （检测通过：/etc/openwrt_release 中 DISTRIB_ID=OpenWrt）" -ForegroundColor Gray }
    Write-Host "  程序版本: $verTxt" -ForegroundColor Gray
    Write-Host "  伪装组件: $camoTxt      深澜认证组件: $srunTxt" -ForegroundColor Gray
    if ($m['srun'] -eq 'on') {
        Write-Host "  深澜自动认证: $autoTxt    接口: $($m['iface'])    IPv4: $($m['has_ipv4'])    联网探测: $onlineTxt" -ForegroundColor Gray
    }
    Write-Host "============================================================" -ForegroundColor DarkCyan
}

function Show-Menu {
    param($State)
    $hasCamo = $false; $hasSrun = $false
    if ($State -and $State.Map) {
        $hasCamo = ($State.Map['camo'] -eq 'on')
        $hasSrun = ($State.Map['srun'] -eq 'on')
    }
    $camoNeed = ""; $srunNeed = ""
    if (-not $hasCamo) { $camoNeed = "  ← 未安装（先选 1）" }
    if (-not $hasSrun) { $srunNeed = "  ← 未安装（先选 5）" }
    $camoBare = ""; $srunBare = ""
    if (-not $hasCamo) { $camoBare = "  ← 未安装" }
    if (-not $hasSrun) { $srunBare = "  ← 未安装" }

    Write-Host ""
    Write-Host "  【伪装组件】 UA2F 改明文 HTTP UA + TTL=128 + 随机 IPID + NTP 服务器/123 劫持" -ForegroundColor Yellow
    Write-Host "    1) 安装 / 修复 伪装组件      （从本电脑上传文件并安装，装完不自动开启）"
    Write-Host "    2) 开启伪装（camo on）      （UA2F + TTL + IPID + NTP 规则立即生效）$camoNeed"
    Write-Host "    3) 关闭伪装（camo off）     （停 UA2F、删规则、恢复 NTP 开关）$camoNeed"
    Write-Host "    4) 卸载伪装组件             （停止并删除 UA2F 程序/服务/配置与伪装规则）$camoBare"
    Write-Host ""
    Write-Host "  【深澜认证组件】 校园网 srun 认证（bitsrun，需 router 模式 + 校园网线插原 WAN 口）" -ForegroundColor Yellow
    Write-Host "    5) 安装 / 修复 深澜认证组件   （bitsrun + 值守服务 + 配置模板）"
    Write-Host "    6) 填写 / 修改 深澜账号       （学校门户、学号、运营商、密码）$srunNeed"
    Write-Host "    7) 测试深澜登录               （router 模式下执行 srun login --debug）$srunNeed"
    Write-Host "    8) 开启 / 关闭 自动认证       （开机自动登录 + 掉线重登，每 60 秒检查）$srunNeed"
    Write-Host "    9) 卸载深澜认证组件           （bitsrun/服务/日志；账号配置可选保留或删除）$srunBare"
    Write-Host ""
    Write-Host "  【查看与维护】" -ForegroundColor Yellow
    Write-Host "    s) 查看全部状态              l) 查看深澜最近日志"
    Write-Host "    c) 配置体检（配置够不够）    u) 更新 OpenWrt Lite（保留配置）"
    Write-Host "    d) 诊断信息（nft/UA2F/网络） 0) 退出"
    Write-Host ""
}

function Read-YesNo {
    param([string]$Prompt, [string]$Default = "Y")
    $suffix = if ($Default -eq "Y") { "(Y/n)" } else { "(y/N)" }
    $v = Read-Host "$Prompt $suffix"
    if ([string]::IsNullOrWhiteSpace($v)) { $v = $Default }
    return ($v -notmatch '^(n|N|no|NO|否)$')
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

function Quote-Remote {
    param([string]$s)
    return "'" + ($s -replace "'", "'\''") + "'"
}

function Pause-Menu {
    [void](Read-Host "`n按回车键返回主菜单")
}

# ---------- 安装包上传与组件安装 ----------

function Send-Package {
    $parent = Split-Path $PkgDir -Parent
    $tar = $null
    foreach ($cand in @("$env:SystemRoot\System32\tar.exe", "C:\Program Files\Git\usr\bin\tar.exe")) {
        if (Test-Path $cand) { $tar = $cand; break }
    }
    if (-not $tar) { $tar = (Get-Command tar -ErrorAction SilentlyContinue).Source }
    if (-not $tar) { throw "本机没有 tar 命令（Windows 10 1803+ 自带 tar.exe，或安装 Git for Windows）" }

    $tmp = Join-Path $env:TEMP ("gr-pkg-" + [Guid]::NewGuid().ToString("N") + ".tar.gz")
    & $tar -czf $tmp -C $parent $PkgLeaf 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $tmp)) { throw "本地打包失败（tar 返回码 $LASTEXITCODE）" }
    $sizeKb = [math]::Round((Get-Item $tmp).Length / 1KB)
    Write-Host "正在上传安装包（约 $sizeKb KB）到路由器 /tmp ..." -ForegroundColor Cyan

    [void](Invoke-Remote "rm -rf /tmp/gr-pkg /tmp/gr-pkg.tar.gz; mkdir -p /tmp/gr-pkg")

    $sshExe = (Get-Command ssh).Source
    $argList = @()
    foreach ($a in $script:SshArgs) {
        if ($a -match '[\s"]') { $argList += ('"' + ($a -replace '"', '\"') + '"') } else { $argList += $a }
    }
    $argList += "$User@$($script:Router)"
    $argList += "cat > /tmp/gr-pkg.tar.gz"

    $outFile = Join-Path $env:TEMP ("gr-up-" + [Guid]::NewGuid().ToString("N") + ".out")
    $errFile = Join-Path $env:TEMP ("gr-up-" + [Guid]::NewGuid().ToString("N") + ".err")
    $p = Start-Process -FilePath $sshExe -ArgumentList $argList -RedirectStandardInput $tmp -RedirectStandardOutput $outFile -RedirectStandardError $errFile -NoNewWindow -PassThru -Wait
    $upCode = $p.ExitCode
    $errTxt = ""
    if (Test-Path $errFile) { $errTxt = (Get-Content $errFile -Raw -ErrorAction SilentlyContinue) }
    Remove-Item $tmp, $outFile, $errFile -Force -ErrorAction SilentlyContinue
    if ($upCode -ne 0) { throw "上传安装包失败（ssh 返回码 $upCode）：$errTxt" }

    $r2 = Invoke-Remote "tar -xzf /tmp/gr-pkg.tar.gz -C /tmp/gr-pkg && rm -f /tmp/gr-pkg.tar.gz && test -f /tmp/gr-pkg/$PkgLeaf/install.sh && echo GR_UNPACK_OK"
    if ($r2.Out -notmatch 'GR_UNPACK_OK') { throw "路由器解包失败：$($r2.Out)" }
    return "/tmp/gr-pkg/$PkgLeaf"
}

function Install-Component {
    param([string]$Component)
    if (-not (Test-OverlaySpace -Components @($Component) -What "安装$(Get-ComponentCn $Component)")) { return 9 }
    try {
        $remotePkg = Send-Package
    } catch {
        Write-Host "错误：$($_.Exception.Message)" -ForegroundColor Red
        return 1
    }
    $nameCn = "全部组件（基础 + 伪装 + 深澜）"
    if ($Component -eq "camo") { $nameCn = "伪装组件" }
    elseif ($Component -eq "srun") { $nameCn = "深澜认证组件" }
    elseif ($Component -eq "base") { $nameCn = "基础组件" }
    Write-Host "正在安装/修复 $nameCn ..." -ForegroundColor Cyan
    $cmd = "sh $remotePkg/install.sh --component $Component --install-deps; rc=`$?; rm -rf /tmp/gr-pkg; exit `$rc"
    $r = Invoke-Remote $cmd
    Write-Host $r.Out
    if ($r.Code -eq 0) {
        Write-Host "$nameCn 安装完成。" -ForegroundColor Green
    } else {
        Write-Host "$nameCn 安装失败（返回码 $($r.Code)），请查看上面的输出。" -ForegroundColor Red
    }
    return $r.Code
}

function Remove-Component {
    param([string]$Component, [bool]$Purge)
    $stPre = Get-State
    if ($Component -eq "camo" -and -not (Test-HasComponent $stPre.Map "camo")) {
        Write-Host "伪装组件本来就未安装，无需卸载。" -ForegroundColor Yellow
        return 0
    }
    if ($Component -eq "srun" -and -not (Test-HasComponent $stPre.Map "srun") -and -not $Purge) {
        Write-Host "深澜认证组件本来就未安装，无需卸载（如要清理残留的 srun.yaml 账号配置，请加 -PurgeConfig）。" -ForegroundColor Yellow
        return 0
    }
    if ($Component -eq "base") {
        if ((Test-HasComponent $stPre.Map "camo") -or (Test-HasComponent $stPre.Map "srun")) {
            Write-Host "× 还有伪装组件或深澜认证组件未卸载，请先分别卸载后再卸载基础组件（或直接卸载全部组件）。" -ForegroundColor Yellow
            return 1
        }
    }
    $cmd = "if [ -x /usr/sbin/grayrouter-owrt ]; then grayrouter-owrt component remove $Component"
    if ($Purge) { $cmd += " --purge-config" }
    $cmd += "; else exit 127; fi"
    $r = Invoke-Remote $cmd
    if ($r.Code -eq 127) {
        # 总控脚本不存在（异常情况）：上传安装包，用 uninstall.sh 强制清理全部残留
        try {
            $remotePkg = Send-Package
            $u = "sh $remotePkg/uninstall.sh --component $Component --yes --force-all"
            if ($Purge) { $u += " --purge-config" }
            $r = Invoke-Remote "$u; rc=`$?; rm -rf /tmp/gr-pkg; exit `$rc"
        } catch {
            Write-Host "错误：$($_.Exception.Message)" -ForegroundColor Red
            return 1
        }
    } elseif ($r.Code -ne 0 -and $r.Out -match '用法: grayrouter-owrt') {
        # 路由器上的总控版本过旧（0.2.x），先升级到当前版本再卸载
        Write-Host "路由器上的总控脚本版本过旧（不支持组件卸载），先升级到当前版本再卸载..." -ForegroundColor Yellow
        $rc = Install-Component "all"
        if ($rc -ne 0) { return $rc }
        $r = Invoke-Remote $cmd
    }
    Write-Host $r.Out
    return $r.Code
}

# ---------- 深澜认证辅助 ----------

function Get-SrunCheck {
    $r = Invoke-Remote "if [ -x /usr/sbin/grayrouter-owrt ]; then grayrouter-owrt srun check; else echo 'CHECK mode=unknown'; fi"
    return [pscustomobject]@{ Map = (Parse-Kv -Text $r.Out -Prefix "CHECK"); Text = $r.Out }
}

function Show-SrunCheckText {
    param([string]$Text)
    foreach ($l in ($Text -split "`n")) {
        if ($l -match '^CHECK\s+') { continue }
        if ($l.Trim()) { Write-Host $l }
    }
}

function Test-SrunLogin {
    param([string]$Extra = "")
    Write-Host "正在测试深澜登录（路由器执行 srun login --debug$Extra）..." -ForegroundColor Cyan
    $r = Invoke-Remote "grayrouter-owrt srun login --debug$Extra"
    Write-Host $r.Out
    return $r.Code
}

function Enable-SrunAuto {
    $r = Invoke-Remote "grayrouter-owrt srun auto on"
    Write-Host $r.Out
    return ($r.Code -eq 0)
}

function Operator-Cn {
    param([string]$t)
    switch ($t) {
        "cmcc" { return "中国移动 (cmcc)" }
        "cucc" { return "中国联通 (cucc)" }
        "ctcc" { return "中国电信 (ctcc)" }
        "" { return "未填" }
        default { return "$t（学校自定义）" }
    }
}

function Set-SrunAccount {
    param([bool]$NonInteractive = $false)
    $st = Get-State
    if ($st.Map['base'] -ne 'on') {
        Write-Host "路由器上还没有安装基础组件，请先选菜单 5 安装深澜认证组件。" -ForegroundColor Yellow
        return 1
    }
    if ($st.Map['srun'] -ne 'on') {
        Write-Host "深澜认证组件未安装（菜单 5 可安装）。不会写入账号。" -ForegroundColor Yellow
        return 1
    }

    $chk = Get-SrunCheck
    $c = $chk.Map
    $curDomain = if ($c.ContainsKey('domain')) { $c['domain'] } else { "" }
    $curUser = if ($c.ContainsKey('username')) { $c['username'] } else { "" }
    $curType = if ($c.ContainsKey('usertype')) { $c['usertype'] } else { "" }
    $mode = if ($c.ContainsKey('mode')) { $c['mode'] } else { $st.Map['mode'] }

    if (-not $NonInteractive) {
        Write-Host ""
        Write-Host "================ 深澜认证怎么用（照着做即可） ================" -ForegroundColor Cyan
        Write-Host "  第 1 步  接线：把校园网网线插到路由器原来的 WAN 口（router 模式下是 eth0.2）"
        Write-Host "  第 2 步  切模式：现场执行  grayrouter-owrt router on  （LAN 会改为 192.168.168.1，"
        Write-Host "           180 秒内用 192.168.168.1 登录并执行  grayrouter-owrt router confirm）"
        Write-Host "  第 3 步  填账号：就是这里——学校深澜门户域名、学号/账号、运营商、密码"
        Write-Host "  第 4 步  测登录：回到菜单选 7「测试深澜登录」，成功后选 8「开启自动认证」"
        Write-Host "  小提示   填完可选菜单 c「配置体检」，检查配置够不够（账号/模式/网口/空间/内存）"
        Write-Host "  运营商可选：1) 中国移动 cmcc    2) 中国联通 cucc"
        Write-Host "              3) 中国电信 ctcc    4) 其他（学校自定义值，如 cmcc@xyw）"
        Write-Host "  ------------------------------------------------------------"
        Write-Host "  当前模式: $(Get-ModeCn $mode)" -ForegroundColor Yellow
        if ($mode -ne 'router') {
            Write-Host "  注意：现在是 AP 模式，只能保存配置，不能真正登录校园网；切 router 模式后才生效。" -ForegroundColor Yellow
        }
        Write-Host "  当前配置: 门户=$curDomain  学号=$curUser  运营商=$(Operator-Cn $curType)  密码=$(if ($c['config'] -eq 'ok') {'已设置'} else {'未设置'})"
        Write-Host "===============================================================" -ForegroundColor Cyan
        Write-Host ""
    }

    if ($NonInteractive) {
        if (-not $Domain -or -not $Username -or -not $UserType -or -not $Password) {
            Write-Host "错误：非交互填写需要同时提供 -Domain -Username -UserType -Password。" -ForegroundColor Red
            return 2
        }
    } else {
        if (-not $Domain) {
            $Domain = Read-Default "学校深澜门户域名/IP（domain，全校相同）" $curDomain
            if ($Domain -eq "www.msftconnecttest.com") {
                Write-Host "  提示：这是 bitsrun 示例默认值，请改成你学校的门户域名或 IP。" -ForegroundColor Yellow
            }
        }
        if (-not $Username) {
            $Username = Read-Default "学号 / 上网账号（username）" $curUser
        }
        if (-not $UserType) {
            Write-Host ""
            Write-Host "  请选择运营商 user_type："
            Write-Host "    1) 中国移动  cmcc"
            Write-Host "    2) 中国联通  cucc"
            Write-Host "    3) 中国电信  ctcc"
            Write-Host "    4) 其他（学校自定义值）"
            $defSel = "1"
            if ($curType -eq 'cucc') { $defSel = "2" }
            elseif ($curType -eq 'ctcc') { $defSel = "3" }
            elseif ($curType -and $curType -notin @('cmcc', 'cucc', 'ctcc')) { $defSel = "4" }
            $sel = Read-Default "  请输入序号或直接输入 user_type 值" $defSel
            switch ($sel) {
                "1" { $UserType = "cmcc" }
                "2" { $UserType = "cucc" }
                "3" { $UserType = "ctcc" }
                "4" {
                    $dt = ""
                    if ($curType -and $curType -notin @('cmcc', 'cucc', 'ctcc')) { $dt = $curType }
                    $UserType = Read-Default "  请输入 user_type（按学校要求填）" $dt
                }
                default { $UserType = $sel.Trim() }
            }
        }
        if (-not $Password) {
            $pw1 = Read-Secret "请输入校园网密码（不回显）"
            if ([string]::IsNullOrEmpty($pw1)) { Write-Host "密码为空，已取消（未改动路由器配置）。" -ForegroundColor Yellow; return 1 }
            $pw2 = Read-Secret "请再输入一次确认"
            if ($pw1 -cne $pw2) { Write-Host "两次输入不一致，已取消（未改动路由器配置）。" -ForegroundColor Yellow; return 1 }
            $Password = $pw1
            $pw1 = $null
            $pw2 = $null
        }
    }

    if ([string]::IsNullOrWhiteSpace($Domain) -or [string]::IsNullOrWhiteSpace($Username) -or
        [string]::IsNullOrWhiteSpace($UserType) -or [string]::IsNullOrEmpty($Password)) {
        Write-Host "错误：domain / username / user_type / password 都不能为空。" -ForegroundColor Red
        return 2
    }
    if ($Password -match "[`r`n]") { Write-Host "错误：密码不能包含换行。" -ForegroundColor Red; return 2 }

    if (-not $NonInteractive) {
        Write-Host ""
        Write-Host "即将写入：门户=$Domain  学号=$Username  运营商=$(Operator-Cn $UserType)  密码=******"
        if (-not (Read-YesNo "确认写入路由器？" "Y")) { Write-Host "已取消，未改动配置。"; return 0 }
    }

    Write-Host "正在写入配置（密码经 SSH 标准输入传输，不出现在命令行）..." -ForegroundColor Cyan
    $remoteCmd = "grayrouter-owrt srun set --domain " + (Quote-Remote $Domain) +
                 " --username " + (Quote-Remote $Username) +
                 " --user-type " + (Quote-Remote $UserType) + " --password-stdin"
    $res = Invoke-Remote $remoteCmd -Stdin $Password
    $Password = $null
    Write-Host $res.Out
    if ($res.Code -ne 0) {
        Write-Host "错误：写入失败（返回码 $($res.Code)）。" -ForegroundColor Red
        return 3
    }

    $after = Get-SrunCheck
    Show-SrunCheckText $after.Text
    $mode2 = if ($after.Map.ContainsKey('mode')) { $after.Map['mode'] } else { $mode }

    if ($NonInteractive) {
        Write-Host "完成：深澜账号已保存（未执行登录测试，也未改动自动认证开关）。" -ForegroundColor Green
        return 0
    }

    $loginOk = $false
    $tested = $false
    if ($mode2 -eq 'router' -and -not $NoTest) {
        if (Read-YesNo "现在用新配置测试登录一次？" "Y") {
            $tested = $true
            $rc = Test-SrunLogin ""
            if ($rc -eq 0) {
                $loginOk = $true
                Write-Host "登录成功！校园网已认证。" -ForegroundColor Green
            } else {
                Write-Host "登录失败（返回码 $rc）。" -ForegroundColor Yellow
                Write-Host "常见原因：门户域名/运营商填错、密码错误、不在校园网内、或学校参数(acid/enc)不同。"
                Write-Host "详细输出在路由器 /tmp/grayrouter-srun.log（可按菜单 l 查看日志）。"
                if (Read-YesNo "要用自动探测 acid/enc 再试一次吗？" "Y") {
                    $rc2 = Test-SrunLogin " --auto"
                    if ($rc2 -eq 0) {
                        $loginOk = $true
                        Write-Host "用自动探测参数登录成功！" -ForegroundColor Green
                    } else {
                        Write-Host "自动探测重试仍失败（返回码 $rc2）。配置已保存，可修正后再试。" -ForegroundColor Yellow
                    }
                }
            }
        }
    } elseif ($mode2 -eq 'ap') {
        Write-Host "当前是 AP 模式：配置已保存，但不会也不能真正登录校园网。" -ForegroundColor Yellow
        Write-Host "真实验证需现场：校园网线插原 WAN 口 → grayrouter-owrt router on → 登录 192.168.168.1 并 router confirm → 选菜单 7 测试登录。"
    }

    if ($mode2 -eq 'ap') {
        if (Read-YesNo "是否先开启自动认证？（切到 router 模式并接入校园网后会自动登录）" "Y") {
            [void](Enable-SrunAuto)
        }
    } elseif ($loginOk) {
        if (Read-YesNo "登录成功。是否开启自动认证（开机自动登录 + 掉线重登，每 60 秒检查）？" "Y") {
            [void](Enable-SrunAuto)
        }
    } else {
        Write-Host "未开启自动认证；确认能登录后可随时在菜单 8 开启。" -ForegroundColor Yellow
    }
    return 0
}

function Show-Logs {
    $cmd = "echo '--- 最近一次认证结果 ---'; cat /tmp/grayrouter-srun.last 2>/dev/null || echo '(暂无记录)'; echo; echo '--- 认证输出（最近 30 行，已脱敏）---'; if [ -f /tmp/grayrouter-srun.log ]; then sed -e 's/password.*/password: ******/g' -e 's/passwd.*/passwd: ******/g' /tmp/grayrouter-srun.log | tail -n 30; else echo '(暂无输出日志)'; fi; echo; echo '--- 自动守护日志（最近 15 行）---'; tail -n 15 /tmp/grayrouter-srun-watch.log 2>/dev/null || echo '(暂无守护日志)'"
    $r = Invoke-Remote $cmd
    $txt = $r.Out -replace '(?i)(password\s*[:=]\s*)\S+', '$1******'
    Write-Host $txt
}

# ---------- 组件存在性预检 / 配置体检 / 更新（0.4.0） ----------

function Test-HasComponent {
    param($Map, [string]$Name)
    if ($null -eq $Map) { return $false }
    switch ($Name) {
        "base" { return ($Map['base'] -eq 'on') }
        "camo" { return ($Map['camo'] -eq 'on') }
        "srun" { return ($Map['srun'] -eq 'on') }
        default { return $false }
    }
}

function Get-ComponentCn {
    param([string]$Name)
    switch ($Name) {
        "base" { return "基础组件" }
        "camo" { return "伪装组件" }
        "srun" { return "深澜认证组件" }
        "all"  { return "全部组件（基础 + 伪装 + 深澜）" }
        default { return "$Name" }
    }
}

function Get-VersionText {
    param([string]$v)
    if (-not $v -or $v -eq 'unknown' -or $v -eq 'na') { return "旧版/未知" }
    if ($v -match '^[vV]') { return $v }
    return "v$v"
}

function Show-MissingHint {
    param([string]$Name, [string]$What = "")
    $tail = ""
    if ($What) { $tail = "，无法执行「$What」" }
    switch ($Name) {
        "base" {
            Write-Host "× 路由器尚未安装 OpenWrt Lite 基础组件$tail。" -ForegroundColor Yellow
            Write-Host "  → 请先选菜单 u「更新 OpenWrt Lite」（未安装时会自动安装全部组件），或选 1 / 5 单独安装。" -ForegroundColor Yellow
        }
        "camo" {
            Write-Host "× 伪装组件未安装$tail。" -ForegroundColor Yellow
            Write-Host "  → 请先选菜单 1「安装 / 修复 伪装组件」，装完再执行本操作。" -ForegroundColor Yellow
        }
        "srun" {
            Write-Host "× 深澜认证组件未安装$tail。" -ForegroundColor Yellow
            Write-Host "  → 请先选菜单 5「安装 / 修复 深澜认证组件」，装完再执行本操作。" -ForegroundColor Yellow
        }
    }
}

function Assert-Component {
    param([string]$Name, [string]$What = "")
    $st = Get-State
    if (Test-HasComponent $st.Map $Name) { return $true }
    Show-MissingHint -Name $Name -What $What
    return $false
}

function Get-OverlayInfo {
    $r = Invoke-Remote "df -k /overlay 2>/dev/null | awk 'NR==2{print `$2, `$3, `$4}'"
    $t = ($r.Out -replace "`r", "").Trim()
    $parts = @($t -split '\s+')
    if ($parts.Count -ge 3 -and $parts[0] -match '^\d+$' -and $parts[1] -match '^\d+$' -and $parts[2] -match '^\d+$') {
        return [pscustomobject]@{ TotalKb = [int64]$parts[0]; UsedKb = [int64]$parts[1]; FreeKb = [int64]$parts[2] }
    }
    return $null
}

function Get-MemAvailableKb {
    $r = Invoke-Remote "awk '/^MemAvailable:/{print `$2}' /proc/meminfo 2>/dev/null"
    $t = ($r.Out -replace "`r", "").Trim()
    if ($t -match '^\d+$') { return [int64]$t }
    return $null
}

function Get-ComponentNeedKb {
    param([string[]]$Components)
    $sum = 0
    foreach ($c in $Components) {
        switch ($c) {
            "base" { $sum += 300 }
            "camo" { $sum += 1000 }
            "srun" { $sum += 3300 }
            "all"  { $sum += 4200 }
            default { $sum += 300 }
        }
    }
    if ($sum -le 0) { $sum = 300 }
    return $sum
}

function Get-UpdateNeedKb {
    # 更新时：已安装组件是原位覆盖（旧文件备份很小），只需少量余量；未安装组件按全新安装算
    param([string[]]$Components, $Map)
    $sum = 0
    foreach ($c in $Components) {
        if ($c -eq 'all') { $sum += 4200; continue }
        if (Test-HasComponent $Map $c) { $sum += 200; continue }
        switch ($c) {
            "base" { $sum += 300 }
            "camo" { $sum += 1000 }
            "srun" { $sum += 3300 }
            default { $sum += 300 }
        }
    }
    if ($sum -le 0) { $sum = 200 }
    return $sum
}

function Format-Mb {
    param([int64]$Kb)
    return ("{0:0.0} MB" -f ($Kb / 1024.0))
}

function Test-OverlaySpace {
    param([string[]]$Components, [string]$What = "安装", [int64]$NeedKb = 0)
    $ov = Get-OverlayInfo
    if ($null -eq $ov) { return $true }
    $need = $NeedKb
    if ($need -le 0) { $need = Get-ComponentNeedKb $Components }
    if ($ov.FreeKb -lt $need) {
        Write-Host "× 路由器 overlay 空间不够，无法$What：约需 $(Format-Mb $need)，当前只剩 $(Format-Mb $ov.FreeKb)。" -ForegroundColor Red
        Write-Host "  → 请先卸载不用的组件（菜单 4 / 9），清理路由器上的旧日志后再试。" -ForegroundColor Yellow
        return $false
    }
    return $true
}

function Test-SrunReady {
    param([string]$What = "深澜认证")
    $st = Get-State
    if (-not (Test-HasComponent $st.Map "srun")) {
        Show-MissingHint -Name "srun" -What $What
        return $null
    }
    $chk = Get-SrunCheck
    if ($chk.Map['config'] -ne 'ok') {
        Write-Host "× 深澜账号还没填完整，无法$What。" -ForegroundColor Yellow
        Write-Host "  → 请先选菜单 6「填写 / 修改 深澜账号」（门户、学号、运营商、密码）。" -ForegroundColor Yellow
        return $null
    }
    return [pscustomobject]@{ State = $st; Check = $chk }
}

function Show-Readiness {
    $st = Get-State
    $m = $st.Map
    $chk = Get-SrunCheck
    $c = $chk.Map
    $ov = Get-OverlayInfo
    $memKb = Get-MemAvailableKb
    $remoteVer = "unknown"
    if ($m.ContainsKey('ver')) { $remoteVer = $m['ver'] }
    $localVer = $script:LocalVersion

    Write-Host ""
    Write-Host "================= 配置体检（检测配置够不够） =================" -ForegroundColor Cyan
    Write-Host "  路由器: $($script:Router)    系统: $($script:OsInfo)" -ForegroundColor Gray
    Write-Host "  程序版本: 路由器端 $(Get-VersionText $remoteVer) / 电脑安装包 $(Get-VersionText $localVer)" -ForegroundColor Gray
    Write-Host "  ------------------------------------------------------------"

    $lack = @()
    $warns = @()

    # 1. 系统
    Write-Host "  [通过] 系统是 OpenWrt（$($script:OsInfo)）" -ForegroundColor Green

    # 2. 基础组件
    if (Test-HasComponent $m 'base') {
        Write-Host "  [通过] 基础组件已安装" -ForegroundColor Green
    } else {
        Write-Host "  [不足] 基础组件未安装：路由器上没有总控脚本" -ForegroundColor Red
        Write-Host "         修复：选菜单 u 更新/安装 OpenWrt Lite（未安装时会安装全部组件）" -ForegroundColor Yellow
        $lack += "基础组件未安装"
    }

    # 3. 伪装组件（可选，不影响深澜登录）
    if (Test-HasComponent $m 'camo') {
        if ($m['camo_run'] -eq 'on') {
            Write-Host "  [通过] 伪装组件已安装并运行中（camo on）" -ForegroundColor Green
        } else {
            Write-Host "  [警告] 伪装组件已安装但未开启（camo off）；需要伪装时选菜单 2 开启" -ForegroundColor Yellow
            $warns += "伪装组件未开启"
        }
    } else {
        Write-Host "  [提示] 伪装组件未安装（可选项，不影响深澜认证；需要时选菜单 1 安装）" -ForegroundColor DarkGray
    }

    # 4. 深澜认证组件
    $hasSrun = Test-HasComponent $m 'srun'
    if ($hasSrun) {
        Write-Host "  [通过] 深澜认证组件已安装" -ForegroundColor Green
    } else {
        Write-Host "  [不足] 深澜认证组件未安装：无法做校园网认证" -ForegroundColor Red
        Write-Host "         修复：选菜单 5 安装/修复 深澜认证组件" -ForegroundColor Yellow
        $lack += "深澜认证组件未安装"
    }

    # 5. 深澜账号配置
    if ($hasSrun) {
        if ($c['config'] -eq 'ok') {
            $dom = ""; $usr = ""; $typ = ""
            if ($c.ContainsKey('domain')) { $dom = $c['domain'] }
            if ($c.ContainsKey('username')) { $usr = $c['username'] }
            if ($c.ContainsKey('usertype')) { $typ = $c['usertype'] }
            if ($dom -eq 'www.msftconnecttest.com') {
                Write-Host "  [不足] 深澜账号：门户还是示例默认值 www.msftconnecttest.com（未改成学校门户）" -ForegroundColor Red
                Write-Host "         修复：选菜单 6 重新填写学校深澜门户域名/IP" -ForegroundColor Yellow
                $lack += "门户仍是示例默认值"
            } else {
                Write-Host "  [通过] 深澜账号已填完整：门户 $dom / 学号 $usr / 运营商 $(Operator-Cn $typ) / 密码已设置" -ForegroundColor Green
            }
        } else {
            $miss = ""
            if ($chk.Text -match '配置\s*:\s*未完成（(.+?)）') { $miss = $Matches[1] }
            if (-not $miss) { $miss = "domain / username / password 未填全" }
            Write-Host "  [不足] 深澜账号未填完整：$miss" -ForegroundColor Red
            Write-Host "         修复：选菜单 6 填写深澜账号（学校门户、学号、运营商、密码）" -ForegroundColor Yellow
            $lack += "深澜账号未填完整（$miss）"
        }
    } else {
        Write-Host "  [提示] 深澜账号：组件未安装，未检查" -ForegroundColor DarkGray
    }

    # 6. 运行模式
    if ($m['mode'] -eq 'router') {
        Write-Host "  [通过] 当前是 router 路由模式（可以做校园网认证）" -ForegroundColor Green
    } else {
        Write-Host "  [不足] 当前是 $(Get-ModeCn $m['mode'])：AP 桥接模式只能保存配置，不能登录校园网" -ForegroundColor Red
        Write-Host "         修复：现场把校园网线插原 WAN 口 → grayrouter-owrt router on → 180 秒内用 192.168.168.1 登录并 router confirm" -ForegroundColor Yellow
        $lack += "不是 router 模式"
    }

    # 7. 认证接口 IPv4
    $iface = $m['iface']
    if ($m['has_ipv4'] -eq 'yes') {
        Write-Host "  [通过] 认证接口 $iface 已取得 IPv4" -ForegroundColor Green
    } else {
        Write-Host "  [不足] 认证接口 $iface 没有 IPv4（校园网未接入 / 不是 DHCP / 网线未插好）" -ForegroundColor Red
        Write-Host "         修复：确认校园网网线插在路由器原 WAN 口；router 模式下用 ifstatus wan 检查" -ForegroundColor Yellow
        $lack += "接口 $iface 没有 IPv4"
    }

    # 8. 联网状态（提示，不作为「够不够」的硬条件）
    if ($m['online'] -eq 'yes') {
        Write-Host "  [通过] 联网探测：已在线（HTTP 204），当前已通过认证" -ForegroundColor Green
    } elseif ($m['has_ipv4'] -eq 'yes') {
        Write-Host "  [提示] 联网探测：尚未在线（HTTP 未返回 204），需要登录校园网后才通" -ForegroundColor Gray
    } else {
        Write-Host "  [提示] 联网探测：接口无 IPv4，无法探测" -ForegroundColor DarkGray
    }

    # 9. 自动认证（建议项）
    if ($hasSrun) {
        if ($m['srun_auto'] -eq 'on') {
            if ($m['watch'] -eq 'on') {
                Write-Host "  [通过] 自动认证已开启（开机自动登录 + 掉线重登，守护进程运行中）" -ForegroundColor Green
            } else {
                Write-Host "  [警告] 自动认证已开启，但守护进程未运行（可先选菜单 8 关闭，再选菜单 8 开启）" -ForegroundColor Yellow
                $warns += "自动认证守护进程未运行"
            }
        } else {
            Write-Host "  [警告] 自动认证未开启：断线后不会自动重登（确认能登录后建议选菜单 8 开启）" -ForegroundColor Yellow
            $warns += "自动认证未开启"
        }
    }

    # 10. 存储空间
    if ($null -ne $ov) {
        $freeMb = Format-Mb $ov.FreeKb
        if ($ov.FreeKb -lt 1024) {
            Write-Host "  [警告] 存储空间：overlay 已用 $(Format-Mb $ov.UsedKb) / 共 $(Format-Mb $ov.TotalKb)，仅剩 $freeMb（不足 1 MB，后续安装/更新可能失败）" -ForegroundColor Yellow
            $warns += "overlay 剩余不足 1MB"
        } else {
            Write-Host "  [通过] 存储空间：overlay 已用 $(Format-Mb $ov.UsedKb) / 共 $(Format-Mb $ov.TotalKb)，剩余 $freeMb" -ForegroundColor Green
        }
    }

    # 11. 内存
    if ($null -ne $memKb) {
        if ($memKb -lt 10240) {
            Write-Host "  [警告] 内存：可用 $(Format-Mb $memKb)（低于 10 MB；登录时需临时解压 bitsrun 约 9.4MB，可能偏紧）" -ForegroundColor Yellow
            $warns += "可用内存偏低"
        } else {
            Write-Host "  [通过] 内存：可用 $(Format-Mb $memKb)" -ForegroundColor Green
        }
    }

    # 12. 版本一致性
    if (-not (Test-HasComponent $m 'base')) {
        Write-Host "  [提示] 程序版本：基础组件未安装" -ForegroundColor DarkGray
    } elseif ($remoteVer -eq 'unknown' -or $remoteVer -eq 'na') {
        Write-Host "  [警告] 路由器端没有版本记录（旧版安装）；可用菜单 u 更新到 $(Get-VersionText $localVer)" -ForegroundColor Yellow
        $warns += "路由器端为旧版，可更新"
    } elseif ($localVer -ne 'unknown' -and $remoteVer -ne $localVer) {
        Write-Host "  [警告] 版本不一致：路由器端 $(Get-VersionText $remoteVer)，电脑安装包 $(Get-VersionText $localVer)（建议选菜单 u 更新，保留配置）" -ForegroundColor Yellow
        $warns += "路由器端与安装包版本不一致"
    } else {
        Write-Host "  [通过] 程序版本一致：$(Get-VersionText $localVer)" -ForegroundColor Green
    }

    Write-Host "  ------------------------------------------------------------"
    if ($lack.Count -eq 0) {
        Write-Host "  结论：配置足够，可以登录校园网。" -ForegroundColor Green
        if ($m['online'] -ne 'yes') {
            Write-Host "        下一步：选菜单 7 测试深澜登录；成功后选菜单 8 开启自动认证。" -ForegroundColor Cyan
        }
        if ($warns.Count -gt 0) {
            Write-Host "        另有 $($warns.Count) 项提醒（不影响登录）：$($warns -join '；')" -ForegroundColor Yellow
        }
        return 0
    }
    Write-Host "  结论：配置还不够，共缺 $($lack.Count) 项：$($lack -join '；')" -ForegroundColor Red
    Write-Host "        请按上面每项后面的「修复」提示处理，改完后重新选菜单 c 体检。" -ForegroundColor Yellow
    return 1
}

function Update-RouterLite {
    param([bool]$NonInteractive = $false)
    $st = Get-State
    $m = $st.Map
    $localVer = $script:LocalVersion
    $remoteVer = "unknown"
    if ($m.ContainsKey('ver')) { $remoteVer = $m['ver'] }

    Write-Host ""
    Write-Host "================= 更新 OpenWrt Lite（保留配置） =================" -ForegroundColor Cyan
    Write-Host "  路由器: $($script:Router)（$($script:OsInfo)）"
    Write-Host "  路由器端版本: $(Get-VersionText $remoteVer)    电脑安装包版本: $(Get-VersionText $localVer)"

    if ($localVer -eq 'unknown' -or $localVer -eq 'na') {
        Write-Host "× 本电脑的安装包缺少 VERSION 文件（或未随仓库更新），无法确定要更新到的版本：$PkgDir" -ForegroundColor Red
        Write-Host "  → 请先在仓库目录执行 git pull 更新安装包。" -ForegroundColor Yellow
        return 1
    }

    $baseOn = Test-HasComponent $m 'base'
    $camoOn = Test-HasComponent $m 'camo'
    $srunOn = Test-HasComponent $m 'srun'
    $wasCamoRun = ($m['camo_run'] -eq 'on')
    $wasAuto = ($m['srun_auto'] -eq 'on')
    $wasWatch = ($m['watch'] -eq 'on')

    $comps = @()
    if ($camoOn) { $comps += "camo" }
    if ($srunOn) { $comps += "srun" }
    if (-not $baseOn -and $comps.Count -eq 0) {
        $comps = @("all")
        Write-Host "  状态：路由器上尚未安装 OpenWrt Lite，将全新安装全部组件（基础 + 伪装 + 深澜）。" -ForegroundColor Yellow
    } elseif ($comps.Count -eq 0) {
        $comps = @("base")
        Write-Host "  状态：只安装了基础组件，本次只更新基础组件。"
    } else {
        $names = @()
        foreach ($x in $comps) { $names += (Get-ComponentCn $x) }
        Write-Host "  状态：将更新 $($names -join ' + ')（会自动带上基础组件）。"
    }
    Write-Host "  保留：深澜账号配置 srun.yaml、基础配置 config；旧程序文件备份到 /etc/grayrouter-owrt/backup-install-*。"
    Write-Host "  说明：不会改动网络 / IP / Wi-Fi / 模式（当前 $(Get-ModeCn $m['mode'])）。"

    $sameVer = (($remoteVer -ne 'unknown') -and ($remoteVer -ne 'na') -and ($remoteVer -eq $localVer))
    $downgrade = $false
    if (-not $sameVer -and $remoteVer -ne 'unknown' -and $remoteVer -ne 'na') {
        if (($remoteVer -match '^\d+(\.\d+)*$') -and ($localVer -match '^\d+(\.\d+)*$')) {
            try {
                $rv = [version]$remoteVer
                $lv = [version]$localVer
                if ($lv -lt $rv) { $downgrade = $true }
            } catch { }
        }
    }

    if ($sameVer) {
        Write-Host "  版本一致：路由器端已经是 v$localVer。" -ForegroundColor Green
    }
    if ($downgrade) {
        Write-Host "  警告：电脑安装包（$(Get-VersionText $localVer)）比路由器上的（$(Get-VersionText $remoteVer)）更旧，" -ForegroundColor Yellow
        Write-Host "        直接覆盖会把路由器降级；请先在本电脑仓库目录执行 git pull 更新安装包。"
    }

    if ($NonInteractive) {
        if (-not $Yes) {
            Write-Host "非交互更新需要加 -Yes 确认；本次未做改动。" -ForegroundColor Yellow
            return 0
        }
        if ($sameVer -and -not $Force) {
            Write-Host "已是最新版本（v$localVer），未做改动。需要强制重装/修复请加 -Force。" -ForegroundColor Green
            return 0
        }
        if ($downgrade -and -not $Force) {
            Write-Host "安装包比路由器端旧，已取消（未做改动）。确认要降级请加 -Force。" -ForegroundColor Yellow
            return 0
        }
    } else {
        if ($sameVer) {
            if (-not (Read-YesNo "仍要重装/修复一遍（覆盖程序文件、保留配置）吗？" "N")) {
                Write-Host "已取消，未做改动。"
                return 0
            }
        }
        if ($downgrade) {
            if (-not (Read-YesNo "仍要降级覆盖吗？" "N")) { Write-Host "已取消，未做改动。"; return 0 }
        }
        if (-not $Yes) {
            if (-not (Read-YesNo "开始更新？（保留账号与配置，不会改网络）" "Y")) {
                Write-Host "已取消，未做改动。"
                return 0
            }
        }
    }

    $updateNeed = Get-UpdateNeedKb -Components $comps -Map $m
    if (-not (Test-OverlaySpace -Components $comps -What "更新" -NeedKb $updateNeed)) { return 1 }

    try {
        $remotePkg = Send-Package
    } catch {
        Write-Host "错误：$($_.Exception.Message)" -ForegroundColor Red
        return 1
    }
    $compNames = @()
    foreach ($x in $comps) { $compNames += (Get-ComponentCn $x) }
    Write-Host "正在更新：$($compNames -join ' + ') → $(Get-VersionText $localVer) ..." -ForegroundColor Cyan
    $scriptTxt = "ok=1; "
    foreach ($x in $comps) {
        $scriptTxt += "echo '--- install --component $x ---'; sh $remotePkg/install.sh --component $x --install-deps || ok=0; "
    }
    $scriptTxt += "rm -rf /tmp/gr-pkg; if [ `$ok = 1 ]; then echo GR_UPDATE_OK; else exit 1; fi"
    $r = Invoke-Remote $scriptTxt
    Write-Host $r.Out
    if ($r.Code -ne 0 -or $r.Out -notmatch 'GR_UPDATE_OK') {
        Write-Host "× 更新失败（返回码 $($r.Code)）。旧程序文件备份在路由器 /etc/grayrouter-owrt/backup-install-*/，可查看上面的输出。" -ForegroundColor Red
        return 1
    }

    # 更新后：恢复此前正在运行的伪装层 / 自动认证守护
    $after = Get-State
    $am = $after.Map
    if ($wasCamoRun -and $am['camo_run'] -ne 'on') {
        Write-Host "更新后伪装层未在运行，正在用新程序重新开启（camo on）..." -ForegroundColor Yellow
        $rc = Invoke-Remote "grayrouter-owrt camo on"
        Write-Host $rc.Out
        $after = Get-State
        $am = $after.Map
    }
    if ($wasAuto -and $wasWatch -and $am['watch'] -ne 'on') {
        Write-Host "更新后自动认证守护未运行，正在重启 grayrouter-srun 服务..." -ForegroundColor Yellow
        [void](Invoke-Remote "/etc/init.d/grayrouter-srun restart")
        $after = Get-State
        $am = $after.Map
    }

    $newVer = "unknown"
    if ($am.ContainsKey('ver')) { $newVer = $am['ver'] }
    Write-Host "  ------------------------------------------------------------"
    if ($newVer -eq $localVer) {
        Write-Host "更新完成：路由器端 OpenWrt Lite 已更新到 v$newVer（配置与账号已保留）。" -ForegroundColor Green
        if ($am['srun'] -eq 'on') {
            $cfgTxt = "账号未填"
            if ($am['srun_cfg'] -eq 'ok') { $cfgTxt = "账号已填（srun.yaml 保留）" }
            Write-Host "  深澜：$cfgTxt；自动认证 auto=$($am['srun_auto'])，守护进程 watch=$($am['watch'])" -ForegroundColor Gray
        }
        if ($am['camo'] -eq 'on') {
            Write-Host "  伪装：$(if ($am['camo_run'] -eq 'on') {'运行中'} else {'已安装未开启'})" -ForegroundColor Gray
        }
        Write-Host "  当前模式：$(Get-ModeCn $am['mode'])；建议选菜单 c 做一次配置体检。" -ForegroundColor Gray
        return 0
    }
    Write-Host "更新命令已执行，但路由器端版本显示为 $(Get-VersionText $newVer)（预期 $(Get-VersionText $localVer)）。" -ForegroundColor Yellow
    Write-Host "请选菜单 s 查看状态，或选菜单 d 查看诊断。" -ForegroundColor Yellow
    return 0
}

# ============================ 入口 ============================

Write-Host ""
Write-Host "=== GrayRouter OpenWrt Lite 组件管理器（小米 R4AC）===" -ForegroundColor Cyan
Write-Host ""

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    Write-Host "错误：本机没有找到 ssh 命令（需要 Windows 10/11 自带的 OpenSSH 客户端）。" -ForegroundColor Red
    exit 1
}

Write-Host "正在探测路由器（192.168.60.2 / 192.168.168.1）..."
$found = Find-Router
if ($null -eq $found) {
    Write-Host ""
    Write-Host "错误：没有找到可管理的 OpenWrt 路由器。请检查：" -ForegroundColor Red
    Write-Host "  1) 电脑与路由器是否在同一网络（AP 模式在 192.168.60.x；router 模式在 192.168.168.x）"
    Write-Host "  2) SSH 私钥是否正确（R4AC 的 Dropbear 不接受 ed25519，需用 RSA 私钥）"
    Write-Host "  3) 路由器是否在线；可用 -Router 指定地址"
    if ($script:ProbeNotOpenWrt) {
        Write-Host "  4) 目标设备有响应，但系统不是 OpenWrt（精确检测要求 /etc/openwrt_release 中 DISTRIB_ID='OpenWrt'），已拒绝操作" -ForegroundColor Yellow
    } else {
        Write-Host "  4) 或目标设备不是 OpenWrt（精确检测要求 /etc/openwrt_release 中 DISTRIB_ID='OpenWrt'）"
    }
    exit 1
}
$script:Router = $found
Write-Host "已连接路由器: $found" -ForegroundColor Green

# ---------- 非交互动作模式 ----------
if ($Action) {
    $act = $Action.Trim().ToLower()
    $stBefore = Get-State
    Show-Banner $stBefore
    Write-Host ""
    $exitCode = 0
    switch ($act) {
        "status" {
            if (-not (Test-HasComponent $stBefore.Map "base")) {
                Show-MissingHint -Name "base" -What "查看状态"
                $exitCode = 1
            } else {
                $r = Invoke-Remote "grayrouter-owrt status"
                Write-Host $r.Out
                $exitCode = $r.Code
            }
        }
        "components" {
            $s = Get-State
            Write-Host $s.Text
            if (-not (Test-HasComponent $s.Map "base")) { $exitCode = 1 }
        }
        "install-camo" { $exitCode = Install-Component "camo" }
        "install-srun" { $exitCode = Install-Component "srun" }
        "remove-camo" { $exitCode = Remove-Component "camo" $false }
        "remove-srun" { $exitCode = Remove-Component "srun" ($PurgeConfig.IsPresent) }
        "camo-on" {
            if (-not (Assert-Component "camo" "开启伪装")) {
                $exitCode = 1
            } else {
                $r = Invoke-Remote "grayrouter-owrt camo on"
                Write-Host $r.Out; $exitCode = $r.Code
            }
        }
        "camo-off" {
            if (-not (Test-HasComponent $stBefore.Map "camo")) {
                Write-Host "伪装组件未安装，本来就没有开启伪装，无需关闭。" -ForegroundColor Yellow
                $exitCode = 0
            } else {
                $r = Invoke-Remote "grayrouter-owrt camo off"
                Write-Host $r.Out; $exitCode = $r.Code
            }
        }
        "srun-check" {
            if (-not (Test-HasComponent $stBefore.Map "srun")) {
                Show-MissingHint -Name "srun" -What "深澜体检"
                $exitCode = 1
            } else {
                $chk = Get-SrunCheck
                Write-Host $chk.Text
            }
        }
        "srun-fill" { $exitCode = Set-SrunAccount -NonInteractive $true }
        "srun-login" {
            $pre = Test-SrunReady "测试深澜登录"
            if ($null -eq $pre) {
                $exitCode = 1
            } elseif ($pre.State.Map['mode'] -ne 'router') {
                Write-Host "× 当前是 $(Get-ModeCn $pre.State.Map['mode'])，不能真正登录校园网。" -ForegroundColor Yellow
                Write-Host "  → 请现场把校园网线插原 WAN 口，切到 router 模式（180 秒内用 192.168.168.1 登录并执行 router confirm）后再测试。" -ForegroundColor Yellow
                $exitCode = 1
            } else {
                $r = Invoke-Remote "grayrouter-owrt srun login --debug"
                Write-Host $r.Out; $exitCode = $r.Code
            }
        }
        "srun-auto-on" {
            $pre = Test-SrunReady "开启自动认证"
            if ($null -eq $pre) {
                $exitCode = 1
            } else {
                $r = Invoke-Remote "grayrouter-owrt srun auto on"
                Write-Host $r.Out; $exitCode = $r.Code
            }
        }
        "srun-auto-off" {
            if (-not (Test-HasComponent $stBefore.Map "srun")) {
                Write-Host "深澜认证组件未安装，自动认证也没有开启，无需关闭。" -ForegroundColor Yellow
                $exitCode = 0
            } else {
                $r = Invoke-Remote "grayrouter-owrt srun auto off"
                Write-Host $r.Out; $exitCode = $r.Code
            }
        }
        "logs" {
            if (-not (Test-HasComponent $stBefore.Map "srun")) {
                Write-Host "提示：深澜认证组件未安装，通常没有认证日志；下面显示路由器上残留的日志（如有）。" -ForegroundColor Yellow
            }
            Show-Logs
        }
        "diag" {
            if (-not (Test-HasComponent $stBefore.Map "base")) {
                Show-MissingHint -Name "base" -What "查看诊断信息"
                $exitCode = 1
            } else {
                $r = Invoke-Remote "grayrouter-owrt diag"
                Write-Host $r.Out
                $exitCode = $r.Code
            }
        }
        "check-config" { $exitCode = Show-Readiness }
        "update" { $exitCode = Update-RouterLite -NonInteractive $true }
        default {
            Write-Host "错误：未知的 -Action 值：$Action" -ForegroundColor Red
            Write-Host "可用：status components install-camo remove-camo camo-on camo-off install-srun remove-srun srun-check srun-fill srun-login srun-auto-on srun-auto-off logs diag check-config update"
            $exitCode = 2
        }
    }
    exit $exitCode
}

# ---------- 交互式中文菜单 ----------
$st = Get-State
Show-Banner $st
if (-not (Test-HasComponent $st.Map "base")) {
    Write-Host "提示：路由器上还没有安装 OpenWrt Lite 组件。可选菜单 u 安装全部组件，或选 1 / 5 单独安装。" -ForegroundColor Yellow
}
$running = $true
while ($running) {
    Show-Menu $st
    $sel = Read-Host "请输入菜单编号/字母"
    if ($null -eq $sel) { break }
    $sel = $sel.Trim().ToLower()
    if ($sel -in @("0", "q", "exit", "退出")) { break }
    if ($sel -eq "") { continue }

    switch ($sel) {
        "1" {
            $rc = Install-Component "camo"
            if ($rc -eq 0) {
                if ($Yes -or (Read-YesNo "伪装组件已安装。现在开启伪装层（camo on）吗？" "Y")) {
                    $r = Invoke-Remote "grayrouter-owrt camo on"
                    Write-Host $r.Out
                }
            }
            Pause-Menu
        }
        "2" {
            if ($st.Map['camo'] -ne 'on') {
                Show-MissingHint -Name "camo" -What "开启伪装"
            } else {
                $r = Invoke-Remote "grayrouter-owrt camo on"
                Write-Host $r.Out
                if ($r.Code -ne 0) { Write-Host "开启失败：请查看上面的输出，或选菜单 d 查看诊断。" -ForegroundColor Yellow }
            }
            Pause-Menu
        }
        "3" {
            if ($st.Map['camo'] -ne 'on') {
                Write-Host "伪装组件未安装，本来就没有开启伪装，无需关闭。" -ForegroundColor Yellow
            } else {
                $r = Invoke-Remote "grayrouter-owrt camo off"
                Write-Host $r.Out
            }
            Pause-Menu
        }
        "4" {
            if ($st.Map['camo'] -ne 'on') {
                Write-Host "伪装组件本来就未安装，无需卸载。" -ForegroundColor Yellow
            } else {
                Write-Host ""
                Write-Host "将卸载【伪装组件】：停止并删除 UA2F 程序/服务/配置，删除 4 张伪装 nft 表，恢复 NTP 服务开关。" -ForegroundColor Yellow
                Write-Host "会保留：基础组件与深澜认证组件（不影响已填的校园网账号）。"
                if (-not $Yes -and -not (Read-YesNo "确认卸载伪装组件？" "N")) {
                    Write-Host "已取消。"
                } else {
                    [void](Remove-Component "camo" $false)
                }
            }
            Pause-Menu
        }
        "5" {
            $rc = Install-Component "srun"
            if ($rc -eq 0) {
                $s = Get-State
                if ($s.Map['srun_cfg'] -eq 'ok' -and -not $Yes) {
                    Write-Host "深澜认证组件已安装，且检测到已保存的账号配置。" -ForegroundColor Green
                    Write-Host "可选菜单 c 做「配置体检」，或选菜单 7 测试登录。" -ForegroundColor Cyan
                } elseif ($s.Map['srun_cfg'] -ne 'ok') {
                    Write-Host "接下来请选菜单 6 填写深澜账号（学校门户、学号、运营商、密码）。" -ForegroundColor Yellow
                }
            }
            Pause-Menu
        }
        "6" {
            [void](Set-SrunAccount -NonInteractive $false)
            Pause-Menu
        }
        "7" {
            if ($st.Map['srun'] -ne 'on') {
                Show-MissingHint -Name "srun" -What "测试深澜登录"
            } elseif ($st.Map['srun_cfg'] -ne 'ok') {
                Write-Host "× 深澜账号还没填完整，请先选菜单 6 填写。" -ForegroundColor Yellow
            } elseif ($st.Map['mode'] -ne 'router') {
                Write-Host "当前是 $(Get-ModeCn $st.Map['mode'])，不能真正登录校园网。" -ForegroundColor Yellow
                Write-Host "请现场把校园网线插到路由器原 WAN 口，切到 router 模式，并在 180 秒内用 192.168.168.1 登录后 router confirm。"
            } else {
                $rc = Test-SrunLogin ""
                if ($rc -eq 0) {
                    Write-Host "登录成功！校园网已认证。" -ForegroundColor Green
                } else {
                    Write-Host "登录失败（返回码 $rc）。常见原因：门户/运营商填错、密码错误、不在校园网内、或学校 acid/enc 参数不同。" -ForegroundColor Yellow
                    if (Read-YesNo "要用自动探测 acid/enc 再试一次吗？" "Y") {
                        $rc2 = Test-SrunLogin " --auto"
                        if ($rc2 -eq 0) { Write-Host "用自动探测参数登录成功！" -ForegroundColor Green }
                        else { Write-Host "自动探测重试仍失败（返回码 $rc2）。可用菜单 l 看日志。" -ForegroundColor Yellow }
                    }
                }
            }
            Pause-Menu
        }
        "8" {
            if ($st.Map['srun'] -ne 'on') {
                Show-MissingHint -Name "srun" -What "开关自动认证"
            } else {
                $isOn = ($st.Map['srun_auto'] -eq 'on')
                if ($isOn) {
                    if ($Yes -or (Read-YesNo "当前自动认证已开启。要关闭吗？" "Y")) {
                        $r = Invoke-Remote "grayrouter-owrt srun auto off"
                        Write-Host $r.Out
                    } else { Write-Host "保持开启。" }
                } else {
                    if ($st.Map['srun_cfg'] -ne 'ok') {
                        Write-Host "× 深澜账号还没填完整，无法开启自动认证；请先选菜单 6 填写。" -ForegroundColor Yellow
                    } else {
                        Write-Host "开启后：设备开机自动登录；仅 router 模式且 WAN 有 IPv4 时，每 60 秒检查一次是否在线，掉线自动重登。"
                        if ($Yes -or (Read-YesNo "确认开启自动认证？" "Y")) {
                            [void](Enable-SrunAuto)
                        } else { Write-Host "未开启。" }
                    }
                }
            }
            Pause-Menu
        }
        "9" {
            if ($st.Map['srun'] -ne 'on') {
                Write-Host "深澜认证组件本来就未安装，无需卸载。" -ForegroundColor Yellow
                Write-Host "（如果只想删除残留的账号配置 srun.yaml，可运行：manage.ps1 -Action remove-srun -PurgeConfig -Yes）" -ForegroundColor Gray
            } else {
                Write-Host ""
                Write-Host "将卸载【深澜认证组件】：删除 bitsrun 压缩程序、grayrouter-srun 值守服务与运行日志。" -ForegroundColor Yellow
                if (-not $Yes -and -not (Read-YesNo "确认卸载深澜认证组件？" "N")) {
                    Write-Host "已取消。"
                } else {
                    $purge = $false
                    if ($PurgeConfig) {
                        $purge = $true
                    } elseif (-not $Yes) {
                        Write-Host "路由器上保存的深澜账号配置（/etc/grayrouter-owrt/srun.yaml，含密码）要一并删除吗？" -ForegroundColor Yellow
                        Write-Host "  选 N（默认）= 保留账号配置，以后重装组件可直接继续用；选 Y = 删除账号密码。"
                        $purge = Read-YesNo "一并删除账号配置？" "N"
                    }
                    [void](Remove-Component "srun" $purge)
                }
            }
            Pause-Menu
        }
        "c" {
            Write-Host ""
            [void](Show-Readiness)
            Pause-Menu
        }
        "u" {
            [void](Update-RouterLite -NonInteractive $false)
            Pause-Menu
        }
        "s" {
            Write-Host ""
            if (-not (Test-HasComponent $st.Map "base")) {
                Show-MissingHint -Name "base" -What "查看全部状态"
                Write-Host ""
                Write-Host $st.Text
            } else {
                $r = Invoke-Remote "grayrouter-owrt status"
                Write-Host $r.Out
                Write-Host ""
                $s2 = Get-State
                Write-Host $s2.Text
            }
            Pause-Menu
        }
        "l" {
            Write-Host ""
            if ($st.Map['srun'] -ne 'on') {
                Write-Host "提示：深澜认证组件未安装，通常没有认证日志；下面显示路由器上残留的日志（如有）。" -ForegroundColor Yellow
            }
            Show-Logs
            Pause-Menu
        }
        "d" {
            if (-not (Test-HasComponent $st.Map "base")) {
                Show-MissingHint -Name "base" -What "查看诊断信息"
            } else {
                $r = Invoke-Remote "grayrouter-owrt diag"
                Write-Host $r.Out
            }
            Pause-Menu
        }
        default {
            Write-Host "无效输入：请输入 1-9、s、l、d、c、u 或 0。示例：填账号选 6，配置体检选 c，更新选 u。" -ForegroundColor Yellow
        }
    }
    $st = Get-State
    Show-Banner $st
}
Write-Host ""
Write-Host "已退出组件管理器。" -ForegroundColor Cyan
exit 0
