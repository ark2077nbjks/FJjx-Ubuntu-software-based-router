"""grayrouter qqbot 公共工具：路径、JSON 信封、subprocess、错误。仅标准库。"""
import json
import os
import re
import subprocess
import sys
import time

SCHEMA_VERSION = 1
PROTOCOL = 1
OUTPUT_LIMIT = 60000
APP_ROOT = os.environ.get("GR_QQBOT_APP_ROOT", "/opt/grayrouter")
DATA_ROOT = os.environ.get("GR_QQBOT_DATA_ROOT", "/var/lib/grayrouter/qqbot")
ETC_ROOT = os.environ.get("GR_QQBOT_ETC_ROOT", "/etc/grayrouter/qqbot")
LOG_DIR = os.environ.get("GR_QQBOT_LOG_DIR", "/var/log/grayrouter")
MANIFEST_DIR = os.path.join(APP_ROOT, "lib", "qqbot", "manifests")
USER_MANIFEST_DIR = os.path.join(ETC_ROOT, "backends.d")

INSTANCE_RE = re.compile(r"^[a-z][a-z0-9-]{1,23}$")
BACKUP_RE = re.compile(r"^[a-z][a-z0-9-]{1,23}-[0-9]{8}-[0-9]{6}\.tar\.gz$")
ANSI_RE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)")


class QqError(Exception):
    def __init__(self, code, message, data=None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.data = data or {}


def emit(ok, code="", msg="", data=None, revision=0):
    payload = {
        "schemaVersion": SCHEMA_VERSION,
        "protocol": PROTOCOL,
        "ok": bool(ok),
        "code": code,
        "msg": msg,
        "revision": int(revision or 0),
        "data": data if data is not None else {},
    }
    text = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
    if len(text.encode("utf-8")) > OUTPUT_LIMIT:
        # 尽量裁剪日志类字符串，保留结构。
        d = payload["data"]
        if isinstance(d, dict):
            for k in ("logs", "diag", "detail"):
                if isinstance(d.get(k), str) and len(d[k]) > 8000:
                    d[k] = d[k][-8000:]
            text = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
        if len(text.encode("utf-8")) > OUTPUT_LIMIT:
            text = json.dumps(
                {k: v for k, v in payload.items() if k != "data"} | {"data": {"truncated": True}},
                ensure_ascii=False,
                separators=(",", ":"),
            )
    sys.stdout.write(text + "\n")
    sys.stdout.flush()


def run(args, timeout=20, input_text=None, env=None):
    """执行命令，返回 (rc, stdout, stderr)。超时抛 QqError(E_TIMEOUT)。"""
    try:
        p = subprocess.run(
            args,
            input=input_text,
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
        )
        return p.returncode, p.stdout or "", p.stderr or ""
    except FileNotFoundError:
        raise QqError("E_DOCKER", f"找不到命令：{args[0]}")
    except subprocess.TimeoutExpired:
        raise QqError("E_TIMEOUT", f"命令超时（{timeout}s）：{' '.join(args[:3])}")


def clean_text(text, limit=32000):
    text = ANSI_RE.sub("", text or "")
    text = text.replace("\x00", "").replace("\r\n", "\n").replace("\r", "\n")
    return text[-limit:]


def mask(value):
    if not value:
        return ""
    s = str(value)
    if len(s) <= 8:
        return "***"
    return s[:3] + "***" + s[-3:]


def now_iso():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def now_stamp():
    return time.strftime("%Y%m%d-%H%M%S")
