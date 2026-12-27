#!/usr/bin/env python3
"""GrayRouter 脚本包发布签名工具（Ed25519 分离签名，RFC 8032）。

签的是包内 GrayRouter-<ver>/SHA256SUMS 的**原样字节**；
签名文件 SHA256SUMS.sig 放在 zip 根（与 GrayRouter-<ver>/ 同级），一行：
    GRSIG1 <key-id> <base64(64 字节签名)>

用法：
    python tools/sign_release.py keygen --out <dir> [--key-id k1]
    python tools/sign_release.py sign  <GrayRouter-X.Y.Z.zip> --key <k1-ed25519.key> --key-id k1
    python tools/sign_release.py verify <GrayRouter-X.Y.Z.zip>
    python tools/sign_release.py show-keys
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import os
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "Ubuntuflie" / "lib"))
import scriptpack  # noqa: E402

SIGNATURE_NAME = scriptpack.SIGNATURE_NAME
SIGNATURE_PREFIX = scriptpack.SIGNATURE_PREFIX
ZIP_STAMP = (2026, 12, 16, 0, 0, 0)


def _manifest_name(names: list[str]) -> str:
    candidates = [n for n in names if n.count("/") == 1 and n.endswith("/SHA256SUMS")
                  and n.startswith("GrayRouter-")]
    if len(candidates) != 1:
        raise SystemExit("zip 里找不到唯一的 GrayRouter-<ver>/SHA256SUMS")
    return candidates[0]


def _signature_info() -> zipfile.ZipInfo:
    info = zipfile.ZipInfo(SIGNATURE_NAME, date_time=ZIP_STAMP)
    info.create_system = 3
    info.external_attr = 0o100644 << 16
    return info


def _rewrite_with_signature(zip_path: Path, signature_line: bytes) -> None:
    """把 zip 重写一份：原条目照抄 + 根级 SHA256SUMS.sig（旧的同名条目被替换，不会重复）。"""
    temporary = zip_path.with_name(zip_path.name + ".sig.tmp")
    if temporary.exists():
        temporary.unlink()
    try:
        with zipfile.ZipFile(zip_path) as source, zipfile.ZipFile(temporary, "x") as target:
            for info in source.infolist():
                if info.filename == SIGNATURE_NAME:
                    continue
                data = source.read(info.filename)
                copy = zipfile.ZipInfo(info.filename, date_time=info.date_time)
                copy.create_system = info.create_system
                copy.external_attr = info.external_attr
                target.writestr(copy, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
            target.writestr(_signature_info(), signature_line, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
        os.replace(temporary, zip_path)
    finally:
        if temporary.exists():
            try:
                temporary.unlink()
            except OSError:
                pass


def sign_zip(zip_path: Path, private_key, key_id: str) -> str:
    """用 Ed25519 私钥给候选包签名（就地重写 zip），返回签名行文本。"""
    with zipfile.ZipFile(zip_path) as archive:
        manifest = _manifest_name(archive.namelist())
        sums = archive.read(manifest)
    signature = private_key.sign(sums)
    line = f"{SIGNATURE_PREFIX} {key_id} {base64.b64encode(signature).decode('ascii')}\n"
    _rewrite_with_signature(zip_path, line.encode("ascii"))
    return line.strip()


def verify_zip(zip_path: Path) -> tuple[str, str]:
    """用内置信任公钥验签，返回 (key_id, manifest 路径)；失败抛 SystemExit。"""
    with zipfile.ZipFile(zip_path) as archive:
        names = archive.namelist()
        if len(names) != len(set(names)):
            raise SystemExit("zip 含重复条目")
        if SIGNATURE_NAME not in names:
            raise SystemExit("未签名：zip 根缺少 SHA256SUMS.sig")
        manifest = _manifest_name(names)
        text = archive.read(SIGNATURE_NAME).decode("utf-8")
        sums = archive.read(manifest)
    try:
        key_id = scriptpack.verify_manifest_signature(sums, text)
    except scriptpack.ScriptPackError as exc:
        raise SystemExit(f"验签失败：{exc}") from exc
    return key_id, manifest


def _cmd_keygen(args: argparse.Namespace) -> int:
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    key_path = out / f"{args.key_id}-ed25519.key"
    if key_path.exists():
        raise SystemExit(f"拒绝覆盖已有私钥：{key_path}")
    key = Ed25519PrivateKey.generate()
    key_path.write_bytes(key.private_bytes(
        serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    public = key.public_key()
    (out / f"{args.key_id}-ed25519.pub").write_bytes(
        public.public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo))
    raw = public.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    (out / f"{args.key_id}-ed25519.pub.hex").write_text(raw.hex() + "\n", encoding="ascii")
    print(f"已生成 {args.key_id}：私钥 {key_path}（不要入库、不要外传）")
    print(f"公钥 hex（填进 Ubuntuflie/lib/scriptpack.py 的 TRUSTED_RELEASE_KEYS）：{raw.hex()}")
    return 0


class _PureEd25519Key:
    """RFC 8032 Ed25519 签名（纯标准库；无 cryptography 环境也能签名，与内置验签同源）。"""

    def __init__(self, seed: bytes):
        self.seed = seed

    def sign(self, message: bytes) -> bytes:
        p, L, B = scriptpack._ED_P, scriptpack._ED_L, scriptpack._ED_B
        h = hashlib.sha512(self.seed).digest()
        a = int.from_bytes(h[:32], "little")
        a &= (1 << 254) - 8
        a |= 1 << 254
        prefix = h[32:]

        def encode(point):
            x, y = point
            return (y | ((x & 1) << 255)).to_bytes(32, "little")

        r = int.from_bytes(hashlib.sha512(prefix + message).digest(), "little") % L
        R = scriptpack._ed_mul(B, r)
        A = scriptpack._ed_mul(B, a)
        k = int.from_bytes(hashlib.sha512(encode(R) + encode(A) + message).digest(), "little") % L
        S = (r + k * a) % L
        return encode(R) + S.to_bytes(32, "little")


_ED25519_PKCS8_PREFIX = bytes.fromhex("302e020100300506032b657004220420")


def _load_pure_private_key(path: Path):
    """解析 Ed25519 PKCS8 PEM（固定 48 字节 DER 前缀 + 32 字节 seed）。"""
    body = []
    in_body = False
    for line in path.read_text(encoding="ascii").splitlines():
        if line.startswith("-----BEGIN PRIVATE KEY-----"):
            in_body = True
            continue
        if line.startswith("-----END PRIVATE KEY-----"):
            break
        if in_body:
            body.append(line.strip())
    raw = base64.b64decode("".join(body))
    if len(raw) != 48 or not raw.startswith(_ED25519_PKCS8_PREFIX):
        raise SystemExit("私钥不是 Ed25519 PKCS8 PEM（纯标准库解析失败）")
    return _PureEd25519Key(raw[16:])


def _load_private_key(path: Path):
    if not path.is_file():
        raise SystemExit(f"私钥文件不存在：{path}")
    try:
        from cryptography.hazmat.primitives import serialization
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    except ImportError:
        return _load_pure_private_key(path)
    key = serialization.load_pem_private_key(path.read_bytes(), password=None)
    if not isinstance(key, Ed25519PrivateKey):
        raise SystemExit("私钥不是 Ed25519 PKCS8 PEM")
    return key


def _cmd_sign(args: argparse.Namespace) -> int:
    zip_path = Path(args.zip)
    if not zip_path.is_file():
        raise SystemExit(f"候选包不存在：{zip_path}")
    key = _load_private_key(Path(args.key))
    line = sign_zip(zip_path, key, args.key_id)
    key_id, manifest = verify_zip(zip_path)
    print(f"SIGNED {zip_path.name} key={key_id} manifest={manifest}")
    return 0


def _cmd_verify(args: argparse.Namespace) -> int:
    key_id, manifest = verify_zip(Path(args.zip))
    print(f"OK key={key_id} manifest={manifest}")
    return 0


def _cmd_show_keys(_args: argparse.Namespace) -> int:
    for key_id, public_hex in scriptpack.TRUSTED_RELEASE_KEYS.items():
        print(f"{key_id} {public_hex}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("keygen", help="生成 Ed25519 发布密钥对（私钥只写本地目录）")
    p.add_argument("--out", required=True)
    p.add_argument("--key-id", default="k1")
    p.set_defaults(func=_cmd_keygen)

    p = sub.add_parser("sign", help="给候选包签名（就地重写 zip，sig 放 zip 根）")
    p.add_argument("zip")
    p.add_argument("--key", required=True, help="Ed25519 PKCS8 PEM 私钥")
    p.add_argument("--key-id", default="k1")
    p.set_defaults(func=_cmd_sign)

    p = sub.add_parser("verify", help="用 scriptpack 内置公钥验签")
    p.add_argument("zip")
    p.set_defaults(func=_cmd_verify)

    p = sub.add_parser("show-keys", help="打印内置信任公钥")
    p.set_defaults(func=_cmd_show_keys)

    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except zipfile.BadZipFile as exc:
        raise SystemExit(f"不是有效的 zip：{exc}") from exc


if __name__ == "__main__":
    raise SystemExit(main())
