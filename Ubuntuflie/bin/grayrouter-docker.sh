#!/usr/bin/env bash
# ============================================================
#  grayrouter-docker.sh —— Docker 只读/生命周期/自定义容器管理（root ctl 或面板账号直连）
#    用法：
#      grayrouter-docker.sh overview
#      grayrouter-docker.sh logs <name> [lines]
#      grayrouter-docker.sh action <name> <start|stop|restart>
#      grayrouter-docker.sh remove <name>
#      grayrouter-docker.sh create <base64url(JSON)>
#      grayrouter-docker.sh image-rm <repo:tag|id>
#      grayrouter-docker.sh pull <image>          # 面板 SSH 直连，不经 ctl（避免 30s ctl 超时）
#    输出：单行紧凑 JSON {"ok":bool,"code":"...","message":"...","data":{...}}
#      总长 ≤60KiB（ctl 通过环境变量回传，Linux 单环境变量上限约 128KiB）。
#    不重启 dockerd、不 prune、不删 volume；只操作被点名的容器/镜像。
# ============================================================
exec /usr/bin/python3 - "$@" <<'PY'
import base64
import binascii
import json
import re
import subprocess
import sys

LIMIT_BYTES = 60000
LOG_BYTES = 32768
NAME_RE = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$")
IMAGE_RE = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9._/:@-]{0,200}$")
IMAGE_RM_RE = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_.:/-]{0,200}$")
TOKEN_RE = re.compile(r"^[A-Za-z0-9_-]{16,6000}$")
PORT_RE = re.compile(r"^(\d{1,5}):(\d{1,5})(/(tcp|udp))?$")
ENV_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$")
ANSI_RE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)")

try:
    sys.stdout.reconfigure(encoding="utf-8")
except Exception:
    pass


class DockerError(Exception):
    def __init__(self, code, message, data=None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.data = data or {}


def clean_summary(text, limit=300):
    text = ANSI_RE.sub("", text or "")
    text = text.replace("\x00", "").replace("\r\n", "\n").replace("\r", "\n")
    text = "".join(ch for ch in text if ch == "\n" or ch == "\t" or ord(ch) >= 32)
    text = " ".join(text.split())
    if len(text) > limit:
        text = text[: limit - 1] + "…"
    return text


def clip(text, limit=300):
    return clean_summary(text, limit)


def emit(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")


def run_docker(args, timeout=20):
    try:
        return subprocess.run(
            ["docker", *args],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            stdin=subprocess.DEVNULL,
            timeout=timeout,
        )
    except FileNotFoundError:
        raise DockerError("E_DOCKER", "未找到 docker 命令")
    except PermissionError:
        raise DockerError("E_DOCKER_PERM", "没有执行 docker 的权限")
    except subprocess.TimeoutExpired:
        raise DockerError("E_TIMEOUT", "Docker 命令超时：docker " + (args[0] if args else ""))


def proc_text(p):
    return (p.stderr or p.stdout or "").strip()


def base_error(p, prefix):
    text = proc_text(p)
    low = text.lower()
    if "permission denied" in low and ("docker" in low or "socket" in low):
        return DockerError("E_DOCKER_PERM", clip(prefix + "：无权访问 Docker（面板账号需在 docker 组）"))
    if ("cannot connect to the docker daemon" in low or "is the docker daemon running" in low
            or "error during connect" in low or "connection refused" in low):
        return DockerError("E_DOCKER", clip(prefix + "：Docker 服务未运行或连接失败"))
    return None


def no_such(text):
    low = (text or "").lower()
    return ("no such container" in low or "no such object" in low or "no such image" in low)


def raise_for(p, prefix, default_code="E_DOCKER", mapping=None):
    err = base_error(p, prefix)
    if err:
        raise err
    text = proc_text(p)
    low = text.lower()
    if no_such(text):
        raise DockerError("E_NOT_FOUND", clip(prefix + "：" + (clean_summary(text) or "对象不存在")))
    for needle, code, msg in mapping or ():
        if needle in low:
            raise DockerError(code, clip(prefix + "：" + msg))
    raise DockerError(default_code, clip(prefix + "：" + (clean_summary(text) or ("退出码 %d" % p.returncode))))


def container_exists(name):
    p = run_docker(["container", "inspect", "--format", "{{.Name}}", name], timeout=10)
    if p.returncode == 0:
        return True
    if no_such(proc_text(p)):
        return False
    raise_for(p, "读取容器失败")


def image_exists(image):
    p = run_docker(["image", "inspect", "--format", "{{.Id}}", image], timeout=10)
    if p.returncode == 0:
        return True
    if no_such(proc_text(p)):
        return False
    raise_for(p, "读取镜像失败")


def check_name(name):
    if not NAME_RE.fullmatch(name or ""):
        raise DockerError("E_BAD_ARG", "容器名不合法（字母数字开头，允许 _ . -，共 1–64 位）")


def check_image(image):
    if not IMAGE_RE.fullmatch(image or ""):
        raise DockerError("E_BAD_ARG", "镜像名不合法（字母数字开头，允许 . _ / : @ -，最长 201 位）")


def cmd_overview(args):
    if args:
        raise DockerError("E_BAD_ARG", "overview 不接受参数")
    ps = run_docker(["ps", "-a", "--format", "{{json .}}"], timeout=20)
    if ps.returncode != 0:
        raise_for(ps, "读取容器列表失败")
    entries = []
    for line in ps.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if isinstance(obj, dict):
            entries.append(obj)
    entries.sort(key=lambda e: (0 if str(e.get("State", "")).lower() == "running" else 1,
                                str(e.get("Names", "")).lower()))
    total_containers = len(entries)
    truncated = total_containers > 80
    selected = entries[:80]

    ids = []
    for e in selected:
        cid = str(e.get("ID") or "")
        if cid:
            ids.append(cid)
    inspects = []
    if ids:
        p = run_docker(["container", "inspect", *ids], timeout=25)
        if p.returncode == 0:
            try:
                inspects = json.loads(p.stdout)
            except Exception:
                inspects = []
        else:
            if base_error(p, "读取容器详情失败"):
                raise base_error(p, "读取容器详情失败")
            for cid in ids:
                q = run_docker(["container", "inspect", cid], timeout=10)
                if q.returncode == 0:
                    try:
                        inspects.extend(json.loads(q.stdout))
                    except Exception:
                        pass
                elif not no_such(proc_text(q)):
                    raise_for(q, "读取容器详情失败")
    by_short = {}
    for ins in inspects if isinstance(inspects, list) else []:
        if isinstance(ins, dict):
            full_id = str(ins.get("Id") or "")
            if full_id:
                by_short[full_id[:12].lower()] = ins

    containers = []
    for e in selected:
        short_id = str(e.get("ID") or "")
        ins = by_short.get(short_id.lower(), {})
        cstate = ins.get("State") if isinstance(ins.get("State"), dict) else {}
        st = str(cstate.get("Status") or e.get("State") or "unknown")
        running = bool(cstate.get("Running")) if "Running" in cstate else (st == "running")
        name = str(ins.get("Name") or e.get("Names") or "").lstrip("/")
        if not name:
            name = short_id
        cfg = ins.get("Config") if isinstance(ins.get("Config"), dict) else {}
        host = ins.get("HostConfig") if isinstance(ins.get("HostConfig"), dict) else {}
        labels = cfg.get("Labels") if isinstance(cfg.get("Labels"), dict) else {}
        rp = host.get("RestartPolicy") if isinstance(host.get("RestartPolicy"), dict) else {}
        restart = str(rp.get("Name") or "no")
        network = str(host.get("NetworkMode") or "")
        image = str(e.get("Image") or cfg.get("Image") or "")

        ports = []
        bindings = host.get("PortBindings") if isinstance(host.get("PortBindings"), dict) else {}
        for cport in sorted(bindings):
            blist = bindings.get(cport) or []
            if not isinstance(blist, list) or not blist:
                continue
            for b in blist:
                if not isinstance(b, dict):
                    continue
                hp = str(b.get("HostPort") or "")
                if not hp:
                    continue
                ip = str(b.get("HostIp") or "")
                if ip == "":
                    ip = "0.0.0.0"
                ports.append("%s:%s->%s" % (ip, hp, cport))
        if len(ports) > 20:
            ports = ports[:20]
            truncated = True

        mounts = []
        raw_mounts = ins.get("Mounts") if isinstance(ins.get("Mounts"), list) else []
        for m in raw_mounts:
            if not isinstance(m, dict):
                continue
            mounts.append({
                "type": str(m.get("Type") or ""),
                "source": str(m.get("Source") or ""),
                "destination": str(m.get("Destination") or ""),
                "rw": bool(m.get("RW", True)),
            })
        if len(mounts) > 20:
            mounts = mounts[:20]
            truncated = True

        containers.append({
            "name": name,
            "image": image,
            "state": st,
            "status": str(e.get("Status") or st),
            "running": running,
            "restartPolicy": restart,
            "networkMode": network,
            "ports": ports,
            "mounts": mounts,
            "managed": labels.get("grayrouter.managed") == "1",
        })

    iproc = run_docker(["images", "--format", "{{json .}}"], timeout=20)
    if iproc.returncode != 0:
        raise_for(iproc, "读取镜像列表失败")
    images = []
    for line in iproc.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if not isinstance(obj, dict):
            continue
        images.append({
            "repository": str(obj.get("Repository") or ""),
            "tag": str(obj.get("Tag") or ""),
            "id": str(obj.get("ID") or ""),
            "size": str(obj.get("Size") or ""),
        })
    images.sort(key=lambda x: (x["repository"].lower(), x["tag"].lower(), x["id"]))
    if len(images) > 100:
        images = images[:100]
        truncated = True

    dproc = run_docker(["system", "df", "--format", "{{json .}}"], timeout=20)
    if dproc.returncode != 0:
        raise_for(dproc, "读取 Docker 磁盘统计失败")
    disk = []
    for line in dproc.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if not isinstance(obj, dict):
            continue
        disk.append({
            "type": str(obj.get("Type") or ""),
            "totalCount": str(obj.get("TotalCount") or ""),
            "active": str(obj.get("Active") or ""),
            "size": str(obj.get("Size") or ""),
            "reclaimable": str(obj.get("Reclaimable") or ""),
        })

    data = {
        "containers": containers,
        "images": images,
        "disk": disk,
        "truncated": truncated,
    }
    result = {"ok": True, "code": "OK", "message": "", "data": data}
    # 硬性控制在 60KiB 以内：依次丢镜像尾部、容器尾部、挂载明细。
    while len(json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode("utf-8")) > LIMIT_BYTES:
        if data["images"]:
            data["images"].pop()
            data["truncated"] = True
        elif len(data["containers"]) > 1:
            data["containers"].pop()
            data["truncated"] = True
        else:
            changed = False
            for c in reversed(data["containers"]):
                if c["mounts"]:
                    c["mounts"] = c["mounts"][:-1]
                    data["truncated"] = True
                    changed = True
                    if len(json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode("utf-8")) <= LIMIT_BYTES:
                        break
            if not changed:
                break
    return data


def sanitize_log_text(text):
    text = ANSI_RE.sub("", text or "")
    text = text.replace("\x00", "").replace("\r\n", "\n").replace("\r", "\n")
    text = "".join(ch for ch in text if ch in "\n\t" or ord(ch) >= 32)
    raw = text.encode("utf-8")
    cut = len(raw) > LOG_BYTES
    if cut:
        raw = raw[-LOG_BYTES:]
        text = raw.decode("utf-8", "ignore")
    return text, cut


def cmd_logs(args):
    if len(args) not in (1, 2):
        raise DockerError("E_BAD_ARG", "用法：logs <name> [lines]")
    name = args[0]
    check_name(name)
    lines = 100
    if len(args) == 2:
        if not re.fullmatch(r"[0-9]{1,3}", args[1]):
            raise DockerError("E_BAD_ARG", "行数需为 1–500 的整数")
        lines = int(args[1])
        if lines < 1 or lines > 500:
            raise DockerError("E_BAD_ARG", "行数需为 1–500 的整数")
    if not container_exists(name):
        raise DockerError("E_NOT_FOUND", "容器不存在：" + name)
    p = run_docker(["logs", "--tail", str(lines), "--timestamps", name], timeout=20)
    if p.returncode != 0:
        raise_for(p, "读取容器日志失败")
    text = p.stdout or ""
    if p.stderr:
        text = (text + ("\n" if text and not text.endswith("\n") else "") + p.stderr)
    text, cut = sanitize_log_text(text)
    data = {"name": name, "lines": lines, "text": text, "truncated": cut}
    result = {"ok": True, "code": "OK", "message": "", "data": data}
    while len(json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode("utf-8")) > LIMIT_BYTES:
        b = data["text"].encode("utf-8")
        if not b:
            break
        data["text"] = b[len(b) // 4:].decode("utf-8", "ignore")
        data["truncated"] = True
    return data


def cmd_action(args):
    if len(args) != 2:
        raise DockerError("E_BAD_ARG", "用法：action <name> <start|stop|restart>")
    name, action = args
    check_name(name)
    if action not in ("start", "stop", "restart"):
        raise DockerError("E_BAD_ARG", "动作只能是 start / stop / restart")
    if not container_exists(name):
        raise DockerError("E_NOT_FOUND", "容器不存在：" + name)
    if action == "stop":
        dargs = ["stop", "-t", "10", name]
    elif action == "restart":
        dargs = ["restart", "-t", "10", name]
    else:
        dargs = ["start", name]
    p = run_docker(dargs, timeout=35)
    if p.returncode != 0:
        raise_for(p, "容器 %s 失败" % action)
    return {"name": name, "action": action}


def cmd_remove(args):
    if len(args) != 1:
        raise DockerError("E_BAD_ARG", "用法：remove <name>")
    name = args[0]
    check_name(name)
    p = run_docker(["container", "inspect", "--format", "{{.State.Running}}", name], timeout=10)
    if p.returncode != 0:
        if no_such(proc_text(p)):
            raise DockerError("E_NOT_FOUND", "容器不存在：" + name)
        raise_for(p, "读取容器状态失败")
    if p.stdout.strip().lower() == "true":
        raise DockerError("E_STATE", "容器正在运行，先停止再删除：" + name)
    q = run_docker(["rm", name], timeout=20)
    if q.returncode != 0:
        raise_for(q, "删除容器失败", mapping=[
            ("is running", "E_STATE", "容器正在运行，先停止再删除"),
            ("conflict", "E_STATE", "容器正在运行，先停止再删除"),
        ])
    return {"name": name}


def parse_ports(value):
    if not isinstance(value, list):
        raise DockerError("E_BAD_ARG", "ports 必须是数组")
    if len(value) > 20:
        raise DockerError("E_BAD_ARG", "端口映射最多 20 条")
    out = []
    seen = set()
    for item in value:
        if not isinstance(item, str):
            raise DockerError("E_BAD_ARG", "端口映射必须是字符串")
        item = item.strip()
        if not item or len(item) > 32 or not PORT_RE.fullmatch(item):
            raise DockerError("E_BAD_ARG", "端口映射格式应为 主机端口:容器端口[/tcp|/udp]：" + clip(item, 40))
        m = PORT_RE.fullmatch(item)
        hp, cp = int(m.group(1)), int(m.group(2))
        if not (1 <= hp <= 65535 and 1 <= cp <= 65535):
            raise DockerError("E_BAD_ARG", "端口超出 1–65535：" + item)
        if item in seen:
            raise DockerError("E_BAD_ARG", "端口映射重复：" + item)
        seen.add(item)
        out.append(item)
    return out


def parse_env(value):
    if not isinstance(value, list):
        raise DockerError("E_BAD_ARG", "env 必须是数组")
    if len(value) > 30:
        raise DockerError("E_BAD_ARG", "环境变量最多 30 条")
    out = []
    for item in value:
        if not isinstance(item, str) or not ENV_RE.fullmatch(item) or len(item) > 512 or "\x00" in item or "\n" in item:
            raise DockerError("E_BAD_ARG", "环境变量格式应为 KEY=VALUE：" + clip(str(item), 40))
        out.append(item)
    return out


def parse_volumes(value):
    if not isinstance(value, list):
        raise DockerError("E_BAD_ARG", "volumes 必须是数组")
    if len(value) > 20:
        raise DockerError("E_BAD_ARG", "目录挂载最多 20 条")
    out = []
    for item in value:
        if not isinstance(item, str) or "\x00" in item or "\n" in item or len(item) > 400:
            raise DockerError("E_BAD_ARG", "挂载路径不合法")
        parts = item.split(":")
        if len(parts) not in (2, 3):
            raise DockerError("E_BAD_ARG", "挂载格式应为 主机目录:容器目录[:ro]：" + clip(item, 60))
        src, dst = parts[0], parts[1]
        mode = parts[2] if len(parts) == 3 else ""
        if mode not in ("", "ro", "rw"):
            raise DockerError("E_BAD_ARG", "挂载选项只允许 ro / rw：" + clip(item, 60))
        if not src.startswith("/") or not dst.startswith("/"):
            raise DockerError("E_BAD_ARG", "挂载的主机目录和容器目录都要用绝对路径：" + clip(item, 60))
        if ".." in src.split("/") or ".." in dst.split("/"):
            raise DockerError("E_BAD_ARG", "挂载路径不允许包含 ..：" + clip(item, 60))
        out.append(item)
    return out


def parse_create_payload(token):
    if " " in token:
        raise DockerError("E_BAD_ARG", "create 参数只能是单个 base64url 串")
    check = token.strip()
    if not TOKEN_RE.fullmatch(check):
        raise DockerError("E_BAD_ARG", "create 参数编码不合法")
    pad = "=" * (-len(check) % 4)
    try:
        raw = base64.urlsafe_b64decode(check + pad)
    except (binascii.Error, ValueError):
        raise DockerError("E_BAD_ARG", "create 参数 base64 解码失败")
    if len(raw) > 4096:
        raise DockerError("E_BAD_ARG", "新建配置超过 4096 字节")
    try:
        obj = json.loads(raw.decode("utf-8"))
    except Exception:
        raise DockerError("E_BAD_ARG", "新建配置不是合法 UTF-8 JSON")
    if not isinstance(obj, dict):
        raise DockerError("E_BAD_ARG", "新建配置必须是 JSON 对象")

    allowed = {"v", "name", "image", "restart", "network", "ports", "env", "volumes", "start"}
    unknown = sorted(set(obj) - allowed)
    if unknown:
        raise DockerError("E_BAD_ARG", "未知字段：" + ", ".join(unknown))
    if obj.get("v") != 1 or type(obj.get("v")) is not int:
        raise DockerError("E_BAD_ARG", "配置版本 v 必须为 1")
    name = obj.get("name")
    image = obj.get("image")
    if not isinstance(name, str) or not isinstance(image, str):
        raise DockerError("E_BAD_ARG", "name / image 必须是字符串")
    check_name(name)
    check_image(image)
    restart = obj.get("restart", "unless-stopped")
    if restart not in ("no", "unless-stopped", "always"):
        raise DockerError("E_BAD_ARG", "重启策略只支持 no / unless-stopped / always")
    network = obj.get("network", "bridge")
    if network not in ("bridge", "host"):
        raise DockerError("E_BAD_ARG", "网络模式只支持 bridge / host")
    ports = parse_ports(obj.get("ports", []))
    env = parse_env(obj.get("env", []))
    volumes = parse_volumes(obj.get("volumes", []))
    start = obj.get("start", True)
    if type(start) is not bool:
        raise DockerError("E_BAD_ARG", "start 必须是布尔值")
    if network == "host" and ports:
        raise DockerError("E_BAD_ARG", "host 网络模式不使用端口映射，ports 需为空")
    return name, image, restart, network, ports, env, volumes, start


def cmd_create(args):
    if len(args) != 1:
        raise DockerError("E_BAD_ARG", "用法：create <base64url>")
    name, image, restart, network, ports, env, volumes, start = parse_create_payload(args[0])
    if container_exists(name):
        raise DockerError("E_NAME_EXISTS", "容器名已存在：" + name)
    if not image_exists(image):
        raise DockerError("E_NOT_FOUND", "本地没有镜像，请先拉取：" + image)
    dargs = ["create", "--name", name, "--label", "grayrouter.managed=1",
             "--restart", restart, "--network", network, "--pull", "never"]
    for item in ports:
        dargs.extend(["-p", item])
    for item in env:
        dargs.extend(["-e", item])
    for item in volumes:
        dargs.extend(["-v", item])
    dargs.append(image)
    p = run_docker(dargs, timeout=30)
    if p.returncode != 0:
        raise_for(p, "创建容器失败", mapping=[
            ("already in use", "E_NAME_EXISTS", "容器名已存在：" + name),
            ("conflict", "E_NAME_EXISTS", "容器名已存在：" + name),
            ("no such image", "E_NOT_FOUND", "本地没有镜像：" + image),
        ])
    if start:
        q = run_docker(["start", name], timeout=30)
        if q.returncode != 0:
            err = base_error(q, "启动容器失败")
            msg = err.message if err else "启动容器失败：" + (clean_summary(proc_text(q)) or ("退出码 %d" % q.returncode))
            raise DockerError("E_START_FAILED", clip("容器 %s 已创建，但%s" % (name, msg), 300), {"name": name})
        return {"name": name, "state": "running"}
    return {"name": name, "state": "created"}


def cmd_image_rm(args):
    if len(args) != 1:
        raise DockerError("E_BAD_ARG", "用法：image-rm <repo:tag|id>")
    ref = args[0].strip()
    if not IMAGE_RM_RE.fullmatch(ref):
        raise DockerError("E_BAD_ARG", "镜像引用不合法：" + clip(ref, 60))
    p = run_docker(["image", "rm", ref], timeout=30)
    if p.returncode != 0:
        raise_for(p, "删除镜像失败", mapping=[
            ("is being used", "E_IN_USE", "镜像正被容器使用：" + ref),
            ("conflict", "E_IN_USE", "镜像正被容器使用或存在多个标签：" + ref),
            ("must be forced", "E_IN_USE", "镜像被多个标签引用，先删除其余标签：" + ref),
            ("referenced in multiple", "E_IN_USE", "镜像被多个标签引用：" + ref),
        ])
    return {"image": ref}


def cmd_pull(args):
    if len(args) != 1:
        raise DockerError("E_BAD_ARG", "用法：pull <image>")
    image = args[0].strip()
    check_image(image)
    p = run_docker(["pull", image], timeout=None)
    if p.returncode != 0:
        raise_for(p, "镜像拉取失败", default_code="E_PULL_FAILED")
    return {"image": image}


def main():
    argv = sys.argv[1:]
    if not argv:
        raise DockerError("E_BAD_ARG", "缺少子命令")
    cmd, args = argv[0], argv[1:]
    if cmd == "overview":
        data = cmd_overview(args)
    elif cmd == "logs":
        data = cmd_logs(args)
    elif cmd == "action":
        data = cmd_action(args)
    elif cmd == "remove":
        data = cmd_remove(args)
    elif cmd == "create":
        data = cmd_create(args)
    elif cmd == "image-rm":
        data = cmd_image_rm(args)
    elif cmd == "pull":
        data = cmd_pull(args)
    else:
        raise DockerError("E_BAD_ARG", "不认识的子命令：" + clip(cmd, 40))
    emit({"ok": True, "code": "OK", "message": "", "data": data})
    return 0


if __name__ == "__main__":
    try:
        code = main()
    except DockerError as e:
        emit({"ok": False, "code": e.code, "message": clip(e.message, 300), "data": e.data})
        code = 1
    except Exception as e:
        emit({"ok": False, "code": "E_DOCKER", "message": clip("Docker 脚本内部错误：" + str(e), 300), "data": {}})
        code = 1
    sys.exit(code)
PY
