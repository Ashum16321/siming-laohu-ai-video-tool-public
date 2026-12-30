$ErrorActionPreference = "Stop"

function Read-FourmingSettings {
    param([Parameter(Mandatory = $true)][string]$ConfigPath)

    $settings = @{}
    if (Test-Path -LiteralPath $ConfigPath) {
        Get-Content -LiteralPath $ConfigPath -Encoding UTF8 | ForEach-Object {
            if ($_ -match '^\s*([^#;][^=]*)=(.*)$') {
                $settings[$matches[1].Trim()] = $matches[2].Trim()
            }
        }
    }
    return $settings
}

function Get-FourmingAuthMode {
    param([hashtable]$Settings)

    $mode = [string]$Settings["auth_mode"]
    if ([string]::IsNullOrWhiteSpace($mode)) {
        if ($Settings["use_chrome_cookies"] -eq "1") { return "browser" }
        return "none"
    }
    $mode = $mode.ToLowerInvariant()
    if ($mode -notin @("none", "browser", "cookie_file")) {
        throw "auth_mode 只能是 none、browser 或 cookie_file，当前值为：$mode"
    }
    return $mode
}

function Get-FourmingYtDlpCommonArgs {
    param(
        [Parameter(Mandatory = $true)][hashtable]$Settings,
        [Parameter(Mandatory = $true)][string]$ToolDir,
        [string]$FfmpegDir
    )

    $args = @(
        "--no-playlist",
        "--windows-filenames",
        "--newline",
        "--force-ipv4",
        "--socket-timeout", "30",
        "--retries", "10",
        "--extractor-retries", "10",
        "--fragment-retries", "10",
        "--retry-sleep", "linear=1::2",
        "--js-runtimes", "node"
    )

    if ($FfmpegDir -and (Test-Path -LiteralPath $FfmpegDir)) {
        $args += @("--ffmpeg-location", $FfmpegDir)
    }

    if ($Settings["proxy_enabled"] -eq "1" -and $Settings["proxy_url"]) {
        $args += @("--proxy", [string]$Settings["proxy_url"])
        Write-Host "已启用代理。"
    }

    $mode = Get-FourmingAuthMode -Settings $Settings
    switch ($mode) {
        "none" {
            Write-Host "身份验证：未启用浏览器 Cookie。" -ForegroundColor Yellow
        }
        "browser" {
            $browser = [string]$Settings["browser_cookie_source"]
            if ([string]::IsNullOrWhiteSpace($browser)) { $browser = "chrome" }
            $browser = $browser.ToLowerInvariant()
            if ($browser -notin @("chrome", "firefox", "edge")) {
                throw "browser_cookie_source 只能是 chrome、firefox 或 edge。"
            }

            $processName = if ($browser -eq "edge") { "msedge" } else { $browser }
            if (Get-Process $processName -ErrorAction SilentlyContinue) {
                throw "检测到 $browser 正在运行。为避免 Cookie 数据库占用，已停止；请完全关闭 $browser 后重试。"
            }

            $source = $browser
            $profile = [string]$Settings["browser_profile"]
            if (-not [string]::IsNullOrWhiteSpace($profile)) {
                $source = "${browser}:$profile"
            }
            $args += @("--cookies-from-browser", $source)
            Write-Host "身份验证：读取本人 $browser 登录状态。"
        }
        "cookie_file" {
            $cookiePath = [Environment]::ExpandEnvironmentVariables([string]$Settings["cookie_file"])
            if ([string]::IsNullOrWhiteSpace($cookiePath)) {
                throw "auth_mode=cookie_file，但未设置 cookie_file。"
            }
            if (-not [IO.Path]::IsPathRooted($cookiePath)) {
                $cookiePath = Join-Path $ToolDir $cookiePath
            }
            if (-not (Test-Path -LiteralPath $cookiePath -PathType Leaf)) {
                throw "找不到 Cookie 文件：$cookiePath"
            }
            $args += @("--cookies", $cookiePath)
            Write-Host "身份验证：使用指定 Cookie 文件。请勿分享该文件。"
        }
    }

    return ,$args
}

function Invoke-FourmingYtDlp {
    param(
        [Parameter(Mandatory = $true)][string]$YtDlp,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $savedPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $result = [System.Collections.Generic.List[string]]::new()
    & $YtDlp @Arguments 2>&1 | ForEach-Object {
        $line = [string]$_
        [void]$result.Add($line)
        Write-Host $line
    }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $savedPreference
    return [PSCustomObject]@{ Output = $result; ExitCode = $code }
}

function Get-FourmingYtDlpFailureKind {
    param([string]$OutputText)

    if ($OutputText -match "Failed to decrypt with DPAPI|Failed to decrypt cookies") { return "cookie_decrypt" }
    if ($OutputText -match "cookies are no longer valid|cookies have been rotated|account cookies.*valid") { return "cookie_expired" }
    if ($OutputText -match "Sign in to confirm|confirm you.re not a bot|LOGIN_REQUIRED") { return "login_required" }
    if ($OutputText -match "PO Token|po_token") { return "po_token" }
    if ($OutputText -match "Could not copy .*cookie database|database is locked") { return "cookie_locked" }
    if ($OutputText -match "has no subtitles|has no automatic captions|There are no subtitles|no subtitles") { return "no_subtitles" }
    if ($OutputText -match "Unable to download|timed out|Temporary failure|Connection refused|ProxyError|SSL") { return "network" }
    return "other"
}

function Show-FourmingYtDlpFailure {
    param([string]$Kind)

    switch ($Kind) {
        "cookie_decrypt" { Write-Host "Chrome Cookie 无法由当前进程解密（DPAPI/App-Bound Encryption）。请改用 Firefox 登录态或受控 Cookie 文件。" -ForegroundColor Red }
        "cookie_expired" { Write-Host "浏览器中的 YouTube 登录 Cookie 已失效。请在对应浏览器重新登录后关闭浏览器，再运行健康检查。" -ForegroundColor Red }
        "login_required" { Write-Host "YouTube 要求登录验证。请启用有效的 Firefox/Chrome 登录态或受控 Cookie 文件。" -ForegroundColor Red }
        "po_token" { Write-Host "YouTube 当前视频要求 PO Token。工具不会绕过平台验证；建议改用已授权的本地视频。" -ForegroundColor Red }
        "cookie_locked" { Write-Host "浏览器 Cookie 数据库被占用。请完全关闭配置中的浏览器后重试。" -ForegroundColor Red }
        "network" { Write-Host "网络、代理或 SSL 连接失败。请先运行菜单中的健康检查。" -ForegroundColor Red }
        default { Write-Host "处理失败。请查看已保存的净化诊断日志。" -ForegroundColor Red }
    }
}

function Write-FourmingDiagnosticLog {
    param(
        [Parameter(Mandatory = $true)][string]$RootDir,
        [Parameter(Mandatory = $true)][string]$Operation,
        [Parameter(Mandatory = $true)]$Result
    )

    $logDir = Join-Path $RootDir "诊断日志"
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $safeOperation = $Operation -replace '[^0-9A-Za-z_-]', '_'
    $path = Join-Path $logDir ("{0}_{1}.log" -f (Get-Date -Format "yyyyMMdd_HHmmss"), $safeOperation)
    $lines = foreach ($item in $Result.Output) {
        $line = [string]$item
        $line = $line -replace 'https?://\S+', '[URL]'
        $line = $line -replace '(?i)(cookie|token|secret|authorization)\s*[:=]\s*\S+', '$1=[REDACTED]'
        $line
    }
    @(
        "time=$(Get-Date -Format o)",
        "operation=$Operation",
        "exit_code=$($Result.ExitCode)",
        "---"
    ) + $lines | Set-Content -LiteralPath $path -Encoding UTF8
    return $path
}
