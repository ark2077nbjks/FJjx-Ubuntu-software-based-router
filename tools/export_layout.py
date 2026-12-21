#!/usr/bin/env python3
"""导出源代码、GitHub 内容和本机使用版。"""

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tempfile
import zipfile


PROJECT_ROOT = Path(__file__).resolve().parents[1]
EXPORT_ROOT = Path(
    os.environ.get(
        "NETPANEL_EXPORT_ROOT",
        str(Path.home() / "Desktop" / "Claudx net"),
    )
)
OLD_DATA_DIRECTORY = Path(
    os.environ.get(
        "NETPANEL_OLD_DATA_DIRECTORY",
        str(Path.home() / "Desktop" / "connectinternet" / "shuju" / "data"),
    )
)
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
EXCLUDED_PARTS = {"tmp", "release-test"}
BUILD_FOLDERS = {"bin", "obj"}
BUILD_SUFFIXES = {".dll", ".exe", ".pdb"}
SCRIPT_DIRECTORIES = (PurePosixPath("Ubuntuflie/bin"), PurePosixPath("Windowsfile/rescue/bin"))
RC_RELEASE_NAME_PATTERN = re.compile(r"NetPanel-[0-9]+\.[0-9]+\.[0-9]+-rc\.[1-9][0-9]*")
FINAL_RELEASE_NAME_PATTERN = re.compile(r"NetPanel-[0-9]+\.[0-9]+\.[0-9]+")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="导出三种 NetPanel 布局。")
    parser.add_argument("--dry-run", action="store_true", help="只列出计划带入的配置文件名。")
    parser.add_argument("--import-data", action="store_true", help="按固定白名单带入旧本机配置。")
    parser.add_argument("--final", action="store_true", help="使用正式版构建。")
    parser.add_argument("--release-root", type=Path, default=RELEASE_DIRECTORY, help="查找发布构建的目录。")
    parser.add_argument("--source-root", type=Path, help="从工作树或其快照复制源码。省略时导出 HEAD。")
    return parser.parse_args()


def git_paths(*args: str) -> set[PurePosixPath]:
    result = subprocess.run(
        ["git", *args],
        cwd=PROJECT_ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if result.returncode != 0:
        raise SystemExit("无法读取 Git 源码清单。")
    return {
        PurePosixPath(os.fsdecode(item))
        for item in result.stdout.split(b"\0")
        if item
    }


def is_excluded(path: PurePosixPath) -> bool:
    return any(
        part.lower() in EXCLUDED_PARTS or ".bak" in part.lower() or re.search(r"\.pre-g[0-9]+$", part)
        for part in path.parts
    ) or any(
        part.lower() == "plan" and next_part.lower() == "reviews"
        for part, next_part in zip(path.parts, path.parts[1:])
    )

def project_build_folders(paths: set[PurePosixPath], source_root: Path | None = None) -> set[PurePosixPath]:
    project_folders = {path.parent for path in paths if path.suffix.lower() == ".csproj"}
    candidates = {
        parent for path in paths for parent in path.parents
        if parent.name.lower() in BUILD_FOLDERS and parent.parent in project_folders
    }
    if source_root is not None:
        return {
            candidate for candidate in candidates
            if any(
                path.is_file() and path.suffix.lower() in BUILD_SUFFIXES
                for path in source_root.joinpath(*candidate.parts).rglob("*")
            )
        }
    return {
        parent for path in paths if path.suffix.lower() in BUILD_SUFFIXES
        for parent in path.parents if parent in candidates
    }


def source_files(source_root: Path | None) -> tuple[set[PurePosixPath], set[PurePosixPath]]:
    if source_root is None:
        tracked = git_paths("ls-tree", "-rz", "--name-only", "HEAD")
        paths = tracked
    else:
        tracked = git_paths("ls-files", "--cached", "-z")
        paths = tracked | git_paths(
            f"--work-tree={source_root}", "ls-files", "--others", "--exclude-standard", "--full-name", "-z"
        )
    build_folders = project_build_folders(paths, source_root)
    selected = {
        path for path in paths
        if not is_excluded(path)
        and not any(parent in build_folders for parent in path.parents)
        and (path in tracked or not any(parent.name.lower() in BUILD_FOLDERS for parent in path.parents))
    }
    assert_no_data(selected, "源码")
    return selected, tracked

def assert_no_data(paths: set[PurePosixPath], label: str) -> None:
    if any(path.name.lower() in DATA_FILES or any(part.lower() == "data" for part in path.parts) for path in paths):
        raise SystemExit(f"{label} 布局中发现 data 目录或白名单配置文件。")


def assert_no_build_outputs(paths: set[PurePosixPath], label: str) -> None:
    if project_build_folders(paths):
        raise SystemExit(f"{label} 布局中发现 .NET 构建目录。")
    for path in paths:
        if is_excluded(path):
            raise SystemExit(f"{label} 布局中发现应排除的文件或目录：{path}")
        if path.suffix.lower() in {".dll", ".pdb"} and any(
            parent.name.lower() in BUILD_FOLDERS for parent in path.parents
        ):
            raise SystemExit(f"{label} 布局的 bin/obj 中发现 .dll 或 .pdb：{path}")


def check_layouts(root: Path, tracked: set[PurePosixPath]) -> None:
    for label in (SOURCE_LAYOUT, GITHUB_LAYOUT, LOCAL_LAYOUT):
        layout = root / label
        if not layout.is_dir():
            continue
        paths = {PurePosixPath(path.relative_to(layout).as_posix()) for path in layout.rglob("*")}
        if label != LOCAL_LAYOUT:
            assert_no_data(paths, label)
        assert_no_build_outputs(paths, label)
        if label == GITHUB_LAYOUT:
            for zip_path in (layout / "release").glob("*.zip"):
                assert_release_zip(zip_path)
            layout = layout / "source"
        if label != LOCAL_LAYOUT and layout.is_dir():
            for directory in SCRIPT_DIRECTORIES:
                expected = {path for path in tracked if path.is_relative_to(directory) and not is_excluded(path)}
                actual = {
                    PurePosixPath(path.relative_to(layout).as_posix())
                    for path in layout.joinpath(*directory.parts).rglob("*") if path.is_file()
                }
                if actual != expected:
                    raise SystemExit(f"{label} 的 {directory} 与 Git 跟踪文件不一致（{len(actual)}/{len(expected)}）。")


def importable_data_files() -> list[str]:
    if not OLD_DATA_DIRECTORY.is_dir():
        raise SystemExit("旧 data 目录不存在。")
    return [
        name
        for name in DATA_FILES
        if (OLD_DATA_DIRECTORY / name).is_file()
        and not (OLD_DATA_DIRECTORY / name).is_symlink()
    ]


def write_source_copy(source_archive: Path, destination: Path, paths: set[PurePosixPath]) -> None:
    with zipfile.ZipFile(source_archive) as archive:
        for entry in archive.infolist():
            relative = PurePosixPath(entry.filename)
            if relative not in paths or entry.is_dir():
                continue

            target = destination.joinpath(*relative.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            with archive.open(entry) as source, target.open("wb") as output:
                shutil.copyfileobj(source, output)


def write_worktree_copy(source_root: Path, destination: Path, paths: set[PurePosixPath]) -> None:
    for relative in sorted(paths):
        source = source_root.joinpath(*relative.parts)
        if source.resolve() != source:
            raise SystemExit(f"源码路径经过链接：{relative}")
        if source.is_file():
            target = destination.joinpath(*relative.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)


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


def current_release_directory(release_root: Path, final: bool) -> Path:
    name_pattern = FINAL_RELEASE_NAME_PATTERN if final else RC_RELEASE_NAME_PATTERN
    candidates = [
        path
        for path in release_root.iterdir()
        if path.is_dir() and name_pattern.fullmatch(path.name)
    ]
    if not candidates:
        release_type = "正式版" if final else "RC"
        raise SystemExit(f"{release_root} 中找不到{release_type}构建。")
    return max(candidates, key=lambda path: path.stat().st_mtime)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def verify_release(release_source: Path) -> None:
    # 按打包时的完整清单复算，以免把改过的文件重新标为可信附件。
    manifest = release_source / "SHA256SUMS"
    if not manifest.is_file():
        raise SystemExit("发布构建缺少 SHA256SUMS。")
    checksums = []
    for path in sorted(release_source.rglob("*"), key=lambda item: item.as_posix()):
        if path.resolve() != path.absolute():
            raise SystemExit("发布构建包含链接，拒绝导出。")
        if not path.is_file() or path == manifest:
            continue
        relative = path.relative_to(release_source)
        if path.name.lower() in DATA_FILES or (
            "data" in (part.lower() for part in relative.parts) and relative.as_posix() != "data/README.md"
        ):
            raise SystemExit("发布构建中发现用户数据，拒绝导出。")
        checksums.append(f"{sha256(path)}  {relative.as_posix()}\n")
    if manifest.read_bytes() != "".join(checksums).encode("utf-8"):
        raise SystemExit("发布构建与 SHA256SUMS 不一致，请重新打包。")
    versions = json.loads((release_source / "versions.json").read_bytes())
    if versions.get("panel") != release_source.name.removeprefix("NetPanel-"):
        raise SystemExit("versions.json 中的面板版本与构建目录不一致。")


def assert_release_zip(zip_path: Path) -> None:
    with zipfile.ZipFile(zip_path) as archive:
        paths = {PurePosixPath(name) for name in archive.namelist()}
        assert_no_data(paths, "GitHub 发布 ZIP")
        assert_no_build_outputs(paths, "GitHub 发布 ZIP")


def write_release_zip(release_source: Path, release_destination: Path, changelog: Path) -> None:
    zip_path = release_destination / f"{release_source.name}.zip"
    verify_release(release_source)
    executable = release_destination / "NetPanel.exe"
    shutil.copy2(release_source / executable.name, executable)
    checksums = []
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(release_source.rglob("*")):
            if not path.is_file():
                continue
            relative_file = PurePosixPath(path.relative_to(release_source).as_posix())
            if any(part.lower() == "data" for part in relative_file.parts) or relative_file == PurePosixPath("SHA256SUMS"):
                continue
            relative = PurePosixPath(release_source.name) / relative_file
            archive.write(path, relative.as_posix())
            checksums.append(f"{sha256(path)}  {relative_file.as_posix()}\n")
        archive.writestr(f"{release_source.name}/SHA256SUMS", "".join(checksums).encode("utf-8"))

    (release_destination / "SHA256SUMS").write_bytes(
        "".join(f"{sha256(asset)}  {asset.name}\n" for asset in (zip_path, executable)).encode("utf-8")
    )
    shutil.copy2(changelog, release_destination / "CHANGELOG.md")
    assert_release_zip(zip_path)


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


def export_layouts(
    args: argparse.Namespace,
    imported_names: list[str],
    paths: set[PurePosixPath],
    tracked: set[PurePosixPath],
) -> None:
    layouts = (SOURCE_LAYOUT, GITHUB_LAYOUT, LOCAL_LAYOUT)
    if any((EXPORT_ROOT / name).exists() or (EXPORT_ROOT / name).is_symlink() for name in layouts):
        raise SystemExit("目标布局已存在，拒绝覆盖。")

    release_source = current_release_directory(args.release_root, args.final)
    if not (release_source / "NetPanel.exe").is_file():
        raise SystemExit("发布构建缺少 NetPanel.exe。")
    if not (release_source / "versions.json").is_file():
        raise SystemExit("发布构建缺少 versions.json。")
    if not (release_source / "rescue").is_dir():
        raise SystemExit("发布构建缺少 rescue 目录。")

    EXPORT_ROOT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".export-layout-", dir=EXPORT_ROOT) as temporary:
        staging = Path(temporary)
        source_copy = staging / SOURCE_LAYOUT
        source_copy.mkdir()
        if args.source_root is None:
            source_archive = staging / "committed-source.zip"
            create_source_archive(source_archive)
            write_source_copy(source_archive, source_copy, paths)
        else:
            write_worktree_copy(args.source_root, source_copy, paths)

        github_output = staging / GITHUB_LAYOUT
        shutil.copytree(source_copy, github_output / "source")
        github_release_output = github_output / "release"
        github_release_output.mkdir()
        changelog = (args.source_root or PROJECT_ROOT) / "CHANGELOG.md"
        write_release_zip(release_source, github_release_output, changelog)

        local_output = staging / LOCAL_LAYOUT
        local_output.mkdir(parents=True, exist_ok=True)
        copy_local_layout(release_source, local_output, imported_names)

        check_layouts(staging, tracked)
        for label in layouts:
            (staging / label).rename(EXPORT_ROOT / label)

    for name in imported_names:
        print(name)


def main() -> None:
    args = parse_args()
    if args.source_root is not None:
        args.source_root = args.source_root.resolve(strict=True)
    imported_names = importable_data_files() if args.import_data else []
    paths, tracked = source_files(args.source_root)
    check_layouts(EXPORT_ROOT, tracked)

    if args.dry_run:
        for name in imported_names:
            print(name)
        return

    export_layouts(args, imported_names, paths, tracked)


if __name__ == "__main__":
    main()
