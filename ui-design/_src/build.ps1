# Generates single-file mockups into 04-<pages> from _src.
# All CSS and the SVG sprite are inlined; no external references.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$src  = $PSScriptRoot
$out  = Join-Path $root "04-页面稿"
if (-not (Test-Path $out)) { New-Item -ItemType Directory -Path $out | Out-Null }

function Read-Utf8([string]$path) { Get-Content -Raw -Encoding UTF8 $path }

$tokens = Read-Utf8 (Join-Path $src "tokens.css")
$base   = Read-Utf8 (Join-Path $src "base.css")
$sprite = Read-Utf8 (Join-Path $src "sprite.html")
$shell  = Read-Utf8 (Join-Path $src "shell.html")
$pages  = Read-Utf8 (Join-Path $src "pages.json") | ConvertFrom-Json

$navKeys = @("overview","devices","wifi","nic","campus","traffic","speed","diagnose","remote","log","system","about")
$themes = @(
  @{ attr = "light"; label = "浅色"; suffix = "浅色"; stage = "" },
  @{ attr = "dark";  label = "深色"; suffix = "深色"; stage = " · 下阶段" }
)

foreach ($p in $pages) {
  $pageCss  = Read-Utf8 (Join-Path $src $p.css)
  $pageHtml = Read-Utf8 (Join-Path $src $p.html)
  foreach ($t in $themes) {
    if ($t.attr -eq "dark" -and -not $p.dark) { continue }
    $body = $shell.Replace("{{CRUMB}}", $p.crumb).Replace("{{CONTENT}}", $pageHtml).Replace("{{THEME_LABEL}}", ($t.label + $t.stage))
    foreach ($k in $navKeys) {
      $cls = ""
      if ($k -eq $p.key) { $cls = " active" }
      $body = $body.Replace("{{A-$k}}", $cls)
    }
    $head = "<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · " + $p.name + "（" + $t.label + $t.stage + "）</title>`n<style>`n"
    $tail = "`n</style>`n</head>`n<body data-theme=`"" + $t.attr + "`">`n"
    $doc = $head + $tokens + "`n" + $base + "`n" + $pageCss + $tail + $sprite + "`n" + $body + "`n</body>`n</html>`n"
    $file = Join-Path $out ($p.name + "-" + $t.suffix + ".html")
    Set-Content -Path $file -Value $doc -Encoding UTF8
    Write-Output ("wrote " + $file)
  }
}
# --- 总览 · 恢复上网（异常态 + 三段确认第 1 步；仅浅色，状态稿） ---
$ovCss = Read-Utf8 (Join-Path $src "p-overview.css")
$rescueCss = Read-Utf8 (Join-Path $src "p-rescue.css")
$dlg = Read-Utf8 (Join-Path $src "p-rescue-dialog.html")
$ov = Read-Utf8 (Join-Path $src "p-overview.html")
$ov = $ov.Replace('<div class="hcell warn" style="flex:1.35">', '<div class="hcell bad" style="flex:1.35">')
$ov = $ov.Replace('<div class="hl">存储 · 需要处理</div>', '<div class="hl">外网 · 已断开</div>')
$ov = $ov.Replace('<div class="hv">磁盘 86%，剩 412 MB</div>', '<div class="hv">校园网认证掉线，出口不通</div>')
$ov = $ov.Replace('<div class="hr">日志可能写满 · 去「系统」清理</div>', '<div class="hr">诊断停在强制门户 · 点右侧恢复上网</div>')
$ov = $ov.Replace('<div class="ico" style="color:var(--ok)"><svg class="i20" viewBox="0 0 24 24"><use href="#ic-globe"/></svg></div>', '<div class="ico" style="color:var(--warn)"><svg class="i20" viewBox="0 0 24 24"><use href="#ic-disk"/></svg></div>')
$ov = $ov.Replace('<div class="hl">外网</div>', '<div class="hl">存储</div>')
$ov = $ov.Replace('<div class="hv">已认证 · 中国联通</div>', '<div class="hv">86% · 剩 412 MB</div>')
$ov = $ov.Replace('<div class="hl" style="margin-top:2px">出口 203.0.113.7 · 延迟 46 ms</div>', '<div class="hl" style="margin-top:2px">日志可能写满</div>')
$ov = $ov.Replace('class="btn sm" title="外网异常时的一键恢复', 'class="btn danger sm" title="外网异常时的一键恢复')
$shellRescue = $shell.Replace('  <footer class="statusbar">', $dlg + "`n  <footer class=""statusbar"">")
$bodyR = $shellRescue.Replace("{{CRUMB}}", "总览").Replace("{{CONTENT}}", $ov).Replace("{{THEME_LABEL}}", "浅色")
foreach ($k in $navKeys) {
  $cls = ""
  if ($k -eq "overview") { $cls = " active" }
  $bodyR = $bodyR.Replace("{{A-$k}}", $cls)
}
$headR = "<!DOCTYPE html>`n<html lang=`"zh-CN`">`n<head>`n<meta charset=`"utf-8`">`n<meta name=`"viewport`" content=`"width=1280`">`n<title>NetPanel · 总览（恢复上网 · 浅色）</title>`n<style>`n"
$docR = $headR + $tokens + "`n" + $base + "`n" + $ovCss + "`n" + $rescueCss + "`n</style>`n</head>`n<body data-theme=`"light`">`n" + $sprite + "`n" + $bodyR + "`n</body>`n</html>`n"
$fileR = Join-Path $out "总览-恢复上网-浅色.html"
Set-Content -Path $fileR -Value $docR -Encoding UTF8
Write-Output ("wrote " + $fileR)
