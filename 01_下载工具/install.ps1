$ErrorActionPreference = "Stop"
$toolDir = $PSScriptRoot
$ytdlpUrl = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe"
$ffmpegUrl = "https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip"

Write-Host "正在检查并更新 yt-dlp……" -ForegroundColor Cyan
Invoke-WebRequest -Uri $ytdlpUrl -OutFile (Join-Path $toolDir "yt-dlp.exe")

$ffmpegExe = Join-Path $toolDir "ffmpeg\bin\ffmpeg.exe"
if (-not (Test-Path $ffmpegExe)) {
    Write-Host "正在首次安装 FFmpeg（文件较大，请耐心等待）……" -ForegroundColor Cyan
    $sessionId = [Guid]::NewGuid().ToString("N")
    $zip = Join-Path $env:TEMP "siming-ffmpeg-$sessionId.zip"
    $extract = Join-Path $env:TEMP "siming-ffmpeg-$sessionId"
    Invoke-WebRequest -Uri $ffmpegUrl -OutFile $zip
    if (Test-Path $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
    $bin = Get-ChildItem -Path $extract -Directory | Select-Object -First 1 | ForEach-Object { Join-Path $_.FullName "bin" }
    if (-not $bin -or -not (Test-Path (Join-Path $bin "ffmpeg.exe"))) {
        throw "FFmpeg 安装包结构异常。"
    }
    New-Item -ItemType Directory -Force -Path (Join-Path $toolDir "ffmpeg") | Out-Null
    Copy-Item -LiteralPath $bin -Destination (Join-Path $toolDir "ffmpeg") -Recurse -Force
    Remove-Item -LiteralPath $zip -Force
    Remove-Item -LiteralPath $extract -Recurse -Force
}

Write-Host ""
Write-Host "安装或更新完成。" -ForegroundColor Green
& (Join-Path $toolDir "yt-dlp.exe") --version
& $ffmpegExe -version | Select-Object -First 1
