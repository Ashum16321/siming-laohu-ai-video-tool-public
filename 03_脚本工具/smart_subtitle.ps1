$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent
$toolDir = Join-Path $rootDir "01_下载工具"
$ytdlp = Join-Path $toolDir "yt-dlp.exe"
$ffmpegDir = Join-Path $toolDir "ffmpeg\bin"
. (Join-Path $PSScriptRoot "yt_dlp_common.ps1")

if (-not (Test-Path -LiteralPath $ytdlp)) { Write-Host "下载组件不完整，请先检查或更新工具。"; exit 1 }
$url = Read-Host "请粘贴视频链接"
if ([string]::IsNullOrWhiteSpace($url)) { exit 1 }
$category = Read-Host "请输入分类（直接回车为“未分类”）"
if ([string]::IsNullOrWhiteSpace($category)) { $category = "未分类" }
$category = $category -replace '[\\/:*?"<>|]', '_'

$subtitleDir = Join-Path $rootDir "02_资料库\03_字幕文件\$category"
$audioDir = Join-Path $rootDir "02_资料库\02_音频\$category"
New-Item -ItemType Directory -Force -Path $subtitleDir, $audioDir | Out-Null
$settings = Read-FourmingSettings -ConfigPath (Join-Path $toolDir "用户设置.ini")
try { $common = Get-FourmingYtDlpCommonArgs -Settings $settings -ToolDir $toolDir -FfmpegDir $ffmpegDir }
catch { Write-Host $_.Exception.Message -ForegroundColor Red; Write-Host "请先运行菜单10“健康检查”。"; exit 3 }

Write-Host "第一步：检查人工字幕和自动字幕……" -ForegroundColor Cyan
$checkStart = (Get-Date).AddSeconds(-2)
$subtitleArgs = $common + @(
    "--skip-download", "--write-subs", "--write-auto-subs", "--sub-langs", "zh.*,en.*",
    "--sub-format", "srt/vtt/best", "--print", "__VIDEO_ID__:%(id)s",
    "-o", (Join-Path $subtitleDir "%(title)s [%(id)s].%(ext)s"), $url
)
$subtitleResult = Invoke-FourmingYtDlp -YtDlp $ytdlp -Arguments $subtitleArgs
$subtitleLog = Write-FourmingDiagnosticLog -RootDir $rootDir -Operation "subtitle_check" -Result $subtitleResult
$subtitleText = $subtitleResult.Output -join [Environment]::NewLine
$kind = Get-FourmingYtDlpFailureKind -OutputText $subtitleText
$videoIdLine = $subtitleResult.Output | Where-Object { [string]$_ -like "__VIDEO_ID__:*" } | Select-Object -Last 1
$videoId = if ($videoIdLine) { ([string]$videoIdLine).Substring("__VIDEO_ID__:".Length).Trim() } else { "" }
$matching = Get-ChildItem -LiteralPath $subtitleDir -File -ErrorAction SilentlyContinue | Where-Object {
    $_.Extension -in @(".vtt", ".srt") -and ($_.LastWriteTime -ge $checkStart -or ($videoId -and $_.Name.Contains("[$videoId]")))
}

if ($matching) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "subtitle_to_text.ps1")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "字幕和纯文本已生成。" -ForegroundColor Green
    exit 0
}
if ($subtitleResult.ExitCode -ne 0 -and $kind -ne "no_subtitles") {
    Show-FourmingYtDlpFailure -Kind $kind
    Write-Host "净化诊断日志：$subtitleLog"
    Write-Host "身份验证未通过时不会进入语音识别。可改用菜单11处理本地视频。" -ForegroundColor Yellow
    exit $subtitleResult.ExitCode
}

Write-Host "没有找到可用字幕。" -ForegroundColor Yellow
$answer = Read-Host "是否下载音频并在本机识别？直接回车表示“是”"
if ($answer -and $answer -notmatch '^(y|yes|是)$') { exit 0 }
$audioArgs = $common + @(
    "-x", "--audio-format", "mp3", "--audio-quality", "5",
    "--print", "after_move:__FINAL_PATH__:%(filepath)s",
    "-o", (Join-Path $audioDir "%(title)s [%(id)s].%(ext)s"), $url
)
$audioResult = Invoke-FourmingYtDlp -YtDlp $ytdlp -Arguments $audioArgs
$audioLog = Write-FourmingDiagnosticLog -RootDir $rootDir -Operation "audio_for_transcript" -Result $audioResult
if ($audioResult.ExitCode -ne 0) {
    Show-FourmingYtDlpFailure -Kind (Get-FourmingYtDlpFailureKind -OutputText ($audioResult.Output -join [Environment]::NewLine))
    Write-Host "净化诊断日志：$audioLog"
    exit $audioResult.ExitCode
}
$pathLine = $audioResult.Output | Where-Object { [string]$_ -like "__FINAL_PATH__:*" } | Select-Object -Last 1
if (-not $pathLine) { throw "没有取得音频文件路径。" }
$audioPath = ([string]$pathLine).Substring("__FINAL_PATH__:".Length).Trim()
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "transcribe_local_media.ps1") -InputPath $audioPath -Category $category
exit $LASTEXITCODE
