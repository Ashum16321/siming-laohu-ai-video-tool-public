$ErrorActionPreference = "Stop"
$rootDir = Split-Path $PSScriptRoot -Parent
$ffmpeg = Join-Path $rootDir "01_下载工具\ffmpeg\bin\ffmpeg.exe"

if (-not (Test-Path $ffmpeg)) {
    Write-Host "没有找到 FFmpeg，请先选择主菜单 5 检查或更新工具。" -ForegroundColor Yellow
    exit 1
}

Write-Host "制作短视频审核包" -ForegroundColor Cyan
$inputText = Read-Host "请把原视频拖进此窗口，然后按回车"
$inputPath = $inputText.Trim().Trim('"')
if (-not (Test-Path -LiteralPath $inputPath -PathType Leaf)) {
    Write-Host "没有找到原视频，已取消。" -ForegroundColor Red
    exit 1
}

$topic = Read-Host "请输入项目主题"
if ([string]::IsNullOrWhiteSpace($topic)) {
    $topic = [IO.Path]::GetFileNameWithoutExtension($inputPath)
}
$safeTopic = $topic.Trim() -replace '[\\/:*?"<>|]', "_"
$start = Read-Host "请输入开始时间（例如 00:01:30；直接回车从头开始）"
if ([string]::IsNullOrWhiteSpace($start)) { $start = "00:00:00" }
$durationText = Read-Host "请输入片段时长（秒，建议 30—90；直接回车为 60）"
if ([string]::IsNullOrWhiteSpace($durationText)) { $durationText = "60" }
$duration = 0
if (-not [int]::TryParse($durationText, [ref]$duration) -or $duration -lt 5 -or $duration -gt 300) {
    Write-Host "时长必须是 5—300 秒之间的整数。" -ForegroundColor Red
    exit 1
}

Write-Host "请选择画面比例："
Write-Host "1. 竖屏 9:16（视频号常用）"
Write-Host "2. 横屏 16:9"
$layout = Read-Host "请输入 1 或 2"

$projectDir = Join-Path $rootDir "02_资料库\09_短视频素材\$safeTopic"
$outputDir = Join-Path $projectDir "03_成片"
$coverDir = Join-Path $projectDir "04_封面"
$publishDir = Join-Path $rootDir "02_资料库\10_视频号发布包\$safeTopic"
New-Item -ItemType Directory -Force -Path $outputDir, $coverDir, $publishDir | Out-Null

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$outputVideo = Join-Path $outputDir "$($safeTopic)_审核片_$stamp.mp4"
$coverPath = Join-Path $coverDir "$($safeTopic)_封面候选_$stamp.jpg"
if ($layout -eq "2") {
    $videoFilter = "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=black,setsar=1"
    $coverFilter = "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2:color=black"
    $ratioName = "横屏16比9"
}
else {
    $videoFilter = "[0:v]scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,boxblur=20:10[bg];[0:v]scale=1080:1920:force_original_aspect_ratio=decrease[fg];[bg][fg]overlay=(W-w)/2:(H-h)/2,setsar=1[v]"
    $coverFilter = "scale=1080:1920:force_original_aspect_ratio=decrease,pad=1080:1920:(ow-iw)/2:(oh-ih)/2:color=black"
    $ratioName = "竖屏9比16"
}

Write-Host "正在生成审核片，请保持窗口打开……" -ForegroundColor Cyan
if ($layout -eq "2") {
    & $ffmpeg -y -ss $start -i $inputPath -t $duration -vf $videoFilter `
        -map 0:v:0 -map "0:a?" -c:v libx264 -preset medium -crf 20 `
        -c:a aac -b:a 192k -movflags +faststart $outputVideo
}
else {
    & $ffmpeg -y -ss $start -i $inputPath -t $duration -filter_complex $videoFilter `
        -map "[v]" -map "0:a?" -c:v libx264 -preset medium -crf 20 `
        -c:a aac -b:a 192k -movflags +faststart $outputVideo
}
if ($LASTEXITCODE -ne 0) {
    Write-Host "审核片生成失败，请查看上方提示。" -ForegroundColor Red
    exit $LASTEXITCODE
}

& $ffmpeg -y -ss $start -i $inputPath -frames:v 1 -vf $coverFilter -q:v 2 $coverPath
if ($LASTEXITCODE -ne 0) {
    Write-Host "视频已生成，但封面候选图生成失败。" -ForegroundColor Yellow
}

$publishInfo = Join-Path $publishDir "发布资料_$stamp.txt"
$info = @"
项目主题：$topic
生成时间：$(Get-Date -Format "yyyy-MM-dd HH:mm:ss")
原视频：$inputPath
截取范围：$start 开始，共 $duration 秒
画面比例：$ratioName
审核片：$outputVideo
封面候选：$coverPath

视频号标题：

视频号描述：

相关话题：

素材来源与必要署名：

审核清单：
[ ] 已核对知识与事实
[ ] 已核对字幕、人物、地名和数字
[ ] 已确认素材有权使用或符合必要引用范围
[ ] 已加入原创讲解、分析或重构，不是简单搬运
[ ] 已检查画面、声音、封面和片尾
[ ] 已经本人确认，可以上传
[ ] 上传后已经本人确认，可以发表
"@
Set-Content -LiteralPath $publishInfo -Value $info -Encoding UTF8

Write-Host ""
Write-Host "短视频审核包已生成：" -ForegroundColor Green
Write-Host $outputVideo
Write-Host $coverPath
Write-Host $publishInfo
Write-Host "注意：本工具只生成审核包，不会自动发表。"
