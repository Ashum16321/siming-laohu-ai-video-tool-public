$ErrorActionPreference = "Continue"
$rootDir = $PSScriptRoot
$toolDir = Join-Path $rootDir "01_下载工具"
$scriptDir = Join-Path $rootDir "03_脚本工具"

while ($true) {
    Clear-Host
    Write-Host "=================================================="
    Write-Host "      四明老胡 AI 视频内容工作台 V1.3.0" -ForegroundColor Cyan
    Write-Host "=================================================="
    Write-Host ""
    Write-Host "  1. 下载视频（字幕自动归档并生成TXT）"
    Write-Host "  2. 只下载音频"
    Write-Host "  3. 智能获取字幕/文字稿"
    Write-Host "  4. 批量把字幕转换为纯文本"
    Write-Host "  5. 检查或更新工具组件"
    Write-Host "  6. 从已下载视频提取 MP3"
    Write-Host "  7. 安装或检查离线语音识别"
    Write-Host "  8. 新建公众号/短视频内容项目"
    Write-Host "  9. 制作短视频审核包"
    Write-Host " 10. 健康检查（组件、代理、身份验证）"
    Write-Host " 11. 本地视频或音频转文字（下载失败时使用）"
    Write-Host "  0. 退出"
    Write-Host ""
    $choice = Read-Host "请输入数字并按回车"
    if ($null -eq $choice) { exit 0 }
    $choice = $choice.Trim()
    switch ($choice) {
        "1" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $toolDir "core.ps1") -Mode video }
        "2" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $toolDir "core.ps1") -Mode audio }
        "3" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "smart_subtitle.ps1") }
        "4" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "subtitle_to_text.ps1") }
        "5" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $toolDir "install.ps1") }
        "6" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "extract_audio.ps1") }
        "7" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "install_whisper.ps1") }
        "8" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "新建内容项目.ps1") }
        "9" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "制作短视频审核包.ps1") }
        "10" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "health_check.ps1") }
        "11" { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $scriptDir "transcribe_local_media.ps1") }
        "0" { exit 0 }
        default { Write-Host "输入无效，请重新选择。" -ForegroundColor Yellow }
    }
    if ($choice -in @("1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11")) {
        Write-Host ""
        [void](Read-Host "按回车返回主菜单")
    }
    else { Start-Sleep -Seconds 1 }
}
