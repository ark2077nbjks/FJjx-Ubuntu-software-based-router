#!/usr/bin/env python3
"""按 bin/manifest.json 的上游清单下载→校验→提取→写入 openwrt-lite/bin/（纯标准库）。

用法（任意目录执行均可）：
    python openwrt-lite/desktop/tool/fetch_binaries.py --update [--only ID]
    python openwrt-lite/desktop/tool/fetch_binaries.py --check  [--only ID]

--update  按 sources 的 url 下载（缓存到 desktop/tool/.cache/）→ 校验 size/sha256 →
          按 extract 规则只取需要的成员（ipk 外层 gzip tar → data.tar.gz → ./usr/bin/ua2f；
          bitsrun tar.gz → bitsrun → 以 mtime=0 重压 gz）→ 写 bin/ua2f/<arch>/ua2f-<bucket>
          或 bin/srun/<abi>/bitsrun.gz → 回写 manifest 的 bin_sha256/bin_size/gz_sha256/gz_size。
          已一致的目标跳过（幂等）。
--check   逐项校验 bin/ 下文件与 manifest 记录一致（CI 用）；不一致退出码 1。
--only ID 只处理某个 source id（如 ua2f:mipsel_24kc:2410 / srun:mipsle_softfloat），调试用。

退出码：0 成功；1 校验不符（打印期望/实际）；2 网络失败；3 用法或清单错误。
"""
import argparse
import gzip
import hashlib
import io
import json
import os
import sys
import tarfile
import time
import urllib.error
import urllib.request

for _s in (sys.stdout, sys.stderr):
    if hasattr(_s, 'reconfigure'):
        try:
            _s.reconfigure(encoding='utf-8', errors='replace')
        except Exception:
            pass

HERE = os.path.dirname(os.path.abspath(__file__))
PKG_ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))        # openwrt-lite/
MANIFEST = os.path.join(PKG_ROOT, 'bin', 'manifest.json')
CACHE_DIR = os.path.join(HERE, '.cache')
UA = 'grayrouter-openwrt-lite-fetch/1'


class VerifyError(Exception):
    pass


class NetError(Exception):
    pass


def _load():
    with open(MANIFEST, encoding='utf-8') as f:
        return json.load(f)


def _save(m):
    tmp = MANIFEST + '.tmp'
    with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(m, f, ensure_ascii=False, indent=2)
        f.write('\n')
    os.replace(tmp, MANIFEST)


def _sha256_bytes(b):
    return hashlib.sha256(b).hexdigest()


def _sha256_file(p):
    h = hashlib.sha256()
    with open(p, 'rb') as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def _norm_member(name):
    n = name.replace('\\', '/')
    while n.startswith('./'):
        n = n[2:]
    return n.lstrip('/')


def _cache_path(sid, url):
    safe = sid.replace(':', '_').replace('/', '_')
    ext = '.ipk' if url.endswith('.ipk') else '.tar.gz' if url.endswith('.tar.gz') else '.bin'
    return os.path.join(CACHE_DIR, safe + ext)


def _download_verified(sid, src):
    """下载并校验 size/sha256；命中缓存直接返回字节。网络失败重试 2 次。返回 bytes。"""
    url, size, sha = src['url'], int(src['size']), src['sha256'].lower()
    cp = _cache_path(sid, url)
    if os.path.isfile(cp) and os.path.getsize(cp) == size and _sha256_file(cp) == sha:
        with open(cp, 'rb') as fh:
            return fh.read()
    last = None
    for attempt in range(3):
        if attempt:
            time.sleep(2)
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA})
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read()
            break
        except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as e:
            last = e
            data = None
    if data is None:
        raise NetError('%s: 下载失败（%s）: %s' % (sid, url, last))
    got = len(data)
    if got != size:
        raise VerifyError('%s: size 不符：期望 %d 实际 %d（%s）' % (sid, size, got, url))
    got_sha = _sha256_bytes(data)
    if got_sha != sha:
        raise VerifyError('%s: sha256 不符：期望 %s 实际 %s' % (sid, sha, got_sha))
    os.makedirs(CACHE_DIR, exist_ok=True)
    tmp = cp + '.tmp'
    with open(tmp, 'wb') as fh:
        fh.write(data)
    os.replace(tmp, cp)
    return data


def _extract_ipk(sid, data, member):
    want = _norm_member(member)
    try:
        outer = tarfile.open(fileobj=io.BytesIO(data), mode='r:gz')
    except tarfile.TarError as e:
        raise VerifyError('%s: 外层不是 gzip tar（%s）' % (sid, e))
    inner = None
    with outer:
        for m in outer.getmembers():
            if _norm_member(m.name) == 'data.tar.gz':
                inner = outer.extractfile(m).read()
                break
    if inner is None:
        raise VerifyError('%s: 外层找不到 data.tar.gz' % sid)
    try:
        tar2 = tarfile.open(fileobj=io.BytesIO(inner), mode='r:gz')
    except tarfile.TarError as e:
        raise VerifyError('%s: data.tar.gz 解不开（%s）' % (sid, e))
    with tar2:
        for m in tar2.getmembers():
            if _norm_member(m.name) == want:
                return tar2.extractfile(m).read()
    raise VerifyError('%s: data.tar.gz 里找不到成员 %s' % (sid, member))


def _extract_tgz_member(sid, data, member):
    want = _norm_member(member)
    try:
        tf = tarfile.open(fileobj=io.BytesIO(data), mode='r:gz')
    except tarfile.TarError as e:
        raise VerifyError('%s: 不是 gzip tar（%s）' % (sid, e))
    with tf:
        for m in tf.getmembers():
            if _norm_member(m.name) == want:
                return tf.extractfile(m).read()
    raise VerifyError('%s: 包里找不到成员 %s' % (sid, member))


def _regzip(raw):
    buf = io.BytesIO()
    with gzip.GzipFile(filename='', mode='wb', compresslevel=9, fileobj=buf, mtime=0) as gz:
        gz.write(raw)
    return buf.getvalue()


def _targets(m):
    """把 manifest 的 ua2f/srun 记录展开成目标列表。"""
    for arch, buckets in m.get('ua2f', {}).items():
        for bucket, rec in buckets.items():
            yield ('ua2f', rec.get('source', ''), rec, os.path.join(PKG_ROOT, rec['file']), 'bin_sha256', 'bin_size')
    for abi, rec in m.get('srun', {}).items():
        yield ('srun', rec.get('source', ''), rec, os.path.join(PKG_ROOT, rec['file']), 'gz_sha256', 'gz_size')


def _extract(src, data, kind, only_id):
    ex = src.get('extract') or {}
    if ex.get('kind') == 'ipk':
        return _extract_ipk(only_id, data, ex['member'])
    if ex.get('kind') == 'tgz':
        raw = _extract_tgz_member(only_id, data, ex['member'])
        return _regzip(raw)
    raise VerifyError('%s: 未知 extract.kind=%r' % (only_id, ex.get('kind')))


def cmd_update(m, only):
    changed = 0
    skipped = 0
    for kind, sid, rec, out, sha_key, size_key in _targets(m):
        if only and sid != only:
            continue
        if not sid or sid not in m.get('sources', {}):
            print('错误: %s 引用了不存在的 source: %r' % (rec.get('file'), sid), file=sys.stderr)
            return 3
        if os.path.isfile(out) and rec.get(sha_key):
            got = _sha256_file(out)
            if got == rec[sha_key] and os.path.getsize(out) == rec.get(size_key):
                skipped += 1
                continue
        src = m['sources'][sid]
        data = _download_verified(sid, src)
        blob = _extract(src, data, kind, sid)
        if os.path.isfile(out) and _sha256_file(out) == _sha256_bytes(blob):
            # 文件已是最新，只补/修正 manifest 记录
            pass
        else:
            os.makedirs(os.path.dirname(out), exist_ok=True)
            tmp = out + '.tmp'
            with open(tmp, 'wb') as fh:
                fh.write(blob)
            os.replace(tmp, out)
        rec[sha_key] = _sha256_bytes(blob)
        rec[size_key] = len(blob)
        changed += 1
        print('写入 %s（%d B，sha256 %s…）' % (rec['file'], len(blob), rec[sha_key][:16]))
    if only and changed == 0 and skipped == 0:
        print('用法错误: --only %s 没有匹配任何目标' % only, file=sys.stderr)
        return 3
    if changed:
        m['updated'] = time.strftime('%Y-%m-%d')
        _save(m)
    print('完成：更新 %d 项，跳过（已一致）%d 项。' % (changed, skipped))
    return 0


def cmd_check(m, only):
    bad = 0
    total = 0
    for kind, sid, rec, out, sha_key, size_key in _targets(m):
        if only and sid != only:
            continue
        total += 1
        rel = rec.get('file', '?')
        if not os.path.isfile(out):
            print('[缺失] %s' % rel)
            bad += 1
            continue
        if not rec.get(sha_key):
            print('[未记录] %s：manifest 里 %s 为空（先跑 --update）' % (rel, sha_key))
            bad += 1
            continue
        got = _sha256_file(out)
        gsz = os.path.getsize(out)
        if got != rec[sha_key] or gsz != rec.get(size_key):
            print('[不符] %s：记录 %s/%s B，实际 %s/%d B' % (rel, rec[sha_key][:16], rec.get(size_key), got[:16], gsz))
            bad += 1
            continue
        print('[OK] %s（%d B）' % (rel, gsz))
    print('校验结果：%d 项，%d 项不符。' % (total, bad))
    return 1 if bad else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description='按 bin/manifest.json 拉取/校验上游二进制（UA2F / BitSrunLoginGo）')
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument('--update', action='store_true', help='下载→校验→提取→写入 bin/ 并回写 manifest')
    g.add_argument('--check', action='store_true', help='校验 bin/ 文件与 manifest 记录一致')
    ap.add_argument('--only', default='', help='只处理指定 source id（调试）')
    a = ap.parse_args(argv)
    if not os.path.isfile(MANIFEST):
        print('找不到 %s' % MANIFEST, file=sys.stderr)
        return 3
    m = _load()
    try:
        if a.check:
            return cmd_check(m, a.only)
        return cmd_update(m, a.only)
    except NetError as e:
        print('网络错误: %s' % e, file=sys.stderr)
        return 2
    except VerifyError as e:
        print('校验失败: %s' % e, file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
