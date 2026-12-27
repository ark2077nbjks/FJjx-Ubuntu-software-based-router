"""QQBot 通用控制核心：实例生命周期、账号绑定与迁移、一键接入、备份恢复。
框架差异由 drivers（<driver>_driver.py）提供；协议端差异由 napcat.py 提供。"""
import copy
import importlib
import json
import os
import re
import secrets
import shutil
import socket
import stat
import tarfile
import tempfile
import time
import urllib.error
import urllib.request

import catalog
import napcat
from store import (
    BACKUPS_DIR,
    DATA_ROOT,
    INSTANCES_DIR,
    STATE_PATH,
    ensure_dirs,
    instance_dir,
    load_secrets,
    load_state,
    locked,
    save_secrets,
    save_state,
)
from util import BACKUP_RE, QqError, clean_text, now_iso, now_stamp, run

CONTAINER_PREFIX = "grayrouter-qqbot-"
HOST_GATEWAY = "172.17.0.1"
MIN_DISK = 3 * 1024 * 1024 * 1024
ONEBOT_URL_RE = re.compile(r"OneBot.*(适配器已连接|connected)|适配器已连接", re.I)


def project(iid):
    return CONTAINER_PREFIX + iid


def container(iid):
    return CONTAINER_PREFIX + iid


def network(iid):
    return CONTAINER_PREFIX + iid


def compose_path(iid):
    return os.path.join(instance_dir(iid), "compose.yaml")


def data_path(iid):
    return os.path.join(instance_dir(iid), "data")


def _state_instance(st, iid):
    if iid not in st["instances"]:
        raise QqError("E_NOT_FOUND", f"实例不存在：{iid}")
    return st["instances"][iid]


def _token(iid):
    sec = load_secrets().get(iid) or {}
    return sec.get("onebotToken") or ""


def _set_token(iid, token):
    sec = load_secrets()
    ent = dict(sec.get(iid) or {})
    ent["onebotToken"] = token
    sec[iid] = ent
    save_secrets(sec)


def _panel_secret(iid):
    ent = (load_secrets().get(iid) or {}).get("panelAuth")
    return ent if isinstance(ent, dict) else None


def _save_panel_secret(iid, username, password, digest):
    sec = load_secrets()
    ent = dict(sec.get(iid) or {})
    ent["panelAuth"] = {"username": str(username or ""), "password": str(password or ""), "hash": str(digest or "")}
    sec[iid] = ent
    save_secrets(sec)


def _panel_needs_provision(drv, cfg, stored):
    """仅当还没有托管密码、且面板未由主人自设密码时才自动生成（AstrBot 强制改密/无密码视为未设置）。"""
    if not callable(getattr(drv, "set_panel_password", None)):
        return False
    if stored and stored.get("password"):
        return False
    info_fn = getattr(drv, "panel_info", None)
    if callable(info_fn):
        try:
            info = info_fn(cfg) or {}
        except Exception:
            info = {}
        if info.get("hasPassword") and not info.get("changeRequired"):
            return False
    return True


def _panel_auth_view(iid, drv, cfg):
    fn = getattr(drv, "panel_info", None)
    if not isinstance(cfg, dict) or not callable(fn):
        return None
    try:
        info = fn(cfg) or {}
    except Exception:
        return None
    stored = _panel_secret(iid) or {}
    password = str(stored.get("password") or "")
    managed = bool(password and stored.get("hash") and stored.get("hash") == info.get("hash"))
    return {
        "username": str(info.get("username") or stored.get("username") or ""),
        "password": password if managed else "",
        "managed": managed,
    }


def image_exists(image):
    rc, _, _ = run(["docker", "image", "inspect", image], timeout=10)
    return rc == 0


def image_id(image):
    rc, out, _ = run(["docker", "image", "inspect", "-f", "{{.Id}}", image], timeout=10)
    return out.strip() if rc == 0 else ""


def _inspect(name):
    rc, out, err = run(["docker", "inspect", name], timeout=10)
    if rc != 0:
        return None
    try:
        arr = json.loads(out)
        return arr[0]
    except Exception:
        return None


def _compose(iid, args, timeout=25):
    cp = compose_path(iid)
    if not os.path.exists(cp):
        raise QqError("E_STATE", f"缺少 compose 文件：{cp}")
    rc, out, err = run(["docker", "compose", "-f", cp, "-p", project(iid)] + args, timeout=timeout)
    return rc, out, err


def render_compose(inst, manifest):
    iid = inst["instanceId"]
    name = container(iid)
    net = network(iid)
    localtime = ""
    if os.path.exists("/etc/localtime"):
        localtime = "      - /etc/localtime:/etc/localtime:ro\n"
    ports = f'      - "0.0.0.0:{inst["webuiPort"]}:{manifest["webui"]["port"]}"\n'
    if inst["hostMode"] == "gateway":
        obport = manifest["onebot"]["containerPort"]
        ports += f'      - "{HOST_GATEWAY}:{obport}:{obport}"\n'
    return (
        f"name: {project(iid)}\n"
        "services:\n"
        "  astrbot:\n"
        f"    image: {inst['image']}\n"
        f"    container_name: {name}\n"
        "    restart: unless-stopped\n"
        "    environment:\n"
        "      - TZ=Asia/Shanghai\n"
        "    ports:\n"
        f"{ports}"
        "    volumes:\n"
        f"      - {data_path(iid)}:/AstrBot/data\n"
        f"{localtime}"
        "    security_opt:\n"
        '      - "no-new-privileges:true"\n'
        f"    mem_limit: {inst['memoryMb']}m\n"
        "    logging:\n"
        "      driver: json-file\n"
        "      options:\n"
        '        max-size: "10m"\n'
        '        max-file: "3"\n'
        "    labels:\n"
        '      grayrouter.managed: "1"\n'
        f'      grayrouter.qqbot.instance: "{iid}"\n'
        f'      grayrouter.qqbot.backend: "{inst["backend"]}"\n'
        "    networks:\n"
        "      - qqbotnet\n"
        "networks:\n"
        "  qqbotnet:\n"
        f"    name: {net}\n"
        "    driver: bridge\n"
    )


def _http_probe(port):
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        r = opener.open(f"http://127.0.0.1:{port}/", timeout=1.5)
        return int(r.status), ""
    except urllib.error.HTTPError as e:
        return int(e.code), ""
    except Exception as e:
        return 0, str(e)[:120]


def _driver_for(backend, manifest):
    """manifest.driver（默认=backend）→ 动态加载 <driver>_driver.py，核心不硬编码框架字段。"""
    name = str((manifest or {}).get("driver") or backend or "")
    if not re.match(r"^[a-z][a-z0-9_]{1,23}$", name):
        raise QqError("E_MANIFEST", f"后端驱动名不合法：{name}")
    try:
        return importlib.import_module(name + "_driver")
    except ImportError:
        raise QqError("E_MANIFEST", f"后端驱动未安装：{name}_driver")


def summary_astrbot(data_dir):
    return _driver_for("astrbot", {}).summary_from_config(_driver_for("astrbot", {}).read_config(data_dir))


def _log_connected_hint(iid, seconds=0):
    deadline = time.time() + max(0, seconds)
    while True:
        rc, out, _ = run(["docker", "logs", "--tail", "160", container(iid)], timeout=8)
        if rc == 0 and ONEBOT_URL_RE.search(clean_text(out)):
            return True
        if time.time() >= deadline:
            return False
        time.sleep(1.0)


def _resolve_account(disc, inst, login=None):
    """当前 NapCat 登录 QQ 优先，其次已绑定账号，再次唯一账号；只选已有配置文件。"""
    files = {}
    for f in disc.get("files") or []:
        qq = napcat.account_qq(f)
        if qq:
            files[qq] = f
    login = login or {}
    cur = str(login.get("qq") or "") if login.get("isLogin") else ""
    bound = str(inst.get("account") or "")
    if cur and cur in files:
        return cur, files[cur]
    if bound and bound in files:
        return bound, files[bound]
    if len(files) == 1:
        qq = next(iter(files))
        return qq, files[qq]
    return cur or bound, None


def _backup_file(path):
    bak = f"{path}.bak_qqbot_{now_stamp()}"
    shutil.copy2(path, bak)
    os.chmod(bak, 0o600)
    return bak


def _atomic_write_config(path, cfg):
    st = os.stat(path)
    raw = (json.dumps(cfg, ensure_ascii=False, indent=2) + "\n").encode("utf-8-sig")
    tmp = os.path.join(os.path.dirname(path), f".qqbot.{os.path.basename(path)}.tmp.{os.getpid()}")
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


def _wait_webui_ready(port, seconds=20):
    deadline = time.time() + seconds
    while time.time() < deadline:
        code, _ = _http_probe(port)
        if code in (200, 301, 302, 401):
            return True
        time.sleep(0.5)
    return False


def _edit_instance_config(iid, m, edit_fn, ensure_running=True):
    """框架配置安全写法：先停（避免内存配置回写覆盖）→ 备份 → 改 → 启动并等就绪；失败回滚。
    edit_fn(cfg) 需返回 {config, changed, ...}。调用方必须已持有实例锁。"""
    drv = _driver_for(m["id"], m)
    info = _inspect(container(iid))
    if not info:
        raise QqError("E_NOT_FOUND", f"实例容器不存在：{container(iid)}")
    was_running = bool((info.get("State") or {}).get("Running"))
    webui_port = int(((load_state().get("instances") or {}).get(iid) or {}).get("webuiPort") or m["webui"]["port"])
    cfg_path = getattr(drv, "config_path", lambda d: os.path.join(d, "cmd_config.json"))(data_path(iid))
    # 快速路径：配置无需改动时保持运行状态，只按需启动容器，避免无谓重启。
    pre_cfg = drv.read_config(data_path(iid))
    if isinstance(pre_cfg, dict):
        pre = edit_fn(copy.deepcopy(pre_cfg))
        if not pre.get("changed"):
            if ensure_running and not was_running:
                rc, out, err = _compose(iid, ["start"], timeout=25)
                if rc != 0:
                    raise QqError("E_COMPOSE", f"启动机器人程序失败：{(err or out).strip()[:200]}")
                if not _wait_webui_ready(webui_port, 20):
                    raise QqError("E_COMPOSE", "机器人程序启动后尚未就绪，请稍后重试")
            pre = dict(pre)
            pre.update({"changed": False, "backup": "", "was_running": was_running})
            return pre
    if was_running:
        rc, out, err = _compose(iid, ["stop"], timeout=20)
        if rc != 0:
            raise QqError("E_COMPOSE", f"暂停机器人程序失败：{(err or out).strip()[:200]}")
    backup = ""
    changed = False
    try:
        cfg = drv.read_config(data_path(iid))
        if not isinstance(cfg, dict):
            raise QqError("E_STATE", "机器人程序配置文件尚未生成，请稍后再试")
        res = edit_fn(cfg)
        changed = bool(res.get("changed"))
        if changed:
            backup = _backup_file(cfg_path)
            _atomic_write_config(cfg_path, res["config"])
        if ensure_running or was_running:
            rc, out, err = _compose(iid, ["start"], timeout=25)
            if rc != 0:
                raise QqError("E_COMPOSE", f"启动机器人程序失败：{(err or out).strip()[:200]}")
            if not _wait_webui_ready(webui_port, 20):
                raise QqError("E_COMPOSE", "机器人程序启动后尚未就绪，请稍后重试")
        res = dict(res)
        res.update({"changed": changed, "backup": os.path.basename(backup) if backup else "", "was_running": was_running})
        return res
    except Exception:
        if changed and backup and os.path.exists(backup):
            try:
                shutil.copy2(backup, cfg_path)
            except OSError:
                pass
        if was_running or ensure_running:
            try:
                _compose(iid, ["start"], timeout=25)
            except Exception:
                pass
        raise


def _adapter_public(ad):
    return {
        "adapterId": ad.get("adapterId") or "",
        "found": bool(ad.get("found")),
        "enabled": bool(ad.get("enabled")),
        "host": ad.get("host") or "",
        "port": ad.get("port"),
        "hostOK": bool(ad.get("hostOK")),
        "validId": bool(ad.get("validId", True)),
        "multiple": int(ad.get("multiple") or 0),
    }


def probe_instance(st, iid, napcat_ctx=None):
    inst = _state_instance(st, iid)
    m = catalog.get_manifest(inst["backend"])
    drv = _driver_for(inst["backend"], m)
    info = _inspect(container(iid))
    running = bool(info and ((info.get("State") or {}).get("Running")))
    status = str(((info or {}).get("State") or {}).get("Status") or "missing")
    http_code, http_err = _http_probe(inst["webuiPort"]) if running else (0, "")
    health = "missing"
    hint = ""
    if running:
        if http_code in (200, 301, 302, 401):
            health = "ok"
        elif http_code == 404:
            health = "degraded"
            hint = "WebUI 返回 404：静态面板缺失或升级缓存；看日志/强刷/重建镜像"
        else:
            health = "starting" if http_code == 0 and status == "running" else "degraded"
    elif status in ("exited", "dead"):
        health = "exited"
    elif status == "restarting":
        health = "restarting"
    net_ok = False
    try:
        if info:
            net_ok = network(iid) in (((info.get("NetworkSettings") or {}).get("Networks")) or {})
    except Exception:
        pass
    token = _token(iid)
    cfg = drv.read_config(data_path(iid))
    summary = drv.summary_from_config(cfg) if isinstance(cfg, dict) else None
    access = drv.build_access(cfg) if isinstance(cfg, dict) and hasattr(drv, "build_access") else None
    if isinstance(cfg, dict):
        ad = drv.find_adapter(cfg)
    else:
        ad = {"found": False, "adapterId": "", "host": "", "port": None, "token": "", "enabled": False,
              "hostOK": False, "validId": False, "multiple": 0}
    effective_token = ad["token"] if (ad.get("found") and ad.get("token")) else token
    port = ad["port"] if (ad.get("found") and ad.get("port")) else int(m["onebot"]["containerPort"])
    path = m["onebot"].get("path", "/ws")
    target_host = container(iid) if inst.get("hostMode", "shared") == "shared" else HOST_GATEWAY
    bound = str(inst.get("account") or "")
    ctx = napcat_ctx if isinstance(napcat_ctx, dict) else _napcat_global()
    login = ctx.get("login") if isinstance(ctx.get("login"), dict) else {}
    login_qq = str(login.get("qq") or "") if login.get("isLogin") else ""
    adapter_ready = bool(ad.get("found") and ad.get("enabled") and ad.get("hostOK") and ad.get("validId", True))
    onebot = {
        "configured": False, "connected": False, "confirmed": False, "target": "",
        "tokenSet": bool(effective_token), "enabled": False, "adapterReady": adapter_ready,
        "boundAccount": bound, "loginQq": login_qq, "targetAccount": "", "networkAttached": False,
        "adapter": _adapter_public(ad), "preflight": None,
    }
    try:
        disc = napcat.discover(inst.get("napcatContainer"))
        qq, f = _resolve_account(disc, inst, login)
        onebot["targetAccount"] = qq
        net_attached = napcat.network_has(disc["container"], network(iid))
        onebot["networkAttached"] = net_attached
        if f:
            entry = napcat.status_entry(f, iid)
            onebot.update({
                "configured": entry["present"],
                "target": entry["target"],
                "enabled": entry.get("enabled", False),
                "connected": bool(entry["present"] and entry.get("enabled") and net_attached and adapter_ready),
            })
        pre, detail = napcat.preflight_ws(disc["container"], target_host, port, path)
        onebot["preflight"] = {"reachable": pre, "detail": detail, "port": port}
    except QqError:
        onebot["preflight"] = None
    if onebot.get("connected"):
        onebot["confirmed"] = _log_connected_hint(iid)
    return {
        "instanceId": iid,
        "backend": inst["backend"],
        "backendName": m.get("name", inst["backend"]),
        "image": inst.get("image"),
        "imageTag": inst.get("imageTag"),
        "webuiPort": inst["webuiPort"],
        "webuiUrlPath": m["webui"].get("path", "/"),
        "hostMode": inst.get("hostMode", "shared"),
        "networkName": network(iid),
        "containerName": container(iid),
        "createdAt": inst.get("createdAt"),
        "account": bound,
        "autoPausedFor": str(inst.get("autoPausedFor") or ""),
        "container": {
            "exists": bool(info),
            "running": running,
            "status": status,
            "startedAt": ((info or {}).get("State") or {}).get("StartedAt", ""),
            "restartCount": int((info or {}).get("RestartCount") or 0),
            "memoryLimit": inst.get("memoryMb"),
        },
        "webui": {
            "reachable": http_code in (200, 301, 302, 401),
            "httpCode": http_code,
            "error": http_err,
            "health": health,
            "hint": hint,
        },
        "network": {"name": network(iid), "attached": net_ok},
        "onebot": onebot,
        "onebotToken": effective_token,
        "summary": summary,
        "access": access,
        "panelAuth": _panel_auth_view(iid, drv, cfg),
        "summaryNote": "" if summary else "机器人程序首次启动后会生成配置；详细配置可打开管理面板查看",
    }


def _empty_login():
    return {"available": False, "isLogin": False, "qq": "", "nick": "", "phase": "", "error": "", "qrUrl": "", "qrAccepted": False, "stale": False}


def _napcat_global():
    try:
        disc = napcat.discover()
        info = disc["info"]
        w = napcat.webui_info(disc["configDir"])
        running = bool((info.get("State") or {}).get("Running"))
        login = napcat.login_status(disc["configDir"]) if w else _empty_login()
        if not running:
            hint = "NapCat 服务当前未运行"
        elif login.get("available") and login.get("isLogin"):
            nick = login.get("nick") or ""
            hint = f"NapCat 当前已登录 QQ {login.get('qq') or '（未知号码）'}" + (f"（{nick}）" if nick else "")
        elif login.get("available"):
            hint = "手机 QQ 已扫码，请在手机上确认" if login.get("qrAccepted") else "等待手机 QQ 扫码登录"
        else:
            hint = "请在 NapCat 面板确认 QQ 登录状态" + (f"：{login.get('error')}" if login.get("error") else "")
        return {
            "container": disc["container"],
            "running": running,
            "status": ((info.get("State") or {}).get("Status")) or "",
            "webui": {"port": w["port"], "path": w["path"], "tokenSet": w["tokenSet"], "token": w["token"], "enable2FA": w["enable2FA"]} if w else None,
            "configDir": disc["configDir"],
            "accounts": [os.path.basename(x) for x in disc["files"]],
            "accountList": napcat.account_list(disc),
            "login": login,
            "loginHint": hint,
        }
    except QqError as e:
        return {"container": napcat.NAPCAT_CONTAINER, "running": False, "error": e.message,
                "accounts": [], "accountList": [], "login": _empty_login(), "loginHint": "未找到 NapCat 容器或配置"}


def status(instance_id=None):
    st = load_state()
    np = _napcat_global()
    if instance_id:
        insts = [probe_instance(st, instance_id, np)]
    else:
        insts = [probe_instance(st, i, np) for i in st["instances"].keys()]
    return {
        "instances": insts,
        "napcat": np,
        "stateRevision": int(st.get("revision", 0)),
        "lastOperation": st.get("lastOperation"),
    }


def _port_free(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        s.bind(("0.0.0.0", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


def install(params):
    with locked():
        reg = catalog.load_manifests()
        bid = str(params.get("backendId") or params.get("backend") or "astrbot")
        if bid not in reg:
            raise QqError("E_NOT_FOUND", f"未知后端：{bid}")
        m = reg[bid]
        clean = catalog.validate_settings(m, params)
        iid = clean["instanceId"]
        st = load_state()
        if iid in st["instances"]:
            old = st["instances"][iid]
            same = all(old.get(k) == clean[k] for k in ("backend", "image", "webuiPort", "memoryMb", "hostMode"))
            if not same:
                raise QqError("E_CONFLICT", f"实例 {iid} 已存在且配置不同；先卸载或换实例名")
            return {"instanceId": iid, "existing": True, "revision": st["revision"], "message": "实例已存在且配置一致"}
        if not image_exists(clean["image"]):
            raise QqError("E_IMAGE", f"本地缺少镜像 {clean['image']}，请先点安装向导拉取镜像")
        if not _port_free(clean["webuiPort"]):
            raise QqError("E_PORT_CONFLICT", f"WebUI 端口 {clean['webuiPort']} 已被占用")
        avail = shutil.disk_usage(DATA_ROOT).free
        if avail < (m.get("resources", {}).get("minDiskBytes") or MIN_DISK):
            raise QqError("E_DISK", f"磁盘可用不足 3GiB（当前 {avail // (1024**3)}GiB）")
        d = instance_dir(iid)
        os.makedirs(d, mode=0o755, exist_ok=True)
        os.makedirs(data_path(iid), mode=0o755, exist_ok=True)
        clean.update({"instanceId": iid, "backend": bid, "network": network(iid), "container": container(iid), "createdAt": now_iso()})
        with open(compose_path(iid), "w", encoding="utf-8") as f:
            f.write(render_compose(clean, m))
        os.chmod(compose_path(iid), 0o600)
        rc, out, err = _compose(iid, ["config", "-q"])
        if rc != 0:
            raise QqError("E_COMPOSE", f"compose 校验失败：{(err or out).strip()[:300]}")
        rc, out, err = _compose(iid, ["up", "-d", "--pull", "never", "--no-build"], timeout=25)
        if rc != 0:
            run(["docker", "compose", "-f", compose_path(iid), "-p", project(iid), "down"], timeout=20)
            raise QqError("E_COMPOSE", f"启动失败：{(err or out).strip()[-300:]}")
        if not _token(iid):
            import secrets as _secrets
            _set_token(iid, _secrets.token_urlsafe(int(m["onebot"].get("tokenBytes", 24))))
        st["instances"][iid] = clean
        save_state(st, "install", "ok", iid)
        return {"instanceId": iid, "existing": False, "revision": st["revision"], "image": clean["image"], "webuiPort": clean["webuiPort"]}


def control(iid, action):
    if action not in ("start", "stop", "restart"):
        raise QqError("E_BAD_ARG", f"不支持的动作：{action}")
    with locked():
        st = load_state()
        _state_instance(st, iid)
        rc, out, err = _compose(iid, [action], timeout=25)
        if rc != 0:
            raise QqError("E_COMPOSE", f"{action} 失败：{(err or out).strip()[-300:]}")
        save_state(st, f"control:{action}", "ok", iid)
        return {"instanceId": iid, "action": action}


def logs(iid, lines=120):
    # SSH 直连自检（面板账号）读不到 root 0600 的 state.json；跳过存在性校验，容器名确定，由 docker logs 兜底。
    if os.access(STATE_PATH, os.R_OK):
        st = load_state()
        _state_instance(st, iid)
    lines = max(10, min(int(lines or 120), 300))
    rc, out, err = run(["docker", "logs", "--tail", str(lines), container(iid)], timeout=10)
    if rc != 0:
        raise QqError("E_DOCKER", f"读取日志失败：{(err or out).strip()[:200]}")
    return {"instanceId": iid, "lines": lines, "logs": clean_text(out or err, 32000)}


def list_backups(instance_id=None):
    ensure_dirs()
    out = []
    for f in sorted(os.listdir(BACKUPS_DIR), reverse=True):
        if not BACKUP_RE.match(f):
            continue
        if instance_id and not f.startswith(instance_id + "-"):
            continue
        p = os.path.join(BACKUPS_DIR, f)
        out.append({"name": f, "size": os.path.getsize(p), "mtime": int(os.path.getmtime(p))})
    return out


def backup(iid):
    with locked():
        st = load_state()
        inst = _state_instance(st, iid)
        ensure_dirs()
        os.makedirs(BACKUPS_DIR, mode=0o700, exist_ok=True)
        avail = shutil.disk_usage(BACKUPS_DIR).free
        size_est = sum(os.path.getsize(os.path.join(dp, fn)) for dp, _, fs in os.walk(data_path(iid)) for fn in fs) if os.path.isdir(data_path(iid)) else 0
        if avail < size_est + 100 * 1024 * 1024:
            raise QqError("E_DISK", "磁盘空间不足，备份中止")
        info = _inspect(container(iid))
        was_running = bool(info and ((info.get("State") or {}).get("Running")))
        name = f"{iid}-{now_stamp()}.tar.gz"
        target = os.path.join(BACKUPS_DIR, name)
        if os.path.exists(target):
            raise QqError("E_CONFLICT", f"同名备份已存在：{name}，请稍后重试")
        stopped = False
        try:
            if was_running:
                rc, out, err = _compose(iid, ["stop"], timeout=20)
                if rc != 0:
                    raise QqError("E_COMPOSE", f"备份前停止 AstrBot 失败：{(err or out).strip()[:200]}")
                stopped = True
            tmp = target + ".tmp"
            meta = {"instance": inst, "manifest": {k: v for k, v in catalog.get_manifest(inst["backend"]).items() if not k.startswith("_")}}
            secret = {"onebotToken": _token(iid)}
            import io
            with tarfile.open(tmp, "w:gz") as tf:
                if os.path.isdir(data_path(iid)):
                    tf.add(data_path(iid), arcname="data")
                if os.path.exists(compose_path(iid)):
                    tf.add(compose_path(iid), arcname="compose.yaml")
                try:
                    disc = napcat.discover(inst.get("napcatContainer"))
                    login = napcat.login_status(disc["configDir"])
                    qq, nf = _resolve_account(disc, inst, login)
                    if nf and os.path.isfile(nf):
                        tf.add(nf, arcname="napcat/" + os.path.basename(nf))
                except QqError:
                    pass
                for arc, obj in (("meta.json", meta), ("secret.json", secret)):
                    raw = (json.dumps(obj, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
                    ti = tarfile.TarInfo(arc)
                    ti.size = len(raw)
                    ti.mode = 0o600
                    tf.addfile(ti, io.BytesIO(raw))
            os.chmod(tmp, 0o600)
            os.replace(tmp, target)
        except Exception:
            if os.path.exists(target):
                try:
                    os.unlink(target)
                except OSError:
                    pass
            raise
        finally:
            if stopped:
                _compose(iid, ["start"], timeout=25)
        # 保留最近 5 份
        for b in list_backups(iid)[5:]:
            try:
                os.unlink(os.path.join(BACKUPS_DIR, b["name"]))
            except OSError:
                pass
        save_state(st, "backup", "ok", name)
        return {"instanceId": iid, "name": name, "size": os.path.getsize(target), "restarted": was_running}


def restore(iid, name):
    if not BACKUP_RE.match(name or ""):
        raise QqError("E_BAD_ARG", f"备份名不合法：{name}")
    src = os.path.join(BACKUPS_DIR, name)
    if not os.path.isfile(src) or not name.startswith(iid + "-"):
        raise QqError("E_NOT_FOUND", f"找不到备份：{name}")
    with locked():
        st = load_state()
        inst = _state_instance(st, iid)
        info = _inspect(container(iid))
        was_running = bool(info and ((info.get("State") or {}).get("Running")))
        if was_running:
            rc, out, err = _compose(iid, ["stop"], timeout=20)
            if rc != 0:
                raise QqError("E_COMPOSE", f"恢复前停止 AstrBot 失败：{(err or out).strip()[:200]}")
        tmp = os.path.join(instance_dir(iid), f".restore.{now_stamp()}")
        os.makedirs(tmp, mode=0o700, exist_ok=True)
        dp = data_path(iid)
        prev = dp + ".pre-restore." + now_stamp()
        napcat_file = None
        napcat_prev = None
        try:
            with tarfile.open(src, "r:gz") as tf:
                for m in tf.getmembers():
                    if m.name.startswith("/") or ".." in m.name.split("/"):
                        raise QqError("E_STATE", f"备份包含非法路径：{m.name}")
                try:
                    tf.extractall(tmp, filter='data')
                except TypeError:
                    tf.extractall(tmp)
            new_data = os.path.join(tmp, "data")
            if not os.path.isdir(new_data):
                raise QqError("E_STATE", "备份缺少 data 目录")
            if os.path.isdir(dp):
                os.replace(dp, prev)
            os.replace(new_data, dp)
            # NapCat 配置（若备份含）
            nb = [x for x in os.listdir(os.path.join(tmp, "napcat")) if x.startswith("onebot11_") and x.endswith(".json")] if os.path.isdir(os.path.join(tmp, "napcat")) else []
            if nb:
                try:
                    disc = napcat.discover(inst.get("napcatContainer"))
                    login = napcat.login_status(disc["configDir"])
                    qq, target_file = _resolve_account(disc, inst, login)
                    if target_file and os.path.basename(target_file) == nb[0]:
                        napcat_prev = f"{target_file}.bak_qqbot_restore_{now_stamp()}"
                        shutil.copy2(target_file, napcat_prev)
                        os.chmod(napcat_prev, 0o600)
                        napcat.restore_backup(os.path.join(tmp, "napcat", nb[0]), target_file)
                        napcat_file = target_file
                except QqError:
                    napcat_file = None
            if was_running:
                rc, out, err = _compose(iid, ["start"], timeout=25)
                if rc != 0:
                    raise QqError("E_COMPOSE", f"恢复后启动失败：{(err or out).strip()[:200]}")
            if napcat_file:
                try:
                    napcat.restart(inst.get("napcatContainer") or "napcat")
                except QqError:
                    pass
            save_state(st, "restore", "ok", name)
            if os.path.isdir(prev):
                shutil.rmtree(prev, ignore_errors=True)
            return {"instanceId": iid, "name": name, "restored": True}
        except Exception:
            try:
                if os.path.isdir(prev):
                    if os.path.isdir(dp):
                        shutil.rmtree(dp, ignore_errors=True)
                    os.replace(prev, dp)
                if napcat_file and napcat_prev and os.path.exists(napcat_prev):
                    napcat.restore_backup(napcat_prev, napcat_file)
                    napcat.restart(inst.get("napcatContainer") or "napcat")
            except Exception:
                pass
            if was_running:
                try:
                    _compose(iid, ["start"], timeout=25)
                except Exception:
                    pass
            raise
        finally:
            shutil.rmtree(tmp, ignore_errors=True)


def remove(iid, purge=False):
    with locked():
        st = load_state()
        inst = st["instances"].get(iid)
        if not inst:
            return {"instanceId": iid, "removed": False, "message": "实例不存在"}
        net = network(iid)
        napcat.network_disconnect(net, inst.get("napcatContainer") or "napcat")

        if os.path.exists(compose_path(iid)):
            rc, out, err = _compose(iid, ["down", "--remove-orphans"], timeout=30)
            if rc != 0:
                raise QqError("E_COMPOSE", f"卸载容器失败：{(err or out).strip()[-300:]}")
        if purge:
            shutil.rmtree(instance_dir(iid), ignore_errors=True)
            for b in list_backups(iid):
                try:
                    os.unlink(os.path.join(BACKUPS_DIR, b["name"]))
                except OSError:
                    pass
            sec = load_secrets()
            sec.pop(iid, None)
            save_secrets(sec)
        del st["instances"][iid]
        save_state(st, "remove", "ok", iid)
        return {"instanceId": iid, "removed": True, "dataKept": not purge}


def pull_image(manifest_id="astrbot", tag=None):
    m = catalog.get_manifest(manifest_id)
    if tag:
        if not catalog.TAG_RE.match(tag):
            raise QqError("E_BAD_ARG", f"tag 不合法：{tag}")
        m = dict(m)
        m["image"] = dict(m["image"], tag=tag)
    refs = [catalog.image_ref(m), catalog.fallback_image_ref(m)]
    refs = [r for r in refs if r]
    if image_exists(refs[0]):
        return {"image": refs[0], "skipped": True, "mirrorUsed": False, "imageId": image_id(refs[0])}
    errors = []
    limits = [240, 360]
    for idx, ref in enumerate(refs):
        started = time.time()
        rc, out, err = run(["/usr/bin/timeout", str(limits[min(idx, 1)]), "docker", "pull", ref], timeout=limits[min(idx, 1)] + 20)
        if rc == 0 and image_exists(ref):
            return {
                "image": ref,
                "skipped": False,
                "mirrorUsed": idx > 0,
                "imageId": image_id(ref),
                "elapsed": round(time.time() - started, 1),
            }
        errors.append(f"{ref}: {(err or out).strip()[-200:]}")
    raise QqError("E_IMAGE", "镜像拉取失败：" + " | ".join(errors)[-400:])


ACCESS_LIMIT = 200


def _normalize_access_params(drv, params):
    if not isinstance(params, dict):
        raise QqError("E_BAD_ARG", "名单参数需要 JSON 对象")
    schema = drv.build_access({})
    allowed = [str(f.get("key")) for f in (schema.get("fields") or []) if isinstance(f, dict) and f.get("key")]
    unknown = [k for k in params if k not in allowed]
    if unknown:
        raise QqError("E_BAD_ARG", "未知名单字段：" + ",".join(unknown))
    out = {}
    for key in allowed:
        raw = params.get(key, [])
        items = raw if isinstance(raw, list) else [raw]
        vals = []
        for it in items:
            for part in re.split(r"[\s,，、;；]+", str(it if it is not None else "")):
                part = part.strip()
                if not part:
                    continue
                if not re.match(r"^\d{4,15}$", part):
                    raise QqError("E_BAD_ARG", f"QQ 号/群号只能填 4-15 位数字：{part[:24]}")
                if part not in vals:
                    vals.append(part)
        if len(vals) > ACCESS_LIMIT:
            raise QqError("E_BAD_ARG", f"每个名单最多 {ACCESS_LIMIT} 个号码")
        out[key] = vals
    return out


def save_access(iid, params):
    with locked():
        st = load_state()
        inst = _state_instance(st, iid)
        m = catalog.get_manifest(inst["backend"])
        drv = _driver_for(inst["backend"], m)
        if not hasattr(drv, "apply_access"):
            raise QqError("E_MANIFEST", f"后端 {inst['backend']} 未提供名单管理")
        values = _normalize_access_params(drv, params)
        res = _edit_instance_config(iid, m, lambda cfg: drv.apply_access(cfg, values), ensure_running=True)
        new_cfg = drv.read_config(data_path(iid)) or {}
        ad = drv.find_adapter(new_cfg)
        save_state(st, "access-save", "ok", "changed" if res.get("changed") else "same")
        return {
            "instanceId": iid,
            "changed": bool(res.get("changed")),
            "adapterId": ad.get("adapterId", ""),
            "message": "已保存并生效" if res.get("changed") else "设置没有变化",
        }


def onebot_connect(iid):
    with locked():
        st = load_state()
        inst = _state_instance(st, iid)
        m = catalog.get_manifest(inst["backend"])
        drv = _driver_for(inst["backend"], m)
        token = _token(iid)
        if not token:
            raise QqError("E_SECRET", "实例缺少连接密钥，请重新安装或生成")
        disc = napcat.discover(inst.get("napcatContainer"))
        login = napcat.login_status(disc["configDir"])
        desired_port = int(m["onebot"]["containerPort"])
        force_port = inst.get("hostMode", "shared") == "gateway"
        panel_set = getattr(drv, "set_panel_password", None)
        panel_stored = _panel_secret(iid)
        panel_password = ""
        panel_provisioned = False
        adapter_changed = False

        def edit(cfg):
            nonlocal adapter_changed, panel_password, panel_provisioned
            res = drv.ensure_adapter(
                cfg, desired_host="0.0.0.0", desired_port=desired_port,
                desired_token=token, force_port=force_port,
            )
            adapter_changed = bool(res.get("changed"))
            if callable(panel_set) and _panel_needs_provision(drv, res["config"], panel_stored):
                if not panel_password:
                    gen = getattr(drv, "generate_panel_password", None)
                    panel_password = gen() if callable(gen) else secrets.token_urlsafe(18)
                pr = drv.set_panel_password(res["config"], panel_password)
                merged = dict(res)
                merged["config"] = pr["config"]
                merged["changed"] = bool(res.get("changed") or pr.get("changed"))
                merged["panelUsername"] = pr.get("username") or "astrbot"
                merged["panelPasswordHash"] = pr.get("hash") or ""
                panel_provisioned = True
                return merged
            return res

        ensured = _edit_instance_config(iid, m, edit, ensure_running=True)
        if panel_provisioned and ensured.get("panelPasswordHash"):
            _save_panel_secret(iid, ensured.get("panelUsername"), panel_password, ensured.get("panelPasswordHash"))
        ingress = ensured.get("ingress") or {}
        port = int(ingress.get("port") or desired_port)
        effective_token = str(ingress.get("token") or token)
        path = m["onebot"].get("path", "/ws")
        cname = disc["container"]
        if inst.get("hostMode", "shared") == "shared":
            napcat.network_connect(network(iid), cname)
            target_host = container(iid)
        else:
            target_host = HOST_GATEWAY
        wait_until = time.time() + (12 if ensured.get("changed") or not ensured.get("was_running") else 3)
        while True:
            pre, detail = napcat.preflight_ws(cname, target_host, port, path)
            if pre is not False or time.time() >= wait_until:
                break
            time.sleep(1.0)
        if pre is False:
            raise QqError(
                "E_ONEBOT_UNREACHABLE",
                f"机器人程序还没准备好接收连接（{target_host}:{port}{path} 未通：{detail}）。请稍等几秒再试；如果仍失败，可在高级详情看日志。",
                {"preflight": detail, "target": f"ws://{target_host}:{port}{path}"},
            )
        url = f"ws://{target_host}:{port}{path}"
        bound = str(inst.get("account") or "")
        login_qq = str(login.get("qq") or "") if login.get("isLogin") else ""
        if login_qq:
            target_qq = login_qq
        elif bound:
            target_qq = bound
        else:
            qqs = [napcat.account_qq(f) for f in disc.get("files") or [] if napcat.account_qq(f)]
            if len(qqs) == 1:
                target_qq = qqs[0]
            else:
                raise QqError(
                    "E_NAPCAT_MULTI",
                    "检测到多个 QQ 的历史配置，请先用手机 QQ 扫码登录要用的 QQ 号，再点一键连接。",
                    {"accounts": qqs},
                )
        mig = napcat.migrate_entry(disc, target_qq, iid, url, effective_token)
        try:
            auto = napcat.set_auto_login(disc["configDir"], target_qq)
        except Exception:
            try:
                napcat.rollback_changes(mig.get("changes") or [])
            except Exception:
                pass
            raise
        changes = list(mig.get("changes") or [])
        if auto.get("changed"):
            changes.append({"path": auto["path"], "backup": auto["backup"]})
        napcat_was_running = bool(((disc.get("info") or {}).get("State") or {}).get("Running"))
        need_restart = bool(mig.get("changed")) or not napcat_was_running
        if need_restart:
            try:
                ok = napcat.restart(cname)
                if not ok:
                    raise QqError("E_NAPCAT", "QQ 连接服务重启后未在 20 秒内恢复运行")
            except Exception as e:
                try:
                    napcat.rollback_changes(changes)
                except Exception:
                    pass
                try:
                    napcat.restart(cname)
                except Exception:
                    pass
                raise QqError("E_NAPCAT", f"QQ 连接服务重启失败，已回滚设置：{e}")
        logged_in = bool(login.get("isLogin"))
        confirmed = _log_connected_hint(iid, seconds=6 if logged_in else 0)
        switched = bool(bound and bound != target_qq)
        inst["account"] = target_qq
        inst["autoPausedFor"] = ""
        migrated = len([c for c in mig["changes"] if os.path.basename(c["path"]) != f"onebot11_{target_qq}.json"])
        if logged_in:
            msg = (f"已接入 QQ {target_qq}，可以开始聊天了。" if confirmed
                   else f"已接入 QQ {target_qq}，正在等待连接建立（通常几秒内完成）。")
        else:
            msg = f"已配置好 QQ {target_qq}；请打开 NapCat 面板，用手机 QQ 扫码登录，登录后会自动接入。"
        save_state(st, "onebot-connect", "ok", target_qq)
        return {
            "instanceId": iid,
            "account": target_qq,
            "previousAccount": bound,
            "switched": switched,
            "url": url,
            "port": port,
            "adapterId": ingress.get("adapterId", ""),
            "adapterCreated": bool(ingress.get("created")),
            "adapterChanged": bool(adapter_changed),
            "adapterNotes": ensured.get("notes") or [],
            "accountCreated": bool(mig.get("created")),
            "migratedEntries": migrated,
            "autoLoginChanged": bool(auto.get("changed")),
            "napcatRestarted": bool(need_restart),
            "backup": os.path.basename(changes[0]["backup"]) if changes else "",
            "preflight": {"reachable": pre, "detail": detail},
            "confirmed": confirmed,
            "loggedIn": logged_in,
            "message": msg,
        }


def onebot_disconnect(iid):
    with locked():
        st = load_state()
        inst = _state_instance(st, iid)
        disc = napcat.discover(inst.get("napcatContainer"))
        login = napcat.login_status(disc["configDir"])
        qq, cfg_file = _resolve_account(disc, inst, login)
        if not cfg_file:
            if bound := str(inst.get("account") or ""):
                cfg_file, _ = napcat.ensure_account_file(disc, bound)
            else:
                raise QqError("E_NAPCAT_MULTI", "有多个 QQ 的历史配置且尚未绑定，请先扫码登录要用的 QQ 号后再断开。")
        res = napcat.remove_entry(cfg_file, iid)
        if res["removed"]:
            try:
                ok = napcat.restart(disc["container"])
                if not ok:
                    raise QqError("E_NAPCAT", "QQ 连接服务重启后未恢复运行")
            except Exception as e:
                try:
                    napcat.restore_backup(res["backup"], cfg_file)
                except Exception:
                    pass
                try:
                    napcat.restart(disc["container"])
                except Exception:
                    pass
                raise QqError("E_NAPCAT", f"QQ 连接服务重启失败，已还原设置：{e}")
        paused_for = (str(login.get("qq") or "") if login.get("isLogin") else "") or str(inst.get("account") or "")
        inst["autoPausedFor"] = paused_for
        save_state(st, "onebot-disconnect", "ok", iid)
        return {
            "instanceId": iid, "removed": res["removed"], "backup": os.path.basename(res["backup"]),
            "autoPausedFor": paused_for, "message": "已断开 QQ 连接；需要时可点一键接入重新连接。",
        }


def diag(instance_id=None):
    st = load_state()
    rc, comp, _ = run(["docker", "compose", "version"], timeout=8)
    out = {
        "compose": (comp or "").strip(),
        "stateRevision": st.get("revision", 0),
        "instances": list(st["instances"].keys()),
        "images": {},
        "backups": list_backups(instance_id) if instance_id else list_backups()[:10],
        "napcat": _napcat_global(),
        "lastOperation": st.get("lastOperation"),
    }
    for iid, inst in st["instances"].items():
        out["images"][iid] = {"image": inst.get("image"), "present": image_exists(inst.get("image")), "id": image_id(inst.get("image"))[:24]}
    if instance_id:
        np = out.get("napcat") if isinstance(out.get("napcat"), dict) else _napcat_global()
        out["instance"] = probe_instance(st, instance_id, np)
        out["napcat_entry"] = None
        try:
            inst = st["instances"][instance_id]
            disc = napcat.discover(inst.get("napcatContainer"))
            login = napcat.login_status(disc["configDir"])
            qq, f = _resolve_account(disc, inst, login)
            if f:
                data = napcat._load(f)
                ent = next((c for c in (data.get("network", {}).get("websocketClients") or []) if isinstance(c, dict) and c.get("name") == napcat.entry_name(instance_id)), None)
                if ent:
                    out["napcat_entry"] = {k: (("***" if k == "token" and v else v)) for k, v in ent.items()}
        except QqError:
            pass
    return out
