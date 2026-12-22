#!/usr/bin/env python3
"""把 Ubuntu Soft Router 客户端（Flutter Windows Release）打成发布用 zip。

白名单打包：ubuntu_soft_router.exe、*.dll、data/**、native_assets.json。
运行期文件（config.json / known_hosts.json / window.json / min_probe.txt）绝不进包。

用法：
  python tools/pack_ubuntu_client.py
  python tools/pack_ubuntu_client.py --release-dir "D:\\...\\app\\build\\windows\\x64\\runner\\Release"
产物（默认 _release/，已 .gitignore）：UbuntuSoftRouter-<ver>-windows-x64.zip + 同名 .sha256
"""
from __future__ import annotations

import argparse
import hashlib
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_RELEASE_DIR = ROOT / "UbuntuClient" / "build" / "windows" / "x64" / "runner" / "Release"
DEFAULT_OUTPUT_DIR = ROOT / "_release"
VERSION_DART = ROOT / "UbuntuClient" / "lib" / "core" / "app_version.dart"
EXE_NAME = "ubuntu_soft_router.exe"

# 明确不进包的运行期文件（即使不小心出现在 release 目录里也跳过）。
FORBIDDEN = {"config.json", "known_hosts.json", "window.json", "min_probe.txt"}


def read_version() -> str:
    text = VERSION_DART.read_text(encoding="utf-8")
    m = re.search(r"kAppVersion\s*=\s*'([0-9][0-9A-Za-z.+-]*)'", text)
    if not m:
        raise SystemExit(f"无法从 {VERSION_DART} 读到 kAppVersion")
    return m.group(1)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def collect(release_dir: Path) -> tuple[list[tuple[Path, str]], list[str]]:
    """返回 (要打包的 [(文件, zip 内相对路径)], 被跳过的顶层名字)。"""
    if not release_dir.is_dir():
        raise SystemExit(f"release 目录不存在：{release_dir}")
    picked: list[tuple[Path, str]] = []
    skipped: list[str] = []
    for entry in sorted(release_dir.iterdir(), key=lambda p: p.name.lower()):
        name = entry.name
        if name in FORBIDDEN:
            skipped.append(name)
            continue
        if entry.is_file() and (name == EXE_NAME or name == "native_assets.json" or name.lower().endswith(".dll")):
            picked.append((entry, name))
            continue
        if entry.is_dir() and name == "data":
            for f in sorted(entry.rglob("*")):
                if f.is_file():
                    picked.append((f, f.relative_to(release_dir).as_posix()))
            continue
        skipped.append(name)
    names = {rel for _, rel in picked}
    if EXE_NAME not in names:
        raise SystemExit(f"release 目录里没有 {EXE_NAME}：{release_dir}")
    if not any(n.startswith("data/") for n in names):
        raise SystemExit("release 目录里没有 data/（Flutter 运行时资源缺失）")
    if not any(n.lower().endswith(".dll") for n in names):
        raise SystemExit("release 目录里没有 dll（flutter_windows.dll 等缺失）")
    return picked, skipped


def main() -> int:
    ap = argparse.ArgumentParser(description="Pack UbuntuSoftRouter client release zip (whitelist).")
    ap.add_argument("--release-dir", type=Path, default=DEFAULT_RELEASE_DIR)
    ap.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT_DIR)
    ap.add_argument("--version", default="", help="默认从 UbuntuClient/lib/core/app_version.dart 读")
    args = ap.parse_args()

    version = args.version.strip() or read_version()
    picked, skipped = collect(args.release_dir)
    args.output_dir.mkdir(parents=True, exist_ok=True)
    top = f"UbuntuSoftRouter-{version}"
    zip_path = args.output_dir / f"{top}-windows-x64.zip"
    tmp = zip_path.with_suffix(".zip.tmp")
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for src, rel in picked:
            z.write(src, f"{top}/{rel}")
    tmp.replace(zip_path)

    # 回读校验：条目数一致、没有运行期文件。
    with zipfile.ZipFile(zip_path) as z:
        got = z.namelist()
        bad = [n for n in got if Path(n).name in FORBIDDEN]
        if bad:
            zip_path.unlink(missing_ok=True)
            raise SystemExit(f"包内出现禁止文件：{bad}")
        if len(got) != len(picked):
            raise SystemExit(f"条目数不符：zip {len(got)} != {len(picked)}")

    digest = sha256_file(zip_path)
    sha_path = zip_path.with_name(zip_path.name + ".sha256")
    sha_path.write_text(f"{digest}  {zip_path.name}\n", encoding="utf-8", newline="\n")
    print(f"zip   : {zip_path}")
    print(f"files : {len(picked)}")
    print(f"size  : {zip_path.stat().st_size} bytes")
    print(f"sha256: {digest}")
    if skipped:
        print("skipped (not in whitelist): " + ", ".join(skipped))
    return 0


if __name__ == "__main__":
    sys.exit(main())
