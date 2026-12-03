# Generate tokens.css from ..\..\tokens.json (PowerShell 5 compatible). Run before build-v2.ps1.
# Name map keeps the CSS variable names pages already use. Edit the map, not tokens.css.
$ErrorActionPreference = "Stop"
$src = $PSScriptRoot
$jsonPath = Join-Path (Split-Path -Parent (Split-Path -Parent $src)) "tokens.json"
$t = (Get-Content -Raw -Encoding UTF8 $jsonPath) | ConvertFrom-Json

function Get-Tok($root, [string]$path) {
  $o = $root
  foreach ($k in $path.Split('.')) {
    if ($null -eq $o) { return $null }
    $prop = $o.PSObject.Properties[$k]
    if ($null -eq $prop) { return $null }
    $o = $prop.Value
  }
  return $o
}
# "50ms durationUltraFast" -> "50ms"; "cubic-bezier(...) curveEasyEase" -> "cubic-bezier(...)"
function First-Word([string]$v) { return ($v -split ' ')[0] }

# css var => path under color.<theme>
$colorMap = [ordered]@{
  "canvas"="bg.canvas"; "surface"="bg.surface"; "subtle"="bg.subtle"; "chip"="bg.chip"; "selected"="bg.selected"
  "hover"="bgOverlay.hover"; "press"="bgOverlay.press"; "hover-seg"="bgOverlay.hoverSeg"
  "line"="border.hair"; "line-strong"="border.strong"; "line-hover"="border.hover"
  "t1"="text.primary"; "t2"="text.secondary"; "t3"="text.tertiary"; "t-disabled"="text.disabled"; "on-accent"="text.onAccent"; "t-inverse"="text.inverse"
  "accent"="accent.fill"; "accent-text"="accent.text"; "accent-soft"="accent.soft"; "accent-hover"="accent.hover"; "accent-press"="accent.press"
  "ok"="success.text"; "ok-fill"="success.fill"; "ok-soft"="success.soft"; "ok-bright"="success.bright"
  "warn"="warning.text"; "warn-fill"="warning.fill"; "warn-soft"="warning.soft"; "warn-soft-strong"="warning.softStrong"
  "danger"="danger.text"; "danger-fill"="danger.fill"; "danger-solid"="danger.solid"; "danger-soft"="danger.soft"; "danger-soft-press"="danger.softPress"; "danger-border"="danger.border"
  "idle"="idle"
  "chart-down"="chart.down"; "chart-up"="chart.up"; "chart-grid"="chart.grid"; "chart-up-soft"="chart.upSoft"
  "stale"="stale"; "focus"="focus"
  "nav-bg"="nav.bg"; "nav-t"="nav.text"; "nav-t-dim"="nav.textDim"; "nav-t-strong"="nav.textStrong"; "nav-hover"="nav.hover"; "nav-press"="nav.press"; "nav-active"="nav.active"; "nav-indicator"="nav.indicator"
  "shell-bg"="shell.backdrop"; "logo-from"="brand.logoFrom"; "logo-to"="brand.logoTo"
  "mask"="overlay.mask"
  "glass-chrome"="glass.chrome"; "glass-line"="glass.chromeBorder"; "glass-hi"="glass.highlight"; "glass-overlay"="glass.overlay"; "glass-nav"="glass.nav"
  "mica-from"="shell.micaFrom"; "mica-to"="shell.micaTo"
}
# css var => path under shadow.web.<theme>
$shadowMap = [ordered]@{ "shadow-1"="1"; "shadow-2"="2"; "shadow-3"="3"; "shadow-seg"="seg"; "shadow-knob"="knob"; "shadow-card-hover"="cardHover" }
# theme-independent
$staticMap = [ordered]@{
  "ui"="typography.fontStack.ui"; "mono"="typography.fontStack.mono"
  "r-xs"="radius.xs|px"; "r-sm"="radius.sm|px"; "r-md"="radius.md|px"; "r-lg"="radius.lg|px"; "r-xl"="radius.xl|px"
  "d-press"="motion.duration.press|word"; "d-hover"="motion.duration.hover|word"; "d-state"="motion.duration.state|word"; "d-enter"="motion.duration.enter|word"; "d-toast"="motion.duration.toast|word"
  "ease"="motion.easing.standard|word"; "ease-out"="motion.easing.enter|word"
  "glass-blur"="effect.glassBlur|px"; "glass-sat"="effect.glassSaturate"
}

function Emit-Theme([string]$theme, [bool]$required) {
  $lines = New-Object System.Collections.Generic.List[string]
  $croot = Get-Tok $t "color.$theme"
  foreach ($k in $colorMap.Keys) {
    $v = Get-Tok $croot $colorMap[$k]
    if ($null -eq $v) { if ($required) { throw "missing color.$theme.$($colorMap[$k])" } else { continue } }
    $lines.Add("  --${k}:$v;")
  }
  $sroot = Get-Tok $t "shadow.web.$theme"
  foreach ($k in $shadowMap.Keys) {
    $v = Get-Tok $sroot $shadowMap[$k]
    if ($null -eq $v) { if ($required) { throw "missing shadow.web.$theme.$($shadowMap[$k])" } else { continue } }
    $lines.Add("  --${k}:$v;")
  }
  return $lines
}

$out = New-Object System.Collections.Generic.List[string]
$out.Add("/* generated from tokens.json, do not edit. Source: ui-design/tokens.json v$($t.meta.version); generator: v2/_src/gen-tokens.ps1 */")
$out.Add(":root {")
foreach ($l in (Emit-Theme "light" $true)) { $out.Add($l) }
foreach ($k in $staticMap.Keys) {
  $spec = $staticMap[$k].Split('|')
  $v = Get-Tok $t $spec[0]
  if ($null -eq $v) { throw "missing $($spec[0])" }
  if ($spec.Length -gt 1 -and $spec[1] -eq "px") { $v = "${v}px" }
  if ($spec.Length -gt 1 -and $spec[1] -eq "word") { $v = First-Word $v }
  $out.Add("  --${k}:$v;")
}
$out.Add("}")
$out.Add("/* dark: only tokens defined under color.dark / shadow.web.dark; others fall back to :root (light-only phase) */")
$out.Add("[data-theme=`"dark`"] {")
foreach ($l in (Emit-Theme "dark" $false)) { $out.Add($l) }
$out.Add("}")

$dest = Join-Path $src "tokens.css"
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($dest, (($out -join "`n") + "`n"), $utf8)
"wrote $dest"
