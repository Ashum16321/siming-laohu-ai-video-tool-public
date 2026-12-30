@echo off
chcp 65001 >nul
setlocal
title 配置微信公众号密钥

set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS_EXE%" (
    echo 未找到 Windows PowerShell，无法配置。
    echo 请联系协助者检查 Windows 系统组件。
    pause
    exit /b 1
)

"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0配置微信公众号密钥.ps1"
set "RESULT=%ERRORLEVEL%"

echo.
if not "%RESULT%"=="0" (
    echo 配置没有完成。请阅读上方红色提示后重新运行。
) else (
    echo 配置已完成，可以关闭此窗口。
)
pause
exit /b %RESULT%
