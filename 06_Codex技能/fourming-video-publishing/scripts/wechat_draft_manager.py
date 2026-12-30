"""Create or update a WeChat Official Account draft from reviewed HTML.

This tool never publishes or mass-sends an article. External writes require
the explicit --confirm-draft flag.
"""

import argparse
import datetime as dt
import html
import json
import mimetypes
import os
import re
from pathlib import Path
from urllib.parse import unquote, urlparse

import requests


API_BASE = "https://api.weixin.qq.com"
FALLBACK_PROXY = os.environ.get("WECHAT_PROXY", "").strip()


def request(session, method, url, **kwargs):
    timeout = kwargs.pop("timeout", 45)
    try:
        return session.request(method, url, timeout=timeout, **kwargs)
    except requests.RequestException:
        if not FALLBACK_PROXY or method.upper() != "GET":
            raise
        proxies = {"http": FALLBACK_PROXY, "https": FALLBACK_PROXY}
        return session.request(
            method, url, timeout=timeout, proxies=proxies, **kwargs
        )


def api_result(response, action):
    response.raise_for_status()
    response.encoding = "utf-8"
    data = response.json()
    if data.get("errcode", 0) != 0:
        code = data.get("errcode")
        message = data.get("errmsg", "未知错误")
        if code == 40164:
            raise RuntimeError(
                f"{action}失败：当前公网 IP 未加入公众号白名单。{message}"
            )
        raise RuntimeError(f"{action}失败：{code} {message}")
    return data


def get_token(session):
    appid = os.environ.get("WECHAT_APPID", "").strip()
    secret = os.environ.get("WECHAT_SECRET", "").strip()
    if not appid or not secret:
        raise RuntimeError("未检测到 WECHAT_APPID 或 WECHAT_SECRET。")
    response = request(
        session,
        "GET",
        f"{API_BASE}/cgi-bin/token",
        params={
            "grant_type": "client_credential",
            "appid": appid,
            "secret": secret,
        },
    )
    data = api_result(response, "获取 access_token")
    return data["access_token"]


def extract_article(document):
    match = re.search(
        r'<article\s+id=["\']wechat-article["\'][^>]*>(.*?)</article>',
        document,
        flags=re.I | re.S,
    )
    if not match:
        raise RuntimeError('HTML 中未找到 id="wechat-article" 的正文区域。')
    return match.group(1).strip()


def resolve_local_images(content, html_path):
    found = []
    for src in re.findall(r'<img\b[^>]*\bsrc=["\']([^"\']+)["\']', content, re.I):
        parsed = urlparse(html.unescape(src))
        if parsed.scheme in ("http", "https", "data"):
            continue
        if parsed.scheme == "file":
            image_path = Path(unquote(parsed.path.lstrip("/")))
        else:
            image_path = (html_path.parent / unquote(parsed.path)).resolve()
        found.append((src, image_path))
    return found


def validate_html(html_path, cover_path):
    document = html_path.read_text(encoding="utf-8")
    content = extract_article(document)
    forbidden = {
        "脚本": r"<script\b",
        "Flex 布局": r"display\s*:\s*flex",
        "Grid 布局": r"display\s*:\s*grid",
        "gap 属性": r"(?:^|[;\"\s])gap\s*:",
        "渐变": r"(?:linear|radial)-gradient",
        "外部样式表": r"<link\b[^>]*rel=[\"']stylesheet",
    }
    problems = [
        name for name, pattern in forbidden.items() if re.search(pattern, content, re.I)
    ]
    local_images = resolve_local_images(content, html_path)
    missing = [str(path) for _, path in local_images if not path.is_file()]
    if not cover_path.is_file():
        missing.append(str(cover_path))
    if problems or missing:
        details = []
        if problems:
            details.append("微信不兼容内容：" + "、".join(problems))
        if missing:
            details.append("缺少图片：" + "；".join(missing))
        raise RuntimeError("\n".join(details))
    return content, local_images


def upload_content_image(session, token, image_path):
    mime = mimetypes.guess_type(image_path.name)[0] or "application/octet-stream"
    with image_path.open("rb") as image_file:
        response = request(
            session,
            "POST",
            f"{API_BASE}/cgi-bin/media/uploadimg",
            params={"access_token": token},
            files={"media": (image_path.name, image_file, mime)},
        )
    return api_result(response, f"上传正文图片 {image_path.name}")["url"]


def upload_cover(session, token, cover_path):
    mime = mimetypes.guess_type(cover_path.name)[0] or "application/octet-stream"
    with cover_path.open("rb") as image_file:
        response = request(
            session,
            "POST",
            f"{API_BASE}/cgi-bin/material/add_material",
            params={"access_token": token, "type": "image"},
            files={"media": (cover_path.name, image_file, mime)},
        )
    data = api_result(response, "上传封面")
    return data["media_id"], data.get("url", "")


def replace_images(content, uploaded):
    for original, remote_url in uploaded.items():
        content = content.replace(original, html.escape(remote_url, quote=True))
    if resolve_local_images(content, Path.cwd() / "placeholder.html"):
        raise RuntimeError("正文仍包含本地图片地址，已停止写入草稿。")
    return content


def write_draft(session, token, article, media_id):
    if media_id:
        endpoint = "/cgi-bin/draft/update"
        payload = {"media_id": media_id, "index": 0, "articles": article}
        action = "更新公众号草稿"
    else:
        endpoint = "/cgi-bin/draft/add"
        payload = {"articles": [article]}
        action = "新建公众号草稿"
    response = request(
        session,
        "POST",
        f"{API_BASE}{endpoint}",
        params={"access_token": token},
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json; charset=utf-8"},
    )
    data = api_result(response, action)
    return media_id or data["media_id"]


def get_draft(session, token, media_id):
    response = request(
        session,
        "POST",
        f"{API_BASE}/cgi-bin/draft/get",
        params={"access_token": token},
        json={"media_id": media_id},
    )
    return api_result(response, "回查公众号草稿")


def parse_args():
    parser = argparse.ArgumentParser(
        description="把审核通过的微信兼容 HTML 写入公众号草稿箱。"
    )
    parser.add_argument("--html", required=True, type=Path)
    parser.add_argument("--title", required=True)
    parser.add_argument("--digest", required=True)
    parser.add_argument("--cover", required=True, type=Path)
    parser.add_argument("--source-url", default="")
    parser.add_argument("--media-id", default="", help="填写后更新原草稿")
    parser.add_argument("--receipt", type=Path)
    parser.add_argument("--check-only", action="store_true")
    parser.add_argument(
        "--confirm-draft",
        action="store_true",
        help="确认允许写入草稿箱；不等于发布或群发",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    html_path = args.html.resolve()
    cover_path = args.cover.resolve()
    content, local_images = validate_html(html_path, cover_path)
    print(f"本地检查通过：正文图片 {len(local_images)} 张。")
    if args.check_only:
        print("仅检查模式：未连接微信，未写入草稿。")
        return
    if not args.confirm_draft:
        raise RuntimeError(
            "未提供 --confirm-draft。请先取得用户明确审核通过和草稿箱写入许可。"
        )

    session = requests.Session()
    token = get_token(session)
    uploaded = {}
    for original, image_path in local_images:
        uploaded[original] = upload_content_image(session, token, image_path)
    content = replace_images(content, uploaded)
    cover_media_id, cover_url = upload_cover(session, token, cover_path)

    article = {
        "title": args.title,
        "author": "",
        "digest": args.digest,
        "content": content,
        "content_source_url": args.source_url,
        "thumb_media_id": cover_media_id,
        "need_open_comment": 1,
        "only_fans_can_comment": 0,
    }
    media_id = write_draft(session, token, article, args.media_id)
    verification = get_draft(session, token, media_id)
    returned = (verification.get("news_item") or [{}])[0]
    returned_content = returned.get("content", "")
    if returned.get("title") != args.title:
        raise RuntimeError("草稿回查标题不一致。")

    receipt_path = args.receipt or html_path.with_name(
        html_path.stem + "_微信公众号草稿回执.json"
    )
    receipt = {
        "updated_at": dt.datetime.now().astimezone().isoformat(timespec="seconds"),
        "status": "verified",
        "action": "updated" if args.media_id else "created",
        "draft_media_id": media_id,
        "title": returned.get("title", ""),
        "article_count": len(verification.get("news_item") or []),
        "content_image_count": len(re.findall(r"<img\b", returned_content, re.I)),
        "local_image_path_count": len(resolve_local_images(returned_content, html_path)),
        "cover_media_id": cover_media_id,
        "cover_url": cover_url,
        "source_html": str(html_path),
    }
    receipt_path.write_text(
        json.dumps(receipt, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print("微信公众号草稿已写入并回查成功。")
    print(f"草稿 media_id：{media_id}")
    print(f"回执：{receipt_path}")
    print("本工具没有执行发布或群发。")


if __name__ == "__main__":
    main()
