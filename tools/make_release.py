#!/usr/bin/env python3
"""Publish a self-contained NetPanel release package into release-test/."""
import argparse
import hashlib
import json
import mmap
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
import zipfile
import prepare_router_candidate


ROOT = Path(__file__).resolve().parent.parent
SCRIPT_VERSION = "1.51.4"  # 已批准的嵌入版本，不能按清单顺序取最新版。
# 分别固定历史发布物与补齐后的安全候选。两者的包内 VERSION 都是 1.51.4。
FROZEN_SHA256 = "b146d0d927d2bb1f32dda3debf4fb6a37e36db333b4ed7ff35a545c16e511327"
TEST_PROJECT = ROOT / "Windowsfile" / "tests" / "NetPanel.Tests" / "NetPanel.Tests.csproj"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Build a self-contained NetPanel release package.")
    parser.add_argument("rc_number", nargs="?", help="正整数 RC 编号，例如 1")
    parser.add_argument("--final", action="store_true", help="生成正式版。")
    parser.add_argument("--release-root", type=Path, default=ROOT / "release-test", help="发布产物目录。")
    parser.add_argument("--source-root", type=Path, default=ROOT, help="从隔离的源码副本构建。")
    args = parser.parse_args()
    if args.final and args.rc_number is not None:
        parser.error("--final 不能与 RC 编号同时使用。")
    if not args.final and (
        args.rc_number is None or not re.fullmatch(r"[1-9][0-9]*", args.rc_number)
    ):
        parser.error("RC 编号必须为无前导零的正整数。")
    return args


def main() -> None:
    args = parse_args()
    source_root = args.source_root.resolve()
    project = source_root / "Windowsfile" / "src" / "NetPanel.csproj"
    rescue_source = source_root / "Windowsfile" / "rescue"
    embedded_asset = project.parent / "assets" / "GrayRouter.zip"
    manifest = source_root / "Ubuntuflie" / "SHA256SUMS"
    base_version = ET.parse(project).getroot().findtext(".//Version")
    if not base_version or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", base_version):
        raise SystemExit("Could not find a stable semantic version in NetPanel.csproj.")

    panel_version = base_version if args.final else f"{base_version}-rc.{args.rc_number}"
    publish_version_args = [f"-p:Version={panel_version}"]
    if args.final:
        revision = subprocess.run(
            ["git", "rev-parse", "--short", "HEAD"],
            cwd=ROOT,
            stdout=subprocess.PIPE,
            check=True,
            text=True,
        ).stdout.strip()
        publish_version_args.extend(
            [
                f"-p:InformationalVersion={panel_version}+{revision}",
                "-p:IncludeSourceRevisionInInformationalVersion=false",
            ]
        )
    release_root = args.release_root.resolve()
    output = release_root / f"NetPanel-{panel_version}"
    release_root.mkdir(parents=True, exist_ok=True)
    if output.exists() or output.is_symlink():
        raise SystemExit(f"Refusing to overwrite existing release output: {output}")

    # MSBuild 优先嵌入此受 Git 跟踪的资源，忽略目录里的历史包不参与发布。
    package_name = f"GrayRouter-{SCRIPT_VERSION}.zip"
    if not embedded_asset.is_file() or not manifest.is_file():
        raise SystemExit("缺少受版本控制的 GrayRouter.zip 或 Ubuntuflie/SHA256SUMS。")
    entries = [line.split() for line in manifest.read_text(encoding="utf-8-sig").splitlines()]
    matches = [entry for entry in entries if entry and entry[-1] == package_name]
    if (len(matches) != 1 or len(matches[0]) != 2
            or matches[0][0].lower() != FROZEN_SHA256):
        raise SystemExit(f"{package_name} 的历史 SHA256 记录缺失、重复或被改写。")

    embedded_hash = sha256(embedded_asset)
    if embedded_hash == FROZEN_SHA256:
        embedded_version = SCRIPT_VERSION
        embedded_kind = "frozen"
    else:
        # 新嵌入包必须由当前受控清单生成，并与源文件、包内清单和摘要逐项一致。
        prepare_router_candidate.validate(embedded_asset, source_root)
        with zipfile.ZipFile(embedded_asset) as archive:
            roots = {name.split("/", 1)[0] for name in archive.namelist() if "/" in name}  # 根级 SHA256SUMS.sig 不算版本目录
        embedded_version = next(iter(roots)).removeprefix("GrayRouter-")
        embedded_kind = "router-safety-candidate"

    rescue_files = sorted(
        path for path in rescue_source.iterdir()
        if path.is_file() and not path.is_symlink() and path.suffix.lower() in {".bat", ".ps1"}
        and not any(part.lower().startswith(".bak") for part in path.suffixes)
    )
    if not rescue_files:
        raise SystemExit(f"No rescue tools found in {rescue_source}.")

    if source_root == ROOT:
        for clean_project in (project, TEST_PROJECT):
            for configuration in ("Debug", "Release"):
                subprocess.run(
                    ["dotnet", "clean", str(clean_project), "--configuration", configuration],
                    cwd=ROOT,
                    check=True,
                )

    with tempfile.TemporaryDirectory(prefix=f".NetPanel-{panel_version}-", dir=release_root) as temporary:
        staging = Path(temporary)
        subprocess.run(
            [
                "dotnet",
                "publish",
                str(project),
                "--configuration",
                "Release",
                "--runtime",
                "win-x64",
                "--self-contained",
                "true",
                "-p:PublishSingleFile=true",
                "-p:IncludeNativeLibrariesForSelfExtract=true",
                *publish_version_args,
                "--output",
                str(staging),
            ],
            cwd=source_root,
            check=True,
        )

        executable = staging / "NetPanel.exe"
        if not executable.is_file():
            raise SystemExit(f"dotnet publish did not create {executable}.")

        # 当前单文件发布不启用压缩，直接检查嵌入资源，避免旧 obj 或错误资源路径造成错包。
        with executable.open("rb") as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as image:
            if sha256(embedded_asset) != embedded_hash or image.find(embedded_asset.read_bytes()) < 0:
                raise SystemExit("面板程序未嵌入已校验的 GrayRouter.zip，拒绝生成发布目录。")

        rescue_directory = staging / "rescue"
        rescue_directory.mkdir()
        for rescue_file in rescue_files:
            shutil.copy2(rescue_file, rescue_directory / rescue_file.name)

        data_readme = staging / "data" / "README.md"
        data_readme.parent.mkdir(parents=True)
        data_readme.write_text(
            "本目录不包含旧配置或用户数据。首次启动时，NetPanel 会在此目录生成本机配置。\n",
            encoding="utf-8",
        )

        versions = {
            "panel": panel_version,
            "embeddedScriptPack": embedded_version,
            "embeddedScriptPackSha256": embedded_hash,
            "embeddedScriptPackKind": embedded_kind,
        }
        (staging / "versions.json").write_text(
            json.dumps(versions, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

        checksum_files = sorted(
            (path for path in staging.rglob("*") if path.is_file() and path.name != "SHA256SUMS"),
            key=lambda path: path.relative_to(staging).as_posix(),
        )
        checksums = "".join(
            f"{sha256(path)}  {path.relative_to(staging).as_posix()}\n"
            for path in checksum_files
        )
        (staging / "SHA256SUMS").write_bytes(checksums.encode("utf-8"))
        staging.rename(output)

    print("SHA256SUMS:")
    print(checksums, end="")

    print(f"Package created at {output}")
    print(f"Panel version: {panel_version}")
    print(f"Embedded script package version: {embedded_version}")
    print("Rescue tools are in rescue/; data contains only an empty-directory note.")


if __name__ == "__main__":
    main()
