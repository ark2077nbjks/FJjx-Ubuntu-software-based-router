"""NapCat 适配：动态发现容器/配置、账号识别与读取、受管条目迁移、网络接入与预检。"""
import copy
import glob
import hashlib
import json
import os
import re
import shutil
import stat
import time
import urllib.request

from util import DATA_ROOT, QqError, now_stamp, run

# NapCat WebUI 登录配额有限（loginRate=10）：状态轮询复用凭证并保留上次有效快照，避免限流导致状态来回跳。
AUTH_TTL = 600
AUTH_RETRY = 15
AUTH_STALE = 90

NAPCAT_CONTAINER = os.environ.get("GR_QQBOT_NAPCAT", "napcat")
QQ_FILE_RE = re.compile(r"^onebot11_(\d{4,15})\.json$")
QQ_RE = re.compile(r"^\d{4,15}$")
DEFAULT_OPTIONS = {
    "musicSignUrl": "",
    "enableLocalFile2Url": False,
    "parseMultMsg": False,
    "imageDownloadProxy": "",
    "timeout": {"baseTimeout": 10000, "uploadSpeedKBps": 256, "downloadSpeedKBps": 256, "maxTimeout": 1800000},
}
NETWORK_KEYS = ("httpServers", "httpSseServers", "httpClients", "websocketServers", "websocketClients", "plugins")
ENTRY_TEMPLATE = {
    "enable": True,
    "name": "",
    "url": "",
    "reportSelfMessage": False,
    "messagePostFormat": "array",
    "debug": False,
    "heartInterval": 30000,
    "reconnectInterval": 30000,
    "verifyCertificate": True,
    "token": "",
}


def _inspect(name):
    rc, out, err = run(["docker", "inspect", name], timeout=10)
    if rc != 0:
        raise QqError("E_NAPCAT", f"找不到 NapCat 容器 {name}：{err.strip()[:200]}")
    try:
        arr = json.loads(out)
        return arr[0]
    except Exception:
        raise QqError("E_NAPCAT", "docker inspect 输出解析失败")


def discover(container=None):
    cname = container or NAPCAT_CONTAINER
    info = _inspect(cname)
    cfg_dir = None
    for m in info.get("Mounts") or []:
        dest = (m.get("Destination") or "").rstrip("/")
        if dest == "/app/napcat/config":
            cfg_dir = m.get("Source")
            break
    if not cfg_dir or not os.path.isdir(cfg_dir):
        raise QqError("E_NAPCAT", f"NapCat 配置目录未找到（{cname} -> /app/napcat/config）")
    files = sorted(glob.glob(os.path.join(cfg_dir, "onebot11_*.json")))
    if not files:
        raise QqError("E_NAPCAT", f"NapCat 配置目录无 onebot11_*.json：{cfg_dir}")
    return {"container": cname, "configDir": cfg_dir, "files": files, "info": info}


def account_qq(path):
    m = QQ_FILE_RE.match(os.path.basename(path or ""))
    return m.group(1) if m else ""


def account_list(disc):
    out = []
    for f in disc.get("files") or []:
        qq = account_qq(f)
        if qq:
            out.append({"qq": qq, "file": os.path.basename(f)})
    return out


def _write_new_json(path, data):
    raw = (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    tmp = os.path.join(os.path.dirname(path), f".qqbot.{os.path.basename(path)}.new.{os.getpid()}")
    fd = os.open(tmp, os.O_CREAT | os.O_WRONLY | os.O_TRUNC, 0o644)
    try:
        os.write(fd, raw)
        os.fsync(fd)
    finally:
        os.close(fd)
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def ensure_account_file(disc, qq):
    """定位指定 QQ 的 onebot11_<QQ>.json；NapCat 还没生成时按当前默认结构创建一个空配置。"""
    qq = str(qq or "").strip()
    if not QQ_RE.match(qq):
        raise QqError("E_NAPCAT", f"QQ 号不合法：{qq}")
    cfg_dir = disc["configDir"]
    target = os.path.join(cfg_dir, f"onebot11_{qq}.json")
    if os.path.isfile(target):
        if target not in disc["files"]:
            disc["files"] = sorted(list(disc["files"]) + [target])
        return target, False
    src = None
    for cand in [os.path.join(cfg_dir, "onebot11.json")] + list(disc.get("files") or []):
        if os.path.isfile(cand):
            try:
                src = _load(cand)
                break
            except QqError:
                pass
    data = {"network": {k: [] for k in NETWORK_KEYS}}
    if isinstance(src, dict):
        for k, v in src.items():
            if k != "network":
                data[k] = copy.deepcopy(v)
    else:
        data.update(copy.deepcopy(DEFAULT_OPTIONS))
    for k in NETWORK_KEYS:
        data["network"].setdefault(k, [])
    _write_new_json(target, data)
    disc["files"] = sorted(list(disc["files"]) + [target])
    return target, True


def select_file(disc, account=None):
    files = disc["files"]
    if account:
        for f in files:
            if os.path.basename(f) == f"onebot11_{account}.json":
                return f
        raise QqError("E_NAPCAT", f"未找到账号配置：{account}")
    if len(files) == 1:
        return files[0]
    raise QqError("E_NAPCAT_MULTI", "检测到多个 QQ 账号配置：" + ",".join(os.path.basename(x) for x in files))


def _load(path):
    try:
        with open(path, "r", encoding="utf-8-sig") as f:
            data = json.load(f)
    except Exception as e:
        raise QqError("E_NAPCAT", f"NapCat 配置不是合法 JSON：{e}")
    if not isinstance(data, dict):
        raise QqError("E_NAPCAT", "NapCat 配置顶层需为对象")
    return data


def _backup(path):
    bak = f"{path}.bak_qqbot_{now_stamp()}"
    shutil.copy2(path, bak)
    os.chmod(bak, 0o600)
    return bak


def _atomic_write(path, data, st):
    tmp = os.path.join(os.path.dirname(path), f".qqbot.{os.path.basename(path)}.tmp.{os.getpid()}")
    raw = (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    fd = os.open(tmp, os.O_CREAT | os.O_WRONLY | os.O_TRUNC, stat.S_IMODE(st.st_mode))
    try:
        os.write(fd, raw)
        os.fsync(fd)
    finally:
        os.close(fd)
    try:
        os.chmod(tmp, stat.S_IMODE(st.st_mode))
        if hasattr(os, "chown") and getattr(os, "geteuid", lambda: 1)() == 0:
            os.chown(tmp, st.st_uid, st.st_gid)
    except OSError:
        pass
    os.replace(tmp, path)
    try:
        dfd = os.open(os.path.dirname(path), os.O_RDONLY)
        try:
            os.fsync(dfd)
        finally:
            os.close(dfd)
    except OSError:
        pass


def _clients(data):
    net = data.get("network")
    if not isinstance(net, dict):
        raise QqError("E_NAPCAT", "NapCat 配置缺少 network 对象")
    clients = net.get("websocketClients")
    if clients is None:
        clients = []
        net["websocketClients"] = clients
    if not isinstance(clients, list):
        raise QqError("E_NAPCAT", "network.websocketClients 需为数组")
    return clients


def entry_name(instance_id):
    return f"grayrouter-{instance_id}"


def status_entry(path, instance_id):
    try:
        data = _load(path)
        net = data.get("network")
        clients = net.get("websocketClients") if isinstance(net, dict) else None
        if not isinstance(clients, list):
            return {"present": False, "enabled": False, "target": "", "tokenSet": False}
        for c in clients:
            if isinstance(c, dict) and c.get("name") == entry_name(instance_id):
                return {
                    "present": True,
                    "enabled": bool(c.get("enable")),
                    "target": str(c.get("url") or ""),
                    "tokenSet": bool(c.get("token")),
                }
    except QqError:
        pass
    return {"present": False, "enabled": False, "target": "", "tokenSet": False}


def put_entry(path, instance_id, url, token):
    data = _load(path)
    clients = _clients(data)
    name = entry_name(instance_id)
    ent = dict(ENTRY_TEMPLATE)
    ent.update({"name": name, "url": url, "token": token, "enable": True})
    replaced = False
    changed = False
    for i, c in enumerate(clients):
        if isinstance(c, dict) and c.get("name") == name:
            old = dict(c)
            old.update(ent)
            replaced = True
            changed = old != c
            if changed:
                clients[i] = old
            break
    if not replaced:
        clients.append(ent)
        changed = True
    if not changed:
        return {"backup": "", "entry": {"name": name, "url": url, "enable": True}, "replaced": True, "changed": False}
    st = os.stat(path)
    bak = _backup(path)
    _atomic_write(path, data, st)
    return {"backup": bak, "entry": {"name": name, "url": url, "enable": True}, "replaced": replaced, "changed": True}


def remove_entry(path, instance_id):
    st = os.stat(path)
    bak = _backup(path)
    data = _load(path)
    clients = _clients(data)
    name = entry_name(instance_id)
    kept = [c for c in clients if not (isinstance(c, dict) and c.get("name") == name)]
    removed = len(kept) != len(clients)
    if removed:
        data["network"]["websocketClients"] = kept
        _atomic_write(path, data, st)
    return {"backup": bak, "removed": removed}


def migrate_entry(disc, target_qq, instance_id, url, token):
    """把受管条目迁到目标 QQ 配置：只改 grayrouter-<实例>，逐文件备份并保留 nb2 等原条目。"""
    target, created = ensure_account_file(disc, target_qq)
    changes = []
    res = put_entry(target, instance_id, url, token)
    if res.get("changed", True):
        changes.append({"path": target, "backup": res["backup"]})
    for f in list(disc.get("files") or []):
        if os.path.abspath(f) == os.path.abspath(target):
            continue
        if status_entry(f, instance_id).get("present"):
            rr = remove_entry(f, instance_id)
            if rr.get("removed"):
                changes.append({"path": f, "backup": rr["backup"]})
    return {"target": target, "qq": target_qq, "created": created, "replaced": res["replaced"], "changed": bool(changes), "changes": changes}


def set_auto_login(config_dir, qq):
    """把目标 QQ 写入 NapCat 快速登录账号；无变化不写盘，变更可随迁移一起回滚。"""
    qq = str(qq or "").strip()
    if not QQ_RE.match(qq):
        raise QqError("E_NAPCAT", f"QQ 号不合法：{qq}")
    path = os.path.join(config_dir, "webui.json")
    if not os.path.isfile(path):
        return {"changed": False, "path": path, "backup": ""}
    data = _load(path)
    if str(data.get("autoLoginAccount") or "") == qq:
        return {"changed": False, "path": path, "backup": ""}
    st = os.stat(path)
    bak = _backup(path)
    data["autoLoginAccount"] = qq
    _atomic_write(path, data, st)
    return {"changed": True, "path": path, "backup": bak}


def rollback_changes(changes):
    errors = []
    for ch in reversed(changes or []):
        try:
            restore_backup(ch.get("backup"), ch.get("path"))
        except Exception as exc:
            errors.append(str(exc))
            continue
        try:
            os.remove(ch.get("backup"))
        except OSError:
            pass
    if errors:
        raise QqError("E_NAPCAT", "部分设置回滚失败：" + "；".join(errors[:2]))


def restore_backup(backup_path, target_path):
    if not backup_path or not os.path.exists(backup_path):
        raise QqError("E_NAPCAT", "缺少可回滚的 NapCat 备份")
    try:
        st = os.stat(target_path)
        mode = stat.S_IMODE(st.st_mode)
        uid, gid = st.st_uid, st.st_gid
    except OSError:
        mode, uid, gid = 0o600, None, None
    tmp = os.path.join(os.path.dirname(target_path), f".qqbot.restore.{os.getpid()}.tmp")
    shutil.copy2(backup_path, tmp)
    os.chmod(tmp, mode)
    if uid is not None and hasattr(os, "chown") and getattr(os, "geteuid", lambda: 1)() == 0:
        try:
            os.chown(tmp, uid, gid)
        except OSError:
            pass
    os.replace(tmp, target_path)


def _http_json(opener, url, payload=None, headers=None, timeout=3.0):
    body = json.dumps(payload).encode("utf-8") if payload is not None else None
    hdrs = {"Content-Type": "application/json"}
    hdrs.update(headers or {})
    req = urllib.request.Request(url, data=body, headers=hdrs, method="POST" if payload is not None else "GET")
    with opener.open(req, timeout=timeout) as r:
        return json.loads(r.read(200 * 1024).decode("utf-8"))


def _auth_cache_path():
    return os.path.join(DATA_ROOT, "napcat-auth.json")


def _auth_key(config_dir, port, token):
    raw = f"{os.path.abspath(config_dir)}|{port}|{token}"
    return hashlib.sha256(raw.encode("utf-8")).hexdigest()[:24]


def _read_auth_cache():
    try:
        with open(_auth_cache_path(), "r", encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except Exception:
        return {}


def _write_auth_cache(cache):
    try:
        os.makedirs(DATA_ROOT, mode=0o700, exist_ok=True)
        def stamp(k):
            v = cache.get(k) or {}
            try:
                return max(float(v.get("at") or 0), float(v.get("lastAt") or 0))
            except Exception:
                return 0.0
        data = {k: cache[k] for k in sorted(cache.keys(), key=stamp)[-8:]}
        path = _auth_cache_path()
        tmp = path + f".tmp.{os.getpid()}"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except Exception:
        pass


def _snapshot(res):
    keys = ("available", "isLogin", "qq", "nick", "phase", "error", "qrUrl", "qrAccepted")
    return {k: res.get(k) for k in keys}


def _stale_result(res, ent, now):
    last = ent.get("last")
    if isinstance(last, dict) and now - float(ent.get("lastAt") or 0) <= AUTH_STALE:
        out = dict(res)
        out.update(last)
        if res.get("error"):
            out["error"] = res["error"]
        out["stale"] = True
        return out
    return res


def login_status(config_dir):
    """只读 NapCat WebUI：复用登录凭证，限流时回退上次有效快照，避免状态来回跳。"""
    res = {
        "available": False, "isLogin": False, "qq": "", "nick": "", "phase": "",
        "error": "", "qrUrl": "", "qrAccepted": False, "stale": False,
    }
    w = webui_info(config_dir)
    if not w or not w.get("tokenSet"):
        res["error"] = "缺少 WebUI token"
        return res
    key = _auth_key(config_dir, w["port"], w["token"])
    cache = _read_auth_cache()
    ent = dict(cache.get(key) or {})
    now = time.time()
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    base = f"http://127.0.0.1:{w['port']}"

    def save():
        cache[key] = ent
        _write_auth_cache(cache)

    def apply_status(st):
        if not isinstance(st, dict) or st.get("code") != 0:
            return False, str(st.get("message") or "状态读取失败") if isinstance(st, dict) else "状态读取失败"
        sd = st.get("data") if isinstance(st.get("data"), dict) else {}
        res["available"] = True
        res["isLogin"] = bool(sd.get("isLogin"))
        res["phase"] = str(sd.get("loginPhase") or "")
        res["error"] = str(sd.get("loginError") or "")
        res["qrUrl"] = str(sd.get("qrcodeurl") or "")
        res["qrAccepted"] = bool(sd.get("qrLoginAccepted"))
        return True, ""

    try:
        cred = str(ent.get("cred") or "")
        fresh = bool(cred) and (now - float(ent.get("at") or 0)) < AUTH_TTL
        if fresh:
            try:
                st = _http_json(opener, base + "/api/QQLogin/CheckLoginStatus", {}, {"Authorization": "Bearer " + cred})
            except Exception:
                return _stale_result(res, ent, now)
            ok, _ = apply_status(st)
            if ok:
                if res["isLogin"]:
                    try:
                        info = _http_json(opener, base + "/api/QQLogin/GetQQLoginInfo", {}, {"Authorization": "Bearer " + cred})
                        idata = info.get("data") if isinstance(info, dict) and info.get("code") == 0 and isinstance(info.get("data"), dict) else {}
                        res["qq"] = str(idata.get("uin") or "")
                        res["nick"] = str(idata.get("nick") or "")
                    except Exception:
                        pass
                ent["last"] = _snapshot(res)
                ent["lastAt"] = now
                save()
                return res
            # 缓存凭证失效：NapCat 常见返回 HTTP 200 + code:-1 / Unauthorized。
            ent.pop("cred", None)
        retry_at = float(ent.get("retryAt") or 0)
        if now < retry_at:
            res["error"] = "NapCat 登录接口繁忙，稍后自动重试"
            out = _stale_result(res, ent, now)
            save()
            return out
        try:
            hash_value = hashlib.sha256((str(w["token"]) + ".napcat").encode("utf-8")).hexdigest()
            login = _http_json(opener, base + "/api/auth/login", {"hash": hash_value})
        except Exception as e:
            res["error"] = clean(str(e))[:120] or "NapCat 登录失败"
            if getattr(e, "code", None) in (429, 403, 503) or "rate limit" in str(e).lower() or "too many" in str(e).lower():
                ent["retryAt"] = now + AUTH_RETRY
                res["error"] = "NapCat 登录接口繁忙，稍后自动重试"
            save()
            return _stale_result(res, ent, now)
        data = login.get("data") if isinstance(login, dict) and isinstance(login.get("data"), dict) else {}
        new_cred = str(data.get("Credential") or "") if isinstance(login, dict) and login.get("code") == 0 else ""
        if not new_cred:
            msg = str(login.get("message") or "") if isinstance(login, dict) else ""
            low = msg.lower()
            ent["retryAt"] = now + AUTH_RETRY
            if "rate limit" in low or "too many" in low or (isinstance(login, dict) and login.get("code") == 429):
                res["error"] = "NapCat 登录接口繁忙，稍后自动重试"
            else:
                res["error"] = msg if msg else "已开启两步验证或读不到登录信息，以 NapCat 面板为准"
            save()
            return _stale_result(res, ent, now)
        ent["cred"] = new_cred
        ent["at"] = now
        ent.pop("retryAt", None)
        save()
        st = _http_json(opener, base + "/api/QQLogin/CheckLoginStatus", {}, {"Authorization": "Bearer " + new_cred})
        ok, why = apply_status(st)
        if not ok:
            res["error"] = "NapCat 状态读取失败：" + why
            return _stale_result(res, ent, now)
        if res["isLogin"]:
            try:
                info = _http_json(opener, base + "/api/QQLogin/GetQQLoginInfo", {}, {"Authorization": "Bearer " + new_cred})
                idata = info.get("data") if isinstance(info, dict) and info.get("code") == 0 and isinstance(info.get("data"), dict) else {}
                res["qq"] = str(idata.get("uin") or "")
                res["nick"] = str(idata.get("nick") or "")
            except Exception:
                pass
        ent["last"] = _snapshot(res)
        ent["lastAt"] = now
        save()
        return res
    except Exception as e:
        res["error"] = clean(str(e))[:120] or "NapCat 状态读取失败"
        return _stale_result(res, ent, now)


def webui_info(config_dir):
    path = os.path.join(config_dir, "webui.json")
    try:
        with open(path, "r", encoding="utf-8-sig") as f:
            d = json.load(f)
    except Exception:
        return None
    if not isinstance(d, dict):
        return None
    return {
        "port": int(d.get("port") or 6099),
        "host": d.get("host") or "::",
        "path": "/webui/",
        "token": d.get("token") or "",
        "tokenSet": bool(d.get("token")),
        "enable2FA": bool(d.get("enable2FA")),
        "disableWebUI": bool(d.get("disableWebUI")),
    }


def container_running(name):
    try:
        info = _inspect(name)
        return bool(((info.get("State") or {}).get("Running")))
    except QqError:
        return False


def restart(container):
    rc, out, err = run(["docker", "restart", container], timeout=30)
    if rc != 0:
        raise QqError("E_NAPCAT", f"重启 NapCat 失败：{clean(err or out)[:240]}")
    return wait_running(container)


def wait_running(container, seconds=20):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if container_running(container):
            return True
        time.sleep(0.5)
    return False


def clean(s):
    return (s or "").strip()


def network_connect(network, container):
    info = _inspect(container)
    nets = ((info.get("NetworkSettings") or {}).get("Networks") or {})
    if network in nets:
        return False
    rc, out, err = run(["docker", "network", "connect", network, container], timeout=15)
    if rc != 0:
        raise QqError("E_NETWORK", f"NapCat 加入网络失败：{(err or out).strip()[:240]}")
    return True


def network_disconnect(network, container):
    try:
        info = _inspect(container)
    except QqError:
        return False
    nets = ((info.get("NetworkSettings") or {}).get("Networks") or {})
    if network not in nets:
        return False
    rc, out, err = run(["docker", "network", "disconnect", network, container], timeout=15)
    return rc == 0


def network_has(container, network):
    try:
        info = _inspect(container)
    except QqError:
        return False
    nets = ((info.get("NetworkSettings") or {}).get("Networks") or {})
    return network in nets


def preflight_ws(container, host, port, path):
    """从协议端容器内探 AstrBot 反向 WS 端口；返回 (reachable|None, detail)。"""
    url = f"http://{host}:{port}{path}"
    rc, out, err = run(
        ["docker", "exec", container, "curl", "-sS", "-m", "3", "-o", "/dev/null", "-w", "%{http_code}", url],
        timeout=8,
    )
    code = (out or "").strip()[-3:]
    if rc == 127 or "not found" in (err or "").lower():
        return None, "curl_unavailable"
    if not code or code == "000":
        return False, clean(err) or "000"
    return True, code
