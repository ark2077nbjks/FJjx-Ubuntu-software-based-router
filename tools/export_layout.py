#!/usr/bin/env python3
"""导出源代码、GitHub 内容和本机使用版。"""

import argparse
import hashlib
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tempfile
import zipfile


PROJECT_ROOT = Path(__file__).resolve().parents[1]
EXPORT_ROOT = Path(r"D:\Users\adminzyfy\Desktop\Claudx net")
OLD_DATA_DIRECTORY = Path(r"D:\Users\adminzyfy\Desktop\connectinternet\shuju\data")
RELEASE_DIRECTORY = PROJECT_ROOT / "release-test"
SOURCE_LAYOUT = "1-源代码"
GITHUB_LAYOUT = "2-GitHub"
LOCAL_LAYOUT = "3-本机使用"
DATA_FILES = (
    "campus.json",
    "remote.json",
    "settings.ini",
    "devnames.json",
    "devlast.json",
    "window.json",
)
EXCLUDED_PARTS = {"bin", "obj", "tmp", "release-test"}
RELEASE_NAME_PATTERN = re.compile(r"NetPanel-[0-9]+\.[0-9]+\.[0-9]+-rc\.[1-9][0-9]*")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="导出三种 NetPanel 布局。")
    parser.add_argument("--dry-run", action="store_true", help="只列出计划带入的配置文件名。")
    parser.add_argument("--import-data", action="store_true", help="按固定白名单带入旧本机配置。")
    return parser.parse_args()


def committed_paths() -> list[PurePosixPath]:
    result = subprocess.run(
        ["git", "ls-tree", "-rz", "--name-only", "HEAD"],
        cwd=PROJECT_ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if result.returncode != 0:
        raise SystemExit("无法读取已提交源码清单。")
    return [
        PurePosixPath(os.fsdecode(item))
        for item in result.stdout.split(b"\0")
        if item
    ]


def is_excluded(path: PurePosixPath) -> bool:
    return any(
        part.lower() in EXCLUDED_PARTS or ".bak" in part.lower()
        for part in path.parts
    )


def assert_source_has_no_data(paths: list[PurePosixPath]) -> None:
    for path in paths:
        if is_excluded(path):
            continue
        if any(part.lower() == "data" for part in path.parts) or path.name in DATA_FILES:
            raise SystemExit("源码导出布局发现 data 目录或白名单配置文件。")


def assert_layout_has_no_data(layout_path: Path, label: str) -> None:
    if not layout_path.exists():
        return

    for current, directories, filenames in os.walk(layout_path):
        if any(name.lower() == "data" for name in directories):
            raise SystemExit(f"{label} 布局中发现 data 目录。")
        if any(name in DATA_FILES for name in filenames):
            raise SystemExit(f"{label} 布局中发现白名单配置文件。")


def importable_data_files() -> list[str]:
    if not OLD_DATA_DIRECTORY.is_dir():
        raise SystemExit("旧 data 目录不存在。")
    return [
        name
        for name in DATA_FILES
        if (OLD_DATA_DIRECTORY / name).is_file()
        and not (OLD_DATA_DIRECTORY / name).is_symlink()
    ]


def validate_committed_source() -> None:
    assert_source_has_no_data(committed_paths())


def write_source_copy(source_archive: Path, destination: Path) -> None:
    with zipfile.ZipFile(source_archive) as archive:
        for entry in archive.infolist():
            relative = PurePosixPath(entry.filename)
            if is_excluded(relative) or entry.is_dir():
                continue

            target = destination.joinpath(*relative.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(entry) as source, target.open("wb") as output:
                shutil.copyfileobj(source, output)


def create_source_archive(archive_path: Path) -> None:
    result = subprocess.run(
        [
            "git",
            "archive",
            "--format=zip",
            f"--output={archive_path}",
            "HEAD",
        ],
        cwd=PROJECT_ROOT,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        check=False,
    )
    if result.returncode != 0:
        raise SystemExit("无法打包已提交源码。")


def current_release_directory() -> Path:
    candidates = [
        path
        for path in RELEASE_DIRECTORY.iterdir()
        if path.is_dir() and RELEASE_NAME_PATTERN.fullmatch(path.name)
    ]
    if not candidates:
        raise SystemExit("release-test 中找不到 RC 构建。")
    return max(candidates, key=lambda path: path.stat().st_mtime)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def assert_release_has_no_whitelist(release_source: Path) -> None:
    if any(path.is_file() and path.name in DATA_FILES for path in release_source.rglob("*")):
        raise SystemExit("RC 构建中发现白名单配置文件，拒绝导出。")


def assert_zip_has_no_data(zip_path: Path) -> None:
    with zipfile.ZipFile(zip_path) as archive:
        for entry in archive.infolist():
            relative = PurePosixPath(entry.filename)
            if any(part.lower() == "data" for part in relative.parts) or relative.name in DATA_FILES:
                raise SystemExit("GitHub 发布 ZIP 中发现 data 目录或白名单配置文件。")


def write_release_zip(release_source: Path, release_destination: Path) -> Path:
    zip_path = release_destination / f"{release_source.name}.zip"
    assert_release_has_no_whitelist(release_source)
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(release_source.rglob("*")):
            if not path.is_file():
                continue
            relative_file = PurePosixPath(path.relative_to(release_source).as_posix())
            if any(part.lower() == "data" for part in relative_file.parts):
                continue
            if relative_file.name in DATA_FILES:
                raise SystemExit("GitHub 发布 ZIP 中发现白名单配置文件。")
            relative = PurePosixPath(release_source.name) / relative_file
            archive.write(path, relative.as_posix())

    (release_destination / "SHA256SUMS").write_text(
        f"{sha256(zip_path)}  {zip_path.name}\n",
        encoding="utf-8",
    )
    shutil.copy2(PROJECT_ROOT / "CHANGELOG.md", release_destination / "CHANGELOG.md")
    assert_zip_has_no_data(zip_path)
    return zip_path


def copy_local_layout(
    release_source: Path,
    destination: Path,
    imported_names: list[str],
) -> None:
    shutil.copy2(release_source / "NetPanel.exe", destination / "NetPanel.exe")
    shutil.copy2(release_source / "versions.json", destination / "versions.json")
    shutil.copytree(release_source / "rescue", destination / "rescue")

    data_destination = destination / "data"
    data_destination.mkdir()
    readme = release_source / "data" / "README.md"
    if readme.is_file():
        shutil.copy2(readme, data_destination / "README.md")

    for name in imported_names:
        shutil.copy2(OLD_DATA_DIRECTORY / name, data_destination / name)


def export_layouts(imported_names: list[str]) -> None:
    output_paths = {
        SOURCE_LAYOUT: EXPORT_ROOT / SOURCE_LAYOUT,
        GITHUB_LAYOUT: EXPORT_ROOT / GITHUB_LAYOUT,
        LOCAL_LAYOUT: EXPORT_ROOT / LOCAL_LAYOUT,
    }
    if any(path.exists() for path in output_paths.values()):
        raise SystemExit("目标布局已存在，拒绝覆盖。")

    validate_committed_source()
    release_source = current_release_directory()
    if not (release_source / "NetPanel.exe").is_file():
        raise SystemExit("RC 构建缺少 NetPanel.exe。")
    if not (release_source / "versions.json").is_file():
        raise SystemExit("RC 构建缺少 versions.json。")
    if not (release_source / "rescue").is_dir():
        raise SystemExit("RC 构建缺少 rescue 目录。")

    scratch_root = PROJECT_ROOT / "tmp"
    scratch_root.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="export-layout-", dir=scratch_root) as temporary:
        source_archive = Path(temporary) / "committed-source.zip"
        create_source_archive(source_archive)

        source_copy = Path(temporary) / "source"
        github_source_copy = Path(temporary) / "github-source"
        source_copy.mkdir()
        github_source_copy.mkdir()
        write_source_copy(source_archive, source_copy)
        write_source_copy(source_archive, github_source_copy)

        source_output = output_paths[SOURCE_LAYOUT]
        github_output = output_paths[GITHUB_LAYOUT]
        local_output = output_paths[LOCAL_LAYOUT]
        github_source_output = github_output / "source"
        github_release_output = github_output / "release"

        source_output.parent.mkdir(parents=True, exist_ok=True)
        source_output.mkdir()
        for path in source_copy.rglob("*"):
            relative = path.relative_to(source_copy)
            destination = source_output / relative
            if path.is_dir():
                destination.mkdir(parents=True, exist_ok=True)
            else:
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, destination)

        github_source_output.parent.mkdir(parents=True, exist_ok=True)
        github_source_output.mkdir(parents=True, exist_ok=True)
        for path in github_source_copy.rglob("*"):
            relative = path.relative_to(github_source_copy)
            destination = github_source_output / relative
            if path.is_dir():
                destination.mkdir(parents=True, exist_ok=True)
            else:
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, destination)

        github_release_output.mkdir(parents=True, exist_ok=True)
        write_release_zip(release_source, github_release_output)

        local_output.mkdir(parents=True, exist_ok=True)
        copy_local_layout(release_source, local_output, imported_names)

    assert_layout_has_no_data(output_paths[SOURCE_LAYOUT], SOURCE_LAYOUT)
    assert_layout_has_no_data(output_paths[GITHUB_LAYOUT], GITHUB_LAYOUT)

    for name in imported_names:
        print(name)


def main() -> None:
    args = parse_args()
    imported_names = importable_data_files() if args.import_data else []
    validate_committed_source()

    assert_layout_has_no_data(EXPORT_ROOT / SOURCE_LAYOUT, SOURCE_LAYOUT)
    assert_layout_has_no_data(EXPORT_ROOT / GITHUB_LAYOUT, GITHUB_LAYOUT)

    if args.dry_run:
        for name in imported_names:
            print(name)
        return

    export_layouts(imported_names)


if __name__ == "__main__":
    main()