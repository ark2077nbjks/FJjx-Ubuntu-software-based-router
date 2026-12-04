# v2 深色稿（D6 前三页：总览、设备、流量）。同一套壳与令牌（tokens.css 已含 [data-theme="dark"]），只换 body data-theme。
# 输出到 ..\ （ui-design\v2\），文件名 <页>-深色-v2.html。依赖 tokens.css（由 build-v2.ps1 生成）。
$ErrorActionPreference = "Stop"
$src = $PSScriptRoot; $out = Split-Path -Parent $src
function RdU([string]$p) { Get-Content -Raw -Encoding UTF8 (Join-Path $src $p) }
$tokens=RdU "tokens.css"; $base=RdU "base.css"; $v2=(RdU "v2.css")+"`n"+(RdU "v2-interact.css")+"`n"+(RdU "v2-d1r.css")+"`n"+(RdU "v2-d3.css")+"`n"+(RdU "v2-d5.css")+"`n"+(RdU "dark-overrides.css"); $js=(RdU "v2-interact.js")+"`n"+(RdU "v2-d1r.js")+"`n"+(RdU "v2-d3.js")+"`n"+(RdU "v2-d5.js"); $sprite=RdU "sprite.html"; $shell=RdU "shell.html"
$navKeys=@("overview","devices","wifi","nic","campus","traffic","speed","diagnose","remote","log","system","about")
$pages=@(
 @{key="overview";name="总览";css="p-overview.css";html="p-overview.html"},
 @{key="devices";name="设备";css="p-devices.css";html="p-devices.html"},
 @{key="traffic";name="流量";css="p-traffic.css";html="p-traffic.html"},
 @{key="campus";name="校园网";css="p-campus.css";html="p-campus.html"},
 @{key="diagnose";name="诊断";css="p-diagnose.css";html="p-diagnose.html"},
 @{key="nic";name="网卡";css="p-nic.css";html="p-nic.html"})
$doneNames=(@($pages | ForEach-Object { "'" + $_.name + "'" }) -join ",")
$js="window.V2PAGES=["+$doneNames+"];`n"+$js
foreach($p in $pages){
 $body=$shell.Replace("{{CRUMB}}","").Replace("{{CONTENT}}",(RdU $p.html)).Replace("{{THEME_LABEL}}","深色")
 foreach($k in $navKeys){ $c=""; if($k -eq $p.key){$c=" active"}; $body=$body.Replace("{{A-$k}}",$c) }
 $doc="<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · "+$p.name+"（深色 v2）</title>`n<style>`n"+$tokens+"`n"+$base+"`n"+(RdU $p.css)+"`n"+$v2+"`n</style>`n</head>`n<body data-theme=`"dark`">`n"+$sprite+"`n"+$body+"`n<script>`n"+$js+"`n</script>`n</body>`n</html>`n"
 $f=Join-Path $out ($p.name+"-深色-v2.html"); Set-Content -Path $f -Value $doc -Encoding UTF8; "wrote $f" }
