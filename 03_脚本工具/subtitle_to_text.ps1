$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent
$sourceDir = Join-Path $rootDir "02_资料库\03_字幕文件"
$outputDir = Join-Path $rootDir "02_资料库\04_纯文本"

if (-not (Test-Path $sourceDir)) {
    Write-Host "尚未找到字幕文件。" -ForegroundColor Yellow
    exit
}

$files = Get-ChildItem -Path $sourceDir -Recurse -File |
    Where-Object { $_.Extension -in @(".vtt", ".srt") }

if (-not $files) {
    Write-Host "没有可转换的 VTT 或 SRT 字幕。" -ForegroundColor Yellow
    exit
}

foreach ($file in $files) {
    $relative = $file.FullName.Substring($sourceDir.Length).TrimStart("\")
    $target = Join-Path $outputDir ([IO.Path]::ChangeExtension($relative, ".txt"))
    New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) | Out-Null

    $lines = Get-Content -LiteralPath $file.FullName -Encoding UTF8
    $result = [System.Collections.Generic.List[string]]::new()
    $previous = ""
    foreach ($line in $lines) {
        $clean = $line.Trim()
        if (-not $clean -or $clean -eq "WEBVTT" -or $clean -match "-->" -or $clean -match "^\d+$" -or $clean -match "^(Kind|Language):") { continue }
        $clean = $clean -replace "<[^>]+>", ""
        $clean = [Net.WebUtility]::HtmlDecode($clean)
        if ($clean -and $clean -ne $previous) {
            $result.Add($clean)
            $previous = $clean
        }
    }
    $result | Set-Content -LiteralPath $target -Encoding UTF8
    Write-Host "已转换：$relative"
}

Write-Host ""
Write-Host "全部转换完成，纯文本保存在：" -ForegroundColor Green
Write-Host $outputDir
