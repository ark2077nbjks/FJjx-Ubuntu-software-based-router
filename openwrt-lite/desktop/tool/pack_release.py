#!/usr/bin/env python3
"""发版打包（0.8.0+）：把当前构建打成 GitHub Release 资产 + sha256（不负责上传）。

前置步骤（人工执行）：
  1) 版本号三处一致：openwrt-lite/VERSION、desktop/pubspec.yaml（version: <ver>+N）、
     lib/core/config.dart（kAppVersion）
  2) python openwrt-lite/desktop/tool/build_pkg_asset.py      # 刷新内置包 assets/pkg/
  3) 在 openwrt-lite/desktop 下执行：flutter build windows --release
  4) 本脚本：python openwrt-lite/desktop/tool/pack_release.py

产物（仓库根 _release/，已 .gitignore；旧版本 grayrouter-* 文件会被清理）：
  grayrouter-desk-<ver>-windows-x64-setup.exe         安装版（Inno Setup，可在线更新）
  grayrouter-desk-<ver>-windows-x64-setup.exe.sha256
  grayrouter-desk-<ver>-windows-x64.zip               便携版
  grayrouter-desk-<ver>-windows-x64.zip.sha256
  grayrouter-openwrt-lite-<ver>.tar.gz                路由器端组件包（独立发布）
  grayrouter-openwrt-lite-<ver>.tar.gz.sha256

资产命名是桌面端在线更新的约定（lib/core/app_update.dart 的 setupAssetName / setupShaAssetName），
不要改名。

ISCC 查找顺序：环境变量 ISCC、PATH、%LOCALAPPDATA%\\Programs\\Inno Setup 6\\ISCC.exe、
C:\\Program Files (x86)\\Inno Setup 6\\ISCC.exe、C:\\Program Files\\Inno Setup 6\\ISCC.exe。
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tarfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
DESKTOP = os.path.abspath(os.path.join(HERE, '..'))
OL = os.path.abspath(os.path.join(DESKTOP, '..'))
REPO = os.path.abspath(os.path.join(OL, '..'))
REL = os.path.join(REPO, '_release')
BUILD = os.path.join(DESKTOP, 'build', 'windows', 'x64', 'runner', 'Release')
ISS_DIR = os.path.join(DESKTOP, 'windows', 'packaging', 'exe')
VER = open(os.path.join(OL, 'VERSION'), encoding='utf-8').read().strip()


def die(msg):
    print('ERROR:', msg)
    sys.exit(1)


# ---------------- 版本一致性预检 ----------------
if not re.fullmatch(r'\d+\.\d+\.\d+', VER):
    die(f'openwrt-lite/VERSION 不是三段数字版本：{VER!r}')
pub = open(os.path.join(DESKTOP, 'pubspec.yaml'), encoding='utf-8').read()
if not re.search(rf'^version: {re.escape(VER)}\+\d+$', pub, re.M):
    die(f'pubspec.yaml 的 version 不是 {VER}+N（先升版本）')
cfg = open(os.path.join(DESKTOP, 'lib', 'core', 'config.dart'), encoding='utf-8').read()
if f"kAppVersion = '{VER}'" not in cfg:
    die(f'lib/core/config.dart 的 kAppVersion 不是 {VER}')
pkg_ver_path = os.path.join(DESKTOP, 'assets', 'pkg', 'VERSION')
pkg_ver = open(pkg_ver_path, encoding='utf-8').read().strip() if os.path.isfile(pkg_ver_path) else ''
if pkg_ver != VER:
    die(f'assets/pkg/VERSION 还是 {pkg_ver!r}，先运行 python tool/build_pkg_asset.py')
if not os.path.isfile(os.path.join(BUILD, 'grayrouter_desk.exe')):
    die('缺 Release 构建，先 flutter build windows --release')
built_ver = open(os.path.join(BUILD, 'data', 'flutter_assets', 'assets', 'pkg', 'VERSION'), encoding='utf-8').read().strip()
if built_ver != VER:
    die(f'Release 构建里内嵌的安装包是 {built_ver!r}，先重新 flutter build windows --release')

os.makedirs(REL, exist_ok=True)
for f in sorted(os.listdir(REL)):
    if f.startswith('grayrouter-') and VER not in f:
        os.remove(os.path.join(REL, f))
        print('removed old', f)


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, 'rb') as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def write_sha(p):
    h = sha256_file(p)
    with open(p + '.sha256', 'w', newline='\n') as fh:
        fh.write(f'{h}  {os.path.basename(p)}\n')
    print('sha256', os.path.basename(p), h[:16], '...')
    return h


# ---------------- 1. 便携版 zip ----------------
zip_path = os.path.join(REL, f'grayrouter-desk-{VER}-windows-x64.zip')
with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED) as z:
    for root, dirs, files in os.walk(BUILD):
        dirs.sort()
        files.sort()
        rel = os.path.relpath(root, BUILD).replace('\\', '/')
        if rel != '.':
            z.writestr(rel + '/', '')
        for f in files:
            full = os.path.join(root, f)
            arc = f if rel == '.' else rel + '/' + f
            z.write(full, arc)
with zipfile.ZipFile(zip_path) as z:
    zv = z.read('data/flutter_assets/assets/pkg/VERSION').decode().strip()
    names = z.namelist()
if zv != VER:
    die(f'zip 内嵌 pkg VERSION={zv} != {VER}')
if 'file_selector_windows_plugin.dll' not in names:
    die('zip 缺少 file_selector_windows_plugin.dll')
print('zip', os.path.getsize(zip_path), 'bytes,', len(names), 'entries')
write_sha(zip_path)

# ---------------- 2. 路由器端组件包 tar.gz（独立发布） ----------------
tar_path = os.path.join(REL, f'grayrouter-openwrt-lite-{VER}.tar.gz')
with tarfile.open(tar_path, 'w:gz', compresslevel=9) as t:
    ti = tarfile.TarInfo('.')
    ti.type = tarfile.DIRTYPE
    ti.mode = 0o755
    t.addfile(ti)
    for root, dirs, files in os.walk(OL):
        dirs[:] = sorted(d for d in dirs if not (os.path.abspath(root) == os.path.abspath(OL) and d == 'desktop'))
        for d in dirs:
            full = os.path.join(root, d)
            arc = './' + os.path.relpath(full, OL).replace('\\', '/')
            ti = tarfile.TarInfo(arc)
            ti.type = tarfile.DIRTYPE
            ti.mode = 0o755
            t.addfile(ti)
        for f in sorted(files):
            if f.endswith(('.tmp', '.bak', '.orig', '.log')):
                continue
            full = os.path.join(root, f)
            arc = './' + os.path.relpath(full, OL).replace('\\', '/')
            t.add(full, arcname=arc, recursive=False)
with tarfile.open(tar_path) as t:
    tv = t.extractfile('./VERSION').read().decode().strip()
if tv != VER:
    die(f'tar VERSION={tv} != {VER}')
print('tar', os.path.getsize(tar_path), 'bytes')
write_sha(tar_path)

# ---------------- 3. 安装版 setup.exe（Inno Setup） ----------------
def find_iscc():
    cands = [os.environ.get('ISCC', '')]
    w = shutil.which('ISCC.exe') or shutil.which('iscc')
    if w:
        cands.append(w)
    la = os.environ.get('LOCALAPPDATA', '')
    if la:
        cands.append(os.path.join(la, 'Programs', 'Inno Setup 6', 'ISCC.exe'))
    cands += [
        r'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
        r'C:\Program Files\Inno Setup 6\ISCC.exe',
    ]
    for c in cands:
        if c and os.path.isfile(c):
            return c
    return None


iscc = find_iscc()
if not iscc:
    die('找不到 ISCC.exe：安装 Inno Setup 6 或设置环境变量 ISCC')
setup_name = f'grayrouter-desk-{VER}-windows-x64-setup.exe'
setup_path = os.path.join(REL, setup_name)
if os.path.isfile(setup_path):
    os.remove(setup_path)
r = subprocess.run(
    [iscc, f'/DAppVersion={VER}', 'inno_setup.iss'],
    cwd=ISS_DIR,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    text=True,
    encoding='utf-8',
    errors='replace',
)
tail = [ln for ln in (r.stdout or '').splitlines() if ln.strip()][-4:]
for ln in tail:
    print('  iscc>', ln)
if r.returncode != 0 or not os.path.isfile(setup_path):
    print(r.stdout or '')
    die(f'ISCC 编译失败（exit={r.returncode}）')
print('setup', os.path.getsize(setup_path), 'bytes')
write_sha(setup_path)

# ---------------- 汇总 ----------------
print('\n=== release assets ===')
for f in sorted(os.listdir(REL)):
    if VER in f:
        p = os.path.join(REL, f)
        print(f'{os.path.getsize(p):>12,}  {f}')
