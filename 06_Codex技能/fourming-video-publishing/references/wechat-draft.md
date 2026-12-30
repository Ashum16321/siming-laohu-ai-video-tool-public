# 微信公众号草稿操作

## 写入前

1. 必须收到用户明确的文章审核通过和草稿箱写入许可。
2. 确认 `WECHAT_APPID`、`WECHAT_SECRET` 已安全保存在用户环境变量。
3. 确认当前公网 IP 在公众号白名单。
4. 查找同主题已有草稿；有 `media_id` 时优先更新。
5. 本地检查 HTML 和所有图片。

## HTML 规则

- 正文位于 `<article id="wechat-article">`。
- 使用单栏结构和内联样式。
- 禁止脚本、外部 CSS、Flex、Grid、gap 和渐变。
- 图片必须是可读取的本地文件或已经上传的微信 URL。
- 正文底部保留“四明老胡”二维码和公众号信息。

## 工具

先运行本地检查：

```powershell
python scripts/wechat_draft_manager.py --html 审核稿.html --title 标题 --digest 摘要 --cover 封面.png --check-only
```

取得许可后写入新草稿：

```powershell
python scripts/wechat_draft_manager.py --html 审核稿.html --title 标题 --digest 摘要 --cover 封面.png --confirm-draft
```

更新已有草稿时增加：

```text
--media-id 已有草稿media_id
```

## 回查

验证标题、文章数量、正文图片数量、本地路径数量和回执文件。默认不调用发布、群发或删除接口。
