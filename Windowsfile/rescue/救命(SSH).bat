@echo off
chcp 65001 >nul
setlocal
title GrayRouter SSH 救援

set "SCRIPT=%~dp0救命(SSH).ps1"
if not exist "%SCRIPT%" (
    echo 发生了什么：找不到 SSH 救援脚本。
    echo 可能原因：救援文件没有放在同一目录。
    echo 怎么解决：将救援文件放回同一目录后重试。
    pause
    exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "RC=%ERRORLEVEL%"
echo.
pause
exit /b %RC%
