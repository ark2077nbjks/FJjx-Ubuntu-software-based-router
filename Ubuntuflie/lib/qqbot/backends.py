"""AstrBot 后端生命周期、状态、备份恢复、OneBot 接线；Compose 是唯一编排引擎。"""
import json
import os
import re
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
    sec[iid] = {"onebotToken": token}
    save_secrets(sec)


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


def summary_astrbot(data_dir):
    p = os.path.join(data_dir, "cmd_config.json")
    try:
        if not os.path.isfile(p) or os.path.getsize(p) > 2 * 1024 * 1024:
            return None
        # AstrBot 4.30.x 的 cmd_config.json 带 UTF-8 BOM。
        with open(p, "r", encoding="utf-8-sig") as f:
            d = json.load(f)
        if not isinstance(d, dict):
            return None
        providers = []
        for x in d.get("provider") or []:
            if isinstance(x, dict):
                providers.append({
                    "id": str(x.get("id") or ""),
                    "type": str(x.get("type") or ""),
                    "provider_type": str(x.get("provider_type") or ""),
                    "api_base": str(x.get("api_base") or ""),
                    "model": str(x.get("model") or x.get("model_name") or ""),
                })
        platforms = []
        for x in d.get("platform") or []:
            if isinstance(x, dict):
                platforms.append({
                    "id": str(x.get("id") or ""),
                    "type": str(x.get("type") or ""),
                    "enable": bool(x.get("enable")),
                })
        ps = d.get("provider_settings") if isinstance(d.get("provider_settings"), dict) else {}
        pls = d.get("platform_settings") if isinstance(d.get("platform_settings"), dict) else {}
        wl = pls.get("id_whitelist") if isinstance(pls.get("id_whitelist"), list) else []
        return {
            "kind": "astrbot-config",
            "configVersion": d.get("config_version"),
            "providers": providers[:20],
            "platforms": platforms[:20],
            "providerEnabled": bool(ps.get("enable", True)),
            "enableIdWhiteList": bool(pls.get("enable_id_white_list")),
            "whiteListCount": len(wl),
        }
    except Exception:
        return None


def _log_connected_hint(iid):
    rc, out, _ = run(["docker", "logs", "--tail", "120", container(iid)], timeout=8)
    if rc != 0:
        return False
    return bool(ONEBOT_URL_RE.search(clean_text(out)))


def probe_instance(st, iid):
    inst = _state_instance(st, iid)
    m = catalog.get_manifest(inst["backend"])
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
    onebot = {"configured": False, "connected": False, "confirmed": False, "target": "", "tokenSet": bool(token)}
    try:
        disc = napcat.discover(inst.get("napcatContainer"))
        f = napcat.select_file(disc, inst.get("account"))
        entry = napcat.status_entry(f, iid)
        onebot.update({
            "configured": entry["present"],
            "target": entry["target"],
            "enabled": entry.get("enabled", False),
            "connected": bool(entry["present"] and entry.get("enabled") and napcat.network_has(disc["container"], network(iid))),
        })
        target_host = container(iid) if inst.get("hostMode") == "shared" else HOST_GATEWAY
        pre, code = napcat.preflight_ws(disc["container"], target_host, m["onebot"]["containerPort"], m["onebot"].get("path", "/ws"))
        onebot["preflight"] = {"reachable": pre, "detail": code}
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
        "onebotToken": token,
        "summary": summary_astrbot(data_path(iid)),
        "summaryNote": "" if summary_astrbot(data_path(iid)) else "配置摘要待首次启动后生成；详细配置请在 AstrBot 面板查看",
    }


def _napcat_global():
    try:
        disc = napcat.discover()
        info = disc["info"]
        w = napcat.webui_info(disc["configDir"])
        return {
            "container": disc["container"],
            "running": bool(((info.get("State") or {}).get("Running"))),
            "status": ((info.get("State") or {}).get("Status")) or "",
            "webui": {"port": w["port"], "path": w["path"], "tokenSet": w["tokenSet"], "token": w["token"], "enable2FA": w["enable2FA"]} if w else None,
            "configDir": disc["configDir"],
            "accounts": [os.path.basename(x) for x in disc["files"]],
            "loginHint": "QQ 登录/扫码请在 NapCat 面板确认（当前日志曾提示待扫码）。",
        }
    except QqError as e:
        return {"container": "napcat", "running": False, "error": e.message}


def status(instance_id=None):
    st = load_state()
    if instance_id:
        insts = [probe_instance(st, instance_id)]
    else:
        insts = [probe_instance(st, i) for i in st["instances"].keys()]
    return {
        "instances": insts,
        "napcat": _napcat_global(),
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
                    nf = napcat.select_file(disc, inst.get("account"))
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
                    target_file = napcat.select_file(disc, inst.get("account"))
                    if os.path.basename(target_file) == nb[0]:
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


def onebot_connect(iid):
    with locked():
        st = load_state()
        inst = _state_instance(st, iid)
        m = catalog.get_manifest(inst["backend"])
        token = _token(iid)
        if not token:
            raise QqError("E_SECRET", "实例缺少 OneBot token，请重新安装或生成")
        disc = napcat.discover(inst.get("napcatContainer"))
        cfg_file = napcat.select_file(disc, inst.get("account"))
        cname = disc["container"]
        if inst.get("hostMode", "shared") == "shared":
            napcat.network_connect(network(iid), cname)
            target_host = container(iid)
        else:
            target_host = HOST_GATEWAY
        port = m["onebot"]["containerPort"]
        path = m["onebot"].get("path", "/ws")
        pre, detail = napcat.preflight_ws(cname, target_host, port, path)
        if pre is False:
            raise QqError(
                "E_ONEBOT_UNREACHABLE",
                f"从 NapCat 探测 AstrBot {target_host}:{port}{path} 未通（{detail}）。请先在 AstrBot 面板创建并启用 OneBot v11 机器人（主机 0.0.0.0、端口 {port}、token 与页面一致），再点连接；本次未修改 NapCat 配置。",
                {"preflight": detail, "target": f"ws://{target_host}:{port}{path}"},
            )
        url = f"ws://{target_host}:{port}{path}"
        res = napcat.put_entry(cfg_file, iid, url, token)
        try:
            ok = napcat.restart(cname)
            if not ok:
                raise QqError("E_NAPCAT", "NapCat 重启后未在 20 秒内恢复运行")
        except Exception as e:
            napcat.restore_backup(res["backup"], cfg_file)
            try:
                napcat.restart(cname)
            except Exception:
                pass
            raise QqError("E_NAPCAT", f"NapCat 重启失败，已回滚配置：{e}")
        confirmed = _log_connected_hint(iid)
        save_state(st, "onebot-connect", "ok", iid)
        return {
            "instanceId": iid,
            "url": url,
            "backup": os.path.basename(res["backup"]),
            "preflight": {"reachable": pre, "detail": detail},
            "confirmed": confirmed,
            "message": "已写入受管条目并重启 NapCat；" + ("AstrBot 日志已见适配器连接" if confirmed else "待 AstrBot 日志确认连接（请核对 token 与适配器是否启用）"),
        }


def onebot_disconnect(iid):
    with locked():
        st = load_state()
        inst = _state_instance(st, iid)
        disc = napcat.discover(inst.get("napcatContainer"))
        cfg_file = napcat.select_file(disc, inst.get("account"))
        res = napcat.remove_entry(cfg_file, iid)
        if res["removed"]:
            ok = napcat.restart(disc["container"])
            if not ok:
                raise QqError("E_NAPCAT", "NapCat 重启后未恢复；配置备份：" + os.path.basename(res["backup"]))
        save_state(st, "onebot-disconnect", "ok", iid)
        return {"instanceId": iid, "removed": res["removed"], "backup": os.path.basename(res["backup"])}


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
        out["instance"] = probe_instance(st, instance_id)
        out["napcat_entry"] = None
        try:
            disc = napcat.discover(st["instances"][instance_id].get("napcatContainer"))
            f = napcat.select_file(disc, st["instances"][instance_id].get("account"))
            data = napcat._load(f)
            ent = next((c for c in (data.get("network", {}).get("websocketClients") or []) if isinstance(c, dict) and c.get("name") == napcat.entry_name(instance_id)), None)
            if ent:
                out["napcat_entry"] = {k: (("***" if k == "token" and v else v)) for k, v in ent.items()}
        except QqError:
            pass
    return out
