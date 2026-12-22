"""从受控 package-files 清单生成独立、可复现的 GrayRouter 脚本包。"""
import argparse
import hashlib
from pathlib import Path, PurePosixPath
import re
import sys
import zipfile


REQUIRED = (
    "bin/grayrouter-backup-paths.sh",
    "bin/grayrouter-backup.sh",
    "bin/grayrouter-configbackup.sh",
    "bin/grayrouter-restore.sh",
    "bin/grayrouter-restore-scripts.sh",
    "bin/grayrouter-update.sh",
    "bin/grayrouter-rollback.sh",
    "bin/grayrouter-ctl.sh",
    "lib/common.sh",
    "lib/detect.sh",
    "lib/scriptpack.py",
    "install.sh",
    "VERSION",
    "package-files.txt",
)
VERSION_RE = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
SIGNATURE_NAME = "SHA256SUMS.sig"


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest().upper()


def read_manifest(root: Path) -> tuple[str, list[str], dict[str, bytes]]:
    package_root = root / "Ubuntuflie"
    version = (package_root / "VERSION").read_text(encoding="utf-8").strip()
    if not VERSION_RE.fullmatch(version):
        raise SystemExit("VERSION 必须是稳定语义版本号。")

    raw_rows = (package_root / "package-files.txt").read_text(encoding="utf-8-sig").splitlines()
    paths: list[str] = []
    for row in raw_rows:
        value = row.strip()
        if not value or value.startswith("#"):
            continue
        path = PurePosixPath(value)
        if (path.is_absolute() or ".." in path.parts or "." in path.parts
                or "\\" in value or path.as_posix() != value):
            raise SystemExit(f"清单路径不安全或格式不规范：{value}")
        paths.append(value)
    if len(paths) != len(set(paths)):
        raise SystemExit("package-files.txt 含重复路径。")
    missing_required = sorted(set(REQUIRED) - set(paths))
    if missing_required:
        raise SystemExit("清单缺少协议必需文件：" + ", ".join(missing_required))

    payload: dict[str, bytes] = {}
    for relative in paths:
        source = package_root.joinpath(*PurePosixPath(relative).parts)
        if source.is_symlink() or not source.is_file():
            raise SystemExit(f"清单文件缺失或不是普通文件：{relative}")
        resolved = source.resolve()
        if not resolved.is_relative_to(package_root.resolve()):
            raise SystemExit(f"清单路径逃出 Ubuntuflie：{relative}")
        payload[relative] = source.read_bytes()

    for relative in REQUIRED:
        expected = package_root.joinpath(*PurePosixPath(relative).parts).read_bytes()
        if payload.get(relative) != expected:
            raise SystemExit(f"路由修复源不一致：{relative}")
    return version, paths, payload


def prepare(root: Path, output: Path) -> str:
    if output.exists() or output.is_symlink():
        raise SystemExit(f"拒绝覆盖已有候选包：{output}")
    version, paths, payload = read_manifest(root.resolve())
    prefix = f"GrayRouter-{version}/"
    sums = "".join(f"{digest(payload[name])}  {name}\n" for name in sorted(paths)).encode("utf-8")
    output.parent.mkdir(parents=True, exist_ok=True)

    try:
        with zipfile.ZipFile(output, "x") as archive:
            for name in sorted(paths):
                entry = zipfile.ZipInfo(prefix + name, date_time=(2026, 12, 16, 0, 0, 0))
                entry.create_system = 3
                mode = 0o100755 if (name.endswith((".sh", ".py", ".desktop"))
                                     or PurePosixPath(name).name == "ua3f") else 0o100644
                entry.external_attr = mode << 16
                archive.writestr(entry, payload[name], compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
            entry = zipfile.ZipInfo(prefix + "SHA256SUMS", date_time=(2026, 12, 16, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, sums, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    except Exception:
        try:
            output.unlink()
        except OSError:
            pass
        raise

    validate(output, root.resolve())
    return hashlib.sha256(output.read_bytes()).hexdigest()


def validate(package: Path, source_root: Path | None = None) -> None:
    with zipfile.ZipFile(package) as archive:
        names = archive.namelist()
        if len(names) != len(set(names)) or archive.testzip() is not None:
            raise SystemExit("候选包 ZIP 结构损坏或含重复路径。")
        versions = {PurePosixPath(name).parts[0] for name in names if len(PurePosixPath(name).parts) > 1}
        if len(versions) != 1:
            raise SystemExit("候选包必须只有一个版本根目录。")
        version_root = next(iter(versions))
        version = version_root.removeprefix("GrayRouter-")
        if not VERSION_RE.fullmatch(version):
            raise SystemExit("候选包目录版本号无效。")
        prefix = version_root + "/"
        outside = {name for name in names if not name.startswith(prefix)}
        # 发布签名 SHA256SUMS.sig 放在 zip 根（与 GrayRouter-<ver>/ 同级），其余根外文件一律拒绝。
        if not outside.issubset({SIGNATURE_NAME}):
            raise SystemExit("候选包含根目录外文件或缺少 SHA256SUMS。")
        relative_files = {name[len(prefix):] for name in names if name.startswith(prefix)}
        if "SHA256SUMS" not in relative_files:
            raise SystemExit("候选包含根目录外文件或缺少 SHA256SUMS。")
        sums_bytes = archive.read(prefix + "SHA256SUMS")
        sums: dict[str, str] = {}
        for line in sums_bytes.decode("utf-8").splitlines():
            match = re.fullmatch(r"([0-9A-F]{64})  ([^\r\n\t]+)", line)
            if not match or match.group(2) in sums:
                raise SystemExit("候选包 SHA256SUMS 格式错误或路径重复。")
            sums[match.group(2)] = match.group(1)
        expected_names = relative_files - {"SHA256SUMS"}
        if set(sums) != expected_names:
            raise SystemExit("候选包文件集合与 SHA256SUMS 不一致。")
        for relative, expected in sums.items():
            if digest(archive.read(prefix + relative)) != expected:
                raise SystemExit(f"候选包摘要校验失败：{relative}")
        missing = sorted(set(REQUIRED) - expected_names)
        if missing:
            raise SystemExit("候选包缺少协议必需文件：" + ", ".join(missing))
        if archive.read(prefix + "VERSION").decode("utf-8").strip() != version:
            raise SystemExit("ZIP 根目录版本与 VERSION 不一致。")
        listed = archive.read(prefix + "package-files.txt").decode("utf-8-sig").splitlines()
        package_files = {line.strip() for line in listed if line.strip() and not line.lstrip().startswith("#")}
        if package_files != expected_names:
            raise SystemExit("package-files.txt 与包内文件集合不一致。")
        if source_root is not None:
            source_root = source_root.resolve() / "Ubuntuflie"
            for relative in REQUIRED:
                source = source_root.joinpath(*PurePosixPath(relative).parts)
                if not source.is_file() or archive.read(prefix + relative) != source.read_bytes():
                    raise SystemExit(f"候选包与受控源码不一致：{relative}")
        if SIGNATURE_NAME in names:
            try:
                import scriptpack as _scriptpack
            except ImportError:
                sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "Ubuntuflie" / "lib"))
                import scriptpack as _scriptpack
            try:
                _scriptpack.verify_manifest_signature(sums_bytes, archive.read(SIGNATURE_NAME).decode("utf-8"))
            except (_scriptpack.ScriptPackError, UnicodeError) as exc:
                raise SystemExit(f"候选包签名校验失败：{exc}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--validate", type=Path, help="只校验现有候选包及其摘要")
    args = parser.parse_args()
    if args.validate:
        validate(args.validate, args.source_root)
        print(f"候选包校验通过：{args.validate}")
    else:
        print(f"SHA256 {prepare(args.source_root, args.output)}  {args.output}")
