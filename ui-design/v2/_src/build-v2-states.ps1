# v2 状态补充页（浅色）。壳/令牌同其他页，不含 dark-overrides；无激活导航项。输出 ..\状态补充-浅色-v2.html
$ErrorActionPreference = "Stop"
$src = $PSScriptRoot; $out = Split-Path -Parent $src
function RdU([string]$p) { Get-Content -Raw -Encoding UTF8 (Join-Path $src $p) }
$tokens=RdU "tokens.css"; $base=RdU "base.css"; $v2=(RdU "v2.css")+"`n"+(RdU "v2-interact.css")+"`n"+(RdU "v2-d1r.css")+"`n"+(RdU "v2-d3.css")+"`n"+(RdU "v2-d5.css"); $js=(RdU "v2-interact.js")+"`n"+(RdU "v2-d1r.js")+"`n"+(RdU "v2-d3.js")+"`n"+(RdU "v2-d5.js"); $sprite=RdU "sprite.html"; $shell=RdU "shell.html"
$navKeys=@("overview","devices","wifi","nic","campus","traffic","speed","diagnose","remote","log","system","about")
$body=$shell.Replace("{{CRUMB}}","").Replace("{{CONTENT}}",(RdU "p-states.html")).Replace("{{THEME_LABEL}}","浅色")
foreach($k in $navKeys){ $body=$body.Replace("{{A-$k}}","") }
$doc="<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · 状态补充（浅色 v2）</title>`n<style>`n"+$tokens+"`n"+$base+"`n"+(RdU "p-states.css")+"`n"+$v2+"`n</style>`n</head>`n<body data-theme=`"light`">`n"+$sprite+"`n"+$body+"`n<script>`n"+$js+"`n</script>`n</body>`n</html>`n"
$f=Join-Path $out "状态补充-浅色-v2.html"; Set-Content -Path $f -Value $doc -Encoding UTF8; "wrote $f"
