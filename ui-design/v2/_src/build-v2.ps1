# v2 mockups: same shell, tokens (generated from tokens.json) + v2.css overrides. Output to ..\ (ui-design\v2\)
$ErrorActionPreference = "Stop"
$src = $PSScriptRoot; $out = Split-Path -Parent $src
& (Join-Path $src "gen-tokens.ps1")
function RdU([string]$p) { Get-Content -Raw -Encoding UTF8 (Join-Path $src $p) }
$tokens=RdU "tokens.css"; $base=RdU "base.css"; $v2=(RdU "v2.css")+"`n"+(RdU "v2-interact.css")+"`n"+(RdU "v2-d1r.css")+"`n"+(RdU "v2-d3.css")+"`n"+(RdU "v2-d5.css"); $js=(RdU "v2-interact.js")+"`n"+(RdU "v2-d1r.js")+"`n"+(RdU "v2-d3.js")+"`n"+(RdU "v2-d5.js"); $sprite=RdU "sprite.html"; $shell=RdU "shell.html"
$navKeys=@("overview","devices","wifi","nic","campus","traffic","speed","diagnose","remote","log","system","about")
# 出稿顺序：D1-r 三页 + D5 九页（顺序按总指挥 12-02：网卡、校园网、诊断、日志、系统、无线、连接、测速、关于）。$done 里的页才输出、侧栏才可点
$done=@("overview","devices","traffic","nic","campus","diagnose","log","system","wifi","remote","speed","about")
$all=@(
 @{key="overview";name="总览";css="p-overview.css";html="p-overview.html"},
 @{key="devices";name="设备";css="p-devices.css";html="p-devices.html"},
 @{key="traffic";name="流量";css="p-traffic.css";html="p-traffic.html"},
 @{key="nic";name="网卡";css="p-nic.css";html="p-nic.html"},
 @{key="campus";name="校园网";css="p-campus.css";html="p-campus.html"},
 @{key="diagnose";name="诊断";css="p-diagnose.css";html="p-diagnose.html"},
 @{key="log";name="日志";css="p-log.css";html="p-log.html"},
 @{key="system";name="系统";css="p-system.css";html="p-system.html"},
 @{key="wifi";name="无线";css="p-wifi.css";html="p-wifi.html"},
 @{key="remote";name="连接";css="p-remote.css";html="p-remote.html"},
 @{key="speed";name="测速";css="p-speed.css";html="p-speed.html"},
 @{key="about";name="关于";css="p-about.css";html="p-about.html"})
$pages=@($all | Where-Object { $done -contains $_.key })
$doneNames=(@($pages | ForEach-Object { "'" + $_.name + "'" }) -join ",")
$js="window.V2PAGES=["+$doneNames+"];`n"+$js
foreach($p in $pages){
 $body=$shell.Replace("{{CRUMB}}","").Replace("{{CONTENT}}",(RdU $p.html)).Replace("{{THEME_LABEL}}","浅色")
 foreach($k in $navKeys){ $c=""; if($k -eq $p.key){$c=" active"}; $body=$body.Replace("{{A-$k}}",$c) }
 $doc="<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · "+$p.name+"（浅色 v2）</title>`n<style>`n"+$tokens+"`n"+$base+"`n"+(RdU $p.css)+"`n"+$v2+"`n</style>`n</head>`n<body data-theme=`"light`">`n"+$sprite+"`n"+$body+"`n<script>`n"+$js+"`n</script>`n</body>`n</html>`n"
 $f=Join-Path $out ($p.name+"-浅色-v2.html"); Set-Content -Path $f -Value $doc -Encoding UTF8; "wrote $f" }
