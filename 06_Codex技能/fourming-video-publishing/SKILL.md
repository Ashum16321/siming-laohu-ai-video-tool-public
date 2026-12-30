---
name: fourming-video-publishing
description: Turn authorized YouTube or local video material into verified transcripts, “四明老胡” WeChat Official Account articles, and reviewed short-video packages for WeChat Channels. Use when the user asks to download a video or subtitles, transcribe a video without captions, analyze geography or education content, create a WeChat-compatible HTML article, add or update a WeChat draft through the official API, repurpose a source video into a short educational video, or prepare/upload a WeChat Channels post.
---

# 四明老胡视频内容工作流

## 核心流程

1. 确认素材来源、使用权限和目标交付物。
2. 使用现有工具包采集视频、字幕、封面、简介和来源信息。
3. 有字幕时下载并转换；无字幕时提取音频并离线识别。
4. 核对文字稿中的人物、地名、数字、年份、术语和因果关系。
5. 选择公众号文章或短视频路线，也可同时执行。
6. 先交付本地审核稿，取得明确审核通过后再写入外部平台。
7. 外部写入后回查并记录回执。

详细流程读取 [references/content-workflow.md](references/content-workflow.md)。

## 公众号路线

1. 按“四明老胡”风格生成文章：简体中文、务实、客观、教师视角。
2. 补充可靠资料和可追溯图片来源。
3. 生成 `id="wechat-article"` 的微信兼容 HTML。
4. 使用单栏和内联样式；禁止脚本、Flex、Grid、gap、渐变、外部 CSS。
5. 保留色块标题、图注、来源、二维码和公众号说明。
6. 让用户审核 HTML。
7. 只有用户明确“审核通过”并允许写入草稿箱后，才调用官方草稿 API。
8. 同主题优先更新已有 `media_id`，避免重复草稿。
9. 只操作草稿；不得把“审核通过”解释为群发或正式发布。

调用草稿工具前读取 [references/wechat-draft.md](references/wechat-draft.md)。可使用 `scripts/wechat_draft_manager.py`。

## 短视频与视频号路线

1. 从一个明确问题出发，默认制作 45—90 秒内容。
2. 必须加入原创讲解、重构、分析、比较或教学说明，不做简单搬运。
3. 先生成事实核查、分镜、旁白、字幕、封面、标题、描述和来源表。
4. 生成 MP4 审核片和封面候选，不自动对外发表。
5. 用户审核成片后，可在已登录的官方视频号助手中协助上传。
6. 点击“发表”前再次取得明确许可。
7. 遇到登录二维码、验证码、协议或版权提示时交由用户本人处理。
8. 不使用来源不明的非官方发布接口，不保存登录口令。

执行前读取 [references/video-channel.md](references/video-channel.md)。

## 版权与事实要求

- 只处理本人拥有、已获授权、公共领域或可合法引用的素材。
- 不把“能下载”视为“可以转载”。
- 外部图表、动画和片段保留来源和必要署名。
- 版权不清楚时停在本地审核包。
- 地理内容优先核对政府机构、科研机构、教材、原始论文和官方数据。

## 交付

明确列出生成文件及用途，并报告当前状态：

- 已采集
- 已转文字
- 已核查
- HTML 待审核
- 公众号草稿已更新
- 短视频待审核
- 视频号待上传
- 视频号待发表确认
- 已发布
