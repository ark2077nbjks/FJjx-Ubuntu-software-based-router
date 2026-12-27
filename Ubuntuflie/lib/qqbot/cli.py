#!/usr/bin/env python3
"""grayrouter-qqbot CLI：统一 JSON 信封；ctl 调用（root）与 SSH 直连 pull-image。"""
import base64
import binascii
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import backends
import catalog
from util import INSTANCE_RE, QqError, emit, now_iso


def b64json(s):
    if not s or len(s) > 6000:
        raise QqError("E_BAD_ARG", "参数为空或过长")
    try:
        pad = "=" * (-len(s) % 4)
        obj = json.loads(base64.urlsafe_b64decode(s + pad).decode("utf-8"))
    except (ValueError, binascii.Error, UnicodeDecodeError) as e:
        raise QqError("E_BAD_ARG", f"参数需为 base64url JSON：{e}")
    if not isinstance(obj, dict):
        raise QqError("E_BAD_ARG", "参数需为 JSON 对象")
    return obj


def iid(arg, required=True):
    if not arg:
        if required:
            raise QqError("E_BAD_ARG", "缺少实例名")
        return None
    if not INSTANCE_RE.match(arg):
        raise QqError("E_BAD_ARG", f"实例名不合法：{arg}")
    return arg


def main(argv):
    if len(argv) < 2:
        raise QqError("E_BAD_ARG", "用法：grayrouter-qqbot.sh <command> [args]")
    cmd = argv[1]
    args = argv[2:]
    if cmd == "--version":
        return {"version": "1.59.1"}
    if cmd == "catalog":
        if args:
            raise QqError("E_BAD_ARG", "catalog 无参数")
        return {"manifests": catalog.list_public_manifests()}
    if cmd in ("status", "backends"):
        if len(args) > 1:
            raise QqError("E_BAD_ARG", "status 最多一个实例名")
        return backends.status(iid(args[0], False) if args else None)
    if cmd == "diag":
        if len(args) > 1:
            raise QqError("E_BAD_ARG", "diag 最多一个实例名")
        return backends.diag(iid(args[0], False) if args else None)
    if cmd == "logs":
        if not (1 <= len(args) <= 2):
            raise QqError("E_BAD_ARG", "用法：logs <实例> [行数]")
        lines = 120
        if len(args) == 2:
            try:
                lines = int(args[1])
            except ValueError:
                raise QqError("E_BAD_ARG", "行数需为整数")
        return backends.logs(iid(args[0]), lines)
    if cmd == "backups":
        if len(args) > 1:
            raise QqError("E_BAD_ARG", "backups 最多一个实例名")
        return {"backups": backends.list_backups(iid(args[0], False) if args else None)}
    if cmd == "install":
        if len(args) != 1:
            raise QqError("E_BAD_ARG", "用法：install <base64url(JSON)>")
        return backends.install(b64json(args[0]))
    if cmd == "control":
        if len(args) != 2:
            raise QqError("E_BAD_ARG", "用法：control <实例> <start|stop|restart>")
        return backends.control(iid(args[0]), args[1])
    if cmd == "backup":
        if len(args) != 1:
            raise QqError("E_BAD_ARG", "用法：backup <实例>")
        return backends.backup(iid(args[0]))
    if cmd == "restore":
        if len(args) != 2:
            raise QqError("E_BAD_ARG", "用法：restore <实例> <备份名>")
        return backends.restore(iid(args[0]), args[1])
    if cmd == "onebot-connect":
        if len(args) != 1:
            raise QqError("E_BAD_ARG", "用法：onebot-connect <实例>")
        return backends.onebot_connect(iid(args[0]))
    if cmd == "access-save":
        if len(args) != 2:
            raise QqError("E_BAD_ARG", "用法：access-save <实例> <base64url(JSON)>")
        return backends.save_access(iid(args[0]), b64json(args[1]))
    if cmd == "onebot-disconnect":
        if len(args) != 1:
            raise QqError("E_BAD_ARG", "用法：onebot-disconnect <实例>")
        return backends.onebot_disconnect(iid(args[0]))
    if cmd == "remove":
        if not (1 <= len(args) <= 2):
            raise QqError("E_BAD_ARG", "用法：remove <实例> [purge]")
        purge = len(args) == 2 and args[1] == "purge"
        if len(args) == 2 and not purge:
            raise QqError("E_BAD_ARG", "第二个参数仅支持 purge")
        return backends.remove(iid(args[0]), purge)
    if cmd == "pull-image":
        if not (1 <= len(args) <= 2):
            raise QqError("E_BAD_ARG", "用法：pull-image [后端] [tag]")
        return backends.pull_image(args[0] if args else "astrbot", args[1] if len(args) == 2 else None)
    raise QqError("E_BAD_ARG", f"未知子命令：{cmd}")


if __name__ == "__main__":
    try:
        data = main(sys.argv)
        emit(True, "", "", data)
    except QqError as e:
        emit(False, e.code, e.message, e.data)
    except Exception as e:  # 不让 traceback 污染 ctl；附简短类型
        emit(False, "E_INTERNAL", f"内部错误：{type(e).__name__}: {e}")
