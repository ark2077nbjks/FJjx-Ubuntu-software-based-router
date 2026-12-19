<#
  GrayRouter OpenWrt Lite · 电脑侧中文组件管理器（小米 R4AC）
  ------------------------------------------------------------
  双击桌面「组件管理器.cmd」即可使用；也可命令行运行：
    powershell -NoProfile -ExecutionPolicy Bypass -File tools\manage.ps1 -Key <私钥路径>

  功能（全中文菜单）：
    自动探测路由器（AP: 192.168.60.2 / router: 192.168.168.1），并精确检测系统是否为 OpenWrt
      （要求 /etc/openwrt_release 中 DISTRIB_ID=OpenWrt；横幅显示 OpenWrt 版本/修订/架构，不是 OpenWrt 则拒绝操作）
    【伪装组件】 安装/修复、开启(camo on)、关闭(camo off)、卸载
    【深澜认证组件】 安装/修复、填写账号（门户/学号/运营商/密码）、测试登录、开启/关闭自动认证、卸载
    【查看】 整体状态、深澜日志、诊断信息

  非交互用法（供自动化/测试）：
    -Action status | components | install-camo | remove-camo | camo-on | camo-off
            | install-srun | remove-srun | srun-check | srun-fill | srun-login
            | srun-auto-on | srun-auto-off | logs | diag
    -Action srun-fill 需同时给出 -Domain -Username -UserType -Password（或已保存默认值）。
    -Remove-Srun 时加 -PurgeConfig 会同时删除路由器上的 srun.yaml 账号密码。
    -Yes 非交互确认（跳过交互式询问）。

  说明：
    * 安装组件时会把本地 openwrt-lite 目录打包上传到路由器 /tmp/gr-pkg 再安装，用完即删；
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
    $cmd = "if [ -x /usr/sbin/grayrouter-owrt ]; then grayrouter-owrt component status; else echo 'COMPONENTS base=no camo=no camo_run=no srun=no srun_cfg=na srun_auto=off watch=off mode=unknown iface=- has_ipv4=no online=unknown'; echo '组件状态: 路由器上尚未安装 OpenWrt Lite 基础组件（或已全部卸载）'; fi"
    $r = Invoke-Remote $cmd
    $map = Parse-Kv -Text $r.Out -Prefix "COMPONENTS"
    if ($map.Count -eq 0) {
        $map = @{ base = 'no'; camo = 'no'; camo_run = 'no'; srun = 'no'; srun_cfg = 'na'; srun_auto = 'off'; watch = 'off'; mode = 'unknown'; iface = '-'; has_ipv4 = 'no'; online = 'unknown' }
        $txt = "组件状态: 未检测到组件管理接口（路由器上是旧版总控，或尚未安装 OpenWrt Lite）。请用菜单 1 或 5 安装/修复组件（会一并升级到 0.3.1）。"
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
    Write-Host "============================================================" -ForegroundColor DarkCyan
    Write-Host "  GrayRouter OpenWrt Lite 组件管理器 · 小米路由器 4A 百兆版（R4AC）" -ForegroundColor Cyan
    Write-Host "  路由器: $($script:Router)    当前模式: $(Get-ModeCn $m['mode'])" -ForegroundColor Gray
    if ($script:OsInfo) { Write-Host "  系统: $($script:OsInfo)    （检测通过：/etc/openwrt_release 中 DISTRIB_ID=OpenWrt）" -ForegroundColor Gray }
    Write-Host "  伪装组件: $camoTxt      深澜认证组件: $srunTxt" -ForegroundColor Gray
    if ($m['srun'] -eq 'on') {
        Write-Host "  深澜自动认证: $autoTxt    接口: $($m['iface'])    IPv4: $($m['has_ipv4'])    联网探测: $onlineTxt" -ForegroundColor Gray
    }
    Write-Host "============================================================" -ForegroundColor DarkCyan
}

function Show-Menu {
    Write-Host ""
    Write-Host "  【伪装组件】 UA2F 改明文 HTTP UA + TTL=128 + 随机 IPID + NTP 服务器/123 劫持" -ForegroundColor Yellow
    Write-Host "    1) 安装 / 修复 伪装组件      （从本电脑上传文件并安装，装完不自动开启）"
    Write-Host "    2) 开启伪装（camo on）      （UA2F + TTL + IPID + NTP 规则立即生效）"
    Write-Host "    3) 关闭伪装（camo off）     （停 UA2F、删规则、恢复 NTP 开关）"
    Write-Host "    4) 卸载伪装组件             （停止并删除 UA2F 程序/服务/配置与伪装规则）"
    Write-Host ""
    Write-Host "  【深澜认证组件】 校园网 srun 认证（bitsrun，需 router 模式 + 校园网线插原 WAN 口）" -ForegroundColor Yellow
    Write-Host "    5) 安装 / 修复 深澜认证组件   （bitsrun + 值守服务 + 配置模板）"
    Write-Host "    6) 填写 / 修改 深澜账号       （学校门户、学号、运营商、密码）"
    Write-Host "    7) 测试深澜登录               （router 模式下执行 srun login --debug）"
    Write-Host "    8) 开启 / 关闭 自动认证       （开机自动登录 + 掉线重登，每 60 秒检查）"
    Write-Host "    9) 卸载深澜认证组件           （bitsrun/服务/日志；账号配置可选保留或删除）"
    Write-Host ""
    Write-Host "  【查看】" -ForegroundColor Yellow
    Write-Host "    s) 查看全部状态              l) 查看深澜最近日志"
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
        Write-Host "  第 4 步  测登录：回到菜单选 7“测试深澜登录”，成功后选 8“开启自动认证”"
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
            $r = Invoke-Remote "if [ -x /usr/sbin/grayrouter-owrt ]; then grayrouter-owrt status; else echo '未安装 OpenWrt Lite 基础组件'; fi"
            Write-Host $r.Out
            $exitCode = $r.Code
        }
        "components" {
            $s = Get-State
            Write-Host $s.Text
        }
        "install-camo" { $exitCode = Install-Component "camo" }
        "install-srun" { $exitCode = Install-Component "srun" }
        "remove-camo" { $exitCode = Remove-Component "camo" $false }
        "remove-srun" { $exitCode = Remove-Component "srun" ($PurgeConfig.IsPresent) }
        "camo-on" {
            $r = Invoke-Remote "grayrouter-owrt camo on"
            Write-Host $r.Out; $exitCode = $r.Code
        }
        "camo-off" {
            $r = Invoke-Remote "grayrouter-owrt camo off"
            Write-Host $r.Out; $exitCode = $r.Code
        }
        "srun-check" {
            $chk = Get-SrunCheck
            Write-Host $chk.Text
        }
        "srun-fill" { $exitCode = Set-SrunAccount -NonInteractive $true }
        "srun-login" {
            $r = Invoke-Remote "grayrouter-owrt srun login --debug"
            Write-Host $r.Out; $exitCode = $r.Code
        }
        "srun-auto-on" {
            $r = Invoke-Remote "grayrouter-owrt srun auto on"
            Write-Host $r.Out; $exitCode = $r.Code
        }
        "srun-auto-off" {
            $r = Invoke-Remote "grayrouter-owrt srun auto off"
            Write-Host $r.Out; $exitCode = $r.Code
        }
        "logs" { Show-Logs }
        "diag" {
            $r = Invoke-Remote "grayrouter-owrt diag"
            Write-Host $r.Out
        }
        default {
            Write-Host "错误：未知的 -Action 值：$Action" -ForegroundColor Red
            Write-Host "可用：status components install-camo remove-camo camo-on camo-off install-srun remove-srun srun-check srun-fill srun-login srun-auto-on srun-auto-off logs diag"
            $exitCode = 2
        }
    }
    exit $exitCode
}

# ---------- 交互式中文菜单 ----------
$st = Get-State
Show-Banner $st
$running = $true
while ($running) {
    Show-Menu
    $sel = Read-Host "请输入菜单编号/字母"
    if ($null -eq $sel) { break }
    $sel = $sel.Trim().ToLower()
    if ($sel -in @("0", "q", "exit", "退出")) { break }
    if ($sel -eq "") { continue }

    switch ($sel) {
        "1" {
            $rc = Install-Component "camo"
            if ($rc -eq 0) {
                if (Read-YesNo "伪装组件已安装。现在开启伪装层（camo on）吗？" "Y") {
                    $r = Invoke-Remote "grayrouter-owrt camo on"
                    Write-Host $r.Out
                }
            }
            Pause-Menu
        }
        "2" {
            $r = Invoke-Remote "grayrouter-owrt camo on"
            Write-Host $r.Out
            if ($r.Code -ne 0) { Write-Host "开启失败：如提示组件未安装，请先选菜单 1 安装伪装组件。" -ForegroundColor Yellow }
            Pause-Menu
        }
        "3" {
            $r = Invoke-Remote "grayrouter-owrt camo off"
            Write-Host $r.Out
            Pause-Menu
        }
        "4" {
            Write-Host ""
            Write-Host "将卸载【伪装组件】：停止并删除 UA2F 程序/服务/配置，删除 4 张伪装 nft 表，恢复 NTP 服务开关。" -ForegroundColor Yellow
            Write-Host "会保留：基础组件与深澜认证组件（不影响已填的校园网账号）。"
            if (-not $Yes) {
                if (-not (Read-YesNo "确认卸载伪装组件？" "N")) { Write-Host "已取消。"; Pause-Menu; continue }
            }
            [void](Remove-Component "camo" $false)
            Pause-Menu
        }
        "5" {
            $rc = Install-Component "srun"
            if ($rc -eq 0) {
                $s = Get-State
                if ($s.Map['srun_cfg'] -eq 'ok' -and -not $Yes) {
                    Write-Host "深澜认证组件已安装，且检测到已保存的账号配置。" -ForegroundColor Green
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
            $s = Get-State
            if ($s.Map['srun'] -ne 'on') {
                Write-Host "深澜认证组件未安装，请先选菜单 5 安装。" -ForegroundColor Yellow
            } elseif ($s.Map['srun_cfg'] -ne 'ok') {
                Write-Host "深澜账号还没填完整，请先选菜单 6 填写。" -ForegroundColor Yellow
            } elseif ($s.Map['mode'] -ne 'router') {
                Write-Host "当前是 $(Get-ModeCn $s.Map['mode'])，不能真正登录校园网。" -ForegroundColor Yellow
                Write-Host "请现场把校园网线插到路由器原 WAN 口，执行 grayrouter-owrt router on，并在 180 秒内用 192.168.168.1 登录后 router confirm。"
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
            $s = Get-State
            if ($s.Map['srun'] -ne 'on') {
                Write-Host "深澜认证组件未安装，请先选菜单 5 安装。" -ForegroundColor Yellow
            } else {
                $isOn = ($s.Map['srun_auto'] -eq 'on')
                if ($isOn) {
                    if ($Yes -or (Read-YesNo "当前自动认证已开启。要关闭吗？" "Y")) {
                        $r = Invoke-Remote "grayrouter-owrt srun auto off"
                        Write-Host $r.Out
                    } else { Write-Host "保持开启。" }
                } else {
                    if ($s.Map['srun_cfg'] -ne 'ok') {
                        Write-Host "深澜账号还没填完整，无法开启自动认证；请先选菜单 6 填写。" -ForegroundColor Yellow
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
            Write-Host ""
            Write-Host "将卸载【深澜认证组件】：删除 bitsrun 压缩程序、grayrouter-srun 值守服务与运行日志。" -ForegroundColor Yellow
            if (-not $Yes) {
                if (-not (Read-YesNo "确认卸载深澜认证组件？" "N")) { Write-Host "已取消。"; Pause-Menu; continue }
            }
            $purge = $false
            if ($PurgeConfig) {
                $purge = $true
            } elseif (-not $Yes) {
                Write-Host "路由器上保存的深澜账号配置（/etc/grayrouter-owrt/srun.yaml，含密码）要一并删除吗？" -ForegroundColor Yellow
                Write-Host "  选 N（默认）= 保留账号配置，以后重装组件可直接继续用；选 Y = 删除账号密码。"
                $purge = Read-YesNo "一并删除账号配置？" "N"
            }
            [void](Remove-Component "srun" $purge)
            Pause-Menu
        }
        "s" {
            $r = Invoke-Remote "if [ -x /usr/sbin/grayrouter-owrt ]; then grayrouter-owrt status; else echo '未安装 OpenWrt Lite 基础组件'; fi"
            Write-Host ""
            Write-Host $r.Out
            Write-Host ""
            $s2 = Get-State
            Write-Host $s2.Text
            Pause-Menu
        }
        "l" {
            Write-Host ""
            Show-Logs
            Pause-Menu
        }
        "d" {
            $r = Invoke-Remote "if [ -x /usr/sbin/grayrouter-owrt ]; then grayrouter-owrt diag; else echo '未安装 OpenWrt Lite 基础组件'; fi"
            Write-Host $r.Out
            Pause-Menu
        }
        default {
            Write-Host "无效输入：请输入 1-9、s、l、d 或 0。示例：填账号选 6，测试登录选 7。" -ForegroundColor Yellow
        }
    }
    $st = Get-State
    Show-Banner $st
}
Write-Host ""
Write-Host "已退出组件管理器。" -ForegroundColor Cyan
exit 0
