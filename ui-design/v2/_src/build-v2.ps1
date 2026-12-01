# v2 mockups: same shell, tokens (generated from tokens.json) + v2.css overrides. Output to ..\ (ui-design\v2\)
$ErrorActionPreference = "Stop"
$src = $PSScriptRoot; $out = Split-Path -Parent $src
& (Join-Path $src "gen-tokens.ps1")
function RdU([string]$p) { Get-Content -Raw -Encoding UTF8 (Join-Path $src $p) }
$tokens=RdU "tokens.css"; $base=RdU "base.css"; $v2=(RdU "v2.css")+"`n"+(RdU "v2-interact.css"); $js=RdU "v2-interact.js"; $sprite=RdU "sprite.html"; $shell=RdU "shell.html"
$navKeys=@("overview","devices","wifi","nic","campus","traffic","speed","diagnose","remote","log","system","about")
$pages=@(
 @{key="overview";name="总览";crumb="总览";css="p-overview.css";html="p-overview.html"},
 @{key="devices";name="设备";crumb="设备与网络 <span class=`"sep`">/</span> <b>设备</b>";css="p-devices.css";html="p-devices.html"},
 @{key="traffic";name="流量";crumb="流量与测速 <span class=`"sep`">/</span> <b>流量</b>";css="p-traffic.css";html="p-traffic.html"})
foreach($p in $pages){
 $body=$shell.Replace("{{CRUMB}}",$p.crumb).Replace("{{CONTENT}}",(RdU $p.html)).Replace("{{THEME_LABEL}}","浅色")
 foreach($k in $navKeys){ $c=""; if($k -eq $p.key){$c=" active"}; $body=$body.Replace("{{A-$k}}",$c) }
 $doc="<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · "+$p.name+"（浅色 v2）</title>`n<style>`n"+$tokens+"`n"+$base+"`n"+(RdU $p.css)+"`n"+$v2+"`n</style>`n</head>`n<body data-theme=`"light`">`n"+$sprite+"`n"+$body+"`n<script>`n"+$js+"`n</script>`n</body>`n</html>`n"
 $f=Join-Path $out ($p.name+"-浅色-v2.html"); Set-Content -Path $f -Value $doc -Encoding UTF8; "wrote $f" }
