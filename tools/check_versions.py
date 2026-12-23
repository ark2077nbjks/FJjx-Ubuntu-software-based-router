#!/usr/bin/env python3
"""版本一致性检查（只读，不改任何文件）。

用法：
  python tools/check_versions.py                      # 两条线都查（严格：不一致 exit 1）
  python tools/check_versions.py --line ubuntu
  python tools/check_versions.py --line openwrt --tag openwrt-lite-v0.8.4.1
  python tools/check_versions.py --line ubuntu --warn   # 日常 CI：只警告不阻断，exit 0

检查规则（2026-12-23 起，见 AGENTS.md 顶部「当前状态」）：
  Ubuntu 线
    1. UbuntuClient/pubspec.yaml 的 version（去掉 +build）
       == UbuntuClient/lib/core/app_version.dart 的 kAppVersion
       == 最新 v* tag（或 --tag）
       == UbuntuClient/CHANGELOG.md 顶部标题里的版本
    2. Ubuntuflie/VERSION == .github/workflows/release-ubuntu.yml 的 SCRIPT_PACK_VERSION
  OpenWrt 线
    3. openwrt-lite/desktop/lib/core/config.dart 的 kAppVersion
       == 最新 openwrt-lite-v* tag（或 --tag）
       == openwrt-lite/CHANGELOG.md 顶部标题里的版本
    4. openwrt-lite/VERSION 是路由器端组件包版本，与桌面端有意解耦（纯前端版本只升桌面端）：
       只报告 INFO，不判 FAIL。

退出码：0 = 全部一致（允许 INFO）；1 = 有 FAIL；2 = 用法 / 读文件出错。
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _out(line: str) -> None:
    print(line)


def read_text(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def first_changelog_version(rel: str) -> str | None:
    """取 CHANGELOG 第一个 `## ` 标题里的 x.y.z（或 x.y.z.w）。"""
    for line in read_text(rel).splitlines():
        if line.startswith("## "):
            m = re.search(r"(\d+(?:\.\d+){2,3})", line)
            if m:
                return m.group(1)
            return None
    return None


def pubspec_version(rel: str) -> str | None:
    for line in read_text(rel).splitlines():
        if line.startswith("version:"):
            return line.split(":", 1)[1].strip().split("+", 1)[0]
    return None


def dart_kappversion(rel: str) -> str | None:
    m = re.search(r"const\s+String\s+kAppVersion\s*=\s*'([^']+)'", read_text(rel))
    return m.group(1) if m else None


def workflow_env_version(rel: str, key: str) -> str | None:
    m = re.search(rf"{key}:\s*'?([0-9][0-9.]*)'?", read_text(rel))
    return m.group(1) if m else None


def latest_tag(pattern: str) -> str | None:
    try:
        out = subprocess.run(
            ["git", "-C", str(ROOT), "tag", "--list", pattern, "--sort=-v:refname"],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
    except OSError:
        return None
    if out.returncode != 0:
        return None
    tags = [t.strip() for t in out.stdout.splitlines() if t.strip()]
    return tags[0] if tags else None


class Result:
    def __init__(self, warn: bool = False) -> None:
        self.fails: list[str] = []
        self.warn = warn

    def ok(self, name: str, msg: str) -> None:
        _out(f"[OK]   {name}  {msg}")

    def fail(self, name: str, msg: str) -> None:
        self.fails.append(f"{name}: {msg}")
        if self.warn:
            _out(f"[WARN] {name}  {msg}")
        else:
            _out(f"[FAIL] {name}  {msg}")

    def info(self, name: str, msg: str) -> None:
        _out(f"[INFO] {name}  {msg}")

    def compare(self, name: str, values: dict[str, str | None]) -> None:
        missing = [k for k, v in values.items() if not v]
        if missing:
            self.fail(name, f"读不到：{', '.join(missing)}")
            return
        uniq = sorted(set(v for v in values.values() if v))
        detail = " == ".join(f"{k} {v}" for k, v in values.items())
        if len(uniq) == 1:
            self.ok(name, detail)
        else:
            self.fail(name, detail)


def check_ubuntu(res: Result, tag_arg: str | None) -> None:
    ver_pub = pubspec_version("UbuntuClient/pubspec.yaml")
    ver_dart = dart_kappversion("UbuntuClient/lib/core/app_version.dart")
    ver_log = first_changelog_version("UbuntuClient/CHANGELOG.md")
    if tag_arg:
        tag = tag_arg if tag_arg.startswith("v") else f"v{tag_arg}"
    else:
        tag = latest_tag("v*")
    tag_ver = tag[1:] if tag and tag.startswith("v") else None
    res.compare("ubuntu/client", {
        "pubspec": ver_pub,
        "app_version.dart": ver_dart,
        "tag": tag_ver,
        "CHANGELOG": ver_log,
    })

    pack_ver = read_text("Ubuntuflie/VERSION").strip()
    wf_ver = workflow_env_version(".github/workflows/release-ubuntu.yml", "SCRIPT_PACK_VERSION")
    res.compare("ubuntu/scriptpack", {
        "Ubuntuflie/VERSION": pack_ver,
        "SCRIPT_PACK_VERSION": wf_ver,
    })


def check_openwrt(res: Result, tag_arg: str | None) -> None:
    ver_dart = dart_kappversion("openwrt-lite/desktop/lib/core/config.dart")
    ver_log = first_changelog_version("openwrt-lite/CHANGELOG.md")
    if tag_arg:
        tag = tag_arg if tag_arg.startswith("openwrt-lite-v") else f"openwrt-lite-v{tag_arg.lstrip('v')}"
    else:
        tag = latest_tag("openwrt-lite-v*")
    prefix = "openwrt-lite-v"
    tag_ver = tag[len(prefix):] if tag and tag.startswith(prefix) else None
    res.compare("openwrt/desktop", {
        "kAppVersion": ver_dart,
        "tag": tag_ver,
        "CHANGELOG": ver_log,
    })

    router_ver = read_text("openwrt-lite/VERSION").strip()
    if ver_dart and router_ver and router_ver != ver_dart:
        res.info("openwrt/router", f"openwrt-lite/VERSION {router_ver}（路由器端，与桌面端 kAppVersion {ver_dart} 有意解耦，不判错）")
    else:
        res.info("openwrt/router", f"openwrt-lite/VERSION {router_ver}")


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8")  # Windows 控制台
    except Exception:
        pass
    ap = argparse.ArgumentParser(description="版本一致性检查（只读）")
    ap.add_argument("--line", choices=["ubuntu", "openwrt", "all"], default="all")
    ap.add_argument("--tag", default=None, help="显式指定发布 tag（CI 用；不传则取本地最新 tag）")
    ap.add_argument("--warn", action="store_true", help="只警告不阻断（退出码恒 0；日常 CI 用）")
    args = ap.parse_args()

    res = Result(warn=args.warn)
    try:
        if args.line in ("ubuntu", "all"):
            check_ubuntu(res, args.tag)
        if args.line in ("openwrt", "all"):
            check_openwrt(res, args.tag)
    except FileNotFoundError as e:
        _out(f"[ERROR] 缺少文件：{e}")
        return 2

    if res.fails:
        if args.warn:
            _out(f"\n版本不一致 {len(res.fails)} 处（--warn 模式，不阻断；发版时会严格检查）：")
            for f in res.fails:
                _out(f"  - {f}")
            return 0
        _out(f"\n版本不一致 {len(res.fails)} 处：")
        for f in res.fails:
            _out(f"  - {f}")
        return 1
    _out("\n版本一致性检查通过。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
