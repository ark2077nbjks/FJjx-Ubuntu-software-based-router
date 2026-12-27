"""后端清单注册表：内置 + 用户覆盖（P1 仅 AstrBot 清单）。"""
import copy
import glob
import json
import os
import re

from util import MANIFEST_DIR, USER_MANIFEST_DIR, INSTANCE_RE, QqError

BACKEND_RE = re.compile(r"^[a-z][a-z0-9-]{1,23}$")
TAG_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")
REPO_RE = re.compile(r"^[a-z0-9][a-z0-9._/-]{1,120}$")


def validate_manifest(m):
    if not isinstance(m, dict):
        raise QqError("E_MANIFEST", "清单不是对象")
    bid = m.get("id")
    if not isinstance(bid, str) or not BACKEND_RE.match(bid):
        raise QqError("E_MANIFEST", f"清单 id 不合法：{bid}")
    if not isinstance(m.get("name"), str) or not m["name"].strip():
        raise QqError("E_MANIFEST", "清单缺少 name")
    drv = m.get("driver")
    if drv is not None and (not isinstance(drv, str) or not re.match(r"^[a-z][a-z0-9_]{1,23}$", drv)):
        raise QqError("E_MANIFEST", f"清单 driver 不合法：{drv}")
    img = m.get("image")
    if not isinstance(img, dict):
        raise QqError("E_MANIFEST", "清单缺少 image")
    if not isinstance(img.get("repository"), str) or not REPO_RE.match(img["repository"]):
        raise QqError("E_MANIFEST", "镜像 repository 不合法")
    if not isinstance(img.get("tag"), str) or not TAG_RE.match(img["tag"]):
        raise QqError("E_MANIFEST", "镜像 tag 不合法")
    web = m.get("webui") or {}
    if not isinstance(web, dict) or not isinstance(web.get("port"), int):
        raise QqError("E_MANIFEST", "webui.port 不合法")
    ob = m.get("onebot") or {}
    if not isinstance(ob, dict) or not isinstance(ob.get("containerPort"), int):
        raise QqError("E_MANIFEST", "onebot.containerPort 不合法")
    if ob.get("hostMode", "shared") not in ("shared", "gateway"):
        raise QqError("E_MANIFEST", "onebot.hostMode 仅支持 shared/gateway")
    res = m.get("resources") or {}
    if not isinstance(res, dict) or not isinstance(res.get("memoryMb", 1024), int):
        raise QqError("E_MANIFEST", "resources.memoryMb 不合法")
    return m


def _load_dir(path):
    found = {}
    for f in sorted(glob.glob(os.path.join(path, "*.json"))):
        try:
            with open(f, "r", encoding="utf-8") as fh:
                m = validate_manifest(json.load(fh))
        except QqError:
            continue
        except Exception:
            continue
        m = copy.deepcopy(m)
        m["_source"] = "user" if path == USER_MANIFEST_DIR else "builtin"
        m["_file"] = f
        found[m["id"]] = m
    return found


def load_manifests():
    reg = {}
    reg.update(_load_dir(MANIFEST_DIR))
    reg.update(_load_dir(USER_MANIFEST_DIR))
    return reg


def get_manifest(backend_id):
    reg = load_manifests()
    m = reg.get(backend_id)
    if not m:
        raise QqError("E_NOT_FOUND", f"未找到后端清单：{backend_id}")
    return m


def list_public_manifests():
    out = []
    for m in load_manifests().values():
        pub = {k: v for k, v in m.items() if not k.startswith("_")}
        out.append(pub)
    return out


def image_ref(m, tag=None):
    repo = m["image"]["repository"]
    tg = tag or m["image"]["tag"]
    return f"{repo}:{tg}"


def fallback_image_ref(m, tag=None):
    repo = m["image"]["repository"]
    tg = tag or m["image"]["tag"]
    prefix = (m["image"].get("fallbackRegistryPrefix") or "").strip("/")
    return f"{prefix}/{repo}:{tg}" if prefix else ""


def validate_settings(m, params):
    if not isinstance(params, dict):
        raise QqError("E_BAD_ARG", "安装参数需要 JSON 对象")
    p = dict(params)
    iid = p.get("instanceId") or m["id"]
    if not isinstance(iid, str) or not INSTANCE_RE.match(iid):
        raise QqError("E_BAD_ARG", "实例名需为 2-24 位小写字母数字连字符，且以字母开头")
    tag = str(p.get("imageTag") or m["image"]["tag"])
    if not TAG_RE.match(tag):
        raise QqError("E_BAD_ARG", "镜像 tag 不合法")
    try:
        port = int(p.get("webuiPort") or m["webui"]["port"])
    except Exception:
        raise QqError("E_BAD_ARG", "webuiPort 需为整数")
    if not (1024 <= port <= 65535):
        raise QqError("E_BAD_ARG", "webuiPort 需在 1024-65535")
    try:
        mem = int(p.get("memoryMb") or m["resources"].get("memoryMb", 1024))
    except Exception:
        raise QqError("E_BAD_ARG", "memoryMb 需为整数")
    if not (256 <= mem <= 8192):
        raise QqError("E_BAD_ARG", "memoryMb 需在 256-8192")
    host_mode = p.get("hostMode") or m["onebot"].get("hostMode", "shared")
    if host_mode not in ("shared", "gateway"):
        raise QqError("E_BAD_ARG", "hostMode 仅支持 shared/gateway")
    return {
        "instanceId": iid,
        "backend": m["id"],
        "image": image_ref(m, tag),
        "imageTag": tag,
        "webuiPort": port,
        "memoryMb": mem,
        "hostMode": host_mode,
    }
