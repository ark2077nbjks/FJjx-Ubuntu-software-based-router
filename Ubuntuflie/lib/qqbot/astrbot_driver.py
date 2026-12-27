"""AstrBot 后端驱动：OneBot 入口补齐/复用、名单（QQ/群号）映射、通用摘要 sections。
核心不出现 AstrBot 字段；未来新增框架只需同级新增 <driver>_driver.py 并在清单写 driver。"""
import copy
import hashlib
import json
import os
import secrets
import string

QUAL_PLATFORM = "aiocqhttp"
DEFAULT_ADAPTER_ID = "grayrouter-onebot"
ADMIN_PLACEHOLDER = "astrbot"
LOCAL_HOSTS = ("0.0.0.0", "::", "[::]")
PBKDF2_ITERATIONS = 600000


def config_path(data_dir):
    return os.path.join(data_dir, "cmd_config.json")


def read_config(data_dir):
    p = config_path(data_dir)
    try:
        if not os.path.isfile(p) or os.path.getsize(p) > 2 * 1024 * 1024:
            return None
        # AstrBot 4.30.x 的 cmd_config.json 带 UTF-8 BOM。
        with open(p, "r", encoding="utf-8-sig") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else None
    except Exception:
        return None


def generate_panel_password():
    """按 AstrBot 面板密码策略生成 24 位强密码（含大小写字母与数字）。"""
    alphabet = string.ascii_letters + string.digits
    chars = [
        secrets.choice(string.ascii_uppercase),
        secrets.choice(string.ascii_lowercase),
        secrets.choice(string.digits),
        *(secrets.choice(alphabet) for _ in range(21)),
    ]
    secrets.SystemRandom().shuffle(chars)
    return "".join(chars)


def panel_info(cfg):
    """只读面板账号与当前口令摘要（不读明文）；摘要用于确认本机保存的密码是否仍有效。"""
    dash = cfg.get("dashboard") if isinstance(cfg, dict) and isinstance(cfg.get("dashboard"), dict) else {}
    pbkdf2 = str(dash.get("pbkdf2_password") or "")
    legacy = str(dash.get("password") or "")
    return {
        "username": str(dash.get("username") or ADMIN_PLACEHOLDER),
        "hash": pbkdf2 or legacy,
        "hasPassword": bool(pbkdf2 or legacy),
        "changeRequired": bool(dash.get("password_change_required")),
    }


def set_panel_password(cfg, raw_password):
    """写入 AstrBot PBKDF2 主口令与旧版 MD5 兼容值，关闭首次强制改密标记。"""
    if not isinstance(raw_password, str) or len(raw_password) < 8:
        raise ValueError("panel password must be at least 8 characters")
    new = copy.deepcopy(cfg)
    dash = new.get("dashboard") if isinstance(new.get("dashboard"), dict) else {}
    dash = dict(dash)
    salt = os.urandom(16).hex()
    dk = hashlib.pbkdf2_hmac("sha256", raw_password.encode("utf-8"), bytes.fromhex(salt), PBKDF2_ITERATIONS).hex()
    pbkdf2 = f"pbkdf2_sha256${PBKDF2_ITERATIONS}${salt}${dk}"
    dash["password"] = hashlib.md5(raw_password.encode("utf-8")).hexdigest()
    dash["pbkdf2_password"] = pbkdf2
    dash["password_storage_upgraded"] = True
    dash["password_change_required"] = False
    dash["username"] = str(dash.get("username") or ADMIN_PLACEHOLDER)
    new["dashboard"] = dash
    return {"config": new, "changed": new != cfg, "username": dash["username"], "hash": pbkdf2}


def _platforms(cfg):
    arr = cfg.get("platform") if isinstance(cfg, dict) else None
    return arr if isinstance(arr, list) else []


def _valid_id(value):
    return isinstance(value, str) and bool(value) and ":" not in value and "!" not in value


def _unique_id(cfg, base):
    used = {str(x.get("id") or "") for x in _platforms(cfg) if isinstance(x, dict)}
    if base not in used:
        return base
    n = 2
    while f"{base}-{n}" in used:
        n += 1
    return f"{base}-{n}"


def _port(value, default=None):
    try:
        n = int(value)
    except Exception:
        return default
    return n if 1 <= n <= 65535 else default


def find_adapter(cfg):
    """只读：定位 AstrBot 的 aiocqhttp 适配器（优先已启用的第一个）。"""
    entries = []
    for i, x in enumerate(_platforms(cfg)):
        if isinstance(x, dict) and str(x.get("type") or "") == QUAL_PLATFORM:
            entries.append((i, x))
    if not entries:
        return {
            "found": False, "adapterId": DEFAULT_ADAPTER_ID, "host": "", "port": None,
            "token": "", "enabled": False, "hostOK": False, "validId": False, "multiple": 0,
        }
    idx, ent = next(((i, x) for i, x in entries if x.get("enable")), entries[0])
    aid = ent.get("id")
    raw_host = str(ent.get("ws_reverse_host") or "")
    return {
        "found": True,
        "adapterId": aid if _valid_id(aid) else DEFAULT_ADAPTER_ID,
        "host": raw_host,
        "port": _port(ent.get("ws_reverse_port")),
        "token": str(ent.get("ws_reverse_token") or ""),
        "enabled": bool(ent.get("enable")),
        "hostOK": raw_host in LOCAL_HOSTS,
        "validId": _valid_id(aid),
        "multiple": len(entries),
    }


def ensure_adapter(cfg, desired_host="0.0.0.0", desired_port=6199, desired_token="", force_port=False):
    """确保存在可用的 aiocqhttp 反向 WS 适配器：无则按默认模板创建，有则沿用并修正不可达/停用项。"""
    new = copy.deepcopy(cfg)
    notes = []
    info = find_adapter(cfg)
    if not info["found"]:
        aid = _unique_id(new, DEFAULT_ADAPTER_ID)
        ent = {
            "id": aid,
            "type": QUAL_PLATFORM,
            "enable": True,
            "ws_reverse_host": desired_host,
            "ws_reverse_port": int(desired_port),
            "ws_reverse_token": desired_token or "",
        }
        new.setdefault("platform", [])
        if not isinstance(new["platform"], list):
            new["platform"] = []
        new["platform"].append(ent)
        notes.append("已自动创建 OneBot 适配器")
        ingress = {
            "found": True, "adapterId": aid, "host": desired_host, "port": int(desired_port),
            "token": desired_token or "", "enabled": True, "hostOK": True, "multiple": 0,
            "source": "created", "created": True,
        }
        return {"config": new, "changed": True, "ingress": ingress, "notes": notes}

    platforms = _platforms(new)
    idx = None
    for i, x in enumerate(platforms):
        if isinstance(x, dict) and str(x.get("type") or "") == QUAL_PLATFORM:
            if x.get("enable"):
                idx = i
                break
            if idx is None:
                idx = i
    ent = platforms[idx]
    changed = False
    if not _valid_id(ent.get("id")):
        ent["id"] = _unique_id(new, DEFAULT_ADAPTER_ID)
        notes.append("已补齐适配器标识")
        changed = True
    if ent.get("enable") is not True:
        ent["enable"] = True
        notes.append("已启用原 OneBot 适配器")
        changed = True
    if str(ent.get("ws_reverse_host") or "") not in LOCAL_HOSTS:
        ent["ws_reverse_host"] = desired_host
        notes.append("已把适配器监听地址修正为可被 NapCat 访问")
        changed = True
    cur_port = _port(ent.get("ws_reverse_port"))
    if force_port and cur_port != int(desired_port):
        ent["ws_reverse_port"] = int(desired_port)
        notes.append("已把适配器端口对齐为网关映射端口")
        changed = True
    elif cur_port is None:
        cur_port = int(desired_port)
        ent["ws_reverse_port"] = cur_port
        notes.append("已补齐适配器端口")
        changed = True
    if not str(ent.get("ws_reverse_token") or "") and desired_token:
        ent["ws_reverse_token"] = desired_token
        notes.append("已为原适配器补上 token")
        changed = True
    ingress = {
        "found": True,
        "adapterId": str(ent.get("id")),
        "host": str(ent.get("ws_reverse_host") or desired_host),
        "port": cur_port,
        "token": str(ent.get("ws_reverse_token") or ""),
        "enabled": True,
        "hostOK": True,
        "multiple": info["multiple"],
        "source": "existing",
        "created": False,
    }
    if not changed:
        notes.append("沿用已有 OneBot 适配器")
    return {"config": new, "changed": changed, "ingress": ingress, "notes": notes}


def _digits(values):
    out = []
    for v in values if isinstance(values, list) else []:
        s = str(v).strip()
        if s.isdigit() and s not in out:
            out.append(s)
    return out


def _parse_access(cfg, adapter_id):
    admins_raw = cfg.get("admins_id") if isinstance(cfg.get("admins_id"), list) else []
    admins, admin_other = [], []
    for x in admins_raw:
        s = str(x).strip()
        if not s or s == ADMIN_PLACEHOLDER:
            continue
        if s.isdigit():
            if s not in admins:
                admins.append(s)
        elif s not in admin_other:
            admin_other.append(s)
    ps = cfg.get("platform_settings") if isinstance(cfg.get("platform_settings"), dict) else {}
    wl = ps.get("id_whitelist") if isinstance(ps.get("id_whitelist"), list) else []
    private, groups, other = [], [], []
    for raw in wl:
        item = str(raw).strip()
        if not item:
            continue
        if item.isdigit():
            if item not in groups:
                groups.append(item)
            continue
        parts = item.split(":")
        if len(parts) == 3 and parts[0] == adapter_id and parts[2].isdigit():
            if parts[1] == "FriendMessage":
                if parts[2] not in private:
                    private.append(parts[2])
                continue
            if parts[1] == "GroupMessage":
                if parts[2] not in groups:
                    groups.append(parts[2])
                continue
        if raw not in other:
            other.append(raw)
    bl = ps.get("id_blacklist") if isinstance(ps.get("id_blacklist"), list) else []
    return {
        "admins": admins, "admin_other": admin_other, "private": private, "groups": groups,
        "other": other, "blacklistCount": len(bl),
        "whiteListEnabled": bool(ps.get("enable_id_white_list", True)),
    }


def build_access(cfg):
    info = find_adapter(cfg)
    aid = info["adapterId"]
    parsed = _parse_access(cfg, aid)
    return {
        "title": "谁可以和机器人聊天",
        "description": "直接填 QQ 号，一行一个或用逗号分隔；留空表示不限制。",
        "saveLabel": "保存并生效",
        "saveHint": "保存后会自动重启机器人程序一次（约几秒）。",
        "adapterId": aid,
        "adminUnset": not parsed["admins"],
        "unknownWhitelistCount": len(parsed["other"]),
        "fields": [
            {"key": "admins", "label": "管理员 QQ 号", "hint": "可以管理机器人，不会被白名单拦住",
             "placeholder": "例如 123456789", "value": parsed["admins"]},
            {"key": "privateWhitelist", "label": "允许私聊的 QQ 号", "hint": "只允许这些 QQ 私聊机器人",
             "placeholder": "例如 123456789", "value": parsed["private"]},
            {"key": "groupWhitelist", "label": "允许的 QQ 群号", "hint": "只允许这些群里和机器人聊天",
             "placeholder": "例如 987654321", "value": parsed["groups"]},
        ],
    }


def apply_access(cfg, values):
    """values 已由核心校验为数字字符串数组（admins/privateWhitelist/groupWhitelist）。"""
    info = find_adapter(cfg)
    aid = info["adapterId"]
    parsed = _parse_access(cfg, aid)
    new = copy.deepcopy(cfg)
    admins = list(dict.fromkeys(list(values.get("admins") or []) + parsed["admin_other"]))
    new["admins_id"] = admins if admins else [ADMIN_PLACEHOLDER]
    wl = []
    for q in values.get("privateWhitelist") or []:
        item = f"{aid}:FriendMessage:{q}"
        if item not in wl:
            wl.append(item)
    for g in values.get("groupWhitelist") or []:
        if g not in wl:
            wl.append(g)
    for item in parsed["other"]:
        if item not in wl:
            wl.append(item)
    ps = new.get("platform_settings")
    if not isinstance(ps, dict):
        ps = {}
        new["platform_settings"] = ps
    ps["enable_id_white_list"] = True
    ps["id_whitelist"] = wl
    return {"config": new, "changed": new != cfg}


def summary_from_config(cfg):
    """只读摘要（不含 API Key / token 明文）+ 给高级详情页的通用 sections。"""
    if not isinstance(cfg, dict):
        return None
    providers = []
    for x in cfg.get("provider") or []:
        if isinstance(x, dict):
            providers.append({
                "id": str(x.get("id") or ""),
                "type": str(x.get("type") or ""),
                "provider_type": str(x.get("provider_type") or ""),
                "api_base": str(x.get("api_base") or ""),
                "model": str(x.get("model") or x.get("model_name") or ""),
            })
    platforms = []
    for x in _platforms(cfg):
        if isinstance(x, dict):
            platforms.append({
                "id": str(x.get("id") or ""),
                "type": str(x.get("type") or ""),
                "enable": bool(x.get("enable")),
            })
    ps = cfg.get("provider_settings") if isinstance(cfg.get("provider_settings"), dict) else {}
    pls = cfg.get("platform_settings") if isinstance(cfg.get("platform_settings"), dict) else {}
    wl = pls.get("id_whitelist") if isinstance(pls.get("id_whitelist"), list) else []
    info = find_adapter(cfg)
    parsed = _parse_access(cfg, info["adapterId"])
    provider_lines = [
        "｜".join(x for x in (p["id"], p["type"], p["model"]) if x) or "（未命名）" for p in providers
    ] or ["未配置模型服务商"]
    platform_lines = [
        f"{p['id'] or '（未命名）'}｜{p['type']}｜{'启用' if p['enable'] else '停用'}" for p in platforms
    ] or ["尚未配置聊天平台"]
    adapter_line = (
        f"{info['adapterId']}（{'启用' if info['enabled'] else '停用'}）"
        if info["found"] else "尚未自动创建"
    )
    access_lines = [
        f"管理员 QQ：{', '.join(parsed['admins']) if parsed['admins'] else '未设置'}",
        f"私聊白名单：{len(parsed['private'])} 个 QQ｜群聊白名单：{len(parsed['groups'])} 个群",
        f"名单状态：{'未限制（名单为空）' if not wl else '已启用'}｜黑名单 {parsed['blacklistCount']} 项",
    ]
    if parsed["other"]:
        access_lines.append(f"其他平台/未知名单条目：{len(parsed['other'])} 项（原样保留）")
    sections = [
        {"id": "overview", "title": "运行配置", "items": [
            {"kind": "kv", "label": "配置版本", "value": str(cfg.get("config_version") or "-")},
            {"kind": "kv", "label": "模型服务商", "value": f"{len(providers)} 个"},
            {"kind": "list", "label": "模型服务商", "values": provider_lines},
            {"kind": "kv", "label": "聊天平台", "value": f"{len(platforms)} 个"},
            {"kind": "list", "label": "平台列表", "values": platform_lines},
        ]},
        {"id": "ingress", "title": "QQ 接入", "items": [
            {"kind": "kv", "label": "OneBot 适配器", "value": adapter_line},
            {"kind": "kv", "label": "监听端口", "value": str(info["port"] or "-")},
            {"kind": "kv", "label": "Token", "value": "已设置" if info["token"] else "未设置"},
        ]},
        {"id": "access", "title": "聊天权限", "items": [
            {"kind": "kv", "label": "权限概要", "value": line} for line in access_lines
        ]},
    ]
    return {
        "kind": "astrbot-config",
        "configVersion": cfg.get("config_version"),
        "providers": providers[:20],
        "platforms": platforms[:20],
        "providerEnabled": bool(ps.get("enable", True)),
        "enableIdWhiteList": bool(pls.get("enable_id_white_list")),
        "whiteListCount": len(wl),
        "sections": sections,
    }
