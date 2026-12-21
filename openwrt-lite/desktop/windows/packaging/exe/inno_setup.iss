; GrayRouter Desk 安装器（Inno Setup 6）—— v0.8.0 在线更新的「安装版」载体。
;
; 参考 FlClash inno_setup.iss（GPL-3.0，见 assets/licenses/FlClash-GPL-3.0.txt）：
;   · 安装到 {localappdata}\Programs\GrayRouterDesk，PrivilegesRequired=lowest（免 UAC，用户目录可写）
;   · 桌面端以 unins000.exe 是否存在判断「安装版」；应用内点「下载并更新」时用
;       grayrouter-desk-<ver>-windows-x64-setup.exe /SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=<pid>
;     启动本安装器并立即退出。本脚本等旧进程退出（WaitForUpdatingApp）→ 结束 {app} 目录内的残留进程
;     （KillProcesses）→ 覆盖安装 → [Run] ... Check: IsAppUpdate 自动重启应用。
;   · 配置在 %APPDATA%\GrayRouterDesk\config.json（不在安装目录），覆盖安装不丢账号与设置。
;   · 只做手动检查（应用不启动静默检查）；便携 zip 版没有 unins000.exe，应用会改为打开发布页。
;
; 编译（打包脚本 tool/pack_release.py 会自动调用；手动编译同样可行）：
;   "C:\Users\adminzyfy\AppData\Local\Programs\Inno Setup 6\ISCC.exe" /DAppVersion=0.8.3.1 inno_setup.iss
; 产物：..\..\..\..\..\_release\grayrouter-desk-<AppVersion>-windows-x64-setup.exe
;
; 注意：文件必须保持 UTF-8 with BOM 或纯 ASCII，否则 ISCC 会按系统 ANSI 码页误读中文。

#ifndef AppVersion
  #define AppVersion "0.8.3.1"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutDir
  #define OutDir "..\..\..\..\..\_release"
#endif

#define AppName "GrayRouter Desk"
#define AppExeName "grayrouter_desk.exe"

[Setup]
; AppId 固定不变：Inno 用它识别「同一个软件的升级安装」。不要改。
AppId={{9E2C6B4A-7D31-4F5E-B0A8-5C1D3E6F7A90}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=GrayRouter
AppPublisherURL=https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router
AppSupportURL=https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/issues
AppUpdatesURL=https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases
VersionInfoCompany=GrayRouter
VersionInfoDescription=GrayRouter Desk 安装器
VersionInfoProductName={#AppName}
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\GrayRouterDesk
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableStartupPrompt=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutDir}
OutputBaseFilename=grayrouter-desk-{#AppVersion}-windows-x64-setup
SetupIconFile=..\..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
UninstallDisplayName={#AppName}
Compression=lzma
SolidCompression=yes
WizardStyle=modern
ShowLanguageDialog=no

[Languages]
; 第一条（简体中文）为默认语言：ShowLanguageDialog=no 时不弹选择框，直接使用第一条。
Name: "chinesesimplified"; MessagesFile: "ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
; 应用内更新：安装完成后自动重启应用（/SILENT 下 silent 为真，所以这行不能带 skipifsilent）。
Filename: "{app}\{#AppExeName}"; Flags: nowait; Check: IsAppUpdate

[Code]
const
  SYNCHRONIZE = $00100000;

function OpenProcess(dwDesiredAccess: DWORD; bInheritHandle: BOOL; dwProcessId: DWORD): THandle;
  external 'OpenProcess@kernel32.dll stdcall';
function WaitForSingleObject(hHandle: THandle; dwMilliseconds: DWORD): DWORD;
  external 'WaitForSingleObject@kernel32.dll stdcall';
function CloseHandle(hObject: THandle): BOOL;
  external 'CloseHandle@kernel32.dll stdcall';

// 应用以 /updatefrom=<pid> 启动本安装器后随即退出（见 lib/core/app_update.dart）。
function UpdatingAppPid: Integer;
begin
  Result := StrToIntDef(ExpandConstant('{param:updatefrom|0}'), 0);
end;

function IsAppUpdate: Boolean;
begin
  Result := UpdatingAppPid > 0;
end;

// 等旧进程自己退出（最多 15 秒），拿不到句柄（已退出）就直接继续。
procedure WaitForUpdatingApp;
var
  Handle: THandle;
begin
  if not IsAppUpdate then
    Exit;
  Handle := OpenProcess(SYNCHRONIZE, False, UpdatingAppPid);
  if Handle <> 0 then
  begin
    WaitForSingleObject(Handle, 15000);
    CloseHandle(Handle);
  end;
end;

// 只结束从本安装目录 {app} 启动的 grayrouter_desk.exe：
// 便携版可能同时在另一个目录运行，不能按进程名误杀。
procedure KillProcesses;
var
  AppDir: String;
  ResultCode: Integer;
begin
  AppDir := AddBackslash(ExpandConstant('{app}'));
  StringChangeEx(AppDir, '''', '''''', True);
  Exec('powershell.exe',
    '-NoProfile -NonInteractive -Command "Get-Process -Name grayrouter_desk -ErrorAction SilentlyContinue | ' +
    'Where-Object { $_.Path -and $_.Path.StartsWith(''' + AppDir + ''', [StringComparison]::OrdinalIgnoreCase) } | Stop-Process -Force"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  WaitForUpdatingApp;
  KillProcesses;
  Result := '';
end;

function InitializeUninstall(): Boolean;
begin
  KillProcesses;
  Result := True;
end;
