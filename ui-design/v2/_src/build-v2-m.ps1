# v2 稿（M1 向导、S6/M6 系统卡片）：同 build-v2.ps1 的令牌与外壳，只出这三页。输出到 ..\（ui-design\v2\）
$ErrorActionPreference = "Stop"
$src = $PSScriptRoot; $out = Split-Path -Parent $src
& (Join-Path $src "gen-tokens.ps1")
function RdU([string]$p) { Get-Content -Raw -Encoding UTF8 (Join-Path $src $p) }
$tokens=RdU "tokens.css"; $base=RdU "base.css"
$v2=(RdU "v2.css")+"`n"+(RdU "v2-interact.css")+"`n"+(RdU "v2-d1r.css")+"`n"+(RdU "v2-d3.css")+"`n"+(RdU "v2-d5.css")
$js=(RdU "v2-interact.js")+"`n"+(RdU "v2-d1r.js")+"`n"+(RdU "v2-d3.js")+"`n"+(RdU "v2-d5.js")
$sprite=RdU "sprite.html"; $shell=RdU "shell.html"
$navKeys=@("overview","devices","wifi","nic","campus","traffic","speed","diagnose","remote","log","system","about")
$doneNames="'总览','设备','流量','网卡','校园网','诊断','日志','系统','无线','连接','测速','关于'"
$js="window.V2PAGES=["+$doneNames+"];`n"+$js

# 1) 首次设置向导（独立窗口，不带侧栏）
$wz=(RdU "p-wizard.css")
$wzBody=RdU "p-wizard.html"
$doc="<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · 首次设置（浅色 v2）</title>`n<style>`n"+$tokens+"`n"+$base+"`n"+$v2+"`n"+$wz+"`n</style>`n</head>`n<body data-theme=`"light`">`n"+$sprite+"`n"+$wzBody+"`n</body>`n</html>`n"
$f=Join-Path $out "首次设置-浅色-v2.html"; Set-Content -Path $f -Value $doc -Encoding UTF8; "wrote $f"

# 2) 系统页：救援与更新两张卡（带外壳，导航停在「系统」）
$sys=RdU "p-system-rescue.html"; $sysCss=RdU "p-system-rescue.css"
$body=$shell.Replace("{{CRUMB}}","").Replace("{{CONTENT}}",$sys).Replace("{{THEME_LABEL}}","浅色")
foreach($k in $navKeys){ $c=""; if($k -eq "system"){$c=" active"}; $body=$body.Replace("{{A-$k}}",$c) }
$doc="<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · 系统：救援与更新（浅色 v2）</title>`n<style>`n"+$tokens+"`n"+$base+"`n"+$v2+"`n"+$sysCss+"`n</style>`n</head>`n<body data-theme=`"light`">`n"+$sprite+"`n"+$body+"`n<script>`n"+$js+"`n</script>`n</body>`n</html>`n"
$f=Join-Path $out "系统-救援与更新-浅色-v2.html"; Set-Content -Path $f -Value $doc -Encoding UTF8; "wrote $f"
