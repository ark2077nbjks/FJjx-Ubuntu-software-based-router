#!/usr/bin/env python3
"""Publish a self-contained NetPanel RC package into release-test/."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "Windowsfile" / "src" / "NetPanel.csproj"
TEST_PROJECT = ROOT / "Windowsfile" / "tests" / "NetPanel.Tests" / "NetPanel.Tests.csproj"
RESCUE_SOURCE = ROOT / "Windowsfile" / "rescue"
EMBEDDED_ASSET = ROOT / "Windowsfile" / "src" / "assets" / "GrayRouter.zip"
SCRIPT_PACKAGE = ROOT / "Ubuntuflie" / "GrayRouter-1.51.4.zip"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Build a self-contained NetPanel RC package.")
    parser.add_argument("rc_number", help="Positive RC number, for example 1")
    args = parser.parse_args()
    if not re.fullmatch(r"[1-9][0-9]*", args.rc_number):
        parser.error("rc_number must be a positive integer without leading zeroes")
    return args


def main() -> None:
    args = parse_args()
    base_version = ET.parse(PROJECT).getroot().findtext(".//Version")
    if not base_version or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", base_version):
        raise SystemExit("Could not find a stable semantic version in NetPanel.csproj.")

    panel_version = f"{base_version}-rc.{args.rc_number}"
    release_root = ROOT / "release-test"
    output = release_root / f"NetPanel-{panel_version}"
    release_root.mkdir(parents=True, exist_ok=True)
    if output.exists() or output.is_symlink():
        raise SystemExit(f"Refusing to overwrite existing release output: {output}")

    if not SCRIPT_PACKAGE.is_file():
        raise SystemExit(f"Missing frozen embedded script package: {SCRIPT_PACKAGE}")
    embedded_source = EMBEDDED_ASSET if EMBEDDED_ASSET.is_file() else SCRIPT_PACKAGE
    if sha256(embedded_source) != sha256(SCRIPT_PACKAGE):
        raise SystemExit("Embedded GrayRouter.zip does not match the frozen GrayRouter-1.51.4.zip package.")

    rescue_files = sorted(
        path for path in RESCUE_SOURCE.iterdir()
        if path.is_file() and not any(part.lower().startswith(".bak") for part in path.suffixes)
    )
    if not rescue_files:
        raise SystemExit(f"No rescue tools found in {RESCUE_SOURCE}.")

    for project in (PROJECT, TEST_PROJECT):
        for configuration in ("Debug", "Release"):
            subprocess.run(
                ["dotnet", "clean", str(project), "--configuration", configuration],
                cwd=ROOT,
                check=True,
            )

    with tempfile.TemporaryDirectory(prefix=f".NetPanel-{panel_version}-", dir=release_root) as temporary:
        staging = Path(temporary)
        subprocess.run(
            [
                "dotnet",
                "publish",
                str(PROJECT),
                "--configuration",
                "Release",
                "--runtime",
                "win-x64",
                "--self-contained",
                "true",
                "-p:PublishSingleFile=true",
                "-p:IncludeNativeLibrariesForSelfExtract=true",
                f"-p:Version={panel_version}",
                "--output",
                str(staging),
            ],
            cwd=ROOT,
            check=True,
        )

        executable = staging / "NetPanel.exe"
        if not executable.is_file():
            raise SystemExit(f"dotnet publish did not create {executable}.")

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
            "embeddedScriptPack": "1.51.4",
        }
        (staging / "versions.json").write_text(
            json.dumps(versions, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

        staging.rename(output)

    print(f"Package created at {output}")
    print(f"Panel version: {panel_version}")
    print("Embedded script package version: 1.51.4")
    print("Rescue tools are beside NetPanel.exe; data contains only an empty-directory note.")


if __name__ == "__main__":
    main()
