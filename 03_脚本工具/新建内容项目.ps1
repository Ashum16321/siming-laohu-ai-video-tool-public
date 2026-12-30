$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent

Write-Host "新建内容项目" -ForegroundColor Cyan
$topic = Read-Host "请输入主题名称（例如：潮汐、洋流、班级管理）"
if ([string]::IsNullOrWhiteSpace($topic)) {
    Write-Host "没有输入主题，已取消。" -ForegroundColor Yellow
    exit 1
}
$safeTopic = $topic.Trim() -replace '[\\/:*?"<>|]', "_"
$sourceUrl = Read-Host "请输入原始视频链接（可以直接回车稍后填写）"

$articleDir = Join-Path $rootDir "02_资料库\08_公众号素材\$safeTopic"
$shortDir = Join-Path $rootDir "02_资料库\09_短视频素材\$safeTopic"
$channelDir = Join-Path $rootDir "02_资料库\10_视频号发布包\$safeTopic"
$directories = @(
    $articleDir,
    (Join-Path $articleDir "assets"),
    (Join-Path $shortDir "01_原片"),
    (Join-Path $shortDir "02_脚本与字幕"),
    (Join-Path $shortDir "03_成片"),
    (Join-Path $shortDir "04_封面"),
    $channelDir
)
$directories | ForEach-Object {
    New-Item -ItemType Directory -Path $_ -Force | Out-Null
}

$registerPath = Join-Path $shortDir "项目登记.txt"
if (-not (Test-Path $registerPath)) {
    $register = @"
项目主题：$topic
建立时间：$(Get-Date -Format "yyyy-MM-dd HH:mm:ss")
原始链接：$sourceUrl
原作者/机构：
素材授权或合理使用依据：
核心知识点：
公众号状态：待分析
短视频状态：待策划
视频号状态：未提交

发布纪律：
1. 先核对事实、术语、图片来源和版权。
2. 先生成 HTML 或视频审核包，未经审核不得发布。
3. 公众号只先进入草稿箱；视频号最终发表前必须再次确认。
"@
    Set-Content -LiteralPath $registerPath -Value $register -Encoding UTF8
}

Write-Host ""
Write-Host "项目已建立：" -ForegroundColor Green
Write-Host $articleDir
Write-Host $shortDir
Write-Host $channelDir
Write-Host ""
Write-Host "下一步：把视频、字幕或文字稿交给 Codex，并说明“按四明老胡工作流处理”。"
