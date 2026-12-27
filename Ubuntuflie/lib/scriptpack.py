#!/usr/bin/env python3
"""GrayRouter 内嵌脚本包的预演、原子更新与版本回退实现。"""
from __future__ import annotations

import base64
import hashlib
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import sys
import tarfile
import time
from typing import Iterable


VERSION_RE = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
HASH_ROW_RE = re.compile(r"^([0-9a-fA-F]{64})  ([^\r\n\t]+)$")
SNAPSHOT_RE = re.compile(
    r"^scripts-(?:[0-9]+\.[0-9]+\.[0-9]+|[0-9]{8}_[0-9]{6}_pre-(?:install|update-[0-9]+|rollback|restore))\.tar\.gz$"
)
SIGNATURE_NAME = "SHA256SUMS.sig"
SIGNATURE_PREFIX = "GRSIG1"

# 发布签名公钥（Ed25519 原始 32 字节 hex）。私钥不入库（见 Ubuntuflie/docs/发布签名.md）。
# 轮换：新增 key-id 并保留旧 key 一段时间，老包仍可验签。
TRUSTED_RELEASE_KEYS: dict[str, str] = {
    "k1": "0137a194546f2034ee134dcc55249bf4c121de7bfabc40a2486bcfe24324eb11",
}
REQUIRED_ROUTER_SCRIPTS = {
    "bin/grayrouter-backup-paths.sh",
    "bin/grayrouter-backup.sh",
    "bin/grayrouter-configbackup.sh",
    "bin/grayrouter-restore.sh",
    "bin/grayrouter-restore-scripts.sh",
}
MANAGED_PREFIX = PurePosixPath("opt/grayrouter")


class ScriptPackError(Exception):
    def __init__(self, message: str, code: int = 1):
        super().__init__(message)
        self.code = code


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# ---------------------------------------------------------------------------
# Ed25519 验签（RFC 8032，纯标准库；不假设设备装了 cryptography / openssl）
# ---------------------------------------------------------------------------
_ED_P = 2**255 - 19
_ED_L = 2**252 + 27742317777372353535851937790883648493
_ED_D = -121665 * pow(121666, _ED_P - 2, _ED_P) % _ED_P
_ED_I = pow(2, (_ED_P - 1) // 4, _ED_P)


def _ed_recover_x(y: int) -> int:
    xx = (y * y - 1) * pow(_ED_D * y * y + 1, _ED_P - 2, _ED_P) % _ED_P
    x = pow(xx, (_ED_P + 3) // 8, _ED_P)
    if (x * x - xx) % _ED_P != 0:
        x = x * _ED_I % _ED_P
    return x if x % 2 == 0 else _ED_P - x


def _ed_decode_point(data: bytes) -> tuple[int, int]:
    if len(data) != 32:
        raise ValueError("point must be 32 bytes")
    y = int.from_bytes(data, "little") & ((1 << 255) - 1)
    if y >= _ED_P:
        raise ValueError("point y is out of range")
    x = _ed_recover_x(y)
    if (x & 1) != (data[31] >> 7):
        x = _ED_P - x
    if (-x * x + y * y - 1 - _ED_D * x * x * y * y) % _ED_P != 0:
        raise ValueError("point is not on the curve")
    return x, y


def _ed_add(p: tuple[int, int], q: tuple[int, int]) -> tuple[int, int]:
    x1, y1 = p
    x2, y2 = q
    dxy = _ED_D * x1 * x2 * y1 * y2
    x3 = (x1 * y2 + x2 * y1) * pow(1 + dxy, _ED_P - 2, _ED_P) % _ED_P
    y3 = (y1 * y2 + x1 * x2) * pow(1 - dxy, _ED_P - 2, _ED_P) % _ED_P
    return x3, y3


def _ed_mul(p: tuple[int, int], e: int) -> tuple[int, int]:
    q = (0, 1)
    while e > 0:
        if e & 1:
            q = _ed_add(q, p)
        p = _ed_add(p, p)
        e >>= 1
    return q


_ED_BY = 4 * pow(5, _ED_P - 2, _ED_P) % _ED_P
_ED_B = (_ed_recover_x(_ED_BY), _ED_BY)


def ed25519_verify(public_key: bytes, message: bytes, signature: bytes) -> bool:
    """RFC 8032 Ed25519 验签；任何非法输入都返回 False，不抛异常。"""
    if len(public_key) != 32 or len(signature) != 64:
        return False
    try:
        a = _ed_decode_point(public_key)
        r = _ed_decode_point(signature[:32])
    except ValueError:
        return False
    s = int.from_bytes(signature[32:], "little")
    if s >= _ED_L:
        return False
    k = int.from_bytes(hashlib.sha512(signature[:32] + public_key + message).digest(), "little")
    return _ed_mul(_ED_B, s) == _ed_add(r, _ed_mul(a, k))


def verify_manifest_signature(sums: bytes, signature_text: str) -> str:
    """验证 SHA256SUMS.sig（`GRSIG1 <key-id> <base64>`），返回 key-id；失败抛 ScriptPackError(16)。"""
    parts = signature_text.strip().split()
    if len(parts) != 3 or parts[0] != SIGNATURE_PREFIX:
        raise ScriptPackError("package signature has an unsupported format", 16)
    key_id, blob = parts[1], parts[2]
    public_hex = TRUSTED_RELEASE_KEYS.get(key_id)
    if public_hex is None:
        raise ScriptPackError(f"package is signed with an unknown key: {key_id[:16]}", 16)
    try:
        signature = base64.b64decode(blob, validate=True)
    except Exception as exc:
        raise ScriptPackError("package signature is not valid base64", 16) from exc
    try:
        public_key = bytes.fromhex(public_hex)
    except ValueError as exc:
        raise ScriptPackError("trusted release key is malformed", 16) from exc
    if not ed25519_verify(public_key, sums, signature):
        raise ScriptPackError("package signature verification failed", 16)
    return key_id


def _signature_file(root: Path, source: Path) -> Path | None:
    """签名文件在 zip 根（/tmp/grayrouter-m6/SHA256SUMS.sig）；也容忍放在版本目录里。"""
    stage = root / "tmp/grayrouter-m6"
    for candidate in (stage / SIGNATURE_NAME, source / SIGNATURE_NAME):
        if candidate.is_file() and not candidate.is_symlink():
            return candidate
    return None


def verify_package_signature(root: Path, source: Path, sums: bytes) -> str:
    signature_file = _signature_file(root, source)
    if signature_file is None:
        raise ScriptPackError("package signature is missing (SHA256SUMS.sig)", 16)
    try:
        text = signature_file.read_text(encoding="utf-8")
    except (OSError, UnicodeError) as exc:
        raise ScriptPackError("package signature is unreadable", 16) from exc
    return verify_manifest_signature(sums, text)


def _safe_relative(value: str) -> str:
    path = PurePosixPath(value)
    if (not value or path.is_absolute() or ".." in path.parts or "." in path.parts
            or "\\" in value or path.as_posix() != value):
        raise ScriptPackError(f"unsafe package path: {value}", 11)
    return value


def package_directory(root: Path) -> Path:
    stage = root / "tmp/grayrouter-m6"
    candidates = sorted(path for path in stage.glob("GrayRouter-*") if path.is_dir() and not path.is_symlink())
    if len(candidates) == 1:
        return candidates[0]
    if not candidates and all((stage / name).is_file() for name in ("VERSION", "SHA256SUMS", "package-files.txt")):
        return stage
    raise ScriptPackError("staged script package is missing or ambiguous", 11)


def validate_package(root: Path) -> tuple[Path, str, dict[str, Path]]:
    source = package_directory(root)
    version = (source / "VERSION").read_text(encoding="utf-8").strip()
    flat_remote_stage = (
        source == root / "tmp/grayrouter-m6"
        and all((source / name).is_file() for name in ("SHA256SUMS", "package-files.txt"))
    )
    if not VERSION_RE.fullmatch(version) or (
        source.name != f"GrayRouter-{version}" and not flat_remote_stage
    ):
        raise ScriptPackError("package version does not match its directory", 11)

    rows: dict[str, str] = {}
    sums_raw = (source / "SHA256SUMS").read_bytes()
    for line in sums_raw.decode("utf-8-sig").splitlines():
        match = HASH_ROW_RE.fullmatch(line)
        if not match:
            raise ScriptPackError("package SHA256SUMS has an invalid row", 11)
        name = _safe_relative(match.group(2))
        if name in rows:
            raise ScriptPackError(f"duplicate package digest: {name}", 11)
        rows[name] = match.group(1).lower()

    listed: list[str] = []
    for line in (source / "package-files.txt").read_text(encoding="utf-8-sig").splitlines():
        value = line.strip()
        if value and not value.startswith("#"):
            listed.append(_safe_relative(value))
    if len(listed) != len(set(listed)):
        raise ScriptPackError("package-files.txt contains duplicate paths", 11)
    if set(listed) != set(rows):
        raise ScriptPackError("package-files.txt and SHA256SUMS disagree", 11)
    if not REQUIRED_ROUTER_SCRIPTS.issubset(rows):
        raise ScriptPackError("package lacks required backup/restore scripts", 11)

    files: dict[str, Path] = {}
    for name, expected in rows.items():
        path = source.joinpath(*PurePosixPath(name).parts)
        if path.is_symlink() or not path.is_file():
            raise ScriptPackError(f"package file is missing or not regular: {name}", 11)
        if not path.resolve().is_relative_to(source.resolve()):
            raise ScriptPackError(f"package file escapes staging directory: {name}", 11)
        if sha256(path.read_bytes()) != expected:
            raise ScriptPackError(f"package digest mismatch: {name}", 11)
        files[name] = path

    actual: set[str] = set()
    for path in source.rglob("*"):
        if path.is_symlink():
            raise ScriptPackError("staged package contains a symbolic link", 11)
        if path.is_file() and path.name not in {"SHA256SUMS", SIGNATURE_NAME}:
            actual.add(path.relative_to(source).as_posix())
    if actual != set(rows):
        raise ScriptPackError("staged package contains unlisted or missing files", 11)
    # 发布签名：签的是 SHA256SUMS 的原样字节；preview 与 apply 都先过这一关。
    verify_package_signature(root, source, sums_raw)
    return source, version, files


def _is_lib_payload(path: PurePosixPath) -> bool:
    if path.parts[:1] != ("lib",):
        return False
    if path.suffix in {".py", ".sh"}:
        return True
    # QQBot 后端清单随脚本包部署（lib/qqbot/manifests/*.json）；只允许这一处 JSON。
    return path.suffix == ".json" and len(path.parts) == 4 and path.parts[1:3] == ("qqbot", "manifests")


def _is_deployed_payload(name: str) -> bool:
    path = PurePosixPath(name)
    if path.parts[0] == "lib":
        return _is_lib_payload(path)
    if path.parts[0] == "components":
        # 随包组件：components/<id>/<文件>（_ 开头是模板，不部署）
        return len(path.parts) >= 3 and not path.parts[1].startswith("_")
    return (path.parts[0] == "bin" and
            (path.suffix in {".py", ".sh"} or path.name == "ua3f"))


def _is_component_manifest(name: str) -> bool:
    path = PurePosixPath(name)
    return (len(path.parts) == 3 and path.parts[0] == "components"
            and not path.parts[1].startswith("_") and path.parts[2] == "manifest.json")


def _managed_destinations(root: Path, files: dict[str, Path] | None = None) -> dict[str, Path]:
    destinations: dict[str, Path] = {}
    if files is not None:
        for name, source in files.items():
            if _is_deployed_payload(name):
                destinations[(MANAGED_PREFIX / name).as_posix()] = source
            if _is_component_manifest(name):
                destinations[f"etc/grayrouter/components.d/{PurePosixPath(name).parts[1]}.json"] = source
    return destinations


def _version_path(root: Path) -> Path:
    return root / "var/lib/grayrouter/VERSION"


def _snapshot_dir(root: Path) -> Path:
    return root / "var/lib/grayrouter/snapshots"


def _installed_targets(root: Path) -> list[tuple[str, Path]]:
    found: dict[str, Path] = {}
    for directory in (root / "opt/grayrouter/bin", root / "opt/grayrouter/lib"):
        if not directory.is_dir():
            continue
        for path in (directory.rglob("*") if directory.name == "lib" else directory.iterdir()):
            if path.is_file() and not path.is_symlink() and (
                    directory.name == "lib" and (path.suffix in {".py", ".sh"}
                        or (path.suffix == ".json" and path.parent.name == "manifests"
                            and path.parent.parent.name == "qqbot"))
                    or directory.name == "bin" and (path.suffix in {".sh", ".py"} or path.name == "ua3f")):
                found[path.relative_to(root).as_posix()] = path
    components = root / "opt/grayrouter/components"
    if components.is_dir():
        for path in components.rglob("*"):
            if path.is_file() and not path.is_symlink():
                found[path.relative_to(root).as_posix()] = path
    manifests = root / "etc/grayrouter/components.d"
    if manifests.is_dir():
        for path in manifests.glob("*.json"):
            if path.is_file() and not path.is_symlink():
                found[path.relative_to(root).as_posix()] = path
    local_bin = root / "usr/local/bin"
    if local_bin.is_dir():
        for path in local_bin.iterdir():
            if not path.is_symlink() or path.suffix not in {".py", ".sh"}:
                continue
            expected = f"/opt/grayrouter/bin/{path.name}"
            try:
                if os.readlink(path) == expected:
                    found[path.relative_to(root).as_posix()] = path
            except OSError:
                continue
    marker = _version_path(root)
    if marker.is_file() and not marker.is_symlink():
        found[marker.relative_to(root).as_posix()] = marker
    return sorted(found.items())


def _snapshot_version(snapshot: Path) -> str:
    marker = Path(str(snapshot) + ".version")
    try:
        version = marker.read_text(encoding="utf-8").strip()
    except OSError:
        return "unknown"
    return version if version == "unknown" or VERSION_RE.fullmatch(version) else "unknown"


def create_snapshot(root: Path, kind: str) -> Path:
    if kind not in {"update", "rollback"}:
        raise ScriptPackError("invalid snapshot kind", 12)
    targets = _installed_targets(root)
    if not targets:
        raise ScriptPackError("no installed script files to preserve", 12)
    directory = _snapshot_dir(root)
    directory.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d_%H%M%S", time.gmtime())
    suffix = str(time.time_ns())
    snapshot = directory / f"scripts-{stamp}_pre-{kind}-{suffix}.tar.gz"
    current_version = "unknown"
    try:
        current_version = _version_path(root).read_text(encoding="utf-8").strip()
        if not VERSION_RE.fullmatch(current_version):
            current_version = "unknown"
    except OSError:
        pass

    try:
        with tarfile.open(snapshot, "x:gz") as archive:
            for relative, path in targets:
                archive.add(path, arcname=relative, recursive=False)
        version_file = Path(str(snapshot) + ".version")
        version_file.write_text(current_version + "\n", encoding="utf-8")
        os.chmod(version_file, 0o600)
    except Exception as exc:
        for path in (snapshot, Path(str(snapshot) + ".version")):
            try:
                path.unlink()
            except OSError:
                pass
        raise ScriptPackError(f"could not create a complete pre-change snapshot: {exc}", 12) from exc
    _prune_script_snapshots(directory)
    return snapshot


SCRIPT_SNAPSHOT_KEEP = 4


def _prune_script_snapshots(directory: Path, keep: int = SCRIPT_SNAPSHOT_KEEP) -> None:
    """脚本快照只留最近 keep 份（.version 一起删）；顺手清孤儿 .version。"""
    try:
        snaps = sorted(directory.glob("scripts-*.tar.gz"),
                       key=lambda p: (p.stat().st_mtime_ns, p.name), reverse=True)
    except OSError:
        return
    for old in snaps[keep:]:
        for path in (old, Path(str(old) + ".version")):
            try:
                path.unlink()
            except OSError:
                pass
    for ver in directory.glob("scripts-*.tar.gz.version"):
        if not Path(str(ver)[:-len(".version")]).exists():
            try:
                ver.unlink()
            except OSError:
                pass


def _safe_snapshot_members(snapshot: Path) -> dict[str, tarfile.TarInfo]:
    members: dict[str, tarfile.TarInfo] = {}
    try:
        with tarfile.open(snapshot, "r:gz") as archive:
            for member in archive.getmembers():
                name = _safe_relative(member.name)
                path = PurePosixPath(name)
                allowed = (
                    path.parts[:3] == ("opt", "grayrouter", "bin")
                    and (path.suffix in {".sh", ".py"} or path.name == "ua3f")
                    or path.parts[:3] == ("opt", "grayrouter", "lib")
                    and (path.suffix in {".py", ".sh"}
                         or (path.suffix == ".json" and len(path.parts) >= 6
                             and path.parts[3:5] == ("qqbot", "manifests")))
                    or path.parts[:3] == ("opt", "grayrouter", "components")
                    and len(path.parts) >= 4
                    or path.parts[:3] == ("etc", "grayrouter", "components.d")
                    and len(path.parts) == 4 and path.suffix == ".json"
                    or path.parts[:3] == ("usr", "local", "bin")
                    and path.suffix in {".py", ".sh"}
                    or name == "var/lib/grayrouter/VERSION"
                )
                if not allowed or name in members or not (member.isfile() or member.issym()):
                    raise ScriptPackError("snapshot contains an unsupported entry", 13)
                if member.issym():
                    link = member.linkname
                    if path.parts[:3] != ("usr", "local", "bin") or link != f"/opt/grayrouter/bin/{path.name}":
                        raise ScriptPackError("snapshot contains an unsafe symbolic link", 13)
                members[name] = member
    except (OSError, tarfile.TarError) as exc:
        raise ScriptPackError(f"snapshot is unreadable: {exc}", 13) from exc
    if not members:
        raise ScriptPackError("snapshot is empty", 13)
    return members


def _atomic_write(path: Path, data: bytes, mode: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    # 保持目录对其他账号可穿越（面板账号直连自检需要读 /opt/grayrouter/lib/qqbot）。
    parent_dir = path.parent
    while parent_dir != parent_dir.parent:
        try:
            os.chmod(parent_dir, 0o755)
        except OSError:
            pass
        parent_dir = parent_dir.parent
    temporary = path.with_name(f".{path.name}.{os.getpid()}.{time.time_ns()}.tmp")
    try:
        with temporary.open("xb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    finally:
        try:
            temporary.unlink()
        except OSError:
            pass


def _atomic_symlink(path: Path, target: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.{os.getpid()}.{time.time_ns()}.tmp")
    try:
        os.symlink(target, temporary)
        os.replace(temporary, path)
    finally:
        try:
            temporary.unlink()
        except OSError:
            pass


def restore_snapshot(root: Path, snapshot: Path) -> str:
    members = _safe_snapshot_members(snapshot)
    current = dict(_installed_targets(root))
    wanted = set(members)
    for relative, path in current.items():
        if relative not in wanted:
            if path.is_dir() and not path.is_symlink():
                raise ScriptPackError("refusing to remove a directory while restoring", 13)
            path.unlink(missing_ok=True)
    with tarfile.open(snapshot, "r:gz") as archive:
        for relative, member in members.items():
            destination = root.joinpath(*PurePosixPath(relative).parts)
            if member.issym():
                if destination.is_symlink() or destination.exists():
                    destination.unlink()
                _atomic_symlink(destination, member.linkname)
            else:
                source = archive.extractfile(member)
                if source is None:
                    raise ScriptPackError("snapshot payload is incomplete", 13)
                if destination.is_symlink():
                    destination.unlink()
                _atomic_write(destination, source.read(), member.mode & 0o777)
    return _snapshot_version(snapshot)


def _matching_snapshots(root: Path) -> list[Path]:
    directory = _snapshot_dir(root)
    if not directory.is_dir():
        return []
    return sorted(
        (path for path in directory.iterdir() if path.is_file() and SNAPSHOT_RE.fullmatch(path.name)),
        key=lambda path: (path.stat().st_mtime_ns, path.name),
        reverse=True,
    )


def select_snapshot(root: Path, target: str) -> Path:
    snapshots = _matching_snapshots(root)
    if target == "previous":
        try:
            current = _version_path(root).read_text(encoding="utf-8").strip()
        except OSError:
            current = "unknown"
        snapshots = [path for path in snapshots if _snapshot_version(path) != current]
        if not snapshots:
            raise ScriptPackError("no previous script snapshot found", 3)
        selected = snapshots[0]
    else:
        if not VERSION_RE.fullmatch(target):
            raise ScriptPackError("invalid script version", 2)
        matches = [path for path in snapshots if _snapshot_version(path) == target]
        if not matches:
            raise ScriptPackError("script version snapshot not found", 3)
        selected = matches[0]
    _safe_snapshot_members(selected)
    return selected


def _write_update(root: Path, files: dict[str, Path], version: str) -> None:
    destinations = _managed_destinations(root, files)
    if not destinations:
        raise ScriptPackError("package has no deployable script files", 11)
    for relative, source in sorted(destinations.items()):
        destination = root.joinpath(*PurePosixPath(relative).parts)
        mode = 0o755 if source.name.endswith((".sh", ".py")) or source.name == "ua3f" else 0o644
        # 目录默认受 root umask(077) 影响成 0700；面板账号直连自检脚本需要能读包（lib/qqbot 等）。
        parent = destination.parent
        parent.mkdir(parents=True, exist_ok=True)
        while parent != root and parent != parent.parent:
            try:
                os.chmod(parent, 0o755)
            except OSError:
                pass
            parent = parent.parent
        _atomic_write(destination, source.read_bytes(), mode)
    local_bin = root / "usr/local/bin"
    for relative in sorted(destinations):
        package_path = PurePosixPath(relative)
        if package_path.parts[2] != "bin" or package_path.suffix not in {".sh", ".py"}:
            continue
        name = package_path.name
        link = local_bin / name
        expected = f"/opt/grayrouter/bin/{name}"
        if link.is_symlink() and os.readlink(link) == expected:
            continue
        if link.exists() and not link.is_symlink():
            raise ScriptPackError(f"refusing to replace a non-link compatibility command: {link}", 14)
        if link.is_symlink():
            link.unlink()
        _atomic_symlink(link, expected)
    _atomic_write(_version_path(root), (version + "\n").encode("utf-8"), 0o644)


def update(root: Path, apply: bool = False) -> int:
    try:
        _, version, files = validate_package(root)
        destinations = _managed_destinations(root, files)
        if not destinations:
            raise ScriptPackError("package has no deployable script files", 11)
        changed: list[str] = []
        for relative, source in sorted(destinations.items()):
            target = root.joinpath(*PurePosixPath(relative).parts)
            if not target.is_file() or target.is_symlink() or target.read_bytes() != source.read_bytes():
                changed.append("/" + relative)
        current_marker = _version_path(root)
        try:
            current_version = current_marker.read_text(encoding="utf-8").strip()
        except OSError:
            current_version = "unknown"
        # 防降级：旧签名包可被重放来装回有漏洞的版本（TUF anti-rollback 思路）；回退请走 script-rollback 快照。
        if VERSION_RE.fullmatch(current_version):
            new_key = tuple(int(part) for part in version.split("."))
            cur_key = tuple(int(part) for part in current_version.split("."))
            if new_key < cur_key:
                raise ScriptPackError(
                    f"refusing to downgrade scripts from {current_version} to {version}; use script-rollback", 17)
        if current_version != version:
            changed.append("/var/lib/grayrouter/VERSION")
        if not apply:
            print("UPDATE|PREVIEW|OK")
            for path in changed:
                print(f"UPDATE|FILE|{path}")
            return 0

        snapshot = create_snapshot(root, "update")
        try:
            _write_update(root, files, version)
        except Exception as exc:
            try:
                restore_snapshot(root, snapshot)
            except Exception as rollback_exc:
                print(f"UPDATE|ERROR|{exc}; automatic restore failed: {rollback_exc}", file=sys.stderr)
                return 15
            print(f"UPDATE|ERROR|{exc}; previous files restored", file=sys.stderr)
            return 13
        print(f"UPDATE|SNAPSHOT|{snapshot.name}")
        print("UPDATE|APPLY|OK")
        return 0
    except (OSError, UnicodeError, ScriptPackError) as exc:
        code = exc.code if isinstance(exc, ScriptPackError) else 11
        print(f"UPDATE|ERROR|{exc}", file=sys.stderr)
        return code


def rollback(root: Path, target: str) -> int:
    try:
        selected = select_snapshot(root, target)
        before = create_snapshot(root, "rollback")
        try:
            version = restore_snapshot(root, selected)
        except Exception as exc:
            try:
                restore_snapshot(root, before)
            except Exception as rollback_exc:
                raise ScriptPackError(
                    f"restore failed ({exc}) and safety restore failed ({rollback_exc}); snapshot {before.name}", 5
                ) from exc
            raise ScriptPackError(f"restore failed; current scripts restored from {before.name}: {exc}", 5) from exc
        print(f"ROLLBACK_OK|{version}|{before.name}")
        return 0
    except (OSError, UnicodeError, ScriptPackError) as exc:
        code = exc.code if isinstance(exc, ScriptPackError) else 5
        print(f"ROLLBACK_ERROR|{exc}", file=sys.stderr)
        return code


def main(argv: Iterable[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if os.name != "posix" or not hasattr(os, "geteuid") or os.geteuid() != 0:
        print("scriptpack commands require the installed root-owned service", file=sys.stderr)
        return 5
    if len(args) == 2 and args[0] == "update" and args[1] == "preview":
        return update(Path("/"), False)
    if len(args) == 3 and args[0] == "update" and args[1:] == ["apply", "--dry-run"]:
        return update(Path("/"), True)
    if len(args) == 3 and args[0] == "rollback" and args[2] == "--yes":
        target = args[1]
        if target != "previous" and not VERSION_RE.fullmatch(target):
            print("ROLLBACK_ERROR|invalid script version", file=sys.stderr)
            return 2
        return rollback(Path("/"), target)
    print("usage: scriptpack.py update preview | update apply --dry-run | rollback <previous|X.Y.Z> --yes",
          file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
