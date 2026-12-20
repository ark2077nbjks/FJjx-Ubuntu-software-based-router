#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/router
T=$(mktemp -d "$PWD/tmp/router/test.XXXXXX")
trap 'rm -rf -- "$T"' EXIT
export TMPDIR="$T" GR_RESTORE_ROOT="$T/live" GR_RESTORE_LOG="$T/log" GR_SANDBOX=1
bin="$PWD/Ubuntuflie/bin"
mkdir -p "$T/source/etc-grayrouter" "$T/live/etc/grayrouter" "$T/fake"
for name in a b; do echo old > "$T/live/etc/grayrouter/$name"; echo new > "$T/source/etc-grayrouter/$name"; done
tar -czf "$T/in.tgz" -C "$T/source" etc-grayrouter
export PATH="$T/fake:$PATH"
for cmd in ip nmcli systemctl tc; do printf '#!/bin/bash\nexit 99\n' > "$T/fake/$cmd"; done
cat > "$T/fake/cp" <<'EOF'
#!/bin/bash
if [[ ${FAULT:-} == copy && $* == *'/new' ]]; then exit 9; fi
exec /usr/bin/cp "$@"
EOF
cat > "$T/fake/mv" <<'EOF'
#!/bin/bash
if [[ ${FAULT:-} == replace && $* == *'/new '* && ( $* == *'/grayrouter/b' || $* == *'/grayrouter-b.sh' ) ]]; then exit 9; fi
exec /usr/bin/mv "$@"
EOF
chmod +x "$T/fake/"*
restore() { bash "$bin/grayrouter-restore.sh" "$T/in.tgz" > "$T/result" 2>&1; }
reject() {
  if restore || grep -Eq '完成。|已恢复|restore ok' "$T/result"; then cat "$T/result"; exit 1; fi
  for name in a b; do grep -qx old "$T/live/etc/grayrouter/$name"; done
  echo "PASS $1"
}
export GR_BACKUP_BIN="$T/bad.sh"
echo 'exit 7' > "$GR_BACKUP_BIN"
reject backup-exit
cat > "$GR_BACKUP_BIN" <<'EOF'
mkdir -p "$1"
tar czf "$1/grayrouter-backup-empty.tar.gz" --files-from=/dev/null
echo "$1/grayrouter-backup-empty.tar.gz"
EOF
reject incomplete-backup
export GR_BACKUP_BIN="$bin/grayrouter-backup.sh"
export FAULT=copy
reject copy
grep -q '暂存' "$T/result" || { cat "$T/result"; exit 1; }
export FAULT=replace
reject replace
grep -q '替换' "$T/result" || { cat "$T/result"; exit 1; }
unset FAULT
restore || { cat "$T/result"; exit 1; }
for name in a b; do grep -qx new "$T/live/etc/grayrouter/$name"; done
echo 'PASS success'

# 本地快照和脚本快照也必须在第二次替换失败时撤销第一项。
export GR_TEST_ROOT="$T/live" SUDO_USER=panel
mkdir -p "$T/live/var/lib/grayrouter/snapshots" "$T/live/var/log" "$T/live/opt/grayrouter/bin"
cat > "$T/fake/getent" <<'EOF'
#!/bin/bash
echo 'panel:x:1000:1000:Test:/root:/bin/bash'
EOF
chmod +x "$T/fake/getent"
for name in a b; do
  echo old > "$T/live/etc/grayrouter/$name"
  echo 'echo old' > "$T/live/opt/grayrouter/bin/grayrouter-$name.sh"
done
python3 - "$T/live/var/lib/grayrouter" <<'PY'
import io,json,hashlib,tarfile,sys
from pathlib import Path
root=Path(sys.argv[1])
def add(t,name,data):
    i=tarfile.TarInfo(name); i.size=len(data); t.addfile(i,io.BytesIO(data))
with tarfile.open(root/'backups/fixture.tar.gz','w:gz') as t:
    files=[]
    for name in ('a','b'):
        p='etc/grayrouter/'+name
        add(t,p,b'new')
        files.append(dict(path='/'+p,sha256=hashlib.sha256(b'new').hexdigest(),mode='644'))
    add(t,'manifest.json',json.dumps({'schema':1,'files':files}).encode())
with tarfile.open(root/'snapshots/scripts-fixture.tar.gz','w:gz') as t:
    for name in ('a','b'): add(t,'/opt/grayrouter/bin/grayrouter-'+name+'.sh',b'echo new')
PY
for script in configbackup restore-scripts; do
  run() { bash "$bin/grayrouter-$script.sh" restore fixture --yes > "$T/result" 2>&1; }
  if FAULT=replace run || grep -Eq '已还原|已恢复脚本' "$T/result"; then cat "$T/result"; exit 1; fi
  grep -q '替换失败' "$T/result" || { cat "$T/result"; exit 1; }
  for name in a b; do grep -q old "$T/live/etc/grayrouter/$name"; grep -q old "$T/live/opt/grayrouter/bin/grayrouter-$name.sh"; done
  echo "PASS $script rollback"
done

# 面板使用内嵌包，不能让它继续分发旧脚本。
python3 - <<'PY'
import hashlib, zipfile
from pathlib import Path
with zipfile.ZipFile('Windowsfile/src/assets/GrayRouter.zip') as z:
    manifest, = [n for n in z.namelist() if n.endswith('/SHA256SUMS')]
    base = manifest.removesuffix('SHA256SUMS')
    for line in z.read(manifest).decode('utf-8-sig').splitlines():
        digest, name = line.split('  ', 1)
        assert hashlib.sha256(z.read(base + name)).hexdigest() == digest.lower(), name
    for key in ['backup', 'restore', 'backup-paths']:
        name = f'bin/grayrouter-{key}.sh'
        assert z.read(base + name) == (Path('Ubuntuflie') / name).read_bytes(), name
print('PASS embedded archive')
PY
