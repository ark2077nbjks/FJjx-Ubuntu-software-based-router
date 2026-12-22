#!/usr/bin/env python3
"""打包「内置更新包」：把路由器端需要的文件打成 tar.gz，供桌面端上传更新用。

用法（任意目录执行均可）：
    python openwrt-lite/desktop/tool/build_pkg_asset.py

产物（desktop/assets/pkg/，不入库，打包桌面端前运行一次）：
    openwrt-lite.tar.gz   顶层目录 openwrt-lite/，含 VERSION、install.sh、uninstall.sh、
                          bootstrap.sh、files/、deps/（排除 desktop/、tools/、文档、licenses）
    VERSION               与 openwrt-lite/VERSION 一致的版本号

桌面端查找顺序：<exe目录>/data/pkg/ → <exe目录>/ → 当前目录/assets/pkg/ → 仓库未打包目录。
"""
import os
import sys
import tarfile

# Windows 控制台/CI 的默认代码页可能不是 UTF-8（如 cp1252），中文输出前统一切到 UTF-8，避免 UnicodeEncodeError。
for _s in (sys.stdout, sys.stderr):
    if hasattr(_s, 'reconfigure'):
        try:
            _s.reconfigure(encoding='utf-8', errors='replace')
        except Exception:
            pass

HERE = os.path.dirname(os.path.abspath(__file__))
PKG_ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))        # openwrt-lite/
OUT_DIR = os.path.join(PKG_ROOT, 'desktop', 'assets', 'pkg')
OUT_TAR = os.path.join(OUT_DIR, 'openwrt-lite.tar.gz')
OUT_VER = os.path.join(OUT_DIR, 'VERSION')

INCLUDE = ['VERSION', 'install.sh', 'uninstall.sh', 'bootstrap.sh', 'files', 'deps']
# files/ 下可能残留的临时文件（禁止进入安装包）
BAD_SUFFIX = ('.tmp', '.bak', '.orig', '.log')


def _filter(info):
    name = info.name.replace('\\', '/')
    if name.endswith(BAD_SUFFIX):
        return None
    # 规范化权限：目录 755，脚本 755，其它 644
    if info.isdir():
        info.mode = 0o755
    elif name.endswith('.sh') or name.endswith('/grayrouter-owrt'):
        info.mode = 0o755
    else:
        info.mode = 0o644
    info.uid = 0
    info.gid = 0
    info.uname = 'root'
    info.gname = 'root'
    # 固定时间戳让产物可复现
    info.mtime = 1766188800
    return info


def main():
    ver_file = os.path.join(PKG_ROOT, 'VERSION')
    if not os.path.isfile(ver_file):
        print('找不到 %s' % ver_file, file=sys.stderr)
        return 1
    ver = open(ver_file, encoding='utf-8').read().strip()
    if not ver:
        print('VERSION 为空', file=sys.stderr)
        return 1

    missing = [n for n in INCLUDE if not os.path.exists(os.path.join(PKG_ROOT, n))]
    if missing:
        print('缺少需要打包的内容: %s' % ', '.join(missing), file=sys.stderr)
        return 1

    os.makedirs(OUT_DIR, exist_ok=True)
    tmp_tar = OUT_TAR + '.tmp'
    with tarfile.open(tmp_tar, 'w:gz', compresslevel=9) as tf:
        for name in INCLUDE:
            src = os.path.join(PKG_ROOT, name)
            tf.add(src, arcname='openwrt-lite/' + name, recursive=True, filter=_filter)
    os.replace(tmp_tar, OUT_TAR)
    with open(OUT_VER, 'w', encoding='utf-8', newline='\n') as f:
        f.write(ver + '\n')

    size_kb = os.path.getsize(OUT_TAR) / 1024.0
    # 校验：顶层目录与关键文件都在
    with tarfile.open(OUT_TAR, 'r:gz') as tf:
        names = set(tf.getnames())
    need = ['openwrt-lite/install.sh', 'openwrt-lite/VERSION', 'openwrt-lite/files/usr/sbin/grayrouter-owrt']
    for n in need:
        if n not in names:
            print('产物校验失败：缺少 %s' % n, file=sys.stderr)
            return 1
    for n in names:
        if n.startswith('openwrt-lite/desktop') or n.startswith('openwrt-lite/tools'):
            print('产物包含不应入库的内容: %s' % n, file=sys.stderr)
            return 1
    print('已生成 %s（%.2f MB，版本 v%s，共 %d 项）' % (OUT_TAR, size_kb / 1024.0, ver, len(names)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
