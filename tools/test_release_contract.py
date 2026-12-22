"""离线回归：需本机已缓存 .NET SDK、win-x64 运行时与项目 NuGet 包。"""
import base64
import hashlib
import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

import export_layout as layout
import make_release as build
import prepare_router_candidate as router
import sign_release
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

sys.path.insert(0, str(build.ROOT / 'Ubuntuflie' / 'lib'))
import scriptpack

# RFC 8032 测试向量 1 的私钥/公钥（公开的测试密钥，不用于发布）。
TEST_KEY_ID = 'test1'
TEST_PRIVATE = Ed25519PrivateKey.from_private_bytes(bytes.fromhex(
    '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60'))
TEST_PUBLIC_HEX = 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a'


class ReleaseContract(unittest.TestCase):
    def setUp(self):
        scratch = build.ROOT / 'tmp' / 'release-contract'
        scratch.mkdir(parents=True, exist_ok=True)
        temp = tempfile.TemporaryDirectory(dir=scratch)
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.source = self.root / 'source'
        self.source.mkdir()
        self.release = self.root / 'release'
        self.export = self.root / 'export'
        self.env = dict(os.environ, NETPANEL_EXPORT_ROOT=str(self.export),
                        RestoreConfigFile=str(self.root / 'NuGet.Config'),
                        DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE='true', NuGetAudit='false')
        (self.root / 'NuGet.Config').write_text(
            '<configuration><packageSources><clear /></packageSources></configuration>', encoding='utf-8')
        # 只复制索引所列路径在工作树中的内容，避免把被忽略的冻结包或构建缓存带入。
        paths = layout.git_paths('ls-files', '-z')
        # 未提交的本轮新增源码在交接期间尚未进入索引；只显式补入受控文件。
        paths.update(map(layout.PurePosixPath, ['Ubuntuflie/lib/scriptpack.py', 'Ubuntuflie/package-files.txt',
                                              'tools/prepare_router_candidate.py', 'tools/sign_release.py',
                                              'Ubuntuflie/bin/grayrouter-selftest.sh']))
        layout.write_worktree_copy(build.ROOT, self.source, {p for p in paths if not layout.is_excluded(p)})
        self.assertFalse((self.source / 'Ubuntuflie/GrayRouter-1.51.4.zip').exists())
        self.assertTrue((self.source / 'Windowsfile/src/assets/GrayRouter.zip').is_file())
        trusted = mock.patch.dict(scriptpack.TRUSTED_RELEASE_KEYS, {TEST_KEY_ID: TEST_PUBLIC_HEX})
        trusted.start()
        self.addCleanup(trusted.stop)

    def tool(self, script, success=True):
        result = subprocess.run([sys.executable, '-B', str(build.ROOT / 'tools' / script), '--final',
                                 '--source-root', str(self.source), '--release-root', str(self.release)],
                                cwd=build.ROOT, env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(result.returncode == 0, success, result.stdout.decode(errors='replace'))

    def test_missing_or_changed_frozen_inputs(self):
        for relative in ('Windowsfile/src/assets/GrayRouter.zip', 'Ubuntuflie/SHA256SUMS'):
            path = self.source / relative
            original = path.read_bytes()
            path.unlink()
            self.tool('make_release.py', False)
            path.write_bytes(b'bad')
            self.tool('make_release.py', False)
            path.write_bytes(original)
            self.assertFalse(list(self.release.glob('NetPanel-*')))

    def test_clean_package_export_and_update(self):
        self.package_and_export()

    def test_router_combination(self):
        asset = self.source / 'Windowsfile/src/assets/GrayRouter.zip'
        frozen = asset.read_bytes()
        historical = self.source / 'Ubuntuflie/SHA256SUMS'
        original = historical.read_bytes()
        historical.write_bytes(original + original)
        self.tool('make_release.py', False)
        historical.write_bytes(original)
        first, second = self.root / 'a.zip', self.root / 'b.zip'
        router.prepare(self.source, first)
        router.prepare(self.source, second)
        self.assertEqual(first.read_bytes(), second.read_bytes())
        self.assertEqual(asset.read_bytes(), frozen)
        self.assertEqual(build.sha256(first), build.sha256(second))
        router.validate(first, self.source)
        embedded = self.source / 'Windowsfile/src/assets/GrayRouter.zip'
        router.validate(embedded, self.source)
        # 出厂嵌入包 = prepare 产物 + 根级 SHA256SUMS.sig（k1 签名）；除签名外逐条一致。
        with zipfile.ZipFile(first) as plain, zipfile.ZipFile(embedded) as shipped:
            self.assertIn('SHA256SUMS.sig', shipped.namelist())
            self.assertEqual(plain.namelist(), [n for n in shipped.namelist() if n != 'SHA256SUMS.sig'])
            for name in plain.namelist():
                self.assertEqual(plain.read(name), shipped.read(name))
        bad_hash = self.root / "bad-hash.zip"
        shutil.copy2(first, bad_hash)
        with zipfile.ZipFile(first) as source_archive, zipfile.ZipFile(bad_hash, "w") as changed_archive:
            for info in source_archive.infolist():
                data = source_archive.read(info.filename)
                if info.filename.endswith("bin/grayrouter-restore.sh"):
                    data = b"tampered"
                changed_archive.writestr(info, data)
        with self.assertRaises(SystemExit):
            router.validate(bad_hash, self.source)
        bad_manifest = self.root / "bad-manifest.zip"
        with zipfile.ZipFile(first) as original_archive, zipfile.ZipFile(bad_manifest, "w") as changed_archive:
            for info in original_archive.infolist():
                data = original_archive.read(info.filename)
                if info.filename.endswith("SHA256SUMS"):
                    data += b"0" * 64 + b"  extra.sh\n"
                changed_archive.writestr(info, data)
        with self.assertRaises(SystemExit):
            router.validate(bad_manifest, self.source)
        with self.assertRaises(SystemExit):
            router.prepare(self.source, first)
        with zipfile.ZipFile(first) as archive:
            manifest = archive.read("GrayRouter-1.55.0/SHA256SUMS").decode().splitlines()
            self.assertEqual(len(manifest) + 1, len(archive.namelist()))
            for row in manifest:
                digest, name = row.split('  ', 1)
                data = archive.read("GrayRouter-1.55.0/" + name)
                self.assertEqual(data, (self.source / 'Ubuntuflie' / name).read_bytes())
                self.assertEqual(digest.lower(), hashlib.sha256(data).hexdigest())
        package_manifest = self.source / 'Ubuntuflie/package-files.txt'
        manifest_original = package_manifest.read_bytes()
        for name in router.REQUIRED:
            rows = manifest_original.decode('utf-8-sig').splitlines()
            package_manifest.write_text('\n'.join(row for row in rows if row != name) + '\n', encoding='utf-8')
            with self.assertRaises(SystemExit, msg=name):
                router.prepare(self.source, self.root / 'bad.zip')
            package_manifest.write_bytes(manifest_original)
            source = self.source / 'Ubuntuflie' / name
            original = source.read_bytes()
            source.unlink()
            with self.assertRaises((SystemExit, FileNotFoundError), msg=name):
                router.prepare(self.source, self.root / 'bad.zip')
            source.write_bytes(original)
        self.assertFalse((self.root / 'bad.zip').exists())

    def stage_script_package(self, signed=True):
        candidate = self.root / 'scriptpack.zip'
        if candidate.exists():
            candidate.unlink()
        router.prepare(self.source, candidate)
        if signed:
            sign_release.sign_zip(candidate, TEST_PRIVATE, TEST_KEY_ID)
        with zipfile.ZipFile(candidate) as archive:
            archive.extractall(self.root / 'device-root/tmp/grayrouter-m6')
        return self.root / 'device-root'

    def test_scriptpack_preview_and_successful_previous_rollback(self):
        root = self.stage_script_package()
        binary = root / 'opt/grayrouter/bin/grayrouter-restore.sh'
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(b'old restore\n')
        marker = root / 'var/lib/grayrouter/VERSION'
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text('1.50.0\n', encoding='utf-8')

        self.assertEqual(scriptpack.update(root, apply=False), 0)
        self.assertEqual(binary.read_bytes(), b'old restore\n')
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.50.0\n')
        self.assertFalse((root / 'var/lib/grayrouter/snapshots').exists())

        self.assertEqual(scriptpack.update(root, apply=True), 0)
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.55.0\n')
        self.assertEqual(binary.read_bytes(), (self.source / 'Ubuntuflie/bin/grayrouter-restore.sh').read_bytes())

        self.assertEqual(scriptpack.rollback(root, 'previous'), 0)
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.50.0\n')
        self.assertEqual(binary.read_bytes(), b'old restore\n')

    def test_scriptpack_rejects_missing_and_tampered_files_without_changes(self):
        root = self.stage_script_package()
        binary = root / 'opt/grayrouter/bin/grayrouter-restore.sh'
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(b'old restore\n')
        marker = root / 'var/lib/grayrouter/VERSION'
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text('1.50.0\n', encoding='utf-8')

        staged = next((root / 'tmp/grayrouter-m6').glob('GrayRouter-*'))
        (staged / 'bin/grayrouter-configbackup.sh').unlink()
        self.assertNotEqual(scriptpack.update(root, apply=True), 0)
        self.assertEqual(binary.read_bytes(), b'old restore\n')
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.50.0\n')
        self.assertFalse((root / 'var/lib/grayrouter/snapshots').exists())

        self.stage_script_package()
        staged = next((root / 'tmp/grayrouter-m6').glob('GrayRouter-*'))
        (staged / 'bin/grayrouter-configbackup.sh').write_bytes(b'tampered\n')
        self.assertNotEqual(scriptpack.update(root, apply=True), 0)
        self.assertEqual(binary.read_bytes(), b'old restore\n')

    def test_scriptpack_partial_failure_restores_pre_update_snapshot(self):
        root = self.stage_script_package()
        binary = root / 'opt/grayrouter/bin/grayrouter-restore.sh'
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(b'old restore\n')
        marker = root / 'var/lib/grayrouter/VERSION'
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text('1.50.0\n', encoding='utf-8')

        original = scriptpack._atomic_write
        calls = 0

        def fail_once(path, data, mode):
            nonlocal calls
            calls += 1
            if calls == 2:
                raise OSError('synthetic write failure')
            return original(path, data, mode)

        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output), \
                mock.patch.object(scriptpack, '_atomic_write', side_effect=fail_once):
            self.assertEqual(scriptpack.update(root, apply=True), 13)
        self.assertIn('UPDATE|ERROR|', output.getvalue())
        self.assertNotIn('UPDATE|APPLY|OK', output.getvalue())
        self.assertEqual(binary.read_bytes(), b'old restore\n')
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.50.0\n')
        snapshots = list((root / 'var/lib/grayrouter/snapshots').glob('*.tar.gz'))
        self.assertEqual(len(snapshots), 1)

    def test_scriptpack_failed_rollback_keeps_current_version_and_reports_failure(self):
        root = self.stage_script_package()
        binary = root / 'opt/grayrouter/bin/grayrouter-restore.sh'
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(b'old restore\n')
        marker = root / 'var/lib/grayrouter/VERSION'
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text('1.50.0\n', encoding='utf-8')
        self.assertEqual(scriptpack.update(root, apply=True), 0)
        current_binary = binary.read_bytes()
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.55.0\n')

        original = scriptpack._atomic_write
        calls = 0

        def fail_once(path, data, mode):
            nonlocal calls
            calls += 1
            if calls == 1:
                raise OSError('synthetic rollback write failure')
            return original(path, data, mode)

        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output), \
                mock.patch.object(scriptpack, '_atomic_write', side_effect=fail_once):
            self.assertEqual(scriptpack.rollback(root, 'previous'), 5)
        self.assertIn('ROLLBACK_ERROR|', output.getvalue())
        self.assertNotIn('ROLLBACK_OK|', output.getvalue())
        self.assertEqual(binary.read_bytes(), current_binary)
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.55.0\n')

    def test_ed25519_rfc8032_vectors(self):
        vectors = [
            (TEST_PUBLIC_HEX, b'',
             'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155'
             '5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b'),
            ('3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c', b'\x72',
             '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da'
             '085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00'),
        ]
        for public_hex, message, signature_hex in vectors:
            public = bytes.fromhex(public_hex)
            signature = bytes.fromhex(signature_hex)
            self.assertTrue(scriptpack.ed25519_verify(public, message, signature))
            bad = bytearray(signature)
            bad[0] ^= 1
            self.assertFalse(scriptpack.ed25519_verify(public, message, bytes(bad)))
            self.assertFalse(scriptpack.ed25519_verify(public, message + b'!', signature))
            self.assertFalse(scriptpack.ed25519_verify(public[:-1], message, signature))
        # S >= L 的延展签名必须拒绝
        public = bytes.fromhex(TEST_PUBLIC_HEX)
        stretched = bytearray(bytes.fromhex(vectors[0][2]))
        stretched[32:] = (2**252 + 27742317777372353535851937790883648493).to_bytes(32, 'little')
        self.assertFalse(scriptpack.ed25519_verify(public, b'', bytes(stretched)))

    def test_signed_candidate_validates_and_bad_signature_is_rejected(self):
        signed = self.root / 'signed.zip'
        router.prepare(self.source, signed)
        with self.assertRaises(SystemExit):
            sign_release.verify_zip(signed)  # 还没签
        sign_release.sign_zip(signed, TEST_PRIVATE, TEST_KEY_ID)
        key_id, manifest = sign_release.verify_zip(signed)
        self.assertEqual(key_id, TEST_KEY_ID)
        self.assertEqual(manifest, 'GrayRouter-1.55.0/SHA256SUMS')
        router.validate(signed, self.source)  # prepare.validate 也验签
        with zipfile.ZipFile(signed) as archive:
            names = archive.namelist()
            rows = archive.read('GrayRouter-1.55.0/SHA256SUMS').decode().splitlines()
            self.assertEqual(names.count('SHA256SUMS.sig'), 1)
            self.assertEqual(len(names), len(rows) + 2)
            self.assertIn('SHA256SUMS.sig', names)
        # 重复签名：替换旧条目，不重复
        sign_release.sign_zip(signed, TEST_PRIVATE, TEST_KEY_ID)
        with zipfile.ZipFile(signed) as archive:
            self.assertEqual(archive.namelist().count('SHA256SUMS.sig'), 1)
        self.assertEqual(sign_release.verify_zip(signed)[0], TEST_KEY_ID)
        # 改签名里的一个字节 → sign_release 与 prepare.validate 都拒绝
        bad = self.root / 'bad-sig.zip'
        with zipfile.ZipFile(signed) as source, zipfile.ZipFile(bad, 'w') as target:
            for info in source.infolist():
                data = source.read(info.filename)
                if info.filename == 'SHA256SUMS.sig':
                    head, key, blob = data.decode().split()
                    raw = bytearray(base64.b64decode(blob))
                    raw[0] ^= 1
                    data = f'{head} {key} {base64.b64encode(bytes(raw)).decode()}\n'.encode()
                target.writestr(info, data)
        with self.assertRaises(SystemExit):
            sign_release.verify_zip(bad)
        with self.assertRaises(SystemExit):
            router.validate(bad, self.source)
        # 换未知 key-id → 拒绝
        unknown = self.root / 'unknown-key.zip'
        with zipfile.ZipFile(signed) as source, zipfile.ZipFile(unknown, 'w') as target:
            for info in source.infolist():
                data = source.read(info.filename)
                if info.filename == 'SHA256SUMS.sig':
                    data = data.replace(b'GRSIG1 test1 ', b'GRSIG1 nokey ')
                target.writestr(info, data)
        with self.assertRaises(SystemExit):
            sign_release.verify_zip(unknown)

    def test_scriptpack_rejects_unsigned_and_tampered_signature(self):
        root = self.stage_script_package()
        binary = root / 'opt/grayrouter/bin/grayrouter-restore.sh'
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(b'old restore\n')
        marker = root / 'var/lib/grayrouter/VERSION'
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text('1.50.0\n', encoding='utf-8')
        signature = root / 'tmp/grayrouter-m6/SHA256SUMS.sig'
        original = signature.read_bytes()
        signature.unlink()
        self.assertEqual(scriptpack.update(root, apply=True), 16)
        self.assertEqual(binary.read_bytes(), b'old restore\n')
        self.assertFalse((root / 'var/lib/grayrouter/snapshots').exists())
        signature.write_bytes(original.replace(b'GRSIG1 test1 ', b'GRSIG1 test2 '))
        self.assertEqual(scriptpack.update(root, apply=False), 16)
        signature.write_bytes(b'GRSIG1 test1 ' + base64.b64encode(b'\x00' * 64) + b'\n')
        self.assertEqual(scriptpack.update(root, apply=True), 16)
        self.assertEqual(binary.read_bytes(), b'old restore\n')
        signature.write_bytes(original)
        self.assertEqual(scriptpack.update(root, apply=True), 0)
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.55.0\n')

    def test_scriptpack_rejects_downgrade(self):
        root = self.stage_script_package()
        binary = root / 'opt/grayrouter/bin/grayrouter-restore.sh'
        binary.parent.mkdir(parents=True, exist_ok=True)
        binary.write_bytes(b'old restore\n')
        marker = root / 'var/lib/grayrouter/VERSION'
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text('1.60.0\n', encoding='utf-8')
        self.assertEqual(scriptpack.update(root, apply=True), 17)
        self.assertEqual(marker.read_text(encoding='utf-8'), '1.60.0\n')
        self.assertEqual(binary.read_bytes(), b'old restore\n')
        self.assertFalse((root / 'var/lib/grayrouter/snapshots').exists())

    def package_and_export(self):
        self.tool('make_release.py')
        package, = self.release.glob('NetPanel-*')
        versions = json.loads((package / 'versions.json').read_bytes())
        self.assertEqual(versions['embeddedScriptPack'], '1.55.0')
        self.assertEqual(versions['embeddedScriptPackSha256'], build.sha256(
            self.source / 'Windowsfile/src/assets/GrayRouter.zip'))
        self.assertEqual(versions['embeddedScriptPackKind'], 'router-safety-candidate')
        exe = package / 'NetPanel.exe'
        with exe.open('r+b') as stream:
            original = stream.read(1)
            stream.seek(0)
            stream.write(b'!')
        self.tool('export_layout.py', False)
        self.assertFalse((self.export / layout.GITHUB_LAYOUT).exists())
        with exe.open('r+b') as stream:
            stream.write(original)
        private = package / 'data/remote.json'
        private.write_bytes(b'private')
        self.tool('export_layout.py', False)
        private.unlink()
        self.tool('export_layout.py')
        self.tool('export_layout.py', False)  # 已导出的布局不能被覆盖。
        public = self.export / layout.GITHUB_LAYOUT / 'release'
        zipped = public / (package.name + '.zip')
        self.assertEqual((public / 'SHA256SUMS').read_bytes(), ''.join(
            f'{build.sha256(p)}  {p.name}\n' for p in (zipped, exe)).encode())
        self.assertEqual(build.sha256(public / exe.name), build.sha256(exe))
        with zipfile.ZipFile(zipped) as archive:
            layout.assert_no_data({layout.PurePosixPath(p) for p in archive.namelist()}, '发布 ZIP')
            self.assertIn(f'{build.sha256(exe)}  NetPanel.exe\n',
                          archive.read(package.name + '/SHA256SUMS').decode())
        # 用真实导出目录模拟 GitHub 的附件列表与响应，走生产解析和下载校验。
        subprocess.run(['dotnet', 'test', str(build.TEST_PROJECT), '--filter',
                        'FullyQualifiedName~UpdaterContractTests'], cwd=build.ROOT, check=True,
                       env=dict(self.env, NETPANEL_TEST_RELEASE=str(public)))
        self.assertEqual((public.parent / 'verified.txt').read_text().lower(), build.sha256(exe))


if __name__ == '__main__':
    unittest.main()
