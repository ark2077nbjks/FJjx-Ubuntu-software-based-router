@echo off
chcp 65001 >nul
setlocal
title GrayRouter 本机网络恢复

net session >nul 2>&1
if errorlevel 1 (
    echo 本机网络恢复需要管理员权限，正在请求 UAC 确认。
    powershell.exe -NoProfile -Command "$p = Start-Process -FilePath '%~f0' -Verb RunAs -PassThru -Wait; exit $p.ExitCode"
    if errorlevel 1 (
        echo 发生了什么：无法取得管理员权限。
        echo 可能原因：UAC 请求被取消。
        echo 怎么解决：在本机以管理员身份重新运行本工具。
        pause
        exit /b 1
    )
    exit /b 0
)

set "SCRIPT=%~dp0恢复网络默认.ps1"
if not exist "%SCRIPT%" (
    echo 发生了什么：找不到网络恢复脚本。
    echo 可能原因：救援文件没有放在同一目录。
    echo 怎么解决：将救援文件放回同一目录后重试。
    pause
    exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (
    echo 恢复步骤和末尾连通检查均已通过。
) else (
    echo 网络恢复未确认，脚本退出码 %RC%。
)
pause
exit /b %RC%
