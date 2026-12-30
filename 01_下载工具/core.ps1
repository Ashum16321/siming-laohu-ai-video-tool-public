param(
    [ValidateSet("video", "audio", "subtitle")]
    [string]$Mode
)

$ErrorActionPreference = "Stop"
$toolDir = $PSScriptRoot
$rootDir = Split-Path $toolDir -Parent
$scriptDir = Join-Path $rootDir "03_脚本工具"
$ytdlp = Join-Path $toolDir "yt-dlp.exe"
$ffmpegDir = Join-Path $toolDir "ffmpeg\bin"
. (Join-Path $scriptDir "yt_dlp_common.ps1")

if (-not (Test-Path -LiteralPath $ytdlp)) {
    Write-Host "尚未安装下载组件，请先选择“检查或更新工具”。" -ForegroundColor Yellow
    exit 1
}

$url = Read-Host "请粘贴视频链接"
if ([string]::IsNullOrWhiteSpace($url)) { Write-Host "没有输入链接，操作已取消。"; exit 1 }
$category = Read-Host "请输入分类（直接回车为“未分类”）"
if ([string]::IsNullOrWhiteSpace($category)) { $category = "未分类" }
$category = $category -replace '[\\/:*?"<>|]', '_'

$settings = Read-FourmingSettings -ConfigPath (Join-Path $toolDir "用户设置.ini")
try {
    $common = Get-FourmingYtDlpCommonArgs -Settings $settings -ToolDir $toolDir -FfmpegDir $ffmpegDir
}
catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host "请先运行菜单10“健康检查”。" -ForegroundColor Yellow
    exit 3
}

switch ($Mode) {
    "video" {
        $dest = Join-Path $rootDir "02_资料库\01_原始视频\$category"
        $args = $common + @(
            "-f", "bv*+ba/b", "--merge-output-format", "mp4",
            "--write-subs", "--write-auto-subs", "--sub-langs", "zh.*,en.*",
            "--write-thumbnail", "--write-description", "--embed-metadata",
            "-o", (Join-Path $dest "%(title)s\%(title)s.%(ext)s"), $url
        )
    }
    "audio" {
        $dest = Join-Path $rootDir "02_资料库\02_音频\$category"
        $args = $common + @(
            "-x", "--audio-format", "mp3", "--audio-quality", "0",
            "-o", (Join-Path $dest "%(title)s.%(ext)s"), $url
        )
    }
    "subtitle" {
        $dest = Join-Path $rootDir "02_资料库\03_字幕文件\$category"
        $args = $common + @(
            "--skip-download", "--write-subs", "--write-auto-subs",
            "--sub-langs", "zh.*,en.*", "-o", (Join-Path $dest "%(title)s.%(ext)s"), $url
        )
    }
}

New-Item -ItemType Directory -Force -Path $dest | Out-Null
$operationStart = (Get-Date).AddSeconds(-2)
Write-Host "开始处理，请保持窗口打开……" -ForegroundColor Cyan
$result = Invoke-FourmingYtDlp -YtDlp $ytdlp -Arguments $args
$logPath = Write-FourmingDiagnosticLog -RootDir $rootDir -Operation $Mode -Result $result
$outputText = $result.Output -join [Environment]::NewLine

$videoSucceeded = $false
if ($Mode -eq "video") {
    $videoSucceeded = [bool](Get-ChildItem -LiteralPath $dest -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in @(".mp4", ".mkv", ".webm", ".mov", ".m4v") -and $_.LastWriteTime -ge $operationStart })
}

if ($result.ExitCode -ne 0 -and -not ($Mode -eq "video" -and $videoSucceeded)) {
    $kind = Get-FourmingYtDlpFailureKind -OutputText $outputText
    if ($Mode -eq "subtitle" -and $kind -eq "no_subtitles") {
        Write-Host "该视频没有可下载字幕。请选择菜单3下载音频并离线识别。" -ForegroundColor Yellow
        exit 2
    }
    Show-FourmingYtDlpFailure -Kind $kind
    Write-Host "净化诊断日志：$logPath"
    if ($kind -in @("cookie_decrypt", "cookie_expired", "login_required", "po_token")) {
        Write-Host "不要反复请求 YouTube；可改用菜单11“本地视频转文字”。" -ForegroundColor Yellow
    }
    exit $result.ExitCode
}

if ($Mode -eq "video" -and $videoSucceeded) {
    if ($result.ExitCode -ne 0) { Write-Host "视频已生成；附加资源存在警告。" -ForegroundColor Yellow }
    $organizer = Join-Path $scriptDir "organize_video_subtitles.ps1"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $organizer -SourceDir $dest -Category $category
    if ($LASTEXITCODE -ne 0) { Write-Host "视频已完成，但字幕整理失败，可稍后选择菜单4。" -ForegroundColor Yellow }
}

Write-Host "处理完成。文件保存在：$dest" -ForegroundColor Green
Write-Host "净化诊断日志：$logPath"
