#!/usr/bin/env python3
"""QEMU 冒烟（CI workflow_dispatch job qemu-smoke 专用；本机 Windows 只做 py_compile）。

配方见 GrayRouter-OpenWrt通用化方案.md §4.7 / §4.12.4：
  --case full-apk     25.12.5（apk）+ x86_64-2410 全量切片：install --component all --install-deps 退出 0，
                      capabilities.os.arch==x86_64、components.camo/srun==true、pkg==apk（Q1）
  --case full-opkg    24.10.8（opkg）+ x86_64-2410 全量切片：同上、pkg==opkg（Q2）
  --case base-only    25.12.5 + base-only 切片：base 装成功、camo/srun 上报不支持且原因非空（Q3）；
                      并跑 l3/ua 冒烟 3 条（l3 on 3 张表 / camo on 无后端 rc=0 且三表仍在 / l3 off 表清零且 NTP 复原）
  --case offline-deps 25.12.5 + user-net restrict=on（只能访问宿主机 10.0.2.2，无外网）+ 全量切片：
                      --install-deps 不静默退出，输出缺失库清单 + 原因提示（Q4）

依赖（仅 CI）：pip install pexpect；apt-get install -y qemu-system-x86。纯标准库其余部分。
前置：先运行 python openwrt-lite/desktop/tool/build_pkg_asset.py 生成 desktop/assets/pkg/index.json 与切片。

产物：<log-dir>/<case>.serial.log（串口全文）与 <log-dir>/<case>.result.json（断言结果），供 CI artifact 留档。
"""
import argparse
import functools
import hashlib
import http.server
import json
import os
import shutil
import sys
import tempfile
import threading
import time
import urllib.request
import zlib

try:
    import pexpect
except ImportError:  # 本机 Windows 没装 pexpect 也能 --help / py_compile
    pexpect = None

HERE = os.path.dirname(os.path.abspath(__file__))
PKG_DIR_DEFAULT = os.path.abspath(os.path.join(HERE, '..', 'assets', 'pkg'))

# 镜像与 sha256（与 UA2F openwrt-qemu.yml 同款，真实值；方案 §4.7）
IMAGES = {
    '25.12.5': {
        'url': 'https://downloads.openwrt.org/releases/25.12.5/targets/x86/64/openwrt-25.12.5-x86-64-generic-ext4-combined.img.gz',
        'sha256': '23e2538e8ab0eb52dfed1c65d608ecdb71ffd432dd54885da138ae67cd9e4461',
        'pkg': 'apk',
    },
    '24.10.8': {
        'url': 'https://downloads.openwrt.org/releases/24.10.8/targets/x86/64/openwrt-24.10.8-x86-64-generic-ext4-combined.img.gz',
        'sha256': '23872c64fdb66d0765e0d17f71453a66e7a91e9ecb10606d5f738e6d166e14ae',
        'pkg': 'opkg',
    },
}

# 用例 → 镜像 / 切片类型 / 网络模式
# net=user     : QEMU user-net（可经宿主机 10.0.2.2 拉切片，也可出公网）
# net=hostonly : QEMU user-net 但 guest 不配默认路由 → 只能访问同网段 10.0.2.2（拉切片），出不了公网（模拟断网）
#                注：不用 restrict=on，因为它会同时隔离宿主机，guest 连 10.0.2.2 也访问不到
CASES = {
    'full-apk': {'image': '25.12.5', 'slice': 'slice', 'net': 'user'},
    'full-opkg': {'image': '24.10.8', 'slice': 'slice', 'net': 'user'},
    'base-only': {'image': '25.12.5', 'slice': 'fallback', 'net': 'user'},
    'offline-deps': {'image': '25.12.5', 'slice': 'slice', 'net': 'hostonly'},
}

ARCH_SLICE_KEY = 'x86_64-2410'
# 首次启动时控制台提示符可能先以 root@(none):~# 出现（hostname 还没被 init 设置），故不限定主机名
PROMPT_RE = r'root@[^\r\n:]+:[^\r\n]*# ?'

BOOT_TIMEOUT = 480
INSTALL_TIMEOUT = 900


class CheckFail(Exception):
    pass


def log(msg):
    print(msg, flush=True)


def ensure_image(version, cache_dir):
    """下载 + 校验 sha256 + 解压 raw 镜像；已存在且大小非 0 直接复用。"""
    meta = IMAGES[version]
    os.makedirs(cache_dir, exist_ok=True)
    gz_name = os.path.basename(meta['url'])
    raw_path = os.path.join(cache_dir, gz_name[:-3] if gz_name.endswith('.gz') else gz_name + '.img')
    if os.path.isfile(raw_path) and os.path.getsize(raw_path) > 0:
        return raw_path
    gz_path = os.path.join(cache_dir, gz_name)
    if not os.path.isfile(gz_path) or sha256_file(gz_path) != meta['sha256']:
        for attempt in range(1, 4):
            try:
                log(f'下载镜像 {version}: {meta["url"]} (第 {attempt} 次)')
                req = urllib.request.Request(meta['url'], headers={'User-Agent': 'grayrouter-qemu-smoke/1.0'})
                with urllib.request.urlopen(req, timeout=120) as r, open(gz_path + '.part', 'wb') as f:
                    shutil.copyfileobj(r, f)
                os.replace(gz_path + '.part', gz_path)
                break
            except Exception as e:
                log(f'  下载失败: {e}')
                if attempt == 3:
                    raise
                time.sleep(2)
        got = sha256_file(gz_path)
        if got != meta['sha256']:
            raise RuntimeError(f'镜像 sha256 不符（{version}）：期望 {meta["sha256"]} 实际 {got}')
    log(f'解压镜像 → {raw_path}')
    # 24.10.8 的 combined.img.gz 在合法 gzip 成员之后还挂了 34 字节尾巴（b'# fake certificate...'），
    # gzip.open().read() 会把它当第二个成员头而报 BadGzipFile；这里用 zlib 只解第一个成员，忽略尾部杂项。
    d = zlib.decompressobj(16 + zlib.MAX_WBITS)
    with open(gz_path, 'rb') as src, open(raw_path + '.part', 'wb') as dst:
        while True:
            chunk = src.read(1 << 20)
            if not chunk:
                break
            dst.write(d.decompress(chunk))
            if d.eof:
                extra = d.unused_data + src.read()
                if extra:
                    log(f'  忽略 gzip 成员之后的尾部 {len(extra)} 字节（{extra[:24]!r}）')
                break
    os.replace(raw_path + '.part', raw_path)
    return raw_path


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


class HostHttp:
    """宿主机侧静态 HTTP 服务（给 QEMU user-net 的 10.0.2.2 拉切片）。"""

    def __init__(self, directory):
        handler = functools.partial(_QuietHandler, directory=directory)
        self.srv = http.server.ThreadingHTTPServer(('0.0.0.0', 0), handler)
        self.port = self.srv.server_address[1]
        self.thread = threading.Thread(target=self.srv.serve_forever, daemon=True)
        self.thread.start()

    def close(self):
        try:
            self.srv.shutdown()
            self.srv.server_close()
        except Exception:
            pass


class _QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass


class Serial:
    """pexpect 串口会话：等到提示符、执行命令、收集输出、写串口日志。"""

    def __init__(self, child, log_path):
        self.child = child
        self.logf = open(log_path, 'w', encoding='utf-8')
        self.acc = []

    def _append(self, text):
        if text:
            self.acc.append(text)
            self.logf.write(text)
            self.logf.flush()

    def wait_prompt(self, timeout):
        """等到 root 提示符，返回自上次调用以来的输出（含命令回显）。"""
        deadline = time.time() + timeout
        while True:
            remain = max(0.5, deadline - time.time())
            try:
                idx = self.child.expect(
                    [PROMPT_RE, r'login: ', r'Please press Enter', pexpect.TIMEOUT, pexpect.EOF],
                    timeout=remain,
                )
            except pexpect.TIMEOUT:
                raise CheckFail(f'等待提示符超时（{timeout}s）；尾部输出：\n{self._tail()}')
            self._append(self.child.before)
            if idx == 0:
                out = ''.join(self.acc)
                self.acc = []
                return out
            if idx == 1:  # login: → root（x86 镜像控制台可能要求登录）
                self.child.sendline('root')
                continue
            if idx == 2:  # 首次启动 "Please press Enter to activate this console."
                self.child.sendline('')
                continue
            if idx == 4:
                raise CheckFail(f'QEMU 提前退出（EOF）；尾部输出：\n{self._tail()}')
            # idx == 3 TIMEOUT 兜底（expect 一般直接抛 TIMEOUT，这里双保险）
            if time.time() >= deadline:
                raise CheckFail(f'等待提示符超时（{timeout}s）；尾部输出：\n{self._tail()}')

    def run(self, cmd, timeout=120):
        self.child.sendline(cmd)
        return self.wait_prompt(timeout)

    def _tail(self, n=4000):
        s = ''.join(self.acc)
        return s[-n:]

    def close(self):
        try:
            self.logf.close()
        except Exception:
            pass


def extract_json(text):
    """从串口混杂输出里截取第一个 { 到最后一个 } 并解析（容忍 \\r 与回显）。"""
    t = text.replace('\r', '')
    i = t.find('{')
    j = t.rfind('}')
    if i < 0 or j <= i:
        return None
    try:
        v = json.loads(t[i:j + 1])
        return v if isinstance(v, dict) else None
    except Exception:
        return None


def must(cond, name, detail=''):
    status = 'PASS' if cond else 'FAIL'
    log(f'  [{status}] {name}' + (f' — {detail}' if detail else ''))
    if not cond:
        raise CheckFail(f'{name} 断言失败' + (f'：{detail}' if detail else ''))


def rc_from(out, key):
    """从输出里取形如 KEY=123 的返回码。"""
    import re
    m = re.search(rf'{re.escape(key)}=(\d+)', out.replace('\r', ''))
    return int(m.group(1)) if m else None


def tagged(text, key):
    """取输出里形如 `KEY=value` 的整行值（只认行首、多条取最后一条，避开串口回显的命令行）。"""
    pref = key + '='
    hits = [ln.strip()[len(pref):].strip()
            for ln in text.replace('\r', '').split('\n')
            if ln.strip().startswith(pref)]
    return hits[-1] if hits else None


def ensure_guest_net(sh, port, slice_name, allow_dhcp=True, default_route=True):
    """让 guest 能访问宿主机 10.0.2.2（QEMU user-net）。先静态配置，失败可按 allow_dhcp 回退 DHCP。

    default_route=False 时只配 10.0.2.15/24 不配默认路由：同网段 10.0.2.2 可达（拉切片），公网不可达（离线用例）。
    """
    route_cmd = 'ip route add default via 10.0.2.2 2>/dev/null; ' if default_route else ''
    out = sh.run(
        'IF=eth0; ip link show br-lan >/dev/null 2>&1 && IF=br-lan; '
        'ip link set $IF up; ip addr add 10.0.2.15/24 dev $IF 2>/dev/null; '
        + route_cmd +
        "mkdir -p /tmp/resolv.conf.d; echo 'nameserver 10.0.2.3' > /tmp/resolv.conf.auto; "
        "echo 'nameserver 10.0.2.3' > /tmp/resolv.conf.d/resolv.conf.auto 2>/dev/null; "
        "echo 'nameserver 10.0.2.3' > /etc/resolv.conf 2>/dev/null; "
        "echo NET_IF=$IF; ip -4 addr show dev $IF | grep 'inet '; ip route show"
        ,
        timeout=90,
    )
    log('guest 网络(静态): ' + ' | '.join(x.strip() for x in out.replace('\r', '').split('\n') if x.strip())[-300:])

    def try_wget():
        o = sh.run(f'wget -q -T 20 -O /tmp/p.tgz http://10.0.2.2:{port}/{slice_name}; echo WGET_RC=$?', timeout=90)
        return rc_from(o, 'WGET_RC') == 0

    if try_wget():
        return
    if not allow_dhcp:
        raise CheckFail(f'guest 无法从 http://10.0.2.2:{port}/{slice_name} 拉取切片（静态配置、不允许 DHCP 回退）')
    log('静态配置未通，回退 DHCP 配置 lan…')
    sh.run(
        'uci set network.lan.proto=dhcp; uci delete network.lan.ipaddr 2>/dev/null; '
        'uci delete network.lan.netmask 2>/dev/null; uci commit network; '
        '/etc/init.d/network restart; echo NET_RESTART=0',
        timeout=120,
    )
    for _ in range(15):
        time.sleep(2)
        o = sh.run("ip -4 addr show | grep 'inet 10.0.2.' || true", timeout=30)
        if '10.0.2.' in o:
            break
    sh.run(
        "mkdir -p /tmp/resolv.conf.d; echo 'nameserver 10.0.2.3' > /tmp/resolv.conf.auto; "
        "echo 'nameserver 10.0.2.3' > /tmp/resolv.conf.d/resolv.conf.auto 2>/dev/null; "
        "echo 'nameserver 10.0.2.3' > /etc/resolv.conf 2>/dev/null; echo RESOLV_OK",
        timeout=30,
    )
    if not try_wget():
        raise CheckFail(f'guest 无法从 http://10.0.2.2:{port}/{slice_name} 拉取切片')


def guest_unpack(sh, slice_name):
    sh.run('rm -rf /tmp/p; mkdir -p /tmp/p && tar -xzf /tmp/p.tgz -C /tmp/p && echo UNPACK_OK', timeout=120)
    o = sh.run('cd /tmp/p/openwrt-lite && sh -n install.sh; echo SYNTAX_RC=$?', timeout=60)
    must(rc_from(o, 'SYNTAX_RC') == 0, 'install.sh sh -n 通过')
    return '/tmp/p/openwrt-lite'


def run_install(sh, expect_rc=None, timeout=INSTALL_TIMEOUT):
    out = sh.run(f'cd /tmp/p/openwrt-lite && sh install.sh --component all --install-deps; echo INSTALL_RC=$?', timeout=timeout)
    rc = rc_from(out, 'INSTALL_RC')
    if expect_rc is not None:
        must(rc == expect_rc, f'install --component all --install-deps 退出码 == {expect_rc}', f'实际 {rc}')
    return out, rc


def get_caps(sh):
    out = sh.run('grayrouter-owrt capabilities --json', timeout=120)
    j = extract_json(out)
    must(j is not None, 'capabilities --json 可解析', out[-300:].replace('\n', ' '))
    return j


def case_full(sh, case, expect_pkg):
    out, _ = run_install(sh, expect_rc=0)
    caps = get_caps(sh)
    os_info = caps.get('os') if isinstance(caps.get('os'), dict) else {}
    comps = caps.get('components') if isinstance(caps.get('components'), dict) else {}
    must(os_info.get('arch') == 'x86_64', 'capabilities.os.arch == x86_64', f'{os_info.get("arch")!r}')
    must(comps.get('camo') is True, 'components.camo == true', f'{comps.get("camo")!r}')
    must(comps.get('srun') is True, 'components.srun == true', f'{comps.get("srun")!r}')
    must(caps.get('pkg') == expect_pkg, f'capabilities.pkg == {expect_pkg}', f'{caps.get("pkg")!r}')
    log(f'  capabilities: arch={os_info.get("arch")} pkg={caps.get("pkg")} switch={caps.get("switch")} '
        f'mode_switch={caps.get("mode_switch")} providers={caps.get("providers")} components={comps}')


def case_base_only(sh):
    out, _ = run_install(sh, expect_rc=0)
    caps = get_caps(sh)
    comps = caps.get('components') if isinstance(caps.get('components'), dict) else {}
    reasons = caps.get('components_reason') if isinstance(caps.get('components_reason'), dict) else {}
    must(comps.get('base') is True, 'components.base == true', f'{comps.get("base")!r}')
    must(comps.get('camo') is False, 'components.camo == false（base-only 无内置 ua2f）', f'{comps.get("camo")!r}')
    must(comps.get('srun') is False, 'components.srun == false（base-only 无内置 bitsrun）', f'{comps.get("srun")!r}')
    must(bool(str(reasons.get('camo') or '').strip()), 'components_reason.camo 非空', f'{reasons.get("camo")!r}')
    must(bool(str(reasons.get('srun') or '').strip()), 'components_reason.srun 非空', f'{reasons.get("srun")!r}')

    # ---- §4.12.4 l3/ua 冒烟 3 条（base-only：无 UA 后端，L3 仍应可独立开） ----
    # 串口会回显命令行，所以用 `echo KEY=值` + 行首解析（tagged），不用起止标记（会被回显的同名标记干扰）
    TBL = "$(nft list tables | grep -c '^table ip grayrouter_')"
    NTPV = "$(uci -q get system.ntp.enable_server 2>/dev/null || echo NTP_UNSET)"
    o0 = sh.run(f'echo NTPVAL={NTPV}', timeout=30)
    ntp_before = tagged(o0, 'NTPVAL') or ''
    # l3 off 在无 ntp_server.orig 时会写 0；开 L3 前未设置（NTP_UNSET）也按 0 对比
    ntp_expect = '0' if ntp_before == 'NTP_UNSET' else ntp_before.strip("'")
    log(f'  NTP enable_server 开 L3 之前: {ntp_before!r}（期望复原为 {ntp_expect!r}）')

    # 1) l3 on → 3 张 grayrouter_* 表（内部会尝试 HTTP 校时，每 URL 最多 6s，超时放宽）
    o1 = sh.run(f'grayrouter-owrt l3 on; echo L3ON_RC=$?; echo TBLCOUNT={TBL}', timeout=180)
    must(tagged(o1, 'L3ON_RC') == '0', 'l3 on 退出码 0', f'{tagged(o1, "L3ON_RC")!r}')
    cnt1 = tagged(o1, 'TBLCOUNT')
    must(cnt1 == '3', 'l3 on 后 nft 表数量 == 3', f'{cnt1!r}')

    # 2) camo on（无 UA 后端）→ rc=0、提示无后端、三表仍在
    o2 = sh.run(
        f'grayrouter-owrt camo on; echo CAMO_RC=$?; echo TBLCOUNT={TBL}; grayrouter-owrt camo status',
        timeout=180,
    )
    must(tagged(o2, 'CAMO_RC') == '0', 'camo on（无后端）退出码 0', f'{tagged(o2, "CAMO_RC")!r}')
    must('UA 改写: 未安装（无后端）' in o2, 'camo on/status 输出含「UA 改写: 未安装（无后端）」')
    cnt2 = tagged(o2, 'TBLCOUNT')
    must(cnt2 == '3', 'camo on 后三表仍在（数量 == 3）', f'{cnt2!r}')

    # 3) l3 off → 0 张表，NTP 设置复原
    o3 = sh.run(
        f'grayrouter-owrt l3 off; echo L3OFF_RC=$?; echo TBLCOUNT={TBL}; echo NTPVAL={NTPV}',
        timeout=90,
    )
    must(tagged(o3, 'L3OFF_RC') == '0', 'l3 off 退出码 0', f'{tagged(o3, "L3OFF_RC")!r}')
    cnt3 = tagged(o3, 'TBLCOUNT')
    must(cnt3 == '0', 'l3 off 后 grayrouter_* 表数量 == 0', f'{cnt3!r}')
    ntp_after = (tagged(o3, 'NTPVAL') or '').strip("'")
    must(ntp_after == ntp_expect, 'l3 off 后 system.ntp.enable_server 复原为开 L3 前的值',
         f'before={ntp_before!r} expect={ntp_expect!r} after={ntp_after!r}')


def case_offline_deps(sh):
    out, rc = run_install(sh, expect_rc=None, timeout=600)
    flat = out.replace('\r', '')
    must(rc is not None and rc != 0, '离线 --install-deps 不静默成功（退出码非 0）', f'rc={rc}')
    must('libnetfilter' in flat or 'libnfnetlink' in flat or '缺失' in flat,
         '输出含缺失库清单', flat[-400:].replace('\n', ' | '))
    must(('无外网' in flat) or ('CONFIG_NF_CONNTRACK_NETLINK' in flat) or ('空间不足' in flat),
         '输出含原因/处理提示（无外网 / CONFIG_NF_CONNTRACK_NETLINK / 空间不足）', flat[-600:].replace('\n', ' | '))
    log(f'  offline install rc={rc}')


def resolve_slice(pkg_dir, kind):
    idx_path = os.path.join(pkg_dir, 'index.json')
    if not os.path.isfile(idx_path):
        raise RuntimeError(f'缺少 {idx_path}（先运行 python openwrt-lite/desktop/tool/build_pkg_asset.py）')
    with open(idx_path, encoding='utf-8') as f:
        idx = json.load(f)
    if kind == 'fallback':
        name = str(idx.get('fallback') or '').strip()
    else:
        slices = idx.get('slices') if isinstance(idx.get('slices'), dict) else {}
        name = str(slices.get(ARCH_SLICE_KEY) or '').strip()
    if not name or not os.path.isfile(os.path.join(pkg_dir, name)):
        raise RuntimeError(f'index.json 里找不到可用切片（kind={kind}, key={ARCH_SLICE_KEY}, 解析到 {name!r}）')
    return name


def main():
    ap = argparse.ArgumentParser(description='QEMU 冒烟（CI 用）')
    ap.add_argument('--case', required=True, choices=sorted(CASES))
    ap.add_argument('--pkg-dir', default=PKG_DIR_DEFAULT, help='assets/pkg 目录（index.json + 切片）')
    ap.add_argument('--log-dir', default=os.path.join(HERE, '..', '..', '..', 'qemu-logs'), help='串口日志与结果输出目录')
    ap.add_argument('--image-cache', default=os.path.join(tempfile.gettempdir(), 'grayrouter-qemu-images'))
    ap.add_argument('--boot-timeout', type=int, default=BOOT_TIMEOUT)
    ap.add_argument('--qemu', default='qemu-system-x86_64')
    args = ap.parse_args()

    if pexpect is None:
        print('缺少 pexpect：pip install pexpect（仅 CI Linux 运行 QEMU 冒烟）', file=sys.stderr)
        return 2
    if shutil.which(args.qemu) is None:
        print(f'找不到 {args.qemu}：apt-get install -y qemu-system-x86', file=sys.stderr)
        return 2

    spec = CASES[args.case]
    os.makedirs(args.log_dir, exist_ok=True)
    log_path = os.path.join(args.log_dir, f'{args.case}.serial.log')
    res_path = os.path.join(args.log_dir, f'{args.case}.result.json')
    result = {'case': args.case, 'image': spec['image'], 'slice': '', 'ok': False, 'error': ''}

    slice_name = resolve_slice(args.pkg_dir, spec['slice'])
    result['slice'] = slice_name
    log(f'=== case={args.case} image={spec["image"]} slice={slice_name} net={spec["net"]} ===')

    httpd = None
    child = None
    ser = None
    try:
        raw = ensure_image(spec['image'], args.image_cache)
        httpd = HostHttp(os.path.abspath(args.pkg_dir))
        log(f'宿主机 HTTP: http://10.0.2.2:{httpd.port}/{slice_name}')

        qemu_args = [
            '-m', '512', '-smp', '1', '-nographic', '-snapshot',
            '-drive', f'file={raw},format=raw,if=virtio',
        ]
        if spec['net'] in ('user', 'hostonly'):
            qemu_args += ['-nic', 'user,model=virtio-net-pci']
        else:
            qemu_args += ['-nic', 'none']

        log('启动 QEMU: ' + args.qemu + ' ' + ' '.join(qemu_args))
        child = pexpect.spawn(args.qemu, qemu_args, encoding='utf-8', codec_errors='replace',
                              timeout=30, dimensions=(60, 200))
        ser = Serial(child, log_path)
        ser.wait_prompt(args.boot_timeout)
        log('已进入 OpenWrt 串口控制台')
        # 早期提示符（root@(none)）出现时 netifd 还没建 br-lan；等 br-lan 出现（boot 完成）再做网络操作
        out = ser.run(
            'n=0; while [ $n -lt 90 ] && [ ! -d /sys/class/net/br-lan ]; do n=$((n+1)); sleep 1; done; echo BR_WAIT=$n',
            180,
        )
        log('  ' + ' | '.join(x.strip() for x in out.replace('\r', '').split('\n') if x.strip())[-200:])
        ser.run('sleep 2; echo SYS_READY', 30)

        if spec['net'] != 'none':
            # hostonly：不配默认路由、不允许 DHCP 回退（保持「只通 10.0.2.2、不通公网」）
            is_user = spec['net'] == 'user'
            ensure_guest_net(ser, httpd.port, slice_name, allow_dhcp=is_user, default_route=is_user)

        guest_unpack(ser, slice_name)

        if args.case in ('full-apk', 'full-opkg'):
            case_full(ser, args.case, IMAGES[spec['image']]['pkg'])
        elif args.case == 'base-only':
            case_base_only(ser)
        elif args.case == 'offline-deps':
            case_offline_deps(ser)

        # 收尾：优雅关机（避免 QEMU 残留）
        try:
            ser.child.sendline('poweroff')
            ser.wait_prompt(20)
        except Exception:
            pass
        result['ok'] = True
        log(f'=== {args.case}: ALL PASS ===')
    except Exception as e:  # noqa: BLE001
        result['error'] = f'{type(e).__name__}: {e}'
        log(f'=== {args.case}: FAILED: {result["error"]} ===')
    finally:
        if ser is not None:
            try:
                ser.logf.write('\n===== runner summary =====\n' + json.dumps(result, ensure_ascii=False) + '\n')
                ser.logf.flush()
            except Exception:
                pass
            ser.close()
        if child is not None:
            try:
                child.terminate(force=True)
            except Exception:
                pass
        if httpd is not None:
            httpd.close()
        try:
            with open(res_path, 'w', encoding='utf-8') as f:
                json.dump(result, f, ensure_ascii=False, indent=2)
        except Exception:
            pass
    return 0 if result['ok'] else 1


if __name__ == '__main__':
    sys.exit(main())
