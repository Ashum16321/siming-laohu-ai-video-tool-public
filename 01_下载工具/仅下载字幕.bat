@echo off
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\03_脚本工具\smart_subtitle.ps1"
pause
