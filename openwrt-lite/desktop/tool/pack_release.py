#!/usr/bin/env python3
"""发版打包（0.8.0+；0.8.3.1 起支持纯前端版本；0.10.0 起支持版本解耦的全量版本）：把当前构建打成 GitHub Release 资产 + sha256（不负责上传）。

两种模式：
  · 全量版本（--full；含 0.10.0 起桌面端 0.10.x 与组件包 0.8.x 版本号不同但同批发行的版本）：
      桌面端资产 + 路由器端组件包 tar.gz 一起打包。
  · 纯前端版本（--desktop-only；或未加 --full 且桌面端 kAppVersion 与组件包版本不同，如 0.8.3.1 对 0.8.3）：
      只打桌面端资产（setup / zip / sha256），不重打、不动路由器端组件包；
      pubspec.yaml 的 version 按 pub 规范写前三段+构建号（0.8.3.1 → 0.8.3+N）。
      版本真源：桌面端 = lib/core/config.dart 的 kAppVersion；路由器组件包 = openwrt-lite/VERSION。
  模式判定：--full / --desktop-only 显式指定优先；都未给时仅当 DESK_VER == PKG_VER 自动按全量。

前置步骤（人工执行）：
  1) 在 openwrt-lite/desktop 下执行：flutter build windows --release
     （全量版本先跑 python openwrt-lite/desktop/tool/build_pkg_asset.py 刷新内置包 assets/pkg/）
  2) 本脚本：python openwrt-lite/desktop/tool/pack_release.py [--full|--desktop-only]

产物（仓库根 _release/，已 .gitignore；旧版本桌面端资产会被清理）：
  grayrouter-desk-<kAppVersion>-windows-x64-setup.exe         安装版（Inno Setup，可在线更新）
  grayrouter-desk-<kAppVersion>-windows-x64-setup.exe.sha256
  grayrouter-desk-<kAppVersion>-windows-x64.zip               便携版
  grayrouter-desk-<kAppVersion>-windows-x64.zip.sha256
  grayrouter-openwrt-lite-<VERSION>.tar.gz                    路由器端组件包（仅全量版本）

资产命名是桌面端在线更新的约定（lib/core/app_update.dart 的 setupAssetName / setupShaAssetName），
不要改名。

ISCC 查找顺序：环境变量 ISCC、PATH、%LOCALAPPDATA%\\Programs\\Inno Setup 6\\ISCC.exe、
C:\\Program Files (x86)\\Inno Setup 6\\ISCC.exe、C:\\Program Files\\Inno Setup 6\\ISCC.exe。
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import zipfile

# Windows 控制台/CI 的默认代码页可能不是 UTF-8（如 cp1252），中文输出前统一切到 UTF-8，避免 UnicodeEncodeError。
for _s in (sys.stdout, sys.stderr):
    if hasattr(_s, 'reconfigure'):
        try:
            _s.reconfigure(encoding='utf-8', errors='replace')
        except Exception:
            pass

HERE = os.path.dirname(os.path.abspath(__file__))
DESKTOP = os.path.abspath(os.path.join(HERE, '..'))
OL = os.path.abspath(os.path.join(DESKTOP, '..'))
REPO = os.path.abspath(os.path.join(OL, '..'))
REL = os.path.join(REPO, '_release')
BUILD = os.path.join(DESKTOP, 'build', 'windows', 'x64', 'runner', 'Release')
ISS_DIR = os.path.join(DESKTOP, 'windows', 'packaging', 'exe')
# 路由器端组件包版本（openwrt-lite/VERSION，三段）；纯前端版本时保持不变。
PKG_VER = open(os.path.join(OL, 'VERSION'), encoding='utf-8').read().strip()
DESKTOP_ONLY_FLAG = '--desktop-only' in sys.argv[1:]
FULL_FLAG = '--full' in sys.argv[1:]
# --android：只把构建好的 APK 打成安卓 Release 资产（grayrouter-desk-<ver>-android.apk + .sha256），
# 不碰 Windows 资产（CI android job 没有 Windows 构建，也没有 ISCC）。
ANDROID_ONLY = '--android' in sys.argv[1:]


def die(msg):
    print('ERROR:', msg)
    sys.exit(1)


# ---------------- 版本一致性预检 ----------------
if not re.fullmatch(r'\d+\.\d+\.\d+', PKG_VER):
    die(f'openwrt-lite/VERSION 不是三段数字版本：{PKG_VER!r}')
cfg = open(os.path.join(DESKTOP, 'lib', 'core', 'config.dart'), encoding='utf-8').read()
_m = re.search(r"kAppVersion = '([^']+)'", cfg)
DESK_VER = _m.group(1) if _m else ''
if not re.fullmatch(r'\d+\.\d+\.\d+(?:\.\d+)?', DESK_VER):
    die(f'lib/core/config.dart 的 kAppVersion 不是 3~4 段数字版本：{DESK_VER!r}')
# 0.10.0 起桌面端（0.10.x）与组件包（0.8.x）版本有意长期解耦，版本号相等不再能代表「全量」：
# 显式旗标优先；都未给时，版本相等 → 全量，版本不同 → 按旧行为纯前端（只打桌面资产，不重打路由器组件包）。
if DESKTOP_ONLY_FLAG and FULL_FLAG:
    die('--full 与 --desktop-only 不能同时使用')
desktop_only = DESKTOP_ONLY_FLAG or (not FULL_FLAG and DESK_VER != PKG_VER)
pub = open(os.path.join(DESKTOP, 'pubspec.yaml'), encoding='utf-8').read()
# pub 规范 version 只能是三段+构建号：0.8.3.1 的 pubspec 写 0.8.3+N。
pub_base = '.'.join(DESK_VER.split('.')[:3])
if not re.search(rf'^version: {re.escape(pub_base)}\+\d+$', pub, re.M):
    die(f'pubspec.yaml 的 version 不是 {pub_base}+N（先升版本）')
def _index_ver(path):
    """从 assets/pkg/index.json 读内嵌组件包版本（0.8.6+ 切片索引）；缺文件/损坏返回 ''。"""
    try:
        with open(path, encoding='utf-8') as fh:
            return str(json.load(fh).get('version') or '')
    except Exception:
        return ''


pkg_ver = _index_ver(os.path.join(DESKTOP, 'assets', 'pkg', 'index.json'))
if pkg_ver != PKG_VER:
    die(f'assets/pkg/index.json 的版本是 {pkg_ver!r}，应为路由器端组件包版本 {PKG_VER}（全量版本先运行 python tool/build_pkg_asset.py）')
if not ANDROID_ONLY:
    if not os.path.isfile(os.path.join(BUILD, 'grayrouter_desk.exe')):
        die('缺 Release 构建，先 flutter build windows --release')
    built_ver = _index_ver(os.path.join(BUILD, 'data', 'flutter_assets', 'assets', 'pkg', 'index.json'))
    if built_ver != PKG_VER:
        die(f'Release 构建里内嵌的组件包是 {built_ver!r}，应为 {PKG_VER}，先重新 flutter build windows --release')
print(f'mode: {"android（APK " + DESK_VER + "）" if ANDROID_ONLY else ("desktop-only（纯前端 " + DESK_VER + "，组件包保持 " + PKG_VER + "）" if desktop_only else "full（桌面端 " + DESK_VER + " + 组件包 " + PKG_VER + "）")}')

os.makedirs(REL, exist_ok=True)
for f in sorted(os.listdir(REL)):
    if f.startswith('grayrouter-desk-') and DESK_VER not in f:
        os.remove(os.path.join(REL, f))
        print('removed old', f)
    elif not desktop_only and f.startswith('grayrouter-openwrt-lite-') and PKG_VER not in f:
        # 纯前端版本时保留上一版路由器端组件包（它是独立发布的，不随前端版本重建）。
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


# ---------------- 0. 安卓 APK（--android 专用；不碰 Windows 资产） ----------------
if ANDROID_ONLY:
    apk_src = os.path.join(DESKTOP, 'build', 'app', 'outputs', 'flutter-apk', 'app-release.apk')
    if not os.path.isfile(apk_src):
        die('缺 APK 构建，先 flutter build apk --release')
    with zipfile.ZipFile(apk_src) as z:
        try:
            av = str(json.loads(z.read('assets/flutter_assets/assets/pkg/index.json').decode('utf-8')).get('version') or '')
        except Exception:
            av = ''
    if av != PKG_VER:
        die(f'APK 内嵌组件包是 {av!r}，应为 {PKG_VER}（先 python tool/build_pkg_asset.py 再 flutter build apk --release）')
    apk_dst = os.path.join(REL, f'grayrouter-desk-{DESK_VER}-android.apk')
    if os.path.isfile(apk_dst):
        os.remove(apk_dst)
    shutil.copyfile(apk_src, apk_dst)
    print('apk', os.path.getsize(apk_dst), 'bytes')
    write_sha(apk_dst)
    print('\n=== release assets (android) ===')
    for f in sorted(os.listdir(REL)):
        if f.startswith(f'grayrouter-desk-{DESK_VER}-android.apk'):
            p = os.path.join(REL, f)
            print(f'{os.path.getsize(p):>12,}  {f}')
    sys.exit(0)

# ---------------- 1. 便携版 zip ----------------
zip_path = os.path.join(REL, f'grayrouter-desk-{DESK_VER}-windows-x64.zip')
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
    try:
        zv = str(json.loads(z.read('data/flutter_assets/assets/pkg/index.json').decode('utf-8')).get('version') or '')
    except Exception:
        zv = ''
    names = z.namelist()
if zv != PKG_VER:
    die(f'zip 内嵌组件包 index.json version={zv!r} != {PKG_VER}')
if 'file_selector_windows_plugin.dll' not in names:
    die('zip 缺少 file_selector_windows_plugin.dll')
print('zip', os.path.getsize(zip_path), 'bytes,', len(names), 'entries')
write_sha(zip_path)

# ---------------- 2. 路由器端组件包 tar.gz（独立发布；纯前端版本跳过） ----------------
if not desktop_only:
    tar_path = os.path.join(REL, f'grayrouter-openwrt-lite-{PKG_VER}.tar.gz')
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
    if tv != PKG_VER:
        die(f'tar VERSION={tv} != {PKG_VER}')
    print('tar', os.path.getsize(tar_path), 'bytes')
    write_sha(tar_path)
else:
    print(f'tar skipped（纯前端版本，路由器端组件包保持 {PKG_VER}）')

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
setup_name = f'grayrouter-desk-{DESK_VER}-windows-x64-setup.exe'
setup_path = os.path.join(REL, setup_name)
if os.path.isfile(setup_path):
    os.remove(setup_path)
r = subprocess.run(
    [iscc, f'/DAppVersion={DESK_VER}', 'inno_setup.iss'],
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
    hit = f.startswith(f'grayrouter-desk-{DESK_VER}-') or (
        not desktop_only and f.startswith(f'grayrouter-openwrt-lite-{PKG_VER}')
    )
    if hit:
        p = os.path.join(REL, f)
        print(f'{os.path.getsize(p):>12,}  {f}')
