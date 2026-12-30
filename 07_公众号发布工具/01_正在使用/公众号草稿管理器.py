#!/usr/bin/env python3
"""微信公众号草稿管理器。

安全边界：
1. 默认只做本地检查；只有 --confirm-draft 才会写入草稿箱。
2. 仅调用素材、图片和草稿接口，永不调用发布、群发或删除接口。
3. POST 请求不自动重试，避免超时后重复创建草稿或素材。
4. 代理只读取 WECHAT_PROXY；不继承系统 HTTP(S)_PROXY。

最小配置文件示例（JSON）：
{
  "html": "文章_HTML审核稿.html",
  "title": "文章标题",
  "digest": "120字以内摘要",
  "cover": "assets/封面.png",
  "receipt": "文章_微信公众号草稿回执.json"
}

可选字段：
{
  "media_id": "已有草稿media_id",
  "source_url": "https://...",
  "author": "",
  "need_open_comment": 1,
  "only_fans_can_comment": 0,
  "follow_hook_markers": ["四明老胡", "扫码关注"],
  "color_markers": ["#164e63", "#eef6fa"],
  "expected_image_count": 7,
  "refresh_cover": false
}

配置中的相对路径均相对于配置文件所在目录。
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import html as html_module
import json
import mimetypes
import os
import re
import sys
from pathlib import Path
from typing import Any
from urllib.parse import unquote, urlparse

import requests


API_BASE = "https://api.weixin.qq.com"
ARTICLE_PATTERN = re.compile(
    r'<article\s+[^>]*id=["\']wechat-article["\'][^>]*>(.*?)</article>',
    re.IGNORECASE | re.DOTALL,
)
IMAGE_PATTERN = re.compile(
    r'(<img\b[^>]*\bsrc\s*=\s*)(["\'])(.*?)(\2)',
    re.IGNORECASE | re.DOTALL,
)
REMOTE_IMAGE_HOSTS = ("mmbiz.qpic.cn", "mmbiz.qlogo.cn")


class DraftManagerError(RuntimeError):
    """Expected, user-facing error without secrets or access tokens."""


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "检查或写入微信公众号草稿。默认仅检查；写入必须显式添加 "
            "--confirm-draft。本工具永不发布、群发或删除。"
        ),
        epilog=(
            '最小配置：{"html":"审核稿.html","title":"标题",'
            '"digest":"摘要","cover":"封面.png","receipt":"回执.json"}；'
            "相对路径以配置文件目录为准。"
        ),
    )
    parser.add_argument("--config", required=True, type=Path, help="文章 JSON 配置")
    parser.add_argument(
        "--confirm-draft",
        action="store_true",
        help="明确允许新建或更新草稿；不等于发布或群发",
    )
    parser.add_argument(
        "--refresh-cover",
        action="store_true",
        help="更新草稿时重新上传封面；默认沿用原草稿封面",
    )
    return parser.parse_args()


def read_json(path: Path, label: str) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8-sig"))
    except FileNotFoundError as exc:
        raise DraftManagerError(f"{label}不存在：{path}") from exc
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise DraftManagerError(f"{label}无法读取或不是有效 JSON：{path}") from exc
    if not isinstance(value, dict):
        raise DraftManagerError(f"{label}顶层必须是 JSON 对象。")
    return value


def resolve_config_path(config_dir: Path, value: Any, field: str) -> Path:
    if not isinstance(value, str) or not value.strip():
        raise DraftManagerError(f"配置缺少非空字段：{field}")
    path = Path(os.path.expandvars(value.strip()))
    return path.resolve() if path.is_absolute() else (config_dir / path).resolve()


def load_config(config_path: Path) -> dict[str, Any]:
    config_path = config_path.resolve()
    raw = read_json(config_path, "配置文件")
    for field in ("html", "title", "digest", "cover", "receipt"):
        if field not in raw:
            raise DraftManagerError(f"配置缺少字段：{field}")

    config_dir = config_path.parent
    title = raw["title"]
    digest = raw["digest"]
    if not isinstance(title, str) or not title.strip():
        raise DraftManagerError("title 必须是非空字符串。")
    if not isinstance(digest, str) or not digest.strip():
        raise DraftManagerError("digest 必须是非空字符串。")
    if len(title) > 64:
        raise DraftManagerError("title 超过 64 个字符，请缩短标题。")
    if len(digest) > 120:
        raise DraftManagerError("digest 超过 120 个字符，请缩短摘要。")

    verification = raw.get("verification", {})
    comments = raw.get("comments", {})
    if not isinstance(verification, dict):
        raise DraftManagerError("verification 必须是 JSON 对象。")
    if not isinstance(comments, dict):
        raise DraftManagerError("comments 必须是 JSON 对象。")
    if "required_text" in verification:
        raw["follow_hook_markers"] = verification["required_text"]
    if "color_markers" in verification:
        raw["color_markers"] = verification["color_markers"]
    if "expected_image_count" in verification:
        raw["expected_image_count"] = verification["expected_image_count"]
    if "enabled" in comments:
        raw["need_open_comment"] = comments["enabled"]
    if "fans_only" in comments:
        raw["only_fans_can_comment"] = comments["fans_only"]

    for field in ("follow_hook_markers", "color_markers"):
        value = raw.get(field, [])
        if not isinstance(value, list) or not all(
            isinstance(item, str) and item for item in value
        ):
            raise DraftManagerError(f"{field} 必须是字符串数组。")

    expected = raw.get("expected_image_count")
    if expected is not None and (
        isinstance(expected, bool) or not isinstance(expected, int) or expected < 0
    ):
        raise DraftManagerError("expected_image_count 必须是非负整数。")

    config = dict(raw)
    config.update(
        {
            "_config_path": config_path,
            "html": resolve_config_path(config_dir, raw["html"], "html"),
            "cover": resolve_config_path(config_dir, raw["cover"], "cover"),
            "receipt": resolve_config_path(config_dir, raw["receipt"], "receipt"),
            "title": title.strip(),
            "digest": digest.strip(),
            "author": str(raw.get("author", "")).strip(),
            "source_url": str(raw.get("source_url", "")).strip(),
            "media_id": str(raw.get("media_id", "")).strip(),
            "need_open_comment": int(bool(raw.get("need_open_comment", 1))),
            "only_fans_can_comment": int(
                bool(raw.get("only_fans_can_comment", 0))
            ),
            "follow_hook_markers": raw.get(
                "follow_hook_markers", ["四明老胡", "扫码关注"]
            ),
            "color_markers": raw.get("color_markers", []),
            "refresh_cover": bool(raw.get("refresh_cover", False)),
        }
    )
    if config["source_url"] and urlparse(config["source_url"]).scheme not in (
        "http",
        "https",
    ):
        raise DraftManagerError("source_url 必须是 http 或 https 地址。")
    return config


def extract_article(document: str) -> str:
    matches = ARTICLE_PATTERN.findall(document)
    if len(matches) != 1:
        raise DraftManagerError(
            'HTML 必须且只能包含一个 <article id="wechat-article"> 正文区域。'
        )
    content = matches[0].strip()
    if not content:
        raise DraftManagerError("wechat-article 正文为空。")
    return content


def image_sources(content: str) -> list[str]:
    return [html_module.unescape(match.group(3).strip()) for match in IMAGE_PATTERN.finditer(content)]


def local_image_path(src: str, html_path: Path) -> Path | None:
    parsed = urlparse(src)
    if parsed.scheme in ("http", "https"):
        return None
    if parsed.scheme == "data":
        raise DraftManagerError("正文不支持 data: 内嵌图片，请改用本地图片文件。")
    if parsed.scheme == "file":
        decoded = unquote(parsed.path)
        if re.match(r"^/[A-Za-z]:/", decoded):
            decoded = decoded[1:]
        return Path(decoded).resolve()
    if parsed.scheme:
        raise DraftManagerError(f"正文图片使用了不支持的地址类型：{parsed.scheme}")
    decoded = unquote(parsed.path)
    return (html_path.parent / decoded).resolve()


def validate_html(config: dict[str, Any]) -> tuple[str, list[tuple[str, Path]]]:
    html_path: Path = config["html"]
    cover_path: Path = config["cover"]
    if not html_path.is_file():
        raise DraftManagerError(f"HTML 审核稿不存在：{html_path}")
    if not cover_path.is_file():
        raise DraftManagerError(f"封面图片不存在：{cover_path}")
    try:
        document = html_path.read_text(encoding="utf-8")
    except (OSError, UnicodeError) as exc:
        raise DraftManagerError(f"HTML 审核稿必须是 UTF-8 文本：{html_path}") from exc

    content = extract_article(document)
    forbidden = {
        "脚本": r"<script\b",
        "外部样式表": r"<link\b[^>]*\brel\s*=\s*[\"']?stylesheet",
        "内嵌样式表": r"<style\b",
        "iframe": r"<iframe\b",
        "object/embed": r"<(?:object|embed)\b",
        "表单": r"<(?:form|input|button|textarea|select)\b",
        "事件处理器": r"\son[a-z]+\s*=",
        "Flex 布局": r"display\s*:\s*flex",
        "Grid 布局": r"display\s*:\s*grid",
        "gap 属性": r"(?:^|[;\"'\s])gap\s*:",
        "渐变": r"(?:linear|radial|conic)-gradient",
    }
    problems = [
        label
        for label, pattern in forbidden.items()
        if re.search(pattern, content, re.IGNORECASE)
    ]
    if problems:
        raise DraftManagerError("HTML 含微信公众号不兼容内容：" + "、".join(problems))

    local_images: list[tuple[str, Path]] = []
    missing: list[str] = []
    for src in image_sources(content):
        path = local_image_path(src, html_path)
        if path is None:
            continue
        local_images.append((src, path))
        if not path.is_file():
            missing.append(str(path))
    if missing:
        raise DraftManagerError("正文缺少图片：" + "；".join(missing))

    image_count = len(image_sources(content))
    expected = config.get("expected_image_count")
    if expected is not None and image_count != expected:
        raise DraftManagerError(
            f"正文图片数量为 {image_count}，与配置期望的 {expected} 不一致。"
        )
    for marker in config["follow_hook_markers"]:
        if marker not in content:
            raise DraftManagerError(f"正文缺少关注钩子标记：{marker}")
    for marker in config["color_markers"]:
        if marker.lower() not in content.lower():
            raise DraftManagerError(f"正文缺少色块标记：{marker}")
    return content, local_images


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def load_receipt(path: Path) -> dict[str, Any]:
    if not path.is_file():
        return {}
    try:
        value = json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, UnicodeError, json.JSONDecodeError):
        print(f"警告：旧回执无法读取，将不使用其缓存：{path}", file=sys.stderr)
        return {}
    return value if isinstance(value, dict) else {}


def receipt_media_id(receipt: dict[str, Any]) -> str:
    for key in ("draft_media_id", "media_id"):
        value = receipt.get(key)
        if isinstance(value, str) and value.strip():
            return value.strip()
    return ""


def is_trusted_wechat_image_url(value: Any) -> bool:
    if not isinstance(value, str):
        return False
    parsed = urlparse(value)
    return parsed.scheme in ("http", "https") and parsed.hostname in REMOTE_IMAGE_HOSTS


def receipt_image_cache(receipt: dict[str, Any]) -> dict[str, dict[str, Any]]:
    value = receipt.get("image_cache", {})
    if not isinstance(value, dict):
        return {}
    result: dict[str, dict[str, Any]] = {}
    for key, item in value.items():
        if (
            isinstance(key, str)
            and re.fullmatch(r"[0-9a-f]{64}", key)
            and isinstance(item, dict)
            and isinstance(item.get("url"), str)
            and is_trusted_wechat_image_url(item["url"])
        ):
            result[key] = dict(item)
    return result


def make_session() -> requests.Session:
    session = requests.Session()
    session.trust_env = False
    proxy = os.environ.get("WECHAT_PROXY", "").strip()
    if proxy:
        parsed = urlparse(proxy)
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            raise DraftManagerError(
                "WECHAT_PROXY 格式无效，应类似 http://127.0.0.1:7897。"
            )
        session.proxies.update({"http": proxy, "https": proxy})
    return session


def request_once(
    session: requests.Session,
    method: str,
    endpoint: str,
    action: str,
    *,
    token: str | None = None,
    **kwargs: Any,
) -> requests.Response:
    """Issue exactly one request and never expose a token-bearing URL on failure."""
    params = dict(kwargs.pop("params", {}))
    if token:
        params["access_token"] = token
    try:
        response = session.request(
            method,
            f"{API_BASE}{endpoint}",
            params=params,
            timeout=kwargs.pop("timeout", (15, 60)),
            **kwargs,
        )
    except requests.Timeout as exc:
        raise DraftManagerError(f"{action}网络超时；为避免重复写入，未自动重试。") from exc
    except requests.RequestException as exc:
        raise DraftManagerError(
            f"{action}网络失败（{exc.__class__.__name__}）；未自动重试。"
        ) from exc
    if response.status_code >= 400:
        raise DraftManagerError(f"{action}HTTP 失败：状态码 {response.status_code}。")
    return response


def api_json(response: requests.Response, action: str) -> dict[str, Any]:
    try:
        data = response.json()
    except (ValueError, requests.JSONDecodeError) as exc:
        raise DraftManagerError(f"{action}返回了无法解析的数据。") from exc
    if not isinstance(data, dict):
        raise DraftManagerError(f"{action}返回格式异常。")
    code = data.get("errcode", 0)
    if code:
        message = str(data.get("errmsg", "未知错误"))
        message = re.sub(r"access[_ ]?token[^\s,;]*", "access_token=[已隐藏]", message, flags=re.I)
        if code == 40164:
            raise DraftManagerError(f"{action}失败：当前公网 IP 未加入公众号白名单。")
        raise DraftManagerError(f"{action}失败：{code} {message[:300]}")
    return data


def get_access_token(session: requests.Session) -> str:
    appid = os.environ.get("WECHAT_APPID", "").strip()
    secret = os.environ.get("WECHAT_SECRET", "").strip()
    if not appid or not secret:
        raise DraftManagerError("未检测到 WECHAT_APPID 或 WECHAT_SECRET。")
    response = request_once(
        session,
        "GET",
        "/cgi-bin/token",
        "获取 access_token",
        params={"grant_type": "client_credential", "appid": appid, "secret": secret},
    )
    token = api_json(response, "获取 access_token").get("access_token")
    if not isinstance(token, str) or not token:
        raise DraftManagerError("获取 access_token 成功响应中缺少 token。")
    return token


def post_json(
    session: requests.Session,
    token: str,
    endpoint: str,
    payload: dict[str, Any],
    action: str,
) -> dict[str, Any]:
    response = request_once(
        session,
        "POST",
        endpoint,
        action,
        token=token,
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Content-Type": "application/json; charset=utf-8"},
    )
    return api_json(response, action)


def upload_content_image(
    session: requests.Session, token: str, path: Path
) -> str:
    mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    with path.open("rb") as stream:
        response = request_once(
            session,
            "POST",
            "/cgi-bin/media/uploadimg",
            f"上传正文图片 {path.name}",
            token=token,
            files={"media": (path.name, stream, mime)},
        )
    url = api_json(response, f"上传正文图片 {path.name}").get("url")
    if not is_trusted_wechat_image_url(url):
        raise DraftManagerError(f"上传正文图片 {path.name} 的响应中缺少 URL。")
    return url


def upload_cover(
    session: requests.Session, token: str, path: Path
) -> tuple[str, str]:
    mime = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    with path.open("rb") as stream:
        response = request_once(
            session,
            "POST",
            "/cgi-bin/material/add_material",
            f"上传封面 {path.name}",
            token=token,
            params={"type": "image"},
            files={"media": (path.name, stream, mime)},
        )
    data = api_json(response, f"上传封面 {path.name}")
    media_id = data.get("media_id")
    if not isinstance(media_id, str) or not media_id:
        raise DraftManagerError("上传封面成功响应中缺少 media_id。")
    return media_id, str(data.get("url", ""))


def all_exact_title_drafts(
    session: requests.Session, token: str, title: str
) -> list[str]:
    matches: list[str] = []
    offset = 0
    count = 20
    while True:
        data = post_json(
            session,
            token,
            "/cgi-bin/draft/batchget",
            {"offset": offset, "count": count, "no_content": 1},
            "遍历公众号草稿",
        )
        items = data.get("item") or []
        if not isinstance(items, list):
            raise DraftManagerError("草稿列表返回格式异常。")
        for item in items:
            if not isinstance(item, dict):
                continue
            articles = (item.get("content") or {}).get("news_item") or []
            if any(
                isinstance(article, dict) and article.get("title") == title
                for article in articles
            ):
                media_id = item.get("media_id")
                if isinstance(media_id, str) and media_id:
                    matches.append(media_id)
        offset += len(items)
        total = data.get("total_count")
        if not items or (isinstance(total, int) and offset >= total) or len(items) < count:
            break
    unique = list(dict.fromkeys(matches))
    if len(unique) > 1:
        raise DraftManagerError(
            f"草稿箱中发现 {len(unique)} 个完全同名草稿，请先人工整理，工具不会猜测更新哪一个。"
        )
    return unique


def get_draft(
    session: requests.Session, token: str, media_id: str
) -> dict[str, Any]:
    return post_json(
        session,
        token,
        "/cgi-bin/draft/get",
        {"media_id": media_id},
        "读取公众号草稿",
    )


def choose_media_id(
    config: dict[str, Any],
    receipt: dict[str, Any],
    title_matches: list[str],
) -> str:
    configured = config["media_id"]
    remembered = receipt_media_id(receipt)
    primary = configured or remembered
    found = title_matches[0] if title_matches else ""
    if configured and remembered and configured != remembered:
        raise DraftManagerError("配置 media_id 与回执 media_id 不一致，请人工核对。")
    if primary and found and primary != found:
        raise DraftManagerError(
            "配置/回执中的 media_id 与同名草稿不一致，请人工核对。"
        )
    return primary or found


def replace_local_images(content: str, replacements: dict[str, str]) -> str:
    def replace(match: re.Match[str]) -> str:
        src = html_module.unescape(match.group(3).strip())
        remote = replacements.get(src)
        if not remote:
            return match.group(0)
        return f"{match.group(1)}{match.group(2)}{html_module.escape(remote, quote=True)}{match.group(4)}"

    result = IMAGE_PATTERN.sub(replace, content)
    unresolved = [
        src
        for src in image_sources(result)
        if local_image_path(src, Path.cwd() / "placeholder.html") is not None
    ]
    if unresolved:
        raise DraftManagerError("正文仍含本地图片地址，已停止写入草稿。")
    return result


def write_draft(
    session: requests.Session,
    token: str,
    article: dict[str, Any],
    media_id: str,
) -> tuple[str, str]:
    if media_id:
        post_json(
            session,
            token,
            "/cgi-bin/draft/update",
            {"media_id": media_id, "index": 0, "articles": article},
            "更新公众号草稿",
        )
        return media_id, "updated"
    data = post_json(
        session,
        token,
        "/cgi-bin/draft/add",
        {"articles": [article]},
        "新建公众号草稿",
    )
    created = data.get("media_id")
    if not isinstance(created, str) or not created:
        raise DraftManagerError("新建草稿成功响应中缺少 media_id。")
    return created, "created"


def count_local_paths(content: str) -> int:
    count = 0
    for src in image_sources(content):
        parsed = urlparse(src)
        if parsed.scheme not in ("http", "https"):
            count += 1
    return count


def verify_draft(
    draft: dict[str, Any], config: dict[str, Any], expected_images: int
) -> dict[str, Any]:
    articles = draft.get("news_item") or []
    first = articles[0] if articles and isinstance(articles[0], dict) else {}
    content = str(first.get("content", ""))
    checks = {
        "title": first.get("title", ""),
        "title_ok": first.get("title") == config["title"],
        "article_count": len(articles),
        "article_count_ok": len(articles) >= 1,
        "content_image_count": len(image_sources(content)),
        "image_count_ok": len(image_sources(content)) == expected_images,
        "local_image_path_count": count_local_paths(content),
        "local_paths_ok": count_local_paths(content) == 0,
        "follow_hook_markers": {
            marker: marker in content for marker in config["follow_hook_markers"]
        },
        "color_markers": {
            marker: marker.lower() in content.lower()
            for marker in config["color_markers"]
        },
    }
    checks["follow_hook_ok"] = all(checks["follow_hook_markers"].values())
    checks["color_markers_ok"] = all(checks["color_markers"].values())
    failed = [
        key
        for key in (
            "title_ok",
            "article_count_ok",
            "image_count_ok",
            "local_paths_ok",
            "follow_hook_ok",
            "color_markers_ok",
        )
        if not checks[key]
    ]
    if failed:
        raise DraftManagerError(
            "草稿已写入，但终检未通过："
            + "、".join(failed)
            + "。请根据回执或草稿内容人工核对。"
        )
    return checks


def save_receipt(path: Path, receipt: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(
        json.dumps(receipt, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    temporary.replace(path)


def run() -> None:
    args = parse_args()
    config = load_config(args.config)
    content, local_images = validate_html(config)
    unique_local_files = {path for _, path in local_images}
    print(
        f"本地检查通过：正文图片 {len(image_sources(content))} 张，"
        f"其中本地文件 {len(unique_local_files)} 个。"
    )
    if not args.confirm_draft:
        print("当前为默认检查模式：未连接微信，未上传图片，未写入草稿。")
        print("审核通过并明确允许写入后，再添加 --confirm-draft。")
        return

    old_receipt = load_receipt(config["receipt"])
    cache = receipt_image_cache(old_receipt)
    session = make_session()
    token = get_access_token(session)

    title_matches = all_exact_title_drafts(session, token, config["title"])
    media_id = choose_media_id(config, old_receipt, title_matches)
    existing_draft = get_draft(session, token, media_id) if media_id else {}

    replacements: dict[str, str] = {}
    cache_hits = 0
    uploaded_count = 0
    now = dt.datetime.now().astimezone().isoformat(timespec="seconds")
    for original, path in local_images:
        digest = sha256_file(path)
        cached = cache.get(digest, {})
        url = cached.get("url", "")
        if is_trusted_wechat_image_url(url):
            cache_hits += 1
        else:
            url = upload_content_image(session, token, path)
            uploaded_count += 1
        replacements[original] = url
        cache[digest] = {
            "url": url,
            "filename": path.name,
            "source_path": str(path),
            "last_used_at": now,
        }
    remote_content = replace_local_images(content, replacements)

    refresh_cover = args.refresh_cover or config["refresh_cover"]
    old_articles = existing_draft.get("news_item") or []
    old_article = old_articles[0] if old_articles and isinstance(old_articles[0], dict) else {}
    cover_media_id = (
        str(old_article.get("thumb_media_id", "")).strip()
        if media_id and not refresh_cover
        else ""
    )
    cover_url = ""
    cover_reused = bool(cover_media_id)
    if not cover_media_id:
        cover_media_id, cover_url = upload_cover(session, token, config["cover"])

    article = {
        "title": config["title"],
        "author": config["author"],
        "digest": config["digest"],
        "content": remote_content,
        "content_source_url": config["source_url"],
        "thumb_media_id": cover_media_id,
        "need_open_comment": config["need_open_comment"],
        "only_fans_can_comment": config["only_fans_can_comment"],
    }
    media_id, operation = write_draft(session, token, article, media_id)
    verified_draft = get_draft(session, token, media_id)
    verification = verify_draft(
        verified_draft, config, len(image_sources(remote_content))
    )
    receipt = {
        "updated_at": now,
        "status": "verified",
        "operation": operation,
        "draft_media_id": media_id,
        "title": config["title"],
        "source_config": str(config["_config_path"]),
        "source_html": str(config["html"]),
        "cover_media_id": cover_media_id,
        "cover_url": cover_url,
        "cover_reused": cover_reused,
        "content_uploads_this_run": uploaded_count,
        "content_cache_hits_this_run": cache_hits,
        "image_cache": cache,
        "verification": verification,
        "safety": {
            "draft_only": True,
            "published": False,
            "automatic_post_retry": False,
        },
    }
    save_receipt(config["receipt"], receipt)
    print(
        f"公众号草稿已{('更新' if operation == 'updated' else '新建')}并回查成功。"
    )
    print(f"草稿 media_id：{media_id}")
    print(f"回执：{config['receipt']}")
    print("本工具没有执行发布、群发或删除。")


def main() -> int:
    try:
        run()
        return 0
    except DraftManagerError as exc:
        print(f"错误：{exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("操作已由用户取消。", file=sys.stderr)
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
