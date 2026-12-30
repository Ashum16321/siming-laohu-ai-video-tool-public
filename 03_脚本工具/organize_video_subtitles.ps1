param(
    [Parameter(Mandatory = $true)]
    [string]$SourceDir,

    [Parameter(Mandatory = $true)]
    [string]$Category
)

$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent
$subtitleRoot = Join-Path $rootDir "02_资料库\03_字幕文件"
$categoryDir = Join-Path $subtitleRoot $Category
$converter = Join-Path $PSScriptRoot "subtitle_to_text.ps1"

if (-not (Test-Path -LiteralPath $SourceDir)) {
    Write-Host "没有找到视频保存目录，跳过字幕整理。" -ForegroundColor Yellow
    exit 0
}

$SourceDir = (Resolve-Path -LiteralPath $SourceDir).Path

$subtitleFiles = Get-ChildItem -LiteralPath $SourceDir -Recurse -File |
    Where-Object { $_.Extension -in @(".vtt", ".srt") }

if (-not $subtitleFiles) {
    Write-Host "本次视频没有可整理的字幕文件。" -ForegroundColor Yellow
    exit 0
}

foreach ($subtitle in $subtitleFiles) {
    $relative = $subtitle.FullName.Substring($SourceDir.Length).TrimStart("\")
    $target = Join-Path $categoryDir $relative
    New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) | Out-Null
    Copy-Item -LiteralPath $subtitle.FullName -Destination $target -Force
    Write-Host "已整理字幕：$relative"
}

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $converter
if ($LASTEXITCODE -ne 0) {
    throw "字幕已复制，但转换纯文本失败。"
}

Write-Host "字幕和纯文本已经整理完成。" -ForegroundColor Green
