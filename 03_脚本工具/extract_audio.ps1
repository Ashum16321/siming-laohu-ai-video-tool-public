param([string]$InputPath)

$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent
$ffmpeg = Join-Path $rootDir "01_下载工具\ffmpeg\bin\ffmpeg.exe"
$outputDir = Join-Path $rootDir "02_资料库\02_音频\本地提取"

if (-not (Test-Path $ffmpeg)) {
    Write-Host "没有找到 FFmpeg，请先在主菜单选择检查或更新工具。" -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($InputPath)) {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = [System.Windows.Forms.OpenFileDialog]::new()
    $dialog.Title = "请选择已经下载的视频"
    $dialog.Filter = "视频文件|*.mp4;*.mkv;*.webm;*.mov;*.avi|所有文件|*.*"
    $initialDir = Join-Path $rootDir "02_资料库\01_原始视频"
    if (Test-Path $initialDir) { $dialog.InitialDirectory = $initialDir }
    if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
        Write-Host "没有选择视频，操作已取消。" -ForegroundColor Yellow
        exit 0
    }
    $InputPath = $dialog.FileName
}

if (-not (Test-Path -LiteralPath $InputPath -PathType Leaf)) {
    Write-Host "找不到所选视频。" -ForegroundColor Red
    exit 1
}

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$baseName = [IO.Path]::GetFileNameWithoutExtension($InputPath)
$outputPath = Join-Path $outputDir ($baseName + ".mp3")
if (Test-Path -LiteralPath $outputPath) {
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $outputPath = Join-Path $outputDir ($baseName + "-" + $stamp + ".mp3")
}

Write-Host "正在从本地视频提取 MP3，不需要联网……" -ForegroundColor Cyan
& $ffmpeg -hide_banner -loglevel warning -i $InputPath -map 0:a:0 -vn -codec:a libmp3lame -q:a 0 -map_metadata 0 $outputPath
if ($LASTEXITCODE -ne 0) {
    Write-Host "提取失败：所选文件可能没有音轨或文件不完整。" -ForegroundColor Red
    exit $LASTEXITCODE
}

Write-Host ""
Write-Host "音频提取完成：" -ForegroundColor Green
Write-Host $outputPath
