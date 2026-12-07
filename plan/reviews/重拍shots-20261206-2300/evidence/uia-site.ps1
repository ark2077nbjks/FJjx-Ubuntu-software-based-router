param([string]$Snap = "C:\Users\adminzyfy\AppData\Local\Temp\opencode\np-verify-20261206")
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
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
if (-not ("Win32U" -as [type])) {
Add-Type @"
using System; using System.Runtime.InteropServices;
public class Win32U {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
}
"@
}
function C([int[]]$codes) { -join ($codes | ForEach-Object { [char]$_ }) }
$exe = Join-Path $Snap "app-debug\NetPanel.exe"
$dataDir = Join-Path $Snap "data"
try {
if (Test-Path $dataDir) { Remove-Item $dataDir -Recurse -Force }
New-Item -ItemType Directory -Force $dataDir | Out-Null
$seed = "C:\Users\adminzyfy\AppData\Local\Temp\opencode\np-t1-20261206\data"
foreach ($f in @("remote.json","campus.json","schema.version")) { Copy-Item (Join-Path $seed $f) $dataDir -Force }
New-Item -ItemType Directory -Force (Join-Path $dataDir "tmp") | Out-Null
$diag = C @(0x8BCA,0x65AD)
$site = C @(0x7AD9,0x70B9,0x8FDE,0x901A)
$proc = Start-Process -FilePath $exe -ArgumentList '--multi',("--page=" + $diag) -WorkingDirectory $Snap -PassThru
$script:StartedPids.Add([int]$proc.Id)
$t=0; while ($t -lt 60) { $a=Get-Process -Id $proc.Id -ErrorAction SilentlyContinue; if (-not $a) { Write-Output "DEAD"; exit 1 }; if ($a.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 250; $t++ }
$hwnd=[IntPtr]$a.MainWindowHandle
[void][Win32U]::SetWindowPos($hwnd,[IntPtr]::Zero,0,0,1000,640,0x16)
Start-Sleep -Milliseconds 900
$st = ((& orca computer get-app-state --app ("pid:"+$proc.Id) --no-screenshot 2>&1) -join "`n")
$m=[regex]::Match($st,'(\d+) [^\n]*?'+[regex]::Escape($site))
if(-not $m.Success){ Write-Output "NO_SITE"; Stop-Process -Id $proc.Id -Force; exit 1 }
$null = & orca computer click --app ("pid:"+$proc.Id) --element-index ([int]$m.Groups[1].Value) --no-screenshot 2>&1
Start-Sleep -Milliseconds 900
$wr=New-Object Win32U+RECT; [void][Win32U]::GetWindowRect($hwnd,[ref]$wr)
Write-Output ("WINDOW|L="+$wr.Left+"|T="+$wr.Top+"|R="+$wr.Right+"|B="+$wr.Bottom+"|W="+($wr.Right-$wr.Left)+"|H="+($wr.Bottom-$wr.Top))
$root=[System.Windows.Automation.AutomationElement]::FromHandle($hwnd)
$all=$root.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
$hdrNames=@((C @(0x7AD9,0x70B9)),(C @(0x7ED3,0x679C)),(C @(0x5404,0x6BB5,0x8017,0x65F6)),(C @(0x9996,0x5B57,0x8282)),(C @(0x603B,0x8BA1)))
foreach($e in $all){
  $cur=$e.Current; $ct=$cur.ControlType.ProgrammaticName; $nm=$cur.Name
  $rr=$cur.BoundingRectangle
  if($ct -match 'DataGrid|List|Table|Pane' -and ($nm -like '*VisibleSite*' -or $ct -match 'DataGrid|List|Table')){
    $pp=$null; $hs=""; 
    try{ if($e.TryGetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern,[ref]$pp)){ $sp=[System.Windows.Automation.ScrollPattern]$pp; $hs="|hscrollable="+$sp.Current.HorizontallyScrollable+"|hview="+$sp.Current.HorizontalViewSize+"|hpercent="+$sp.Current.HorizontalScrollPercent } }catch{}
    Write-Output ("EL|"+$ct+"|name="+$nm+"|L="+[Math]::Round($rr.X,1)+"|T="+[Math]::Round($rr.Y,1)+"|W="+[Math]::Round($rr.Width,1)+"|H="+[Math]::Round($rr.Height,1)+$hs)
  }
  if($hdrNames -contains $nm){ $rr2=$cur.BoundingRectangle; Write-Output ("HDR|"+$nm+"|L="+[Math]::Round($rr2.X,1)+"|R="+[Math]::Round($rr2.X+$rr2.Width,1)+"|W="+[Math]::Round($rr2.Width,1)) }
}
Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
Write-Output "DONE"
}
finally {
  Stop-StartedApps
}