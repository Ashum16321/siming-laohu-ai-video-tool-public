@echo off
chcp 65001 >nul
setlocal
title 登录 GitHub

set "GH_EXE="
for /f "delims=" %%G in ('where gh.exe 2^>nul') do (
    if not defined GH_EXE set "GH_EXE=%%G"
)

if not defined GH_EXE if exist "%~dp0..\..\..\.local-tools\gh_2.96.0\bin\gh.exe" (
    set "GH_EXE=%~dp0..\..\..\.local-tools\gh_2.96.0\bin\gh.exe"
)
if not defined GH_EXE if exist "%LOCALAPPDATA%\Programs\GitHub CLI\gh.exe" (
    set "GH_EXE=%LOCALAPPDATA%\Programs\GitHub CLI\gh.exe"
)
if not defined GH_EXE if exist "%ProgramFiles%\GitHub CLI\gh.exe" (
    set "GH_EXE=%ProgramFiles%\GitHub CLI\gh.exe"
)

if not defined GH_EXE (
    echo 未找到 GitHub CLI（gh.exe）。
    echo 请先安装 GitHub CLI，或把 gh.exe 放入 PATH。
    echo 本工具也会自动查找项目根目录下的 .local-tools。
    pause
    exit /b 1
)

echo 将使用：
echo %GH_EXE%
echo.
"%GH_EXE%" auth status --hostname github.com >nul 2>&1
if "%ERRORLEVEL%"=="0" (
    echo 当前电脑已经登录 GitHub，无需重复登录。
    "%GH_EXE%" auth status --hostname github.com
    pause
    exit /b 0
)

echo 即将打开浏览器进行 GitHub 官方设备登录。
echo 页面显示成功后，请返回本窗口等待结果。
echo.
"%GH_EXE%" auth login --hostname github.com --git-protocol https --web
set "RESULT=%ERRORLEVEL%"

echo.
if not "%RESULT%"=="0" (
    echo GitHub 登录未完成，请检查上方提示后重试。
    pause
    exit /b %RESULT%
)

"%GH_EXE%" auth status --hostname github.com
if not "%ERRORLEVEL%"=="0" (
    echo 登录命令已结束，但状态校验没有通过，请重新运行本文件。
    pause
    exit /b 1
)

echo.
echo GitHub 登录成功。
pause
exit /b 0
