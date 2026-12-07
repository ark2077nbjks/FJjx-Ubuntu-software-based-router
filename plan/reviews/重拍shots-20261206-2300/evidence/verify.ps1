param(
  [string]$Snap = "C:\Users\adminzyfy\AppData\Local\Temp\opencode\np-verify-20261206",
  [string]$Seed = "C:\Users\adminzyfy\AppData\Local\Temp\opencode\np-t1-20261206\data"
)
if (-not ("NpConsoleGuard" -as [type])) {
  Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class NpConsoleGuard {
  [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
"@
}
$consoleHandle = [NpConsoleGuard]::GetConsoleWindow()
if ($consoleHandle -ne [IntPtr]::Zero -and [NpConsoleGuard]::IsWindowVisible($consoleHandle) -and [Environment]::CommandLine -match '(?i)(^|\s)-File(\s|$)') {
  [void][NpConsoleGuard]::ShowWindow($consoleHandle, 0)
}
$script:StartedPids = New-Object System.Collections.Generic.List[int]
function Stop-StartedApps {
  foreach ($startedId in @($script:StartedPids)) {
    Stop-Process -Id $startedId -Force -ErrorAction SilentlyContinue
  }
  $script:StartedPids.Clear()
}
$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
if (-not ("Win32V" -as [type])) {
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Win32V {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
}
"@
}

function C([int[]]$codes) { -join ($codes | ForEach-Object { [char]$_ }) }

$pages = @(
  @{ i="01"; s="overview";   p=(C @(0x603B,0x89C8)) },
  @{ i="02"; s="campus";     p=(C @(0x6821,0x56ED,0x7F51)) },
  @{ i="03"; s="device";     p=(C @(0x8BBE,0x5907)) },
  @{ i="04"; s="traffic";    p=(C @(0x6D41,0x91CF)) },
  @{ i="05"; s="wireless";   p=(C @(0x65E0,0x7EBF)) },
  @{ i="06"; s="nic";        p=(C @(0x7F51,0x5361)) },
  @{ i="07"; s="diagnose";   p=(C @(0x8BCA,0x65AD)) },
  @{ i="08"; s="speedtest";  p=(C @(0x6D4B,0x901F)) },
  @{ i="09"; s="connection"; p=(C @(0x8FDE,0x63A5)) },
  @{ i="10"; s="log";        p=(C @(0x65E5,0x5FD7)) },
  @{ i="11"; s="system";     p=(C @(0x7CFB,0x7EDF)) },
  @{ i="12"; s="about";      p=(C @(0x5173,0x4E8E)) }
)
$SITE = C @(0x7AD9,0x70B9,0x8FDE,0x901A)   # site connectivity subtab
$NDX  = C @(0x7F51,0x7EDC,0x8BCA,0x65AD)   # network diagnosis subtab
$TABWORD = C @(0x9009,0x9879,0x5361,0x9879) # tab item control type word
$DISABLED = "(disabled)"

$exe   = Join-Path $Snap "app-debug\NetPanel.exe"
$dataDir = Join-Path $Snap "data"
$logFile = Join-Path $dataDir "app.log"

function PrepData {
  if (Test-Path $dataDir) { Remove-Item $dataDir -Recurse -Force }
  New-Item -ItemType Directory -Force $dataDir | Out-Null
  foreach ($f in @("remote.json","campus.json","schema.version")) {
    Copy-Item (Join-Path $Seed $f) $dataDir -Force
  }
  New-Item -ItemType Directory -Force (Join-Path $dataDir "tmp") | Out-Null
}

function Get-AppPid { (Get-Process NetPanel -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1) }

function LaunchAndWait([string]$page) {
  $proc = Start-Process -FilePath $exe -ArgumentList '--multi',("--page=" + $page) -WorkingDirectory $Snap -PassThru
  $script:StartedPids.Add([int]$proc.Id)
  $t = 0
  while ($t -lt 60) {
    $alive = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
    if (-not $alive) { return @{ ok=$false; pid=$proc.Id; reason="DEAD" } }
    if ($alive.MainWindowHandle -ne 0) { return @{ ok=$true; pid=$proc.Id; hwnd=$alive.MainWindowHandle } }
    Start-Sleep -Milliseconds 250; $t++
  }
  return @{ ok=$false; pid=$proc.Id; reason="NOTIMEOUT" }
}

function Get-StateText([int]$procId) {
  return ((& orca computer get-app-state --app ("pid:" + $procId) --no-screenshot 2>&1) -join "`n")
}

function Get-TabIndices([int]$procId) {
  $txt = Get-StateText $procId
  $pat = '(?<![\t])\t\t(?!\t)(\d+) [^\n]*?' + [regex]::Escape($TABWORD) + ' (?!\(disabled\))'
  $res = New-Object System.Collections.ArrayList
  foreach ($m in [regex]::Matches($txt, $pat)) { [void]$res.Add([int]$m.Groups[1].Value) }
  return ,$res
}

function Resize-1000([IntPtr]$hwnd) {
  [void][Win32V]::SetWindowPos($hwnd, [IntPtr]::Zero, 0, 0, 1000, 640, 0x16)
}

function Capture([IntPtr]$hwnd, [string]$path) {
  $r = New-Object Win32V+RECT
  [void][Win32V]::GetWindowRect($hwnd, [ref]$r)
  $cw = $r.Right - $r.Left; $ch = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap $cw, $ch
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  $ok = [Win32V]::PrintWindow($hwnd, $hdc, 2)
  $g.ReleaseHdc($hdc); $g.Dispose()
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  return @($cw, $ch, $ok)
}

function Luma([int]$rr,[int]$gg,[int]$bb) { return (0.2126*$rr + 0.7152*$gg + 0.0722*$bb) }

function RegionStats($bmp, [double]$x0,[double]$x1,[double]$y0,[double]$y1) {
  $w = $bmp.Width; $h = $bmp.Height
  $lx = [int]($w*$x0); $hx = [int]($w*$x1)
  $ty = [int]($h*$y0); $by = [int]($h*$y1)
  if ($hx -le $lx) { $hx = $lx+1 }
  if ($by -le $ty) { $by = $ty+1 }
  $sr=0.0; $sg=0.0; $sb=0.0; $n=0.0
  $vals = New-Object System.Collections.Generic.List[double]
  $stepx = [Math]::Max(1, [int](($hx-$lx)/60))
  $stepy = [Math]::Max(1, [int](($by-$ty)/60))
  for ($y=$ty; $y -lt $by; $y+=$stepy) {
    for ($x=$lx; $x -lt $hx; $x+=$stepx) {
      $c = $bmp.GetPixel($x,$y)
      $sr += $c.R; $sg += $c.G; $sb += $c.B; $n += 1
      $vals.Add((Luma $c.R $c.G $c.B))
    }
  }
  $vals.Sort()
  $p5 = $vals[[int]([Math]::Floor($vals.Count*0.05))]
  $p95 = $vals[[int]([Math]::Floor($vals.Count*0.95))]
  return @{
    R=[Math]::Round($sr/$n,1); G=[Math]::Round($sg/$n,1); B=[Math]::Round($sb/$n,1);
    luma=[Math]::Round((Luma ($sr/$n) ($sg/$n) ($sb/$n)),1);
    p5=[Math]::Round($p5,1); p95=[Math]::Round($p95,1)
  }
}

function Contrast($p5,$p95) {
  function Lin([double]$c) { $c=$c/255.0; if ($c -le 0.03928) { return $c/12.92 } else { return [Math]::Pow((($c+0.055)/1.055),2.4) } }
  $l1 = 0.2126*(Lin $p95) + 0.7152*(Lin $p95) + 0.0722*(Lin $p95)
  $l0 = 0.2126*(Lin $p5) + 0.7152*(Lin $p5) + 0.0722*(Lin $p5)
  if ($l0 -gt $l1) { $tmp=$l1; $l1=$l0; $l0=$tmp }
  return [Math]::Round((($l1+0.05)/($l0+0.05)),2)
}

function StatsLine([string]$mode,[string]$name,$bmp) {
  $regions = @(
    @{ n="sidebar";  x0=0.05; x1=0.19; y0=0.30; y1=0.85 },
    @{ n="content";  x0=0.35; x1=0.95; y0=0.35; y1=0.85 },
    @{ n="nativetitle"; x0=0.30; x1=0.70; y0=0.015; y1=0.05 },
    @{ n="appchrome"; x0=0.30; x1=0.70; y0=0.07; y1=0.115 },
    @{ n="island";   x0=0.45; x1=0.58; y0=0.07; y1=0.115 },
    @{ n="footer";   x0=0.30; x1=0.70; y0=0.93; y1=0.985 }
  )
  foreach ($rg in $regions) {
    $st = RegionStats $bmp $rg.x0 $rg.x1 $rg.y0 $rg.y1
    $cr = Contrast $st.p5 $st.p95
    Write-Output ("STATS|" + $mode + "|" + $name + "|" + $rg.n + "|rgb=" + $st.R + "," + $st.G + "," + $st.B + "|luma=" + $st.luma + "|p5=" + $st.p5 + "|p95=" + $st.p95 + "|contrast=" + $cr)
  }
}

function CountExc { if (Test-Path $logFile) { return ([regex]::Matches([IO.File]::ReadAllText($logFile,[Text.Encoding]::UTF8), 'Exception')).Count } else { return 0 } }

function Run-Mode([string]$mode) {
  $shotDir = Join-Path $Snap ("shots-" + $mode)
  if (Test-Path $shotDir) { Remove-Item $shotDir -Recurse -Force }
  New-Item -ItemType Directory -Force $shotDir | Out-Null
  PrepData
  $exc0 = CountExc
  $l = LaunchAndWait $pages[0].p
  if (-not $l.ok) { Write-Output ("MODE|" + $mode + "|LAUNCHFAIL|" + $l.reason); return }
  $procId = [int]$l.pid
  $hwnd = [IntPtr]$l.hwnd
  Resize-1000 $hwnd
  Start-Sleep -Milliseconds 900
  $dpi = [Win32V]::GetDpiForWindow($hwnd)
  Write-Output ("MODE|" + $mode + "|pid=" + $procId + "|dpi=" + $dpi)
  for ($k=0; $k -lt $pages.Count; $k++) {
    $pg = $pages[$k]
    $tabs = Get-TabIndices $procId
    if ($k -ge $tabs.Count) { Write-Output ("PAGE|" + $mode + "|" + $pg.i + "|" + $pg.s + "|NO_TAB"); continue }
    $null = & orca computer click --app ("pid:" + $procId) --element-index ([int]$tabs[$k]) --no-screenshot 2>&1
    Start-Sleep -Milliseconds 650
    $alive = [bool](Get-Process -Id $procId -ErrorAction SilentlyContinue)
    $path = Join-Path $shotDir ($pg.i + "-" + $pg.s + "-1000x640.png")
    $cap = Capture $hwnd $path
    $bmp = [System.Drawing.Bitmap]::FromFile($path)
    StatsLine $mode $pg.s $bmp
    $bmp.Dispose()
    Write-Output ("PAGE|" + $mode + "|" + $pg.i + "|" + $pg.s + "|alive=" + $alive + "|size=" + $cap[0] + "x" + $cap[1] + "|printwindow=" + $cap[2])
  }
  # diagnose site table
  $tabs = Get-TabIndices $procId
  if ($tabs.Count -ge 7) {
    $null = & orca computer click --app ("pid:" + $procId) --element-index ([int]$tabs[6]) --no-screenshot 2>&1
    Start-Sleep -Milliseconds 650
    $st = Get-StateText $procId
    $m = [regex]::Match($st, '(\d+) [^\n]*?' + [regex]::Escape($SITE))
    if ($m.Success) {
      $null = & orca computer click --app ("pid:" + $procId) --element-index ([int]$m.Groups[1].Value) --no-screenshot 2>&1
      Start-Sleep -Milliseconds 900
      $sitePath = Join-Path $shotDir "07b-diagnose-site-1000x640.png"
      $cap = Capture $hwnd $sitePath
      $bmp = [System.Drawing.Bitmap]::FromFile($sitePath)
      StatsLine $mode "diagnose-site" $bmp
      $bmp.Dispose()
      Write-Output ("SITE|" + $mode + "|size=" + $cap[0] + "x" + $cap[1] + "|printwindow=" + $cap[2])
      # UIA: scroll patterns and header rects
      $root = [System.Windows.Automation.AutomationElement]::FromHandle($hwnd)
      $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
      $hdrNames = @((C @(0x7AD9,0x70B9)), (C @(0x7ED3,0x679C)), (C @(0x5404,0x6BB5,0x8017,0x65F6)), (C @(0x9996,0x5B57,0x8282)), (C @(0x603B,0x8BA1)))
      $minL = 1e9; $maxR = -1e9
      foreach ($e in $all) {
        $cur = $e.Current
        $ct = $cur.ControlType.ProgrammaticName
        $nm = $cur.Name
        if ($ct -match 'List|DataGrid|Table|Pane|Custom') {
          $pp = $null
          try {
            if ($e.TryGetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern, [ref]$pp)) {
              $sp = [System.Windows.Automation.ScrollPattern]$pp
              Write-Output ("UIA-SCROLL|" + $mode + "|type=" + $ct + "|name=" + $nm + "|hscrollable=" + $sp.Current.HorizontallyScrollable + "|hpercent=" + $sp.Current.HorizontalScrollPercent + "|hview=" + $sp.Current.HorizontalViewSize)
            }
          } catch {}
        }
        if ($hdrNames -contains $nm) {
          $rr = $cur.BoundingRectangle
          Write-Output ("UIA-HDR|" + $mode + "|" + $nm + "|x=" + [Math]::Round($rr.X,1) + "|w=" + [Math]::Round($rr.Width,1) + "|right=" + [Math]::Round($rr.X+$rr.Width,1))
          if ($rr.X -lt $minL) { $minL = $rr.X }
          if (($rr.X+$rr.Width) -gt $maxR) { $maxR = $rr.X + $rr.Width }
        }
      }
      if ($maxR -gt -1e8) { Write-Output ("UIA-TABLE|" + $mode + "|left=" + [Math]::Round($minL,1) + "|right=" + [Math]::Round($maxR,1) + "|width=" + [Math]::Round(($maxR-$minL),1)) }
      $wr = $hwnd
      $winRect = New-Object Win32V+RECT
      [void][Win32V]::GetWindowRect($hwnd, [ref]$winRect)
      Write-Output ("UIA-WIN|" + $mode + "|width=" + ($winRect.Right-$winRect.Left) + "|right=" + $winRect.Right)
    } else { Write-Output ("SITE|" + $mode + "|NO_SUBTAB") }
  }
  $exc1 = CountExc
  $aliveEnd = [bool](Get-Process -Id $procId -ErrorAction SilentlyContinue)
  Write-Output ("DONE-MODE|" + $mode + "|alive=" + $aliveEnd + "|exc_before=" + $exc0 + "|exc_after=" + $exc1)
  Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 600
  Stop-StartedApps
}

# ---------------- light ----------------
try {
  Run-Mode "light"

  # ---------------- dark ----------------
  $key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
  $old = (Get-ItemProperty -Path $key -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme
  if ($null -eq $old) { $old = 1 }
  try {
    Set-ItemProperty -Path $key -Name AppsUseLightTheme -Value 0 -Type DWord
    Start-Sleep -Milliseconds 500
    Write-Output ("REG|set AppsUseLightTheme=0 (was " + $old + ")")
    Run-Mode "dark"
  }
  finally {
    Set-ItemProperty -Path $key -Name AppsUseLightTheme -Value $old -Type DWord
    Write-Output ("REG|restored AppsUseLightTheme=" + $old)
  }
  Write-Output "ALLDONE"
}
finally {
  Stop-StartedApps
}
