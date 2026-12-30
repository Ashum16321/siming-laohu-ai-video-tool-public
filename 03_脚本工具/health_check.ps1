$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent
$toolDir = Join-Path $rootDir "01_下载工具"
. (Join-Path $PSScriptRoot "yt_dlp_common.ps1")

$ytdlp = Join-Path $toolDir "yt-dlp.exe"
$ffmpeg = Join-Path $toolDir "ffmpeg\bin\ffmpeg.exe"
$whisper = Join-Path $rootDir "05_语音识别\runtime\whisper-cli.exe"
$model = Join-Path $rootDir "05_语音识别\models\ggml-base-q5_1.bin"
$settings = Read-FourmingSettings -ConfigPath (Join-Path $toolDir "用户设置.ini")
$checks = [ordered]@{
    checked_at = (Get-Date).ToString("o")
    tool_root = $rootDir
    ytdlp_exists = Test-Path -LiteralPath $ytdlp
    ffmpeg_exists = Test-Path -LiteralPath $ffmpeg
    whisper_exists = Test-Path -LiteralPath $whisper
    whisper_model_exists = Test-Path -LiteralPath $model
    proxy_enabled = ($settings["proxy_enabled"] -eq "1")
    proxy_reachable = $null
    auth_mode = $null
    browser_cookie_source = [string]$settings["browser_cookie_source"]
    authentication_test = "not_run"
    failure_kind = ""
}

try { $checks.auth_mode = Get-FourmingAuthMode -Settings $settings }
catch { $checks.auth_mode = "invalid"; $checks.failure_kind = "config" }

if ($checks.proxy_enabled -and $settings["proxy_url"]) {
    try {
        $uri = [Uri]$settings["proxy_url"]
        $client = New-Object Net.Sockets.TcpClient
        $connect = $client.BeginConnect($uri.Host, $uri.Port, $null, $null)
        $checks.proxy_reachable = $connect.AsyncWaitHandle.WaitOne(3000, $false) -and $client.Connected
        $client.Close()
    }
    catch { $checks.proxy_reachable = $false }
}

Write-Host ""
Write-Host "四明老胡工具健康检查" -ForegroundColor Cyan
Write-Host "yt-dlp：$($checks.ytdlp_exists)"
Write-Host "FFmpeg：$($checks.ffmpeg_exists)"
Write-Host "Whisper：$($checks.whisper_exists)；模型：$($checks.whisper_model_exists)"
Write-Host "代理可达：$($checks.proxy_reachable)"
Write-Host "认证模式：$($checks.auth_mode)；浏览器：$($checks.browser_cookie_source)"

if (-not $checks.ytdlp_exists -or -not $checks.ffmpeg_exists) {
    $checks.failure_kind = "missing_component"
}
else {
    $url = Read-Host "可粘贴一个 YouTube 链接测试身份验证；直接回车只检查本地组件"
    if (-not [string]::IsNullOrWhiteSpace($url)) {
        try {
            $common = Get-FourmingYtDlpCommonArgs -Settings $settings -ToolDir $toolDir -FfmpegDir (Split-Path $ffmpeg -Parent)
            $testArgs = $common + @("--simulate", "-f", "bv*+ba/b", "--print", "__VIDEO_ID__:%(id)s", "--print", "__FORMAT__:%(format_id)s", $url)
            $result = Invoke-FourmingYtDlp -YtDlp $ytdlp -Arguments $testArgs
            $logPath = Write-FourmingDiagnosticLog -RootDir $rootDir -Operation "healthcheck" -Result $result
            $outputText = $result.Output -join [Environment]::NewLine
            $detectedKind = Get-FourmingYtDlpFailureKind -OutputText $outputText
            $blockingWarnings = @("cookie_decrypt", "cookie_expired", "login_required", "po_token", "cookie_locked", "network")
            if ($result.ExitCode -eq 0 -and $detectedKind -notin $blockingWarnings) {
                $checks.authentication_test = "passed"
                Write-Host "YouTube 素材访问测试通过。" -ForegroundColor Green
            }
            else {
                $checks.authentication_test = "failed"
                $checks.failure_kind = if ($detectedKind -eq "other") { "download_test_failed" } else { $detectedKind }
                Show-FourmingYtDlpFailure -Kind $checks.failure_kind
            }
            Write-Host "净化日志：$logPath"
        }
        catch {
            $checks.authentication_test = "failed"
            $checks.failure_kind = "config_or_browser_state"
            Write-Host $_.Exception.Message -ForegroundColor Red
        }
    }
}

$reportDir = Join-Path $rootDir "诊断日志"
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null
$reportPath = Join-Path $reportDir ("{0}_healthcheck.json" -f (Get-Date -Format "yyyyMMdd_HHmmss"))
$checks | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $reportPath -Encoding UTF8
Write-Host "健康检查报告：$reportPath"
if ($checks.failure_kind) { exit 2 }
exit 0
