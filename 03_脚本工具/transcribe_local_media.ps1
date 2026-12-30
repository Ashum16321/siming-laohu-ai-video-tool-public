param(
    [string]$InputPath,
    [string]$Category
)

$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent
$toolDir = Join-Path $rootDir "01_下载工具"
$ffmpeg = Join-Path $toolDir "ffmpeg\bin\ffmpeg.exe"
$whisperExe = Join-Path $rootDir "05_语音识别\runtime\whisper-cli.exe"
$modelPath = Join-Path $rootDir "05_语音识别\models\ggml-base-q5_1.bin"
$installer = Join-Path $PSScriptRoot "install_whisper.ps1"

if ([string]::IsNullOrWhiteSpace($InputPath)) { $InputPath = Read-Host "请粘贴本地视频或音频的完整路径" }
$InputPath = $InputPath.Trim('"')
if (-not (Test-Path -LiteralPath $InputPath -PathType Leaf)) {
    Write-Host "找不到本地媒体文件：$InputPath" -ForegroundColor Red
    exit 1
}
if ([string]::IsNullOrWhiteSpace($Category)) { $Category = Read-Host "请输入分类（直接回车为“未分类”）" }
if ([string]::IsNullOrWhiteSpace($Category)) { $Category = "未分类" }
$Category = $Category -replace '[\\/:*?"<>|]', '_'

if (-not (Test-Path -LiteralPath $ffmpeg)) { Write-Host "缺少 FFmpeg，请先检查或更新工具。" -ForegroundColor Red; exit 1 }
if (-not (Test-Path -LiteralPath $whisperExe) -or -not (Test-Path -LiteralPath $modelPath)) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$subtitleDir = Join-Path $rootDir "02_资料库\03_字幕文件\$Category"
$textDir = Join-Path $rootDir "02_资料库\04_纯文本\$Category"
New-Item -ItemType Directory -Force -Path $subtitleDir, $textDir | Out-Null

$baseName = [IO.Path]::GetFileNameWithoutExtension($InputPath)
$safeBaseName = $baseName -replace '[\\/:*?"<>|]', '_'
$outputTxt = Join-Path $textDir "$safeBaseName.txt"
$outputSrt = Join-Path $subtitleDir "$safeBaseName.srt"
$threads = [Math]::Max(1, [Math]::Floor([Environment]::ProcessorCount / 2))

# whisper.cpp 在 Windows 下可能无法可靠读取中文路径，因此使用公共 ASCII 临时目录。
$publicRoot = if ($env:PUBLIC) { $env:PUBLIC } else { "C:\Users\Public" }
$asciiRoot = Join-Path $publicRoot "SimingWhisperTemp"
$asciiRuntime = Join-Path $asciiRoot "runtime"
$asciiModelDir = Join-Path $asciiRoot "models"
$workDir = Join-Path $asciiRoot "work"
New-Item -ItemType Directory -Force -Path $asciiRuntime, $asciiModelDir, $workDir | Out-Null
$asciiWhisperExe = Join-Path $asciiRuntime "whisper-cli.exe"
$asciiModelPath = Join-Path $asciiModelDir "ggml-base-q5_1.bin"
if (-not (Test-Path -LiteralPath $asciiWhisperExe)) {
    Get-ChildItem -LiteralPath (Split-Path $whisperExe -Parent) -File | Copy-Item -Destination $asciiRuntime -Force
}
if (-not (Test-Path -LiteralPath $asciiModelPath) -or (Get-Item $asciiModelPath).Length -ne (Get-Item $modelPath).Length) {
    Copy-Item -LiteralPath $modelPath -Destination $asciiModelPath -Force
}

$workId = [guid]::NewGuid().ToString("N")
$wavPath = Join-Path $workDir "$workId.wav"
$workPrefix = Join-Path $workDir $workId
try {
    Write-Host "正在转换音频格式……" -ForegroundColor Cyan
    & $ffmpeg -hide_banner -loglevel error -y -i $InputPath -ar 16000 -ac 1 -c:a pcm_s16le $wavPath
    if ($LASTEXITCODE -ne 0) { throw "音频格式转换失败。" }
    Write-Host "正在本地识别文字……" -ForegroundColor Cyan
    & $asciiWhisperExe -m $asciiModelPath -f $wavPath -l auto -t $threads -otxt -osrt -of $workPrefix
    if ($LASTEXITCODE -ne 0) { throw "本地语音识别失败。" }
    if (-not (Test-Path -LiteralPath "$workPrefix.txt")) { throw "识别程序没有生成文字稿。" }
    Copy-Item -LiteralPath "$workPrefix.txt" -Destination $outputTxt -Force
    if (Test-Path -LiteralPath "$workPrefix.srt") { Copy-Item -LiteralPath "$workPrefix.srt" -Destination $outputSrt -Force }
}
finally {
    foreach ($temporary in @($wavPath, "$workPrefix.txt", "$workPrefix.srt")) {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    }
}

Write-Host "本地转写完成。" -ForegroundColor Green
Write-Host "文字稿：$outputTxt"
Write-Host "字幕：$outputSrt"
