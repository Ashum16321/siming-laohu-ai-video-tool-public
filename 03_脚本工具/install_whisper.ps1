param([switch]$AcceptDownload)

$ErrorActionPreference = "Stop"

$rootDir = Split-Path $PSScriptRoot -Parent
$voiceDir = Join-Path $rootDir "05_语音识别"
$runtimeDir = Join-Path $voiceDir "runtime"
$modelDir = Join-Path $voiceDir "models"
$tempDir = Join-Path $voiceDir "temp"
$whisperExe = Join-Path $runtimeDir "whisper-cli.exe"
$modelPath = Join-Path $modelDir "ggml-base-q5_1.bin"
$configPath = Join-Path $rootDir "01_下载工具\用户设置.ini"

$runtimeUrl = "https://github.com/ggml-org/whisper.cpp/releases/download/v1.9.1/whisper-bin-x64.zip"
$runtimeSha256 = "7d8be46ecd31828e1eb7a2ecdd0d6b314feafd82163038ab6092594b0a063539"
$modelUrl = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base-q5_1.bin?download=true"
$modelSha1 = "a3733eda680ef76256db5fc5dd9de8629e62c5e7"

New-Item -ItemType Directory -Force -Path $runtimeDir, $modelDir, $tempDir | Out-Null

$settings = @{}
if (Test-Path $configPath) {
    Get-Content $configPath -Encoding UTF8 | ForEach-Object {
        if ($_ -match '^\s*([^#;][^=]*)=(.*)$') {
            $settings[$matches[1].Trim()] = $matches[2].Trim()
        }
    }
}

function Invoke-Download {
    param([string]$Url, [string]$Destination)
    $baseArgs = @("-L", "--fail", "--retry", "5", "--retry-delay", "2", "-o", $Destination, $Url)

    Write-Host "先尝试直接下载……"
    & curl.exe @baseArgs
    if ($LASTEXITCODE -eq 0) { return }

    if ($settings["proxy_enabled"] -eq "1" -and $settings["proxy_url"]) {
        Write-Host "直连失败，改用配置中的代理重新下载……" -ForegroundColor Yellow
        if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
        $proxyArgs = @("-L", "--fail", "--retry", "5", "--retry-delay", "2", "--proxy", $settings["proxy_url"], "-o", $Destination, $Url)
        & curl.exe @proxyArgs
        if ($LASTEXITCODE -eq 0) { return }
    }

    throw "下载失败：$Url"
}

if (-not (Test-Path $whisperExe)) {
    Write-Host "正在下载离线语音识别程序（约 8MB）……" -ForegroundColor Cyan
    $runtimeZip = Join-Path $tempDir "whisper-bin-x64.zip"
    Invoke-Download -Url $runtimeUrl -Destination $runtimeZip
    $actualHash = (Get-FileHash -LiteralPath $runtimeZip -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $runtimeSha256) {
        Remove-Item -LiteralPath $runtimeZip -Force
        throw "语音识别程序校验失败，请重新运行。"
    }
    Expand-Archive -LiteralPath $runtimeZip -DestinationPath $runtimeDir -Force
    Remove-Item -LiteralPath $runtimeZip -Force

    $nestedExe = Get-ChildItem -LiteralPath $runtimeDir -Recurse -Filter "whisper-cli.exe" -File |
        Select-Object -First 1
    if ($nestedExe -and $nestedExe.DirectoryName -ne $runtimeDir) {
        Get-ChildItem -LiteralPath $nestedExe.DirectoryName -File | Copy-Item -Destination $runtimeDir -Force
    }
}

if (-not (Test-Path $modelPath)) {
    Write-Host "首次使用需要下载中文语音识别模型（约 57MB）。" -ForegroundColor Cyan
    if (-not $AcceptDownload) {
    $answer = Read-Host "现在下载吗？直接按回车表示“是”"
    if ($answer -and $answer -notmatch '^(y|yes|是)$') {
        Write-Host "已取消。需要时可再次运行本安装程序。" -ForegroundColor Yellow
        exit 2
    }
    }

    $modelPart = "$modelPath.part"
    Invoke-Download -Url $modelUrl -Destination $modelPart
    $actualModelHash = (Get-FileHash -LiteralPath $modelPart -Algorithm SHA1).Hash.ToLowerInvariant()
    if ($actualModelHash -ne $modelSha1) {
        Remove-Item -LiteralPath $modelPart -Force
        throw "语音识别模型校验失败，请重新运行。"
    }
    Move-Item -LiteralPath $modelPart -Destination $modelPath -Force
}

if (-not (Test-Path $whisperExe) -or -not (Test-Path $modelPath)) {
    throw "离线语音识别组件不完整，请重新运行安装。"
}

Write-Host ""
Write-Host "离线语音识别组件已经准备好。" -ForegroundColor Green
Write-Host "程序：$whisperExe"
Write-Host "模型：$modelPath"
