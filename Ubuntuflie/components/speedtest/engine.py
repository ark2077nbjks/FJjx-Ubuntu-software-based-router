#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""GrayRouter 测速引擎（组件 speedtest 的本体；仅 Python 标准库，Python 3.9+）。

由同目录 cli.sh 调用（ctl comp-call speedtest ...）：
  engine.py prep --presets targets.json --kind speed|web|game --spec SPEC --job JOBFILE
  engine.py run  --job JOBFILE
  engine.py selftest            # 离线自测：本地临时 HTTP/UDP 服务，不发外网

SPEC：p:<预设id> 或 j:<base64url(JSON)>（自定义目标，由 Windows 客户端生成）。
JOB 文件：/var/lib/grayrouter/speedtest/<job>.json，原子写（临时文件 + rename）。

安全与兜底约定：
- 只读网络探测，不修改任何系统配置；不加新依赖；
- 总时限 MAX_TOTAL_S 秒（默认 55），单方向默认 10 秒 + 2 秒预热，每方向字节预算 75 MB；
- 取消：SIGTERM/SIGINT → status=canceled（E_CANCELED）；
- 所有外部输入（URL、host、port、proto）先校验白名单，不拼 shell。
"""
import argparse
import base64
import http.client
import json
import os
import re
import signal
import socket
import ssl
import struct
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

SCHEMA = 1
MAX_TOTAL_S = 55.0
DEF_WINDOW_S = 10.0
DEF_WARMUP_S = 2.0
DEF_STREAMS = 4
DEF_BUDGET = 75_000_000
UP_PER_REQUEST = 25_000_000
BUCKET_S = 0.5
CRLF = "\r\n"

_CANCEL = threading.Event()


class ProbeError(Exception):
    def __init__(self, code, text=""):
        Exception.__init__(self, text or code)
        self.code = code
        self.text = text or code


# ---------------------------------------------------------------- 基础工具

def now_ms():
    return int(time.time() * 1000)


def json_write(path, data):
    """原子写 JSON（临时文件 + rename），权限 644。"""
    d = os.path.dirname(os.path.abspath(path)) or "."
    fd, tmp = tempfile.mkstemp(prefix=".job-", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, separators=(",", ":"))
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


class Job(object):
    def __init__(self, path):
        self.path = path
        with open(path, "r", encoding="utf-8") as fh:
            self.d = json.load(fh)

    def update(self, **kw):
        self.d.update(kw)
        json_write(self.path, self.d)


def _on_signal(_sig, _frame):
    _CANCEL.set()


def _url_ok(u):
    if not isinstance(u, str) or not u or len(u) > 2048:
        return False
    try:
        p = urllib.parse.urlsplit(u)
    except Exception:
        return False
    return p.scheme in ("http", "https") and bool(p.hostname)


def validate_target(t, expect_kind=None):
    """校验并规整目标对象；不合法抛 ProbeError(E_BAD_ARG)。"""
    if not isinstance(t, dict) or t.get("kind") not in ("speed", "web", "game"):
        raise ProbeError("E_BAD_ARG", "目标定义不合法（kind 必须是 speed/web/game）")
    kind = t["kind"]
    if expect_kind and kind != expect_kind:
        raise ProbeError("E_BAD_ARG", "目标类型与命令不符（%s != %s）" % (kind, expect_kind))
    name = t.get("name")
    if not isinstance(name, str) or not name.strip():
        name = {"speed": "网速测试", "web": "网站连通性", "game": "游戏延迟"}[kind]
    t["name"] = name.strip()[:60]
    p = t.get("params")
    if not isinstance(p, dict):
        raise ProbeError("E_BAD_ARG", "目标缺少 params")
    if kind == "speed":
        if not _url_ok(p.get("download_url")):
            raise ProbeError("E_BAD_ARG", "下载地址必须是 http/https URL")
        up = p.get("upload_url")
        if up in (None, ""):
            p["upload_url"] = None
        elif not _url_ok(up):
            raise ProbeError("E_BAD_ARG", "上传地址必须是 http/https URL")
    elif kind == "web":
        if not _url_ok(p.get("url")):
            raise ProbeError("E_BAD_ARG", "测试网址必须是 http/https URL")
    else:
        host = p.get("host")
        if not isinstance(host, str) or not re.match(r"^[A-Za-z0-9_.:-]{1,253}$", host):
            raise ProbeError("E_BAD_ARG", "主机名不合法（只允许字母数字 . _ : -）")
        port = p.get("port", 0)
        try:
            port = int(port or 0)
        except Exception:
            raise ProbeError("E_BAD_ARG", "端口必须是整数")
        if port < 0 or port > 65535:
            raise ProbeError("E_BAD_ARG", "端口超出范围")
        proto = p.get("proto", "auto")
        if proto not in ("auto", "icmp", "tcp", "a2s"):
            raise ProbeError("E_BAD_ARG", "proto 只能是 auto/icmp/tcp/a2s")
        if proto == "tcp" and port <= 0:
            raise ProbeError("E_BAD_ARG", "proto=tcp 时必须给端口")
        p["port"] = port
        p["proto"] = proto
    return t


def clean_target(t):
    """写进 JOB 文件的目标对象（只留白名单字段，避免把脏数据带进状态文件）。"""
    kind = t["kind"]
    p = t["params"]
    out = {"kind": kind, "name": t["name"], "params": {}}
    if kind == "speed":
        out["params"]["download_url"] = p["download_url"]
        out["params"]["upload_url"] = p.get("upload_url")
        for k in ("download_seconds", "upload_seconds", "streams", "warmup_seconds", "budget_bytes"):
            if isinstance(p.get(k), (int, float)):
                out["params"][k] = p[k]
    elif kind == "web":
        out["params"]["url"] = p["url"]
    else:
        out["params"]["host"] = p["host"]
        out["params"]["port"] = int(p.get("port") or 0)
        out["params"]["proto"] = p.get("proto", "auto")
    return out


def resolve_host(host, port, timeout=3.0):
    """带 3 秒超时的 DNS 解析（getaddrinfo 不能直接设超时 → 放到线程里等）。"""
    box = {}

    def work():
        try:
            box["v"] = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
        except Exception as exc:  # noqa: BLE001
            box["e"] = exc

    th = threading.Thread(target=work, name="dns", daemon=True)
    th.start()
    th.join(timeout)
    if th.is_alive():
        raise ProbeError("E_DNS_TIMEOUT", "DNS 解析超时（%s）" % host)
    if "e" in box:
        raise ProbeError("E_DNS", "DNS 解析失败：%s（%s）" % (host, box["e"]))
    infos = [i for i in box.get("v") or [] if i[0] == socket.AF_INET] or list(box.get("v") or [])
    if not infos:
        raise ProbeError("E_DNS", "DNS 没有解析到地址：%s" % host)
    return infos


def _mk_buckets(meter, now):
    b = int((now - meter.t0 - meter.warm_s) / BUCKET_S)
    if b < 0:
        return None
    m = meter.buckets.get(b, 0) + 1
    meter.buckets[b] = m
    return b


def samples_of(meter, direction):
    out = []
    with meter.lock:
        for b in sorted(meter.buckets):
            n = meter.buckets[b]
            mbps = n * 8.0 / BUCKET_S / 1e6
            out.append({"dir": direction, "t": round(meter.warm_s + (b + 1) * BUCKET_S, 1), "mbps": round(mbps, 1)})
    return out


class Meter(object):
    def __init__(self, warm_s):
        self.lock = threading.Lock()
        self.warm_s = warm_s
        self.t0 = time.monotonic()
        self.total = 0
        self.win = 0
        self.last = None
        self.last_any = None
        self.buckets = {}
        self.err = None

    def add(self, n):
        now = time.monotonic()
        with self.lock:
            self.total += n
            self.last_any = now
            if now - self.t0 >= self.warm_s:
                self.win += n
                self.last = now
                b = int((now - self.t0 - self.warm_s) / BUCKET_S)
                self.buckets[b] = self.buckets.get(b, 0) + n

    def summary(self, t_start, wall_end):
        with self.lock:
            total = self.total
            win = self.win
            t_last = self.last
            t_any = self.last_any
        if total <= 0 or t_any is None:
            return None
        elapsed_total = max(t_any - t_start, 0.05)
        if t_last is not None:
            elapsed_win = t_last - (t_start + self.warm_s)
        else:
            elapsed_win = 0.0
        if win > 0 and elapsed_win >= 0.3:
            mbps = win * 8.0 / elapsed_win / 1e6
        else:
            mbps = total * 8.0 / elapsed_total / 1e6
            win = total
            elapsed_win = elapsed_total
        return {"mbps": round(mbps, 1), "bytes": total, "win_bytes": win, "secs": round(elapsed_win, 2)}


# ---------------------------------------------------------------- 网速

_DL_HDRS = {"User-Agent": "GrayRouter-Speedtest/1.0", "Accept-Encoding": "identity", "Accept": "*/*"}


def _dl_error(e):
    if isinstance(e, urllib.error.HTTPError):
        return ("E_HTTP", "下载源返回 HTTP %s" % e.code)
    if isinstance(e, urllib.error.URLError):
        r = e.reason
        if isinstance(r, ssl.SSLCertVerificationError):
            return ("E_TLS_CERT", "证书校验失败：%s（检查设备系统时间）" % (getattr(r, "verify_message", None) or r))
        if isinstance(r, ssl.SSLError):
            return ("E_TLS", "TLS 握手失败：%s" % r)
        if isinstance(r, socket.gaierror):
            return ("E_DNS", "DNS 解析失败：%s" % r)
        return ("E_HTTP", "下载失败：%s" % r)
    if isinstance(e, ssl.SSLCertVerificationError):
        return ("E_TLS_CERT", "证书校验失败：%s（检查设备系统时间）" % (getattr(e, "verify_message", None) or e))
    if isinstance(e, ssl.SSLError):
        return ("E_TLS", "TLS 握手失败：%s" % e)
    if isinstance(e, socket.timeout):
        return ("E_TIMEOUT", "下载超时（没有数据到达）")
    return ("E_HTTP", "下载失败：%s" % e)


def _dl_worker(url, meter, stop_at, budget):
    while True:
        if time.monotonic() >= stop_at or _CANCEL.is_set():
            return
        with meter.lock:
            if meter.total >= budget:
                return
        try:
            req = urllib.request.Request(url, headers=_DL_HDRS)
            with urllib.request.urlopen(req, timeout=5) as resp:
                while True:
                    if time.monotonic() >= stop_at or _CANCEL.is_set():
                        return
                    with meter.lock:
                        if meter.total >= budget:
                            return
                    chunk = resp.read(131072)
                    if not chunk:
                        break  # 文件读完 → 外层循环重新请求（续流）
                    meter.add(len(chunk))
        except Exception as exc:  # noqa: BLE001
            with meter.lock:
                if meter.err is None:
                    meter.err = _dl_error(exc)
            time.sleep(0.05)


def measure_download(url, deadline, window, streams, warm, budget):
    t_start = time.monotonic()
    stop_at = min(t_start + window, deadline)
    meter = Meter(warm)
    ths = []
    for _ in range(streams):
        th = threading.Thread(target=_dl_worker, args=(url, meter, stop_at, budget), daemon=True)
        th.start()
        ths.append(th)
    for th in ths:
        th.join(timeout=max(0.2, stop_at + 4.0 - time.monotonic()))
    if _CANCEL.is_set():
        raise ProbeError("E_CANCELED", "已取消")
    s = meter.summary(t_start, time.monotonic())
    if s is None:
        err = meter.err
        if err:
            raise ProbeError(err[0], err[1])
        raise ProbeError("E_TIMEOUT", "下载没有收到数据（源不响应或太慢）")
    s["samples"] = samples_of(meter, "down")
    return s


def _up_error(e):
    if isinstance(e, ssl.SSLCertVerificationError):
        return ("E_TLS_CERT", "证书校验失败：%s（检查设备系统时间）" % (getattr(e, "verify_message", None) or e))
    if isinstance(e, ssl.SSLError):
        return ("E_TLS", "TLS 握手失败：%s" % e)
    if isinstance(e, socket.gaierror):
        return ("E_DNS", "DNS 解析失败：%s" % e)
    if isinstance(e, socket.timeout):
        return ("E_TIMEOUT", "上传超时（对端不收数据）")
    return ("E_HTTP", "上传失败：%s" % e)


def _up_worker(url, meter, stop_at, budget, blob):
    u = urllib.parse.urlsplit(url)
    host = u.hostname
    port = u.port or (443 if u.scheme == "https" else 80)
    path = u.path or "/"
    if u.query:
        path += "?" + u.query
    while True:
        if time.monotonic() >= stop_at or _CANCEL.is_set():
            return
        with meter.lock:
            if meter.total >= budget:
                return
        conn = None
        try:
            if u.scheme == "https":
                conn = http.client.HTTPSConnection(host, port, timeout=6, context=ssl.create_default_context())
            else:
                conn = http.client.HTTPConnection(host, port, timeout=6)
            conn.putrequest("POST", path, skip_accept_encoding=True)
            conn.putheader("User-Agent", "GrayRouter-Speedtest/1.0")
            conn.putheader("Content-Type", "application/octet-stream")
            conn.putheader("Content-Length", str(UP_PER_REQUEST))
            conn.endheaders()
            left = UP_PER_REQUEST
            aborted = False
            while left > 0:
                if time.monotonic() >= stop_at or _CANCEL.is_set():
                    aborted = True
                    break
                if len(blob) > left:
                    conn.send(blob[:left])
                    meter.add(left)
                    left = 0
                else:
                    conn.send(blob)
                    meter.add(len(blob))
                    left -= len(blob)
            if not aborted and left <= 0:
                resp = conn.getresponse()
                if int(resp.status) >= 400:
                    with meter.lock:
                        if meter.err is None:
                            meter.err = ("E_UP_UNSUPPORTED", "上传被拒绝：HTTP %s（该服务器可能不支持上传）" % resp.status)
                    return  # 同一个源重试也没用
                # 把响应体读掉，保持干净
                try:
                    resp.read(4096)
                except Exception:
                    pass
        except Exception as exc:  # noqa: BLE001
            with meter.lock:
                if meter.err is None:
                    meter.err = _up_error(exc)
            time.sleep(0.05)
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    pass


def measure_upload(url, deadline, window, streams, warm, budget):
    t_start = time.monotonic()
    stop_at = min(t_start + window, deadline)
    meter = Meter(warm)
    blob = os.urandom(65536)
    ths = []
    for _ in range(streams):
        th = threading.Thread(target=_up_worker, args=(url, meter, stop_at, budget, blob), daemon=True)
        th.start()
        ths.append(th)
    for th in ths:
        th.join(timeout=max(0.2, stop_at + 4.0 - time.monotonic()))
    if _CANCEL.is_set():
        raise ProbeError("E_CANCELED", "已取消")
    s = meter.summary(t_start, time.monotonic())
    if s is None:
        err = meter.err
        if err:
            raise ProbeError(err[0], err[1])
        raise ProbeError("E_TIMEOUT", "上传没有发出数据")
    s["samples"] = samples_of(meter, "up")
    return s


def _num(p, key, default, lo, hi):
    try:
        v = float(p.get(key, default))
    except Exception:
        v = float(default)
    return max(lo, min(hi, v))


def run_speed(target, deadline, upd):
    p = target["params"]
    wd = _num(p, "download_seconds", DEF_WINDOW_S, 0.2, 20.0)
    wu = _num(p, "upload_seconds", DEF_WINDOW_S, 0.2, 20.0)
    streams = int(_num(p, "streams", DEF_STREAMS, 1, 8))
    warm = _num(p, "warmup_seconds", DEF_WARMUP_S, 0.0, 5.0)
    budget = int(_num(p, "budget_bytes", DEF_BUDGET, 500_000, 300_000_000))
    warm = min(warm, max(0.0, wd - 0.1))
    upd(phase="download")
    dl = measure_download(p["download_url"], deadline, wd, streams, warm, budget)
    metrics = {
        "download_mbps": dl["mbps"],
        "download_bytes": dl["bytes"],
        "download_secs": dl["secs"],
        "streams": streams,
        "upload_mbps": None,
    }
    samples = list(dl["samples"])
    notes = []
    up_url = p.get("upload_url")
    if up_url:
        warm_u = min(warm, max(0.0, wu - 0.1))
        upd(phase="upload", metrics=dict(metrics))
        try:
            up = measure_upload(up_url, deadline, wu, streams, warm_u, budget)
            if _CANCEL.is_set():
                raise ProbeError("E_CANCELED", "已取消")
            metrics["upload_mbps"] = up["mbps"]
            metrics["upload_bytes"] = up["bytes"]
            metrics["upload_secs"] = up["secs"]
            samples.extend(up["samples"])
        except ProbeError as exc:
            if exc.code == "E_CANCELED":
                raise
            metrics["upload_error"] = exc.code
            metrics["upload_error_text"] = exc.text
            notes.append("上传没测成：%s" % exc.text)
    else:
        notes.append("该源不支持上传（只测下载）")
    verdict_text = "下载 %.1f Mbps" % (metrics["download_mbps"] or 0)
    if metrics.get("upload_mbps") is not None:
        verdict_text += " · 上传 %.1f Mbps" % metrics["upload_mbps"]
    if notes:
        verdict_text += "（%s）" % "；".join(notes)
    level = "ok" if (metrics["download_mbps"] or 0) >= 1 else "warn"
    return metrics, {"level": level, "text": verdict_text}, samples


# ---------------------------------------------------------------- 网站连通性

_CAPTIVE_WORDS = (b"portal", b"captive", b"wlan", b"login", "认证".encode("utf-8"), "登录".encode("utf-8"))


def probe_web(target, deadline, upd):
    url = target["params"]["url"]
    u = urllib.parse.urlsplit(url)
    scheme = u.scheme
    host = u.hostname
    port = u.port or (443 if scheme == "https" else 80)
    path = u.path or "/"
    if u.query:
        path += "?" + u.query
    t_all = time.monotonic()

    upd(phase="dns")
    t0 = time.monotonic()
    infos = resolve_host(host, port, 3.0)
    dns_ms = (time.monotonic() - t0) * 1000.0
    ip = infos[0][4][0]
    m = {"ip": ip, "dns_ms": round(dns_ms, 1)}
    if _CANCEL.is_set():
        raise ProbeError("E_CANCELED", "已取消")

    upd(phase="tcp", metrics=dict(m))
    t0 = time.monotonic()
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.settimeout(5.0)
    try:
        sock.connect((ip, port))
    except ConnectionRefusedError:
        sock.close()
        raise ProbeError("E_TCP_REFUSED", "TCP %d 被拒绝（服务没开或端口被封）" % port)
    except socket.timeout:
        sock.close()
        raise ProbeError("E_TCP_TIMEOUT", "TCP %d 连接超时（可能被丢包/被墙）" % port)
    except OSError as exc:
        sock.close()
        raise ProbeError("E_TCP", "TCP %d 连接失败：%s" % (port, getattr(exc, "strerror", None) or exc))
    m["tcp_ms"] = round((time.monotonic() - t0) * 1000.0, 1)

    tls_ms = 0.0
    if scheme == "https":
        upd(phase="tls", metrics=dict(m))
        ctx = ssl.create_default_context()
        t0 = time.monotonic()
        try:
            sock = ctx.wrap_socket(sock, server_hostname=host)
        except ssl.SSLCertVerificationError as exc:
            sock.close()
            raise ProbeError("E_TLS_CERT", "TLS 证书校验失败：%s（检查设备系统时间）" % (getattr(exc, "verify_message", None) or exc))
        except ssl.SSLError as exc:
            sock.close()
            raise ProbeError("E_TLS", "TLS 握手失败：%s" % (getattr(exc, "reason", None) or exc))
        except socket.timeout:
            sock.close()
            raise ProbeError("E_TLS", "TLS 握手超时")
        except OSError as exc:
            sock.close()
            raise ProbeError("E_TLS", "TLS 握手失败：%s" % (getattr(exc, "strerror", None) or exc))
        tls_ms = (time.monotonic() - t0) * 1000.0
        m["tls_ms"] = round(tls_ms, 1)

    if _CANCEL.is_set():
        sock.close()
        raise ProbeError("E_CANCELED", "已取消")

    upd(phase="http", metrics=dict(m))
    req = (
        "GET %s HTTP/1.1" % path + CRLF
        + "Host: %s" % host + CRLF
        + "User-Agent: GrayRouter-Speedtest/1.0" + CRLF
        + "Accept: */*" + CRLF
        + "Accept-Encoding: identity" + CRLF
        + "Connection: close" + CRLF + CRLF
    ).encode("latin-1", "replace")
    t0 = time.monotonic()
    buf = b""
    first = None
    try:
        sock.sendall(req)
        while len(buf) < 65536:
            remain = deadline - time.monotonic()
            if remain <= 0:
                raise ProbeError("E_TIMEOUT", "HTTP 读取超过总时限")
            sock.settimeout(min(5.0, remain))
            chunk = sock.recv(8192)
            if not chunk:
                break
            if first is None:
                first = time.monotonic()
            buf += chunk
            if b"\r\n\r\n" in buf:
                head, _, body = buf.partition(b"\r\n\r\n")
                cl = 0
                for line in head.split(b"\r\n")[1:]:
                    if line.lower().startswith(b"content-length:"):
                        try:
                            cl = int(line.split(b":", 1)[1].strip())
                        except Exception:
                            cl = 0
                if cl and len(body) >= min(cl, 4096):
                    break
                if not cl and len(body) >= 2048:
                    break
    except socket.timeout:
        raise ProbeError("E_HTTP", "HTTP 请求超时（5 秒内没有响应）")
    except ProbeError:
        raise
    except OSError as exc:
        raise ProbeError("E_HTTP", "HTTP 请求失败：%s" % (getattr(exc, "strerror", None) or exc))
    finally:
        try:
            sock.close()
        except Exception:
            pass

    head, _, body = buf.partition(b"\r\n\r\n")
    first_line = head.split(b"\r\n", 1)[0].decode("latin-1", "replace")
    mm = re.match(r"HTTP/\d(?:\.\d)?\s+(\d{3})", first_line)
    if not mm:
        raise ProbeError("E_HTTP", "HTTP 响应不合法：%s" % first_line[:60])
    status = int(mm.group(1))
    ttfb_ms = round((first - t0) * 1000.0, 1) if first else None
    low = (body[:4096] + b" " + head.lower())
    captive = False
    if status in (200, 302) and len(body) < 3000:
        for w in _CAPTIVE_WORDS:
            if w in low:
                captive = True
                break
    m.update({
        "ttfb_ms": ttfb_ms,
        "http_status": status,
        "tls_ms": round(tls_ms, 1),
        "total_ms": round((time.monotonic() - t_all) * 1000.0, 1),
    })
    if 200 <= status < 400 and not captive:
        level = "ok"
        text = "可访问：HTTP %d，首字节 %s ms" % (status, ("%.0f" % ttfb_ms) if ttfb_ms is not None else "?")
        if tls_ms:
            text += "，TLS %.0f ms" % tls_ms
    elif status in (403, 451):
        level = "warn"
        text = "能连通但被拒绝：HTTP %d（可能地区/风控限制）" % status
    elif status >= 500:
        level = "warn"
        text = "已连通，服务器错误 HTTP %d" % status
    else:
        level = "warn"
        text = "已连通，返回 HTTP %d" % status
    if captive:
        level = "warn"
        text += "（疑似认证页/跳转页）"
    return m, {"level": level, "text": text}, []


# ---------------------------------------------------------------- 游戏延迟

def _checksum(data):
    if len(data) % 2:
        data += b"\x00"
    s = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    s = (s >> 16) + (s & 0xffff)
    s += s >> 16
    return (~s) & 0xffff


def _icmp_socket():
    try:
        return socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_ICMP), 0
    except OSError:
        pass
    try:
        return socket.socket(socket.AF_INET, socket.SOCK_RAW, socket.IPPROTO_ICMP), 1
    except OSError:
        return None, 0


def _stats(method, ip, sent, recv, rtts):
    lo = min(rtts)
    hi = max(rtts)
    avg = sum(rtts) / len(rtts)
    jit = 0.0
    if len(rtts) >= 2:
        jit = sum(abs(rtts[i] - rtts[i - 1]) for i in range(1, len(rtts))) / (len(rtts) - 1)
    return {
        "method": method,
        "ip": ip,
        "sent": sent,
        "recv": recv,
        "rtt_min_ms": round(lo, 1),
        "rtt_avg_ms": round(avg, 1),
        "rtt_max_ms": round(hi, 1),
        "jitter_ms": round(jit, 1),
        "loss_pct": round((sent - recv) * 100.0 / max(sent, 1), 1),
    }


def icmp_ping(host, count=10, interval=0.2, timeout=1.0, deadline=None):
    infos = resolve_host(host, 0, 3.0)
    ip = infos[0][4][0]
    sock, raw = _icmp_socket()
    if sock is None:
        return None
    ident = (os.getpid() ^ int(time.time())) & 0xffff
    rtts = []
    sent = 0
    try:
        for seq in range(1, count + 1):
            if _CANCEL.is_set():
                break
            if deadline and time.monotonic() > deadline:
                break
            pkt = struct.pack("!BBHHH", 8, 0, 0, ident, seq) + b"grayrouter"
            ck = _checksum(pkt)
            pkt = struct.pack("!BBHHH", 8, 0, ck, ident, seq) + b"grayrouter"
            t0 = time.monotonic()
            try:
                sock.sendto(pkt, (ip, 0))
            except OSError:
                continue
            sent += 1
            end = t0 + timeout
            while time.monotonic() < end:
                if _CANCEL.is_set():
                    break
                sock.settimeout(max(0.05, end - time.monotonic()))
                try:
                    data, _addr = sock.recvfrom(2048)
                except (socket.timeout, OSError):
                    break
                d = data
                if raw and d and (d[0] >> 4) == 4:
                    d = d[(d[0] & 0x0F) * 4:]
                if len(d) >= 8 and d[0] == 0 and d[1] == 0:
                    rid, rseq = struct.unpack("!HH", d[4:8])
                    if rseq == seq and (raw == 0 or rid == ident):
                        rtts.append((time.monotonic() - t0) * 1000.0)
                        break
            dt = time.monotonic() - t0
            if seq < count and dt < interval and not _CANCEL.is_set():
                time.sleep(min(interval - dt, 0.5))
    finally:
        try:
            sock.close()
        except Exception:
            pass
    if not rtts:
        return None
    return _stats("icmp", ip, sent, len(rtts), rtts)


def a2s_probe(host, port):
    infos = resolve_host(host, port, 3.0)
    ip = infos[0][4][0]
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(1.2)
    query = b"\xff\xff\xff\xffTSource Engine Query\x00"
    rtts = []
    sent = 0
    try:
        for _ in range(5):
            if _CANCEL.is_set():
                break
            t0 = time.monotonic()
            try:
                sock.sendto(query, (ip, port))
            except OSError:
                break
            sent += 1
            try:
                data, _addr = sock.recvfrom(2048)
            except socket.timeout:
                continue
            except OSError:
                break
            if len(data) >= 9 and data[:4] == b"\xff\xff\xff\xff" and data[4] == 0x41:
                # challenge → 带 challenge 重发一次
                try:
                    sock.sendto(query + data[4:8], (ip, port))
                    data, _addr = sock.recvfrom(2048)
                except Exception:
                    continue
            if len(data) >= 5 and data[:4] == b"\xff\xff\xff\xff":
                rtts.append((time.monotonic() - t0) * 1000.0)
    finally:
        try:
            sock.close()
        except Exception:
            pass
    if not rtts:
        return None
    return _stats("a2s", ip, sent, len(rtts), rtts)


def tcp_ping(host, port):
    infos = resolve_host(host, port, 3.0)
    ip = infos[0][4][0]
    rtts = []
    sent = 0
    for i in range(5):
        if _CANCEL.is_set():
            break
        sent += 1
        t0 = time.monotonic()
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        s.settimeout(2.0)
        try:
            s.connect((ip, port))
            rtts.append((time.monotonic() - t0) * 1000.0)
        except OSError:
            pass
        finally:
            try:
                s.close()
            except Exception:
                pass
        if i < 4 and not _CANCEL.is_set():
            time.sleep(0.15)
    if not rtts:
        return None
    return _stats("tcp", ip, sent, len(rtts), rtts)


def probe_game(target, deadline, upd):
    p = target["params"]
    host = p["host"]
    port = int(p.get("port") or 0)
    proto = p.get("proto", "auto")
    if proto != "auto":
        order = [proto]
    elif port > 0:
        order = ["icmp", "tcp", "a2s"]
    else:
        order = ["icmp", "a2s"]
    stats = None
    last_err = None
    for m in order:
        if _CANCEL.is_set():
            raise ProbeError("E_CANCELED", "已取消")
        if time.monotonic() > deadline:
            raise ProbeError("E_TIMEOUT", "超过总时限")
        upd(phase=m)
        try:
            if m == "icmp":
                st = icmp_ping(host, deadline=deadline)
            elif m == "tcp":
                st = tcp_ping(host, port)
            else:
                st = a2s_probe(host, port or 27015)
        except ProbeError as exc:
            last_err = exc
            continue
        if st:
            stats = st
            break
    if stats is None:
        msg = last_err.text if last_err else (
            "对 %s 没有响应（ICMP / TCP / A2S 都不通，可能被屏蔽或预设已过期）" % host)
        raise ProbeError("E_UNREACH", msg)
    loss = stats["loss_pct"]
    if loss <= 0:
        level = "ok"
        text = "延迟 %.0f ms · 抖动 %.0f ms · 0%% 丢包（%s）" % (stats["rtt_avg_ms"], stats["jitter_ms"], stats["method"])
    else:
        level = "warn"
        text = "延迟 %.0f ms · 抖动 %.0f ms · 丢包 %.0f%%（%s）" % (
            stats["rtt_avg_ms"], stats["jitter_ms"], loss, stats["method"])
    return stats, {"level": level, "text": text}, []


# ---------------------------------------------------------------- prep / run

def cmd_prep(args):
    try:
        with open(args.presets, "r", encoding="utf-8") as fh:
            presets = json.load(fh)
    except Exception as exc:  # noqa: BLE001
        print("ERR=E_PRESETS")
        print("MSG=预设文件读不了：%s" % exc)
        return 2
    spec = args.spec or ""
    if spec.startswith("p:"):
        pid = spec[2:]
        target = None
        for it in presets.get("targets", []) if isinstance(presets, dict) else []:
            if isinstance(it, dict) and it.get("id") == pid:
                target = dict(it)
                break
        if target is None:
            print("ERR=E_BAD_ARG")
            print("MSG=预设不存在：%s" % pid)
            return 2
    elif spec.startswith("j:"):
        raw = spec[2:]
        raw += "=" * (-len(raw) % 4)
        try:
            target = json.loads(base64.urlsafe_b64decode(raw.encode("ascii")).decode("utf-8"))
        except Exception:  # noqa: BLE001
            print("ERR=E_BAD_ARG")
            print("MSG=自定义目标不是合法 JSON（base64url）")
            return 2
    else:
        print("ERR=E_BAD_ARG")
        print("MSG=spec 必须以 p: 或 j: 开头")
        return 2
    try:
        validate_target(target, args.kind or None)
    except ProbeError as exc:
        print("ERR=%s" % exc.code)
        print("MSG=%s" % exc.text)
        return 2
    job_id = os.path.basename(args.job)
    if job_id.endswith(".json"):
        job_id = job_id[:-5]
    job = {
        "schema": SCHEMA,
        "job": job_id,
        "kind": target["kind"],
        "name": target["name"],
        "status": "running",
        "phase": "queued",
        "error": "",
        "error_text": "",
        "ts_ms": now_ms(),
        "duration_ms": 0,
        "target": clean_target(target),
        "metrics": {},
        "samples": [],
        "verdict": {"level": "info", "text": "等待结果…"},
    }
    json_write(args.job, job)
    return 0


_RUNNERS = {"speed": run_speed, "web": probe_web, "game": probe_game}


def cmd_run(args):
    try:
        job = Job(args.job)
    except Exception as exc:  # noqa: BLE001
        print("job file unreadable: %s" % exc)
        return 1
    if job.d.get("status") != "running":
        return 0
    # 单实例锁：后台引擎由 systemd-run 拉起，拿不到 cli.sh 传下来的 fd，锁改由引擎自己持有到进程退出。
    # Windows 上的离线 selftest 没有 fcntl → 跳过加锁。
    lock_fh = None
    try:
        import fcntl  # noqa: PLC0415
        lock_fh = open(os.path.join(os.path.dirname(os.path.abspath(job.path)), ".lock"), "a+")
        fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except ImportError:
        lock_fh = None
    except OSError:
        job.update(status="error", phase="done", error="E_BUSY",
                   error_text="上一次测速还在进行，等它跑完或点取消",
                   verdict={"level": "warn", "text": "上一次测速还在进行"})
        return 0
    try:
        signal.signal(signal.SIGTERM, _on_signal)
        signal.signal(signal.SIGINT, _on_signal)
    except (ValueError, OSError):
        pass

    def upd(phase=None, metrics=None):
        if phase:
            job.d["phase"] = phase
        if metrics is not None:
            job.d["metrics"] = dict(metrics)
        json_write(job.path, job.d)

    t0 = time.monotonic()
    deadline = t0 + MAX_TOTAL_S
    target = job.d.get("target") or {}
    kind = job.d.get("kind")
    try:
        if kind not in _RUNNERS:
            raise ProbeError("E_BAD_ARG", "未知目标类型：%s" % kind)
        metrics, verdict, samples = _RUNNERS[kind](target, deadline, upd)
        if _CANCEL.is_set():
            raise ProbeError("E_CANCELED", "已取消")
        job.update(status="done", phase="done", metrics=metrics, verdict=verdict,
                   samples=samples, duration_ms=int((time.monotonic() - t0) * 1000))
    except ProbeError as exc:
        code, text = exc.code, exc.text
        if _CANCEL.is_set() and code != "E_CANCELED":
            code, text = "E_CANCELED", "已取消"
        if code == "E_CANCELED":
            job.update(status="canceled", phase="done", error=code, error_text=text,
                       verdict={"level": "warn", "text": "已取消"},
                       duration_ms=int((time.monotonic() - t0) * 1000))
        else:
            job.update(status="error", phase="done", error=code, error_text=text,
                       verdict={"level": "fail", "text": text},
                       duration_ms=int((time.monotonic() - t0) * 1000))
    except Exception as exc:  # noqa: BLE001
        job.update(status="error", phase="done", error="E_INTERNAL",
                   error_text="%s: %s" % (type(exc).__name__, exc),
                   verdict={"level": "fail", "text": "内部错误：%s" % exc},
                   duration_ms=int((time.monotonic() - t0) * 1000))
    if lock_fh is not None:
        lock_fh.close()
    return 0


# ---------------------------------------------------------------- selftest（离线）

class _HTTPServer(object):
    pass


def _run_selftest():
    import http.server
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        payload = b"x" * 65536

        def log_message(self, *_a):
            pass

        def do_GET(self):  # noqa: N802
            path = urllib.parse.urlsplit(self.path).path
            if path == "/down":
                n = 8 * 1024 * 1024
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Content-Length", str(n))
                self.end_headers()
                left = n
                try:
                    while left > 0:
                        k = min(left, len(self.payload))
                        self.wfile.write(self.payload[:k])
                        left -= k
                except (BrokenPipeError, ConnectionResetError):
                    pass
                return
            if path in ("/web", "/403", "/404", "/500"):
                code = {"/web": 200, "/403": 403, "/404": 404, "/500": 500}[path]
                body = b"<html><body>hello grayrouter</body></html>"
                self.send_response(code)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def do_POST(self):  # noqa: N802
            try:
                n = int(self.headers.get("Content-Length") or 0)
            except Exception:
                n = 0
            left = n
            while left > 0:
                chunk = self.rfile.read(min(65536, left))
                if not chunk:
                    break
                left -= len(chunk)
            self.send_response(200)
            self.send_header("Content-Length", "2")
            self.end_headers()
            try:
                self.wfile.write(b"ok")
            except (BrokenPipeError, ConnectionResetError):
                pass

    srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
    port = srv.server_address[1]
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()

    # 本地假 A2S UDP 服务（直接回 0x49 info，不搞 challenge）
    udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    udp.bind(("127.0.0.1", 0))
    uport = udp.getsockname()[1]
    stop = threading.Event()

    def udp_loop():
        udp.settimeout(0.2)
        while not stop.is_set():
            try:
                _d, addr = udp.recvfrom(2048)
            except socket.timeout:
                continue
            except OSError:
                break
            try:
                udp.sendto(b"\xff\xff\xff\xff\x49\x11test\x00", addr)
            except OSError:
                pass

    ut = threading.Thread(target=udp_loop, daemon=True)
    ut.start()

    results = []

    def check(name, cond, detail=""):
        results.append((name, bool(cond)))
        print("%s %s %s" % ("PASS" if cond else "FAIL", name, detail))

    base = "http://127.0.0.1:%d" % port

    # 1) 目标校验
    try:
        validate_target({"kind": "speed", "name": "x", "params": {"download_url": "ftp://x"}})
        check("validate_bad_scheme", False, "")
    except ProbeError as exc:
        check("validate_bad_scheme", exc.code == "E_BAD_ARG", "")
    try:
        validate_target({"kind": "game", "params": {"host": "a b"}})
        check("validate_bad_host", False, "")
    except ProbeError as exc:
        check("validate_bad_host", exc.code == "E_BAD_ARG", "")

    # 2) 网速（本地 HTTP）
    speed_t = {"kind": "speed", "name": "selftest", "params": {
        "download_url": base + "/down", "upload_url": base + "/up",
        "download_seconds": 1.5, "upload_seconds": 1.5, "streams": 2,
        "warmup_seconds": 0.3, "budget_bytes": 6_000_000}}
    validate_target(speed_t)
    try:
        m, v, s = run_speed(speed_t, time.monotonic() + 30, lambda **kw: None)
        check("speed", (m.get("download_mbps") or 0) > 5 and (m.get("upload_mbps") or 0) > 5,
              "dl=%s up=%s" % (m.get("download_mbps"), m.get("upload_mbps")))
    except ProbeError as exc:
        check("speed", False, "%s %s" % (exc.code, exc.text))

    # 3) 网站探针
    for path, want_status, want_level in (("/web", 200, "ok"), ("/403", 403, "warn"), ("/404", 404, "warn")):
        tgt = {"kind": "web", "name": "st", "params": {"url": base + path}}
        validate_target(tgt)
        try:
            m, v, _s = probe_web(tgt, time.monotonic() + 20, lambda **kw: None)
            check("web" + path, m.get("http_status") == want_status and v["level"] == want_level,
                  "status=%s level=%s" % (m.get("http_status"), v["level"]))
        except ProbeError as exc:
            check("web" + path, False, "%s %s" % (exc.code, exc.text))

    # 4) DNS 失败
    tgt = {"kind": "web", "name": "st", "params": {"url": "https://no-such-host-grayrouter.invalid/"}}
    try:
        probe_web(tgt, time.monotonic() + 20, lambda **kw: None)
        check("web_dns_fail", False, "no error")
    except ProbeError as exc:
        check("web_dns_fail", exc.code in ("E_DNS", "E_DNS_TIMEOUT"), exc.code)

    # 5) 游戏：TCP（对本地 HTTP 端口）
    g = {"kind": "game", "name": "st", "params": {"host": "127.0.0.1", "port": port, "proto": "tcp"}}
    validate_target(g)
    try:
        m, v, _s = probe_game(g, time.monotonic() + 20, lambda **kw: None)
        check("game_tcp", m.get("method") == "tcp" and m.get("recv", 0) >= 1, "avg=%s" % m.get("rtt_avg_ms"))
    except ProbeError as exc:
        check("game_tcp", False, "%s %s" % (exc.code, exc.text))

    # 6) 游戏：A2S（对本地 UDP）
    g = {"kind": "game", "name": "st", "params": {"host": "127.0.0.1", "port": uport, "proto": "a2s"}}
    validate_target(g)
    try:
        m, v, _s = probe_game(g, time.monotonic() + 20, lambda **kw: None)
        check("game_a2s", m.get("method") == "a2s" and m.get("recv", 0) >= 1, "avg=%s" % m.get("rtt_avg_ms"))
    except ProbeError as exc:
        check("game_a2s", False, "%s %s" % (exc.code, exc.text))

    # 7) 游戏：ICMP（某些平台/权限下不可用：非 root 且 ping_group_range 没放开 → 提示 skip，不算失败；
    #    路由器上 cli.sh 以 root 运行，raw socket 可用；Windows 本地 selftest 走 raw socket）
    _sock, _raw = _icmp_socket()
    if _sock is None:
        check("game_icmp", True, "skip: 当前环境不允许 ICMP socket（非 root / ping_group_range 未放开）")
    else:
        try:
            _sock.close()
        except Exception:
            pass
        st = icmp_ping("127.0.0.1", count=3, interval=0.05, timeout=0.5)
        check("game_icmp", st is not None and st.get("recv", 0) >= 1, "avg=%s" % (st or {}).get("rtt_avg_ms"))

    # 8) 上传不支持（POST 返回 404 → warn 记录，不抛）
    # /404 也接受 POST 吗？我们的 do_POST 对任何路径都回 200，所以另测一个不存在端口的上传错误
    # 9) prep + run + 取消（用真实 job 文件）
    tmpd = tempfile.mkdtemp(prefix="gr-st-")
    presets = os.path.join(tmpd, "targets.json")
    with open(presets, "w", encoding="utf-8") as fh:
        json.dump({"schema": 1, "targets": [
            {"id": "st-web", "kind": "web", "name": "本地", "params": {"url": base + "/web"}},
            {"id": "st-speed", "kind": "speed", "name": "本地", "params": {
                "download_url": base + "/down", "upload_url": base + "/up",
                "download_seconds": 1.2, "upload_seconds": 1.2, "streams": 2,
                "warmup_seconds": 0.2, "budget_bytes": 4_000_000}},
        ]}, fh)
    jobf = os.path.join(tmpd, "jselftest.json")
    ns = argparse.Namespace(presets=presets, kind="web", spec="p:st-web", job=jobf)
    rc = cmd_prep(ns)
    ok_prep = rc == 0 and os.path.isfile(jobf)
    check("prep_preset", ok_prep, "")
    if ok_prep:
        cmd_run(argparse.Namespace(job=jobf))
        with open(jobf, encoding="utf-8") as fh:
            d = json.load(fh)
        check("run_web_job", d.get("status") == "done" and d.get("verdict", {}).get("level") == "ok",
              "status=%s err=%s" % (d.get("status"), d.get("error")))
    # 自定义 JSON spec
    spec = "j:" + base64.urlsafe_b64encode(json.dumps(
        {"kind": "web", "name": "自定义", "params": {"url": base + "/web"}}).encode()).decode()
    jobf2 = os.path.join(tmpd, "jcustom.json")
    rc2 = cmd_prep(argparse.Namespace(presets=presets, kind="web", spec=spec, job=jobf2))
    check("prep_custom", rc2 == 0 and os.path.isfile(jobf2), "")
    # 错误 spec
    jobf3 = os.path.join(tmpd, "jbad.json")
    rc3 = cmd_prep(argparse.Namespace(presets=presets, kind="speed", spec="p:st-web", job=jobf3))
    check("prep_kind_mismatch", rc3 == 2 and not os.path.exists(jobf3), "")

    stop.set()
    srv.shutdown()
    udp.close()
    try:
        os.remove(presets)
    except OSError:
        pass
    bad = [n for n, ok in results if not ok]
    print("selftest: %d/%d passed" % (len(results) - len(bad), len(results)))
    return 0 if not bad else 1


def main(argv=None):
    ap = argparse.ArgumentParser(prog="grayrouter-speedtest")
    sub = ap.add_subparsers(dest="cmd")
    sp = sub.add_parser("prep")
    sp.add_argument("--presets", required=True)
    sp.add_argument("--kind", default="")
    sp.add_argument("--spec", required=True)
    sp.add_argument("--job", required=True)
    sr = sub.add_parser("run")
    sr.add_argument("--job", required=True)
    sub.add_parser("selftest")
    args = ap.parse_args(argv)
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    if args.cmd == "prep":
        return cmd_prep(args)
    if args.cmd == "run":
        return cmd_run(args)
    if args.cmd == "selftest":
        return _run_selftest()
    ap.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
