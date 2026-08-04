#!/usr/bin/env bash
set -Eeuo pipefail

# ============================================================
# NodeSeek RSS Keyword Monitor
# Management command: nsmonitor
# ============================================================

SCRIPT_VERSION="1.0.1"

APP_DIR="/opt/nsmonitor"
MANAGER_SCRIPT="${APP_DIR}/manager.sh"
PY_SCRIPT="${APP_DIR}/nsmonitor.py"
CONFIG_FILE="${APP_DIR}/config.json"
STATE_FILE="${APP_DIR}/state.json"
VENV_DIR="${APP_DIR}/.venv"
VERSION_FILE="${APP_DIR}/version"

SERVICE_NAME="nsmonitor.service"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}"
COMMAND_LINK="/usr/local/bin/nsmonitor"

BACKUP_DIR="/root/nsmonitor-backups"

SELF_PATH="$(readlink -f "${BASH_SOURCE[0]}" 2>/dev/null || true)"

if [[ -t 1 ]]; then
    C_RESET=$'\033[0m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'
    C_CYAN=$'\033[36m'
    C_BOLD=$'\033[1m'
else
    C_RESET=""
    C_RED=""
    C_GREEN=""
    C_YELLOW=""
    C_BLUE=""
    C_CYAN=""
    C_BOLD=""
fi

info() {
    printf '%s[INFO]%s %s\n' "${C_CYAN}" "${C_RESET}" "$*"
}

success() {
    printf '%s[OK]%s %s\n' "${C_GREEN}" "${C_RESET}" "$*"
}

warn() {
    printf '%s[WARN]%s %s\n' "${C_YELLOW}" "${C_RESET}" "$*" >&2
}

error() {
    printf '%s[ERROR]%s %s\n' "${C_RED}" "${C_RESET}" "$*" >&2
}

die() {
    error "$*"
    exit 1
}

pause_screen() {
    if [[ -t 0 ]]; then
        echo
        read -r -p "按 Enter 键返回菜单..." _
    fi
}

confirm() {
    local prompt="${1:-确定继续吗？}"
    local answer=""

    read -r -p "${prompt} [y/N]: " answer
    [[ "${answer:-}" =~ ^[Yy]$ ]]
}

ensure_root() {
    if [[ "${EUID}" -ne 0 ]]; then
        info "需要 root 权限，正在通过 sudo 重新运行……"
        exec sudo -E bash "${BASH_SOURCE[0]}" "$@"
    fi
}

is_installed() {
    [[ -f "${PY_SCRIPT}" && -f "${CONFIG_FILE}" && -f "${SERVICE_FILE}" ]]
}

require_installed() {
    if ! is_installed; then
        error "尚未安装 NodeSeek 关键词监控服务。"
        error "请先在主菜单选择“1. 安装/更新/修复”。"
        return 1
    fi
}

service_active() {
    systemctl is-active --quiet "${SERVICE_NAME}" 2>/dev/null
}

service_enabled() {
    systemctl is-enabled --quiet "${SERVICE_NAME}" 2>/dev/null
}

python_bin() {
    printf '%s\n' "${VENV_DIR}/bin/python"
}

run_python() {
    require_installed || return 1

    if [[ ! -x "$(python_bin)" ]]; then
        error "Python 虚拟环境不存在，请执行安装/更新/修复。"
        return 1
    fi

    "$(python_bin)" "${PY_SCRIPT}" --config "${CONFIG_FILE}" "$@"
}

restart_if_active() {
    if service_active; then
        info "正在重启服务以应用新配置……"
        if systemctl restart "${SERVICE_NAME}"; then
            sleep 1
            if service_active; then
                success "服务已重新启动。"
            else
                error "服务重启失败，请查看日志。"
                systemctl --no-pager --full status "${SERVICE_NAME}" || true
                return 1
            fi
        else
            error "无法重启服务。"
            return 1
        fi
    else
        warn "服务当前未运行，新配置将在下次启动时生效。"
    fi
}

show_header() {
    local active_text enabled_text version_text keyword_text interval_text
    local border="+----------------------------------------------------------+"

    if service_active; then
        active_text="${C_GREEN}运行中${C_RESET}"
    else
        active_text="${C_RED}未运行${C_RESET}"
    fi

    if service_enabled; then
        enabled_text="${C_GREEN}已启用${C_RESET}"
    else
        enabled_text="${C_YELLOW}未启用${C_RESET}"
    fi

    version_text="${SCRIPT_VERSION}"
    if [[ -f "${VERSION_FILE}" ]]; then
        version_text="$(cat "${VERSION_FILE}" 2>/dev/null || printf '%s' "${SCRIPT_VERSION}")"
    fi

    keyword_text="未安装"
    interval_text="-"

    if is_installed && [[ -x "$(python_bin)" ]]; then
        keyword_text="$(run_python config-get keywords 2>/dev/null || printf '%s' '读取失败')"
        interval_text="$(run_python config-get poll_seconds 2>/dev/null || printf '%s' '-')"
    fi

    clear 2>/dev/null || true

    printf '%s%s%s\n' "${C_CYAN}" "${border}" "${C_RESET}"
    printf '%s|%s          NodeSeek 关键词监控管理工具                  %s|%s\n' \
        "${C_CYAN}" "${C_BOLD}" "${C_CYAN}" "${C_RESET}"
    printf '%s|%s                   nsmonitor                              %s|%s\n' \
        "${C_CYAN}" "${C_BOLD}" "${C_CYAN}" "${C_RESET}"
    printf '%s%s%s\n' "${C_CYAN}" "${border}" "${C_RESET}"
    printf '  程序版本：%s\n' "${version_text}"
    printf '  服务状态：%b\n' "${active_text}"
    printf '  开机启动：%b\n' "${enabled_text}"
    printf '  监控关键词：%s\n' "${keyword_text}"
    printf '  扫描间隔：%s 秒\n' "${interval_text}"
    echo
}

write_monitor_program() {
    cat > "${PY_SCRIPT}" <<'PYCODE'
#!/usr/bin/env python3

from __future__ import annotations

import argparse
import html
import json
import logging
import os
import re
import signal
import sys
import tempfile
import threading
import time
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable
from urllib.parse import urlparse
from xml.etree import ElementTree


PROGRAM_VERSION = "1.0.1"

DEFAULT_CONFIG: dict[str, Any] = {
    "rss_url": "https://rss.nodeseek.com/",
    "keywords": ["linux"],
    "exclude_keywords": [],
    "tg_token": "",
    "tg_chat_id": "",
    "poll_seconds": 120,
    "request_timeout": 20,
    "bootstrap_silent": True,
    "verify_tls": True,
    "max_seen": 5000,
    "user_agent": (
        "Mozilla/5.0 (X11; Linux x86_64) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/124.0.0.0 Safari/537.36"
    ),
    "telegram_preview": True,
    "log_level": "INFO",
    "fetch_retries": 3,
    "telegram_retries": 3,
}

EDITABLE_KEYS = set(DEFAULT_CONFIG)
BOOL_KEYS = {
    "bootstrap_silent",
    "verify_tls",
    "telegram_preview",
}
INT_KEYS = {
    "poll_seconds",
    "request_timeout",
    "max_seen",
    "fetch_retries",
    "telegram_retries",
}
LIST_KEYS = {
    "keywords",
    "exclude_keywords",
}

STOP_EVENT = threading.Event()


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def atomic_write_json(path: Path, data: Any, mode: int = 0o600) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)

    fd, tmp_name = tempfile.mkstemp(
        prefix=f".{path.name}.",
        suffix=".tmp",
        dir=str(path.parent),
    )

    try:
        with os.fdopen(fd, "w", encoding="utf-8") as file_obj:
            json.dump(data, file_obj, ensure_ascii=False, indent=2)
            file_obj.write("\n")
            file_obj.flush()
            os.fsync(file_obj.fileno())

        os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def load_json_file(path: Path, default: Any) -> Any:
    if not path.exists():
        return default

    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        raise ValueError(f"无法读取 JSON 文件 {path}: {exc}") from exc


def parse_bool(value: Any) -> bool:
    if isinstance(value, bool):
        return value

    text = str(value).strip().lower()

    if text in {"1", "true", "yes", "y", "on", "是", "启用"}:
        return True

    if text in {"0", "false", "no", "n", "off", "否", "禁用"}:
        return False

    raise ValueError(f"无效的布尔值：{value}")


def parse_list(value: Any) -> list[str]:
    if isinstance(value, list):
        items = value
    else:
        items = str(value).split(",")

    result: list[str] = []
    seen: set[str] = set()

    for item in items:
        cleaned = str(item).strip()
        normalized = cleaned.casefold()

        if cleaned and normalized not in seen:
            result.append(cleaned)
            seen.add(normalized)

    return result


@dataclass
class Config:
    rss_url: str
    keywords: list[str]
    exclude_keywords: list[str]
    tg_token: str
    tg_chat_id: str
    poll_seconds: int
    request_timeout: int
    bootstrap_silent: bool
    verify_tls: bool
    max_seen: int
    user_agent: str
    telegram_preview: bool
    log_level: str
    fetch_retries: int
    telegram_retries: int

    @classmethod
    def from_file(
        cls,
        path: Path,
        require_telegram: bool = True,
    ) -> "Config":
        raw = load_json_file(path, {})

        if not isinstance(raw, dict):
            raise ValueError("配置文件的顶层内容必须是 JSON 对象")

        merged = dict(DEFAULT_CONFIG)
        merged.update(raw)

        merged["keywords"] = parse_list(merged.get("keywords", []))
        merged["exclude_keywords"] = parse_list(
            merged.get("exclude_keywords", [])
        )

        for key in BOOL_KEYS:
            merged[key] = parse_bool(merged[key])

        for key in INT_KEYS:
            try:
                merged[key] = int(merged[key])
            except (TypeError, ValueError) as exc:
                raise ValueError(f"{key} 必须是整数") from exc

        for key in {
            "rss_url",
            "tg_token",
            "tg_chat_id",
            "user_agent",
            "log_level",
        }:
            merged[key] = str(merged[key]).strip()

        allowed = set(cls.__dataclass_fields__)
        filtered = {
            key: value
            for key, value in merged.items()
            if key in allowed
        }

        config = cls(**filtered)
        config.validate(require_telegram=require_telegram)
        return config

    def validate(self, require_telegram: bool = True) -> None:
        parsed = urlparse(self.rss_url)

        if parsed.scheme not in {"http", "https"} or not parsed.netloc:
            raise ValueError("RSS 地址必须是有效的 HTTP 或 HTTPS 地址")

        if not self.keywords:
            raise ValueError("关键词不能为空")

        if require_telegram:
            if not self.tg_token:
                raise ValueError("Telegram Bot Token 不能为空")

            if not self.tg_chat_id:
                raise ValueError("Telegram Chat ID 不能为空")

        if self.poll_seconds < 20:
            raise ValueError("扫描间隔不能低于 20 秒")

        if self.request_timeout < 5:
            raise ValueError("请求超时不能低于 5 秒")

        if self.request_timeout > 300:
            raise ValueError("请求超时不能高于 300 秒")

        if self.max_seen < 100:
            raise ValueError("最大历史记录不能低于 100")

        if self.fetch_retries < 1 or self.fetch_retries > 10:
            raise ValueError("RSS 重试次数必须在 1 到 10 之间")

        if self.telegram_retries < 1 or self.telegram_retries > 10:
            raise ValueError("Telegram 重试次数必须在 1 到 10 之间")

        level = self.log_level.upper()
        if level not in {"DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"}:
            raise ValueError("无效的日志级别")

        self.log_level = level


@dataclass
class MonitorState:
    initialized: bool
    seen: list[str]
    created_at: str
    updated_at: str
    last_scan_at: str
    last_scan_ok: bool
    last_error: str

    @classmethod
    def empty(cls) -> "MonitorState":
        now = utc_now()
        return cls(
            initialized=False,
            seen=[],
            created_at=now,
            updated_at=now,
            last_scan_at="",
            last_scan_ok=False,
            last_error="",
        )

    @classmethod
    def from_file(cls, path: Path) -> "MonitorState":
        if not path.exists():
            return cls.empty()

        try:
            raw = load_json_file(path, {})
        except Exception as exc:
            logging.warning("状态文件损坏，将从空状态开始：%s", exc)
            return cls.empty()

        if isinstance(raw, list):
            now = utc_now()
            return cls(
                initialized=True,
                seen=[str(item) for item in raw],
                created_at=now,
                updated_at=now,
                last_scan_at="",
                last_scan_ok=False,
                last_error="",
            )

        if not isinstance(raw, dict):
            return cls.empty()

        empty = cls.empty()

        return cls(
            initialized=bool(raw.get("initialized", False)),
            seen=[
                str(item)
                for item in raw.get("seen", [])
                if str(item).strip()
            ],
            created_at=str(raw.get("created_at", empty.created_at)),
            updated_at=str(raw.get("updated_at", empty.updated_at)),
            last_scan_at=str(raw.get("last_scan_at", "")),
            last_scan_ok=bool(raw.get("last_scan_ok", False)),
            last_error=str(raw.get("last_error", "")),
        )

    def save(self, path: Path, max_seen: int) -> None:
        if len(self.seen) > max_seen:
            self.seen = self.seen[-max_seen:]

        self.updated_at = utc_now()
        atomic_write_json(path, asdict(self))


@dataclass(frozen=True)
class FeedPost:
    post_id: str
    title: str
    link: str
    published: str = ""


def normalize_text(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip().casefold()


def keyword_matches(
    title: str,
    link: str,
    keywords: Iterable[str],
    exclude_keywords: Iterable[str],
) -> tuple[bool, list[str]]:
    haystack = normalize_text(f"{title} {link}")

    excluded = [
        keyword
        for keyword in exclude_keywords
        if normalize_text(keyword) in haystack
    ]

    if excluded:
        return False, []

    matched = [
        keyword
        for keyword in keywords
        if normalize_text(keyword) in haystack
    ]

    return bool(matched), matched


def safe_url(url: str) -> str:
    parsed = urlparse(url)

    if parsed.scheme not in {"http", "https"}:
        return ""

    if not parsed.netloc:
        return ""

    return url


def parse_feed(xml_text: str) -> list[FeedPost]:
    try:
        root = ElementTree.fromstring(xml_text)
    except ElementTree.ParseError as exc:
        raise ValueError(f"RSS XML 解析失败：{exc}") from exc

    posts: list[FeedPost] = []
    unique_ids: set[str] = set()

    for item in root.findall(".//item"):
        title = (item.findtext("title") or "").strip()
        link = (item.findtext("link") or "").strip()
        guid = (item.findtext("guid") or "").strip()
        published = (item.findtext("pubDate") or "").strip()
        post_id = guid or link or title

        if not title or not link or not post_id:
            continue

        if post_id in unique_ids:
            continue

        unique_ids.add(post_id)
        posts.append(
            FeedPost(
                post_id=post_id,
                title=title,
                link=link,
                published=published,
            )
        )

    if posts:
        return posts

    atom_ns = {"a": "http://www.w3.org/2005/Atom"}

    for entry in root.findall(".//a:entry", atom_ns):
        title = (
            entry.findtext(
                "a:title",
                default="",
                namespaces=atom_ns,
            )
            or ""
        ).strip()

        id_text = (
            entry.findtext(
                "a:id",
                default="",
                namespaces=atom_ns,
            )
            or ""
        ).strip()

        published = (
            entry.findtext(
                "a:published",
                default="",
                namespaces=atom_ns,
            )
            or entry.findtext(
                "a:updated",
                default="",
                namespaces=atom_ns,
            )
            or ""
        ).strip()

        link = ""

        for link_element in entry.findall("a:link", atom_ns):
            candidate = (link_element.attrib.get("href") or "").strip()
            relation = (link_element.attrib.get("rel") or "alternate").strip()

            if candidate and relation in {"alternate", ""}:
                link = candidate
                break

            if candidate and not link:
                link = candidate

        post_id = id_text or link or title

        if not title or not link or not post_id:
            continue

        if post_id in unique_ids:
            continue

        unique_ids.add(post_id)
        posts.append(
            FeedPost(
                post_id=post_id,
                title=title,
                link=link,
                published=published,
            )
        )

    return posts


def get_requests_module():
    try:
        from curl_cffi import requests
    except ImportError as exc:
        raise RuntimeError(
            "缺少 curl_cffi，请执行 nsmonitor 的安装/更新/修复功能"
        ) from exc

    return requests


def request_with_retries(
    method: str,
    url: str,
    *,
    retries: int,
    timeout: int,
    verify: bool,
    headers: dict[str, str] | None = None,
    json_body: dict[str, Any] | None = None,
):
    requests = get_requests_module()
    last_error: Exception | None = None

    for attempt in range(1, retries + 1):
        try:
            kwargs: dict[str, Any] = {
                "timeout": timeout,
                "verify": verify,
                "impersonate": "chrome124",
            }

            if headers:
                kwargs["headers"] = headers

            if json_body is not None:
                kwargs["json"] = json_body

            response = requests.request(method, url, **kwargs)
            response.raise_for_status()
            return response

        except Exception as exc:
            last_error = exc

            if attempt >= retries:
                break

            wait_seconds = min(2 ** (attempt - 1), 8)
            logging.warning(
                "请求失败，第 %d/%d 次，%d 秒后重试：%s",
                attempt,
                retries,
                wait_seconds,
                exc,
            )

            if STOP_EVENT.wait(wait_seconds):
                raise RuntimeError("程序正在停止") from exc

    raise RuntimeError(
        f"请求在重试 {retries} 次后仍失败：{last_error}"
    )


def fetch_feed(config: Config) -> list[FeedPost]:
    response = request_with_retries(
        "GET",
        config.rss_url,
        retries=config.fetch_retries,
        timeout=config.request_timeout,
        verify=config.verify_tls,
        headers={
            "User-Agent": config.user_agent,
            "Accept": (
                "application/rss+xml, application/atom+xml, "
                "application/xml, text/xml, */*"
            ),
        },
    )

    posts = parse_feed(response.text)

    if not posts:
        raise RuntimeError("RSS 请求成功，但没有解析到任何帖子")

    return posts


def telegram_api(
    config: Config,
    method: str,
    payload: dict[str, Any] | None = None,
) -> dict[str, Any]:
    api_url = (
        f"https://api.telegram.org/bot{config.tg_token}/{method}"
    )

    response = request_with_retries(
        "POST" if payload is not None else "GET",
        api_url,
        retries=config.telegram_retries,
        timeout=config.request_timeout,
        verify=config.verify_tls,
        json_body=payload,
    )

    try:
        body = response.json()
    except Exception as exc:
        raise RuntimeError(
            f"Telegram 返回了无法解析的内容：{response.text[:300]}"
        ) from exc

    if not body.get("ok"):
        description = body.get("description", "未知 Telegram API 错误")
        raise RuntimeError(description)

    return body


def send_telegram_message(
    config: Config,
    title: str,
    link: str,
    matched_keywords: list[str],
) -> None:
    keyword_text = ", ".join(matched_keywords)

    message = (
        "<b>NodeSeek 关键词提醒</b>\n\n"
        f"<b>标题：</b>{html.escape(title)}\n"
        f"<b>命中：</b>{html.escape(keyword_text)}\n"
        f"<b>链接：</b>{html.escape(link)}"
    )

    payload = {
        "chat_id": config.tg_chat_id,
        "text": message,
        "parse_mode": "HTML",
        "disable_web_page_preview": not config.telegram_preview,
    }

    telegram_api(config, "sendMessage", payload)


def test_telegram(config: Config) -> None:
    body = telegram_api(config, "getMe")
    bot = body.get("result", {})
    username = bot.get("username", "unknown")
    first_name = bot.get("first_name", "unknown")

    print(f"Bot 验证成功：{first_name} (@{username})")

    payload = {
        "chat_id": config.tg_chat_id,
        "text": (
            "<b>NodeSeek Monitor 测试成功</b>\n\n"
            "Telegram Bot 与 Chat ID 配置正确。\n"
            f"测试时间：{html.escape(utc_now())}"
        ),
        "parse_mode": "HTML",
        "disable_web_page_preview": True,
    }

    telegram_api(config, "sendMessage", payload)
    print("测试消息发送成功。")


def mark_seen(
    state: MonitorState,
    seen_set: set[str],
    post_id: str,
) -> None:
    if post_id in seen_set:
        return

    seen_set.add(post_id)
    state.seen.append(post_id)


def scan_once(
    config: Config,
    state_path: Path,
    *,
    notify: bool = True,
) -> dict[str, int]:
    state = MonitorState.from_file(state_path)
    seen_set = set(state.seen)

    try:
        posts = fetch_feed(config)

        if not state.initialized and config.bootstrap_silent:
            for post in posts:
                mark_seen(state, seen_set, post.post_id)

            state.initialized = True
            state.last_scan_at = utc_now()
            state.last_scan_ok = True
            state.last_error = ""
            state.save(state_path, config.max_seen)

            logging.info(
                "首次静默初始化完成，已记录 %d 篇现有帖子，不发送通知。",
                len(posts),
            )

            return {
                "feed_total": len(posts),
                "new_posts": len(posts),
                "keyword_hits": 0,
                "sent": 0,
                "failed": 0,
                "bootstrap": 1,
            }

        state.initialized = True

        new_count = 0
        match_count = 0
        sent_count = 0
        failed_count = 0

        # RSS 通常是新到旧排列。反转后按旧到新发送，顺序更自然。
        for post in reversed(posts):
            if STOP_EVENT.is_set():
                break

            if post.post_id in seen_set:
                continue

            new_count += 1

            clean_link = safe_url(post.link)

            if not clean_link:
                logging.warning("忽略不安全或无效链接：%s", post.link)
                mark_seen(state, seen_set, post.post_id)
                continue

            matched, matched_keywords = keyword_matches(
                post.title,
                clean_link,
                config.keywords,
                config.exclude_keywords,
            )

            if not matched:
                mark_seen(state, seen_set, post.post_id)
                continue

            match_count += 1

            if not notify:
                print(f"[MATCH] {post.title}")
                print(f"        {clean_link}")
                print(f"        关键词：{', '.join(matched_keywords)}")
                continue

            try:
                send_telegram_message(
                    config,
                    post.title,
                    clean_link,
                    matched_keywords,
                )

                mark_seen(state, seen_set, post.post_id)
                sent_count += 1

                # 每次成功发送后立即保存，降低进程意外退出导致重复通知的概率。
                state.last_scan_at = utc_now()
                state.last_scan_ok = True
                state.last_error = ""
                state.save(state_path, config.max_seen)

                # 裁剪后需要同步内存集合。
                seen_set = set(state.seen)

                logging.info(
                    "通知发送成功：%s，命中关键词：%s",
                    post.title,
                    matched_keywords,
                )

            except Exception as exc:
                failed_count += 1

                # 发送失败时不标记为已读，下轮会继续尝试。
                logging.error(
                    "Telegram 通知发送失败，下轮将重试：%s | %s",
                    post.title,
                    exc,
                )

        state.last_scan_at = utc_now()
        state.last_scan_ok = failed_count == 0
        state.last_error = (
            ""
            if failed_count == 0
            else f"{failed_count} 条 Telegram 消息发送失败"
        )
        state.save(state_path, config.max_seen)

        result = {
            "feed_total": len(posts),
            "new_posts": new_count,
            "keyword_hits": match_count,
            "sent": sent_count,
            "failed": failed_count,
            "bootstrap": 0,
        }

        logging.info(
            "扫描完成：feed_total=%d, new_posts=%d, "
            "keyword_hits=%d, sent=%d, failed=%d",
            result["feed_total"],
            result["new_posts"],
            result["keyword_hits"],
            result["sent"],
            result["failed"],
        )

        return result

    except Exception as exc:
        state.last_scan_at = utc_now()
        state.last_scan_ok = False
        state.last_error = str(exc)

        try:
            state.save(state_path, config.max_seen)
        except Exception:
            logging.exception("无法保存失败状态")

        raise


def configure_logging(level: str) -> None:
    numeric_level = getattr(logging, level.upper(), logging.INFO)

    logging.basicConfig(
        level=numeric_level,
        format="%(asctime)s | %(levelname)s | %(message)s",
    )


def handle_stop_signal(signum: int, frame: Any) -> None:
    del frame
    logging.info("收到停止信号 %s，准备退出。", signum)
    STOP_EVENT.set()


def run_forever(config: Config, state_path: Path) -> None:
    signal.signal(signal.SIGTERM, handle_stop_signal)
    signal.signal(signal.SIGINT, handle_stop_signal)

    logging.info(
        "NodeSeek Monitor 启动。RSS=%s，关键词=%s，排除关键词=%s",
        config.rss_url,
        config.keywords,
        config.exclude_keywords,
    )

    while not STOP_EVENT.is_set():
        try:
            scan_once(config, state_path, notify=True)
        except Exception as exc:
            logging.exception("本轮扫描失败：%s", exc)

        if STOP_EVENT.wait(config.poll_seconds):
            break

    logging.info("NodeSeek Monitor 已停止。")


def mask_token(token: str) -> str:
    if not token:
        return "未设置"

    if len(token) <= 10:
        return token[:2] + "******"

    return token[:8] + "********" + token[-4:]


def config_to_display(config: Config) -> dict[str, Any]:
    return {
        "程序版本": PROGRAM_VERSION,
        "RSS 地址": config.rss_url,
        "监控关键词": config.keywords,
        "排除关键词": config.exclude_keywords,
        "Telegram Token": mask_token(config.tg_token),
        "Telegram Chat ID": config.tg_chat_id,
        "扫描间隔（秒）": config.poll_seconds,
        "请求超时（秒）": config.request_timeout,
        "首次静默初始化": config.bootstrap_silent,
        "TLS 证书验证": config.verify_tls,
        "Telegram 链接预览": config.telegram_preview,
        "最大历史记录": config.max_seen,
        "RSS 请求重试次数": config.fetch_retries,
        "Telegram 重试次数": config.telegram_retries,
        "日志级别": config.log_level,
        "User-Agent": config.user_agent,
    }


def init_config(config_path: Path) -> None:
    if config_path.exists():
        print(f"配置文件已存在：{config_path}")
        return

    atomic_write_json(config_path, DEFAULT_CONFIG)
    print(f"默认配置已创建：{config_path}")


def get_config_value(config_path: Path, key: str) -> None:
    raw = load_json_file(config_path, {})

    if not isinstance(raw, dict):
        raise ValueError("配置文件格式错误")

    merged = dict(DEFAULT_CONFIG)
    merged.update(raw)

    if key not in merged:
        raise ValueError(f"未知配置项：{key}")

    value = merged[key]

    if isinstance(value, list):
        print(",".join(str(item) for item in value))
    elif isinstance(value, bool):
        print("true" if value else "false")
    else:
        print(value)


def set_config_value(config_path: Path, key: str, value: str) -> None:
    if key not in EDITABLE_KEYS:
        raise ValueError(f"不允许修改的配置项：{key}")

    raw = load_json_file(config_path, {})

    if not isinstance(raw, dict):
        raise ValueError("配置文件格式错误")

    updated = dict(DEFAULT_CONFIG)
    updated.update(raw)

    if key in LIST_KEYS:
        parsed_value: Any = parse_list(value)
    elif key in BOOL_KEYS:
        parsed_value = parse_bool(value)
    elif key in INT_KEYS:
        try:
            parsed_value = int(value)
        except ValueError as exc:
            raise ValueError(f"{key} 必须是整数") from exc
    else:
        parsed_value = value.strip()

    updated[key] = parsed_value

    # 保存前执行完整验证，但允许分步骤设置 Telegram。
    temp_path = config_path.with_suffix(".validation.tmp.json")

    try:
        atomic_write_json(temp_path, updated)
        Config.from_file(
            temp_path,
            require_telegram=False,
        )
    finally:
        try:
            temp_path.unlink()
        except FileNotFoundError:
            pass

    atomic_write_json(config_path, updated)
    print(f"配置已更新：{key}")


def clear_state(state_path: Path) -> None:
    if state_path.exists():
        state_path.unlink()

    print("已清空所有历史记录。")
    print("下次扫描将根据 bootstrap_silent 设置决定是否静默初始化。")


def show_state(state_path: Path) -> None:
    state = MonitorState.from_file(state_path)

    result = {
        "initialized": state.initialized,
        "seen_count": len(state.seen),
        "created_at": state.created_at,
        "updated_at": state.updated_at,
        "last_scan_at": state.last_scan_at,
        "last_scan_ok": state.last_scan_ok,
        "last_error": state.last_error,
    }

    print(json.dumps(result, ensure_ascii=False, indent=2))


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="NodeSeek RSS Keyword Monitor"
    )

    parser.add_argument(
        "--config",
        type=Path,
        required=True,
        help="JSON 配置文件路径",
    )

    parser.add_argument(
        "--state",
        type=Path,
        default=None,
        help="状态文件路径",
    )

    subparsers = parser.add_subparsers(
        dest="command",
        required=True,
    )

    subparsers.add_parser("run")
    subparsers.add_parser("scan-once")
    subparsers.add_parser("scan-dry-run")
    subparsers.add_parser("test-rss")
    subparsers.add_parser("test-telegram")
    subparsers.add_parser("validate-config")
    subparsers.add_parser("config-show")
    subparsers.add_parser("config-init")
    subparsers.add_parser("clear-state")
    subparsers.add_parser("state-show")
    subparsers.add_parser("version")

    get_parser = subparsers.add_parser("config-get")
    get_parser.add_argument("key")

    set_parser = subparsers.add_parser("config-set")
    set_parser.add_argument("key")
    set_parser.add_argument("value")

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()

    config_path: Path = args.config
    state_path: Path = (
        args.state
        if args.state is not None
        else config_path.parent / "state.json"
    )

    try:
        if args.command == "version":
            print(PROGRAM_VERSION)
            return 0

        if args.command == "config-init":
            init_config(config_path)
            return 0

        if args.command == "config-get":
            get_config_value(config_path, args.key)
            return 0

        if args.command == "config-set":
            set_config_value(config_path, args.key, args.value)
            return 0

        if args.command == "clear-state":
            clear_state(state_path)
            return 0

        if args.command == "state-show":
            show_state(state_path)
            return 0

        config = Config.from_file(config_path)
        configure_logging(config.log_level)

        if args.command == "validate-config":
            config.validate(require_telegram=True)
            print("配置验证通过。")
            return 0

        if args.command == "config-show":
            print(
                json.dumps(
                    config_to_display(config),
                    ensure_ascii=False,
                    indent=2,
                )
            )
            return 0

        if args.command == "test-rss":
            posts = fetch_feed(config)
            print("RSS 测试成功。")
            print(f"RSS 地址：{config.rss_url}")
            print(f"解析帖子数量：{len(posts)}")
            print("最新几篇帖子：")

            for post in posts[:5]:
                print(f"- {post.title}")
                print(f"  {post.link}")

            return 0

        if args.command == "test-telegram":
            test_telegram(config)
            return 0

        if args.command == "scan-once":
            result = scan_once(config, state_path, notify=True)
            print(json.dumps(result, ensure_ascii=False, indent=2))
            return 1 if result["failed"] else 0

        if args.command == "scan-dry-run":
            result = scan_once(config, state_path, notify=False)
            print(json.dumps(result, ensure_ascii=False, indent=2))
            return 0

        if args.command == "run":
            run_forever(config, state_path)
            return 0

        parser.error("未知命令")
        return 2

    except KeyboardInterrupt:
        print("\n操作已取消。", file=sys.stderr)
        return 130

    except Exception as exc:
        print(f"错误：{exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
PYCODE

    chmod 755 "${PY_SCRIPT}"
}

write_systemd_service() {
    cat > "${SERVICE_FILE}" <<EOF
[Unit]
Description=NodeSeek RSS Keyword Monitor
Documentation=https://rss.nodeseek.com/
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${APP_DIR}
ExecStart=${VENV_DIR}/bin/python ${PY_SCRIPT} --config ${CONFIG_FILE} --state ${STATE_FILE} run

Restart=on-failure
RestartSec=10
TimeoutStopSec=30

NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=${APP_DIR}

UMask=0077

[Install]
WantedBy=multi-user.target
EOF

    chmod 644 "${SERVICE_FILE}"
}

install_manager_script() {
    if [[ -z "${SELF_PATH}" || ! -r "${SELF_PATH}" ]]; then
        die "无法读取当前脚本，不能安装 nsmonitor 管理命令。请先将脚本保存到本地文件再执行。"
    fi

    local current_real target_real
    current_real="$(readlink -f "${SELF_PATH}" 2>/dev/null || true)"
    target_real="$(readlink -f "${MANAGER_SCRIPT}" 2>/dev/null || true)"

    if [[ "${current_real}" != "${target_real}" ]]; then
        install -m 755 "${SELF_PATH}" "${MANAGER_SCRIPT}"
    else
        chmod 755 "${MANAGER_SCRIPT}"
    fi

    ln -sfn "${MANAGER_SCRIPT}" "${COMMAND_LINK}"
}

create_default_config() {
    "${VENV_DIR}/bin/python" "${PY_SCRIPT}" \
        --config "${CONFIG_FILE}" \
        config-init
}

set_config() {
    local key="$1"
    local value="$2"

    "$(python_bin)" "${PY_SCRIPT}" \
        --config "${CONFIG_FILE}" \
        config-set "${key}" "${value}"
}

get_config() {
    local key="$1"

    "$(python_bin)" "${PY_SCRIPT}" \
        --config "${CONFIG_FILE}" \
        config-get "${key}"
}

configure_initial_settings() {
    local current value

    echo
    printf '%s首次配置%s\n' "${C_BOLD}" "${C_RESET}"
    echo "--------------------------------------------"

    current="$(get_config keywords)"
    read -r -p "监控关键词，使用英文逗号分隔 [${current}]: " value
    value="${value:-${current}}"
    set_config keywords "${value}"

    while true; do
        value=""
        read -r -s -p "Telegram Bot Token: " value
        echo

        if [[ -n "${value}" ]]; then
            set_config tg_token "${value}"
            break
        fi

        warn "Telegram Bot Token 不能为空。"
    done

    while true; do
        value=""
        read -r -p "Telegram Chat ID: " value

        if [[ -n "${value}" ]]; then
            set_config tg_chat_id "${value}"
            break
        fi

        warn "Telegram Chat ID 不能为空。"
    done

    current="$(get_config poll_seconds)"
    read -r -p "扫描间隔，单位秒，最低 20 秒 [${current}]: " value
    value="${value:-${current}}"

    if ! set_config poll_seconds "${value}"; then
        warn "扫描间隔无效，保留原值 ${current}。"
        set_config poll_seconds "${current}"
    fi

    current="$(get_config bootstrap_silent)"
    read -r -p "首次安装是否静默记录现有帖子，不发送旧帖 [${current}] (true/false): " value
    value="${value:-${current}}"

    if ! set_config bootstrap_silent "${value}"; then
        warn "输入无效，保留原值。"
        set_config bootstrap_silent "${current}"
    fi
}

install_or_update() {
    ensure_root "$@"

    local was_installed="false"

    if is_installed; then
        was_installed="true"

        echo
        warn "检测到已经安装，将更新或修复程序文件。"
        info "现有配置和历史记录默认会保留。"

        if ! confirm "继续更新/修复吗？"; then
            info "操作已取消。"
            return 0
        fi
    fi

    if [[ ! -f /etc/os-release ]]; then
        die "无法识别操作系统。"
    fi

    # shellcheck disable=SC1091
    source /etc/os-release

    if [[ "${ID:-}" != "debian" && "${ID_LIKE:-}" != *"debian"* && "${ID:-}" != "ubuntu" ]]; then
        warn "当前系统不是 Debian/Ubuntu 系，但仍将尝试使用 apt 安装。"
    fi

    info "安装系统依赖……"
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y \
        python3 \
        python3-venv \
        python3-pip \
        ca-certificates \
        curl

    info "创建程序目录……"
    mkdir -p "${APP_DIR}"
    chmod 700 "${APP_DIR}"

    info "写入 Python 监控程序……"
    write_monitor_program

    info "创建或修复 Python 虚拟环境……"
    if [[ ! -x "${VENV_DIR}/bin/python" ]]; then
        rm -rf "${VENV_DIR}"
        python3 -m venv "${VENV_DIR}"
    fi

    "${VENV_DIR}/bin/python" -m pip install --upgrade pip
    "${VENV_DIR}/bin/python" -m pip install --upgrade curl_cffi

    if [[ ! -f "${CONFIG_FILE}" ]]; then
        info "创建默认配置……"
        create_default_config
        chmod 600 "${CONFIG_FILE}"

        configure_initial_settings
    else
        chmod 600 "${CONFIG_FILE}"
        success "已保留原配置：${CONFIG_FILE}"
    fi

    if [[ -f "${STATE_FILE}" ]]; then
        chmod 600 "${STATE_FILE}"
        success "已保留历史记录：${STATE_FILE}"
    fi

    info "验证配置……"
    if ! run_python validate-config; then
        warn "配置验证失败，服务暂不启动。"
        warn "请安装完成后运行 nsmonitor 修改配置。"
    fi

    info "安装 systemd 服务……"
    write_systemd_service

    info "安装 nsmonitor 管理命令……"
    install_manager_script

    printf '%s\n' "${SCRIPT_VERSION}" > "${VERSION_FILE}"
    chmod 644 "${VERSION_FILE}"

    systemctl daemon-reload
    systemctl enable "${SERVICE_NAME}"

    if run_python validate-config >/dev/null 2>&1; then
        info "启动服务……"
        systemctl restart "${SERVICE_NAME}"
        sleep 2

        if service_active; then
            success "NodeSeek 关键词监控服务已经启动。"
        else
            error "服务启动失败。"
            systemctl --no-pager --full status "${SERVICE_NAME}" || true
        fi
    fi

    echo
    success "安装/更新/修复完成。"
    echo
    echo "以后可使用以下命令进入管理菜单："
    printf '  %snsmonitor%s\n' "${C_GREEN}" "${C_RESET}"
    echo

    if [[ "${was_installed}" == "false" ]]; then
        echo "建议安装后先执行："
        echo "  1. 测试 RSS"
        echo "  2. 测试 Telegram"
        echo "  3. 查看运行状态"
    fi
}

edit_keywords() {
    require_installed || return 1

    local current new_value

    current="$(get_config keywords)"

    echo
    echo "当前监控关键词：${current}"
    echo "多个关键词请使用英文逗号分隔。"
    echo "只要标题或链接命中任意一个关键词就会发送通知。"
    echo

    read -r -p "请输入新的监控关键词 [直接回车保持不变]: " new_value

    if [[ -z "${new_value}" ]]; then
        info "未修改关键词。"
        return 0
    fi

    if set_config keywords "${new_value}"; then
        success "监控关键词已更新。"
        restart_if_active
    fi
}

edit_exclude_keywords() {
    require_installed || return 1

    local current new_value

    current="$(get_config exclude_keywords)"

    echo
    echo "当前排除关键词：${current:-无}"
    echo "命中排除关键词的帖子不会发送通知。"
    echo "多个排除关键词请使用英文逗号分隔。"
    echo "输入英文单词 clear 可清空排除关键词。"
    echo

    read -r -p "请输入新的排除关键词 [直接回车保持不变]: " new_value

    if [[ -z "${new_value}" ]]; then
        info "未修改排除关键词。"
        return 0
    fi

    if [[ "${new_value,,}" == "clear" ]]; then
        new_value=""
    fi

    if set_config exclude_keywords "${new_value}"; then
        success "排除关键词已更新。"
        restart_if_active
    fi
}

edit_telegram() {
    require_installed || return 1

    local token chat_id current_chat

    current_chat="$(get_config tg_chat_id)"

    echo
    echo "当前 Telegram Chat ID：${current_chat:-未设置}"
    echo "出于安全原因，不显示当前 Bot Token。"
    echo

    token=""
    read -r -s -p "请输入新的 Bot Token [直接回车保持原值]: " token
    echo

    chat_id=""
    read -r -p "请输入新的 Chat ID [${current_chat}]: " chat_id

    if [[ -n "${token}" ]]; then
        set_config tg_token "${token}"
    fi

    if [[ -n "${chat_id}" ]]; then
        set_config tg_chat_id "${chat_id}"
    fi

    if [[ -z "${token}" && -z "${chat_id}" ]]; then
        info "Telegram 配置未修改。"
        return 0
    fi

    if run_python validate-config; then
        success "Telegram 配置已更新并通过基本验证。"
        restart_if_active
    else
        error "配置已写入，但完整验证失败，请重新检查。"
    fi
}

edit_rss() {
    require_installed || return 1

    local current new_value

    current="$(get_config rss_url)"

    echo
    echo "当前 RSS 地址：${current}"
    read -r -p "请输入新的 RSS 地址 [直接回车保持不变]: " new_value

    if [[ -z "${new_value}" ]]; then
        info "RSS 地址未修改。"
        return 0
    fi

    if set_config rss_url "${new_value}"; then
        success "RSS 地址已更新。"
        restart_if_active
    fi
}

edit_poll_seconds() {
    require_installed || return 1

    local current new_value

    current="$(get_config poll_seconds)"

    echo
    echo "当前扫描间隔：${current} 秒"
    echo "最低允许设置为 20 秒。"
    read -r -p "请输入新的扫描间隔 [直接回车保持不变]: " new_value

    if [[ -z "${new_value}" ]]; then
        info "扫描间隔未修改。"
        return 0
    fi

    if set_config poll_seconds "${new_value}"; then
        success "扫描间隔已更新。"
        restart_if_active
    fi
}

edit_advanced_config() {
    require_installed || return 1

    local choice current value

    while true; do
        clear 2>/dev/null || true

        echo "+----------------------------------------------------------+"
        echo "|                    高级配置                              |"
        echo "+----------------------------------------------------------+"
        echo "|  1. 请求超时时间                                         |"
        echo "|  2. 首次静默初始化                                       |"
        echo "|  3. TLS 证书验证                                         |"
        echo "|  4. Telegram 链接预览                                    |"
        echo "|  5. 最大历史记录数量                                     |"
        echo "|  6. RSS 请求重试次数                                     |"
        echo "|  7. Telegram 请求重试次数                                |"
        echo "|  8. 日志级别                                             |"
        echo "|  0. 返回主菜单                                           |"
        echo "+----------------------------------------------------------+"
        echo

        read -r -p "请选择 [0-8]: " choice

        case "${choice:-}" in
            1)
                current="$(get_config request_timeout)"
                read -r -p "请求超时时间，单位秒 [${current}]: " value
                value="${value:-${current}}"
                set_config request_timeout "${value}" && restart_if_active
                pause_screen
                ;;
            2)
                current="$(get_config bootstrap_silent)"
                echo "此设置只影响状态文件不存在时的首次扫描。"
                read -r -p "是否首次静默初始化 [${current}] (true/false): " value
                value="${value:-${current}}"
                set_config bootstrap_silent "${value}" && restart_if_active
                pause_screen
                ;;
            3)
                current="$(get_config verify_tls)"
                read -r -p "是否验证 TLS 证书 [${current}] (true/false): " value
                value="${value:-${current}}"
                set_config verify_tls "${value}" && restart_if_active
                pause_screen
                ;;
            4)
                current="$(get_config telegram_preview)"
                read -r -p "是否显示 Telegram 链接预览 [${current}] (true/false): " value
                value="${value:-${current}}"
                set_config telegram_preview "${value}" && restart_if_active
                pause_screen
                ;;
            5)
                current="$(get_config max_seen)"
                read -r -p "最大历史记录数量 [${current}]: " value
                value="${value:-${current}}"
                set_config max_seen "${value}" && restart_if_active
                pause_screen
                ;;
            6)
                current="$(get_config fetch_retries)"
                read -r -p "RSS 请求重试次数 [${current}]: " value
                value="${value:-${current}}"
                set_config fetch_retries "${value}" && restart_if_active
                pause_screen
                ;;
            7)
                current="$(get_config telegram_retries)"
                read -r -p "Telegram 请求重试次数 [${current}]: " value
                value="${value:-${current}}"
                set_config telegram_retries "${value}" && restart_if_active
                pause_screen
                ;;
            8)
                current="$(get_config log_level)"
                echo "可选值：DEBUG、INFO、WARNING、ERROR、CRITICAL"
                read -r -p "日志级别 [${current}]: " value
                value="${value:-${current}}"
                set_config log_level "${value}" && restart_if_active
                pause_screen
                ;;
            0)
                return 0
                ;;
            *)
                warn "无效选项。"
                sleep 1
                ;;
        esac
    done
}

show_current_config() {
    require_installed || return 1

    echo
    run_python config-show

    echo
    echo "运行状态："
    run_python state-show || true
}

test_rss() {
    require_installed || return 1

    echo
    info "正在测试 RSS 地址、网络连接和 XML 解析……"

    if run_python test-rss; then
        success "RSS 测试通过。"
    else
        error "RSS 测试失败。"
        return 1
    fi
}

test_telegram() {
    require_installed || return 1

    echo
    info "正在验证 Telegram Bot 并发送测试消息……"

    if run_python test-telegram; then
        success "Telegram 测试通过。"
    else
        error "Telegram 测试失败。"
        return 1
    fi
}

manual_scan() {
    require_installed || return 1

    echo
    info "正在执行一次正式扫描……"
    echo "符合关键词的新帖子将发送 Telegram 通知。"
    echo

    if run_python scan-once; then
        success "手动扫描完成。"
    else
        error "扫描过程中出现错误，请检查上方输出。"
        return 1
    fi
}

dry_run_scan() {
    require_installed || return 1

    echo
    info "正在执行匹配测试……"
    echo "本操作不会发送 Telegram 消息，也不会将匹配帖子标记为已读。"
    echo

    run_python scan-dry-run
}

start_service() {
    require_installed || return 1

    if ! run_python validate-config; then
        error "配置验证失败，拒绝启动。"
        return 1
    fi

    systemctl start "${SERVICE_NAME}"
    sleep 1

    if service_active; then
        success "服务已启动。"
    else
        error "服务启动失败。"
        systemctl --no-pager --full status "${SERVICE_NAME}" || true
        return 1
    fi
}

stop_service() {
    require_installed || return 1

    systemctl stop "${SERVICE_NAME}"
    success "服务已停止。"
}

restart_service() {
    require_installed || return 1

    if ! run_python validate-config; then
        error "配置验证失败，拒绝重启。"
        return 1
    fi

    systemctl restart "${SERVICE_NAME}"
    sleep 1

    if service_active; then
        success "服务已重新启动。"
    else
        error "服务重启失败。"
        systemctl --no-pager --full status "${SERVICE_NAME}" || true
        return 1
    fi
}

show_service_status() {
    require_installed || return 1

    echo
    systemctl --no-pager --full status "${SERVICE_NAME}" || true

    echo
    echo "监控状态文件："
    run_python state-show || true
}

logs_menu() {
    require_installed || return 1

    local choice

    while true; do
        clear 2>/dev/null || true

        echo "+----------------------------------------------------------+"
        echo "|                    日志管理                              |"
        echo "+----------------------------------------------------------+"
        echo "|  1. 查看最近 50 行日志                                   |"
        echo "|  2. 查看最近 100 行日志                                  |"
        echo "|  3. 查看最近 500 行日志                                  |"
        echo "|  4. 查看今天的日志                                       |"
        echo "|  5. 实时查看日志                                         |"
        echo "|  0. 返回主菜单                                           |"
        echo "+----------------------------------------------------------+"
        echo

        read -r -p "请选择 [0-5]: " choice

        case "${choice:-}" in
            1)
                journalctl -u "${SERVICE_NAME}" -n 50 --no-pager
                pause_screen
                ;;
            2)
                journalctl -u "${SERVICE_NAME}" -n 100 --no-pager
                pause_screen
                ;;
            3)
                journalctl -u "${SERVICE_NAME}" -n 500 --no-pager
                pause_screen
                ;;
            4)
                journalctl -u "${SERVICE_NAME}" --since today --no-pager
                pause_screen
                ;;
            5)
                echo "按 Ctrl+C 退出实时日志并返回。"
                sleep 1
                journalctl -u "${SERVICE_NAME}" -f || true
                ;;
            0)
                return 0
                ;;
            *)
                warn "无效选项。"
                sleep 1
                ;;
        esac
    done
}

enable_autostart() {
    require_installed || return 1

    systemctl enable "${SERVICE_NAME}"
    success "开机自动启动已启用。"
}

disable_autostart() {
    require_installed || return 1

    systemctl disable "${SERVICE_NAME}"
    success "开机自动启动已禁用。"
}

clear_seen_state() {
    require_installed || return 1

    echo
    warn "清空历史记录后，所有帖子都会重新视为未处理。"

    if [[ "$(get_config bootstrap_silent)" == "true" ]]; then
        echo "当前首次静默初始化为 true。"
        echo "因此下一轮会记录现有帖子，但不会发送旧帖通知。"
    else
        warn "当前首次静默初始化为 false。"
        warn "清空后下一轮可能会发送 RSS 中现有的匹配帖子。"
    fi

    echo

    if ! confirm "确定清空历史记录吗？"; then
        info "操作已取消。"
        return 0
    fi

    local was_active="false"

    if service_active; then
        was_active="true"
        systemctl stop "${SERVICE_NAME}"
    fi

    run_python clear-state

    if [[ "${was_active}" == "true" ]]; then
        systemctl start "${SERVICE_NAME}"
    fi

    success "历史记录已清空。"
}

backup_data() {
    require_installed || return 1

    local timestamp backup_file
    timestamp="$(date '+%Y%m%d-%H%M%S')"
    backup_file="${BACKUP_DIR}/nsmonitor-backup-${timestamp}.tar.gz"

    mkdir -p "${BACKUP_DIR}"
    chmod 700 "${BACKUP_DIR}"

    local files=()
    files+=("config.json")
    files+=("version")

    if [[ -f "${STATE_FILE}" ]]; then
        files+=("state.json")
    fi

    tar -C "${APP_DIR}" -czf "${backup_file}" "${files[@]}"
    chmod 600 "${backup_file}"

    success "备份已创建："
    echo "${backup_file}"
}

restore_data() {
    require_installed || return 1

    local backup_file restore_dir was_active="false"

    echo
    echo "现有备份："

    if [[ -d "${BACKUP_DIR}" ]]; then
        find "${BACKUP_DIR}" \
            -maxdepth 1 \
            -type f \
            -name 'nsmonitor-backup-*.tar.gz' \
            -printf '  %p\n' \
            2>/dev/null | sort -r || true
    fi

    echo
    read -r -p "请输入要恢复的备份文件完整路径: " backup_file

    if [[ -z "${backup_file}" ]]; then
        info "未输入备份文件。"
        return 0
    fi

    if [[ ! -f "${backup_file}" ]]; then
        error "备份文件不存在：${backup_file}"
        return 1
    fi

    if ! tar -tzf "${backup_file}" >/dev/null 2>&1; then
        error "备份文件损坏或不是有效的 tar.gz 文件。"
        return 1
    fi

    if ! confirm "恢复操作将覆盖当前配置和状态，确定继续吗？"; then
        info "操作已取消。"
        return 0
    fi

    restore_dir="$(mktemp -d)"
    trap 'rm -rf "${restore_dir:-}"' RETURN

    tar -xzf "${backup_file}" -C "${restore_dir}"

    if [[ ! -f "${restore_dir}/config.json" ]]; then
        error "备份中没有 config.json。"
        return 1
    fi

    if service_active; then
        was_active="true"
        systemctl stop "${SERVICE_NAME}"
    fi

    install -m 600 "${restore_dir}/config.json" "${CONFIG_FILE}"

    if [[ -f "${restore_dir}/state.json" ]]; then
        install -m 600 "${restore_dir}/state.json" "${STATE_FILE}"
    else
        rm -f "${STATE_FILE}"
    fi

    if ! run_python validate-config; then
        error "恢复后的配置验证失败。"
        warn "服务不会自动启动，请修改配置后再启动。"
        return 1
    fi

    if [[ "${was_active}" == "true" ]]; then
        systemctl start "${SERVICE_NAME}"
    fi

    success "配置和状态恢复完成。"
}

uninstall_program() {
    local choice

    if ! is_installed && [[ ! -e "${COMMAND_LINK}" ]]; then
        warn "未检测到已安装的 nsmonitor。"
        return 0
    fi

    echo
    printf '%s卸载选项%s\n' "${C_BOLD}" "${C_RESET}"
    echo "--------------------------------------------"
    echo "1. 卸载程序和服务，保留配置及历史记录"
    echo "2. 完全卸载，删除程序、配置和历史记录"
    echo "0. 取消"
    echo

    read -r -p "请选择 [0-2]: " choice

    case "${choice:-}" in
        1)
            if ! confirm "确定卸载程序并保留数据吗？"; then
                return 0
            fi

            systemctl disable --now "${SERVICE_NAME}" 2>/dev/null || true
            rm -f "${SERVICE_FILE}"
            rm -f "${COMMAND_LINK}"
            rm -f "${PY_SCRIPT}"
            rm -f "${MANAGER_SCRIPT}"
            rm -rf "${VENV_DIR}"
            systemctl daemon-reload
            systemctl reset-failed 2>/dev/null || true

            success "程序和服务已卸载。"
            echo "保留的数据目录：${APP_DIR}"
            echo "重新运行当前安装脚本即可恢复程序。"
            ;;
        2)
            warn "完全卸载将删除 Telegram 配置和所有历史记录。"

            if ! confirm "确定要完全卸载吗？"; then
                return 0
            fi

            local verify_text
            read -r -p "请输入 DELETE 确认完全删除: " verify_text

            if [[ "${verify_text}" != "DELETE" ]]; then
                warn "确认文本不正确，已取消。"
                return 0
            fi

            systemctl disable --now "${SERVICE_NAME}" 2>/dev/null || true
            rm -f "${SERVICE_FILE}"
            rm -f "${COMMAND_LINK}"
            rm -rf "${APP_DIR}"
            systemctl daemon-reload
            systemctl reset-failed 2>/dev/null || true

            success "nsmonitor 已完全卸载。"
            ;;
        0)
            info "已取消卸载。"
            ;;
        *)
            error "无效选项。"
            ;;
    esac
}

show_help() {
    cat <<EOF
NodeSeek 关键词监控管理工具 v${SCRIPT_VERSION}

用法：
  nsmonitor                   进入交互式管理菜单
  nsmonitor menu              进入交互式管理菜单
  nsmonitor install           安装、更新或修复
  nsmonitor status            查看服务状态
  nsmonitor start             启动服务
  nsmonitor stop              停止服务
  nsmonitor restart           重启服务
  nsmonitor logs              查看实时日志
  nsmonitor config            查看当前配置
  nsmonitor test-rss          测试 RSS
  nsmonitor test-telegram     测试 Telegram
  nsmonitor scan              手动扫描一次
  nsmonitor enable            启用开机自动启动
  nsmonitor disable           禁用开机自动启动
  nsmonitor backup            备份配置及状态
  nsmonitor uninstall         卸载
  nsmonitor version           显示版本
  nsmonitor help              显示帮助
EOF
}

main_menu() {
    local choice

    while true; do
        show_header

        echo "+----------------------------------------------------------+"
        echo "|  0. 退出                                                 |"
        echo "+----------------------------------------------------------+"
        echo "|  1. 安装 / 更新 / 修复                                   |"
        echo "|  2. 修改监控关键词                                       |"
        echo "|  3. 修改排除关键词                                       |"
        echo "|  4. 修改 Telegram 配置                                   |"
        echo "|  5. 修改 RSS 地址                                        |"
        echo "|  6. 修改扫描间隔                                         |"
        echo "|  7. 高级配置                                             |"
        echo "|  8. 查看当前配置                                         |"
        echo "+----------------------------------------------------------+"
        echo "|  9. 测试 RSS                                             |"
        echo "| 10. 测试 Telegram                                        |"
        echo "| 11. 正式扫描一次                                         |"
        echo "| 12. 仅测试关键词匹配                                     |"
        echo "+----------------------------------------------------------+"
        echo "| 13. 启动服务                                             |"
        echo "| 14. 停止服务                                             |"
        echo "| 15. 重启服务                                             |"
        echo "| 16. 查看运行状态                                         |"
        echo "| 17. 日志管理                                             |"
        echo "+----------------------------------------------------------+"
        echo "| 18. 启用开机自动启动                                     |"
        echo "| 19. 禁用开机自动启动                                     |"
        echo "| 20. 清空已处理记录                                       |"
        echo "| 21. 备份配置和状态                                       |"
        echo "| 22. 恢复配置和状态                                       |"
        echo "| 23. 卸载                                                 |"
        echo "+----------------------------------------------------------+"
        echo

        read -r -p "请输入选项 [0-23]: " choice

        case "${choice:-}" in
            0)
                echo
                info "已退出 nsmonitor。"
                exit 0
                ;;
            1)
                install_or_update
                pause_screen
                ;;
            2)
                edit_keywords
                pause_screen
                ;;
            3)
                edit_exclude_keywords
                pause_screen
                ;;
            4)
                edit_telegram
                pause_screen
                ;;
            5)
                edit_rss
                pause_screen
                ;;
            6)
                edit_poll_seconds
                pause_screen
                ;;
            7)
                edit_advanced_config
                ;;
            8)
                show_current_config
                pause_screen
                ;;
            9)
                test_rss
                pause_screen
                ;;
            10)
                test_telegram
                pause_screen
                ;;
            11)
                manual_scan
                pause_screen
                ;;
            12)
                dry_run_scan
                pause_screen
                ;;
            13)
                start_service
                pause_screen
                ;;
            14)
                stop_service
                pause_screen
                ;;
            15)
                restart_service
                pause_screen
                ;;
            16)
                show_service_status
                pause_screen
                ;;
            17)
                logs_menu
                ;;
            18)
                enable_autostart
                pause_screen
                ;;
            19)
                disable_autostart
                pause_screen
                ;;
            20)
                clear_seen_state
                pause_screen
                ;;
            21)
                backup_data
                pause_screen
                ;;
            22)
                restore_data
                pause_screen
                ;;
            23)
                uninstall_program
                pause_screen
                ;;
            *)
                warn "无效选项，请输入 0 到 23。"
                sleep 1
                ;;
        esac
    done
}

command_main() {
    local command="${1:-menu}"

    case "${command}" in
        menu)
            main_menu
            ;;
        install|update|repair)
            install_or_update
            ;;
        status)
            show_service_status
            ;;
        start)
            start_service
            ;;
        stop)
            stop_service
            ;;
        restart)
            restart_service
            ;;
        logs)
            require_installed
            journalctl -u "${SERVICE_NAME}" -f
            ;;
        config)
            show_current_config
            ;;
        test-rss)
            test_rss
            ;;
        test-telegram)
            test_telegram
            ;;
        scan)
            manual_scan
            ;;
        enable)
            enable_autostart
            ;;
        disable)
            disable_autostart
            ;;
        backup)
            backup_data
            ;;
        uninstall)
            uninstall_program
            ;;
        version|-v|--version)
            echo "nsmonitor ${SCRIPT_VERSION}"
            ;;
        help|-h|--help)
            show_help
            ;;
        *)
            error "未知命令：${command}"
            echo
            show_help
            exit 1
            ;;
    esac
}

ensure_root "$@"
command_main "$@"


