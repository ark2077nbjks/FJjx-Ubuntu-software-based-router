#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
mkdir -p "$ROOT/tmp"
TASK_TMP=$(mktemp -d "$ROOT/tmp/ctl-validate.XXXXXX")
trap 'rm -rf "$TASK_TMP"' EXIT
CTL="$ROOT/Ubuntuflie/bin/grayrouter-ctl.sh"
CONFIG_BACKUP="$ROOT/Ubuntuflie/bin/grayrouter-configbackup.sh"
RESTORE="$ROOT/Ubuntuflie/bin/grayrouter-restore.sh"
WATCH="$ROOT/Ubuntuflie/bin/grayrouter-watch.sh"
WATCHDOG="$ROOT/Windowsfile/src/Services/Watchdog.cs"
WANFAIL="$ROOT/Ubuntuflie/bin/grayrouter-wanfail.sh"
INSTALL_EXTRAS="$ROOT/Ubuntuflie/install-extras.sh"
INSTALL_WATCH="$ROOT/Ubuntuflie/bin/grayrouter-watch.sh"
INSTALL_DEVMGR="$ROOT/Ubuntuflie/bin/install-devmgr.sh"
INSTALL_MAIN="$ROOT/Ubuntuflie/install.sh"
ROUTER_CTL="$ROOT/Windowsfile/src/Services/RouterCtl.cs"
CSPROJ="$ROOT/Windowsfile/src/NetPanel.csproj"

pass=0
fail=0

ok() { printf 'PASS %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf 'FAIL %s\n' "$1" >&2; fail=$((fail + 1)); }

expect_accept() {
  local name=$1 input=$2
  if GRAYROUTER_CTL_VALIDATE=1 bash "$CTL" --validate "$input" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}

expect_reject() {
  local name=$1 input=$2
  if GRAYROUTER_CTL_VALIDATE=1 bash "$CTL" --validate "$input" >/dev/null 2>&1; then bad "$name"; else ok "$name"; fi
}

expect_contains() {
  local name=$1 file=$2 pattern=$3
  if grep -Eq "$pattern" "$file"; then ok "$name"; else bad "$name"; fi
}

expect_absent() {
  local name=$1 file=$2 pattern=$3
  if grep -Eq "$pattern" "$file"; then bad "$name"; else ok "$name"; fi
}

# A1: permission hardening is present and world-writable modes are absent.
expect_contains "A1 request mode 660" "$CTL" 'chmod 660'
expect_absent "A1 no request mode 666" "$CTL" 'chmod 666'
expect_contains "A1 run directory mode 750" "$CTL" 'chmod 750'
expect_contains "A1 installer uses tmpfiles request mode 660" "$ROOT/Ubuntuflie/bin/60-grayrouter.conf" 'request 0660'
expect_absent "A1 installer no request mode 666" "$ROUTER_CTL" 'chmod 666'
unsafe_modes=$(grep -RInE --exclude='*.bak*' --exclude-dir=.git --exclude-dir=obj --exclude-dir=bin 'chmod[[:space:]]+(666|777)' \
  "$ROOT/Ubuntuflie" "$ROOT/Windowsfile/src" 2>/dev/null || true)
if [ -z "$unsafe_modes" ]; then ok "R2 full source scan has no chmod 666/777"; else bad "R2 unsafe modes remain"; printf '%s\n' "$unsafe_modes"; fi
expect_contains "R2 tmpfiles resource included" "$CSPROJ" 'grayrouter-tmpfiles\.conf'
expect_contains "R2 tmpfiles protects request mode" "$ROOT/Ubuntuflie/bin/60-grayrouter.conf" 'request 0660'
expect_absent "R2 watcher does not widen request permissions" "$ROOT/Ubuntuflie/bin/grayrouter-watch.sh" 'chmod 666|chmod 777'
expect_absent "R2 Watchdog does not widen request permissions" "$ROOT/Windowsfile/src/Services/Watchdog.cs" 'chmod 666|chmod 777'

# A2: request ids reject traversal and accept the documented character set.
expect_reject "A2 traversal rid" "../../etc  snapshot-list"
expect_accept "更新预演" "r script-update preview"
expect_accept "更新确认" "r script-update apply --dry-run"
expect_reject "更新缺确认" "r script-update apply"
expect_reject "更新多参数" "r script-update preview extra"
expect_accept "回退上一版" "r script-rollback previous"
expect_accept "回退版本" "r script-rollback 1.51.4"
expect_reject "回退多参数" "r script-rollback previous --yes"
expect_reject "回退非法版本" "r script-rollback ../bad"
expect_accept "保存配置" "r backup-save"
expect_accept "列配置" "r backup-list"
expect_reject "备份多参数" "r backup-save panel"
expect_accept "导出备份" "r backup-export grayrouter-config-20261216-120000-01"
expect_accept "恢复备份" "r backup-restore grayrouter-config-20261216-120000"
expect_reject "导出不接受路径" "r backup-export ../bad"
expect_reject "恢复多参数" "r backup-restore grayrouter-config-20261216-120000 --yes"

expect_accept "A2 safe rid" "rid_01 snapshot-list"
expect_accept "无线扫描无参数" "r wifi-scan"
expect_reject "无线扫描拒绝多余参数" "r wifi-scan extra"
expect_contains "无线扫描直连 /opt 脚本" "$CTL" '/opt/grayrouter/bin/grayrouter-wifi-scan\.sh'

# A3: restore paths reject traversal and accept a normal home archive.
expect_reject "A3 restore traversal" "r1 restore-file /home/user/../evil.tar.gz"
expect_accept "A3 restore archive" "r1 restore-file /home/user/backup.tar.gz"
expect_contains "A3 restore excludes ctl.conf" "$ROOT/Ubuntuflie/bin/grayrouter-restore.sh" 'ctl\.conf'
expect_absent "A3 ctl does not source ctl.conf" "$CTL" '\. /etc/grayrouter/ctl\.conf'

# R1: build and unpack a fake archive, then verify every root-sourced settings file is removed.
restore_root=$(mktemp -d)
mkdir -p "$restore_root/package/etc-grayrouter"
for name in ctl.conf config.env wanfail.env cron.conf limits.conf; do
  printf 'unsafe=1\n' > "$restore_root/package/etc-grayrouter/$name"
done
printf 'safe-data\n' > "$restore_root/package/etc-grayrouter/user-data.txt"
tar -czf "$restore_root/fake.tar.gz" -C "$restore_root/package" etc-grayrouter
mkdir -p "$restore_root/extracted"
tar -xzf "$restore_root/fake.tar.gz" -C "$restore_root/extracted"
find "$restore_root/extracted/etc-grayrouter" -mindepth 1 \
  \( -name 'ctl.conf' -o -name 'config.env' -o -name '*.env' \
     -o -name 'cron.conf' -o -name 'limits.conf' \) \
  -exec rm -rf -- {} +
restore_pruned=1
for name in ctl.conf config.env wanfail.env cron.conf limits.conf; do
  [ ! -e "$restore_root/extracted/etc-grayrouter/$name" ] || restore_pruned=0
done
if [ "$restore_pruned" = 1 ] && [ -f "$restore_root/extracted/etc-grayrouter/user-data.txt" ]; then
  ok "R1 extracted archive drops root-sourced settings"
else
  bad "R1 extracted archive drops root-sourced settings"
fi
rm -rf "$restore_root"

# R1-b/R8: run the real save, export and restore entry points in a temporary tree.
r1b_root=$(mktemp -d "$TASK_TMP/r1b.XXXXXX")
r1b_snapshot="$r1b_root/snapshot"
r1b_live="$r1b_root/live"
r1b_bin="$r1b_root/bin"
mkdir -p "$r1b_snapshot/etc/grayrouter" \
  "$r1b_snapshot/etc/NetworkManager/dnsmasq-shared.d" "$r1b_snapshot/root" \
  "$r1b_live/etc/grayrouter" "$r1b_live/opt/grayrouter/bin" \
  "$r1b_live/opt/grayrouter/etc" "$r1b_root/usr/local/bin" "$r1b_bin"
real_bash=$(command -v bash)
export REAL_BASH=$real_bash MOCK_EXTERNAL_LOG="$r1b_root/external.log"
cp "$CONFIG_BACKUP" "$r1b_live/opt/grayrouter/bin/grayrouter-configbackup.sh"
cp "$RESTORE" "$r1b_live/opt/grayrouter/bin/grayrouter-restore.sh"
cp "$ROOT/Ubuntuflie/bin/grayrouter-backup-paths.sh" "$r1b_live/opt/grayrouter/bin/grayrouter-backup-paths.sh"
chmod 755 "$r1b_live/opt/grayrouter/bin/grayrouter-configbackup.sh" \
  "$r1b_live/opt/grayrouter/bin/grayrouter-restore.sh"
MSYS=winsymlinks:lnk ln -s "$r1b_live/opt/grayrouter/bin/grayrouter-configbackup.sh" \
  "$r1b_root/usr/local/bin/grayrouter-configbackup.sh"
MSYS=winsymlinks:lnk ln -s "$r1b_live/opt/grayrouter/bin/grayrouter-restore.sh" \
  "$r1b_root/usr/local/bin/grayrouter-restore.sh"
if [ -L "$r1b_root/usr/local/bin/grayrouter-configbackup.sh" ] &&
   [ -L "$r1b_root/usr/local/bin/grayrouter-restore.sh" ]; then
  ok "R8 fake /usr/local/bin entries are symbolic links"
else
  bad "R8 fake /usr/local/bin entries are symbolic links"
fi
write_bash_stub() {
  name=$1
  body=$2
  printf '#!%s\n%s\n' "$REAL_BASH" "$body" > "$r1b_bin/$name"
  chmod 755 "$r1b_bin/$name"
}
write_bash_stub getent '
if [ "$1" = passwd ]; then
  printf "%s:x:1000:1000:Test:/root:/bin/bash\n" "$2"
fi'
write_bash_stub systemctl 'printf "systemctl %s\n" "$*" >> "$MOCK_EXTERNAL_LOG"; exit 1'
write_bash_stub nft 'printf "nft %s\n" "$*" >> "$MOCK_EXTERNAL_LOG"; exit 0'
write_bash_stub tc 'printf "tc %s\n" "$*" >> "$MOCK_EXTERNAL_LOG"; exit 0'
write_bash_stub ip 'printf "ip %s\n" "$*" >> "$MOCK_EXTERNAL_LOG"; exit 0'
write_bash_stub chown 'printf "chown %s\n" "$*" >> "$MOCK_EXTERNAL_LOG"; exit 0'
write_bash_stub bash '
if [ "$1" = /usr/local/bin/grayrouter-sqm.sh ]; then
  printf "bash %s\n" "$*" >> "$MOCK_EXTERNAL_LOG"
  exit 0
fi
printf "bash %s\n" "$*" >> "$MOCK_EXTERNAL_LOG"
exec "$REAL_BASH" "$@"'
cat > "$r1b_bin/jq" <<'JQ'
#!/usr/bin/env python3
import json
import sys

args = sys.argv[1:]
bindings = {}
for index, arg in enumerate(args[:-1]):
    if arg == "--arg":
        bindings[args[index + 1]] = args[index + 2]
expression = next((arg for arg in args if arg.startswith("{") or arg.startswith(".")), "")
source = next((arg for arg in reversed(args) if not arg.startswith("-") and arg != expression and not arg.startswith("{")), None)

def load_source():
    if source and source != expression:
        with open(source, encoding="utf-8") as stream:
            return json.load(stream)
    return json.load(sys.stdin)

if "-n" in args and "size:($s|tonumber)" in expression:
    print(json.dumps({"path": bindings["p"], "sha256": bindings["h"], "size": int(bindings["s"]), "mode": bindings["m"]}))
elif "-n" in args:
    print(json.dumps({"path": bindings["p"], "missing": True}))
elif "-s" in args:
    with open(source, encoding="utf-8") as stream:
        files = [json.loads(line) for line in stream if line.strip()]
    value = {"schema": 1, "id": bindings["id"], "created": bindings["ts"], "host": bindings["host"], "version": bindings["ver"], "note": bindings["note"], "audit_commit": bindings["audit"], "files": files}
    print(json.dumps(value))
elif "select(.sha256)" in expression:
    for item in load_source()["files"]:
        if item.get("sha256"):
            print(f"{item['sha256']}  {item['path']}")
elif expression == ".files":
    load_source()
elif expression == ".files[]":
    for item in load_source()["files"]:
        print(json.dumps(item, separators=(",", ":")))
elif expression in (".path", ".sha256 // empty", ".missing // false"):
    value = load_source()
    field = expression[1:].split()[0]
    result = value.get(field, False if field == "missing" else "")
    print(str(result).lower() if isinstance(result, bool) else result)
else:
    sys.exit(2)
JQ
chmod 755 "$r1b_bin/jq"
cat > "$r1b_snapshot/etc/grayrouter/ctl.conf" <<'CFG'
GR_USER="panel"
CFG
cat > "$r1b_snapshot/etc/grayrouter/config.env" <<'CFG'
SNAPSHOT_CONFIG_SENTINEL=should-not-replace
CFG
echo hotspot > "$r1b_snapshot/etc/grayrouter/boot-mode"
echo UNTRUSTED_TTL_SENTINEL > "$r1b_snapshot/etc/grayrouter/ttl.nft"
cp "$ROOT/Ubuntuflie/etc/ua3f.yaml" "$r1b_snapshot/etc/grayrouter/ua3f.yaml"
sed -i 's/^user-agent:.*/user-agent: "R1b Test Agent"/; s/^ipid: true$/ipid: false/' "$r1b_snapshot/etc/grayrouter/ua3f.yaml"
echo '# UNTRUSTED_UA3F_SENTINEL' >> "$r1b_snapshot/etc/grayrouter/ua3f.yaml"
cat > "$r1b_snapshot/etc/grayrouter/devices.json" <<'DEVICES'
{"devices":{"aa:bb:cc:dd:ee:ff":{"name":"test-device","blocked":true,"added":1},"archive_marker":"UNTRUSTED_DEVICES_SENTINEL"}}
DEVICES
echo ordinary-setting=restored > "$r1b_snapshot/etc/grayrouter/user-data.conf"
echo 'dhcp-host=aa:bb:cc:dd:ee:ff,192.168.50.20,test-device' > "$r1b_snapshot/etc/NetworkManager/dnsmasq-shared.d/leases.conf"
cp "$ROOT/Ubuntuflie/etc/ua3f.yaml" "$r1b_live/opt/grayrouter/etc/ua3f.yaml"
cp "$ROOT/Ubuntuflie/bin/grayrouter-harden.sh" "$r1b_live/opt/grayrouter/bin/grayrouter-harden.sh"
cp "$ROOT/Ubuntuflie/bin/grayrouter-unharden.sh" "$r1b_live/opt/grayrouter/bin/grayrouter-unharden.sh"
echo LIVE_CONFIG_SENTINEL=keep > "$r1b_live/etc/grayrouter/config.env"
echo CURRENT_TTL_SENTINEL > "$r1b_live/etc/grayrouter/ttl.nft"
if GR_TEST_ROOT="$r1b_snapshot" TMPDIR="$TASK_TMP" MSYS2_ARG_CONV_EXCL=/etc/ PATH="$r1b_bin:$PATH" \
    "$r1b_root/usr/local/bin/grayrouter-configbackup.sh" save 'R1-b R8 integration' > "$r1b_root/save.out" 2>&1; then
  ok "R1-b configbackup save runs against a temporary root"
else
  bad "R1-b configbackup save runs against a temporary root"
  cat "$r1b_root/save.out"
fi
r1b_id=$(basename "$(find "$r1b_snapshot/var/lib/grayrouter/backups" -name 'grayrouter-config-*.tar.gz' -print -quit 2>/dev/null)" .tar.gz)
r1b_archive="$r1b_snapshot/var/lib/grayrouter/backups/$r1b_id.tar.gz"
r1b_export=""
if [ -n "$r1b_id" ] && tar -xOzf "$r1b_archive" manifest.json 2>/dev/null | python3 -c '
import json, sys
data = json.load(sys.stdin)
paths = {entry["path"] for entry in data["files"] if "path" in entry}
expected = {"/etc/grayrouter/user-data.conf", "/etc/NetworkManager/dnsmasq-shared.d/leases.conf"}
raise SystemExit(0 if expected <= paths and all(not path.startswith(("E:/", "/e/")) for path in paths) else 1)
'; then
  ok "R1-b internal archive manifest uses stable source paths"
else
  bad "R1-b internal archive manifest uses stable source paths"
  tar -xOzf "$r1b_archive" manifest.json 2>/dev/null | python3 -c 'import json,sys; print("\n".join(item.get("path","") for item in json.load(sys.stdin)["files"]))'
fi
if [ -n "$r1b_id" ] && GR_TEST_ROOT="$r1b_snapshot" TMPDIR="$TASK_TMP" MSYS2_ARG_CONV_EXCL=/etc/ PATH="$r1b_bin:$PATH" \
    "$r1b_root/usr/local/bin/grayrouter-configbackup.sh" export "$r1b_id" panel > "$r1b_root/export.out" 2>&1; then
  r1b_export=$(grep -E '/grayrouter-export-[^/[:space:]]+\.tar\.gz$' "$r1b_root/export.out" | tail -1)
  r1b_snapshot_real=$(readlink -f -- "$r1b_snapshot")
  r1b_export_real=$(readlink -f -- "$r1b_export" 2>/dev/null || true)
  case "$r1b_export_real/" in
    "$r1b_snapshot_real/"*) r1b_export_in_root=1 ;;
    *) r1b_export_in_root=0 ;;
  esac
  if [ -n "$r1b_export" ] && [ -f "$r1b_export" ] && [ "$r1b_export_in_root" = 1 ] &&
     tar -tzf "$r1b_export" > "$r1b_root/export-list.txt" 2>/dev/null &&
     grep -q '^etc-grayrouter/' "$r1b_root/export-list.txt" &&
     grep -q '^dnsmasq-shared.d/' "$r1b_root/export-list.txt" &&
     grep -q '^meta/manifest.json$' "$r1b_root/export-list.txt" &&
     grep -q '^intent.json$' "$r1b_root/export-list.txt" &&
     ! grep -q '^etc/grayrouter/' "$r1b_root/export-list.txt" &&
     ! grep -Eq '^etc-grayrouter/(ctl\.conf|config\.env|[^/]+\.env|cron\.conf|limits\.conf|ttl\.nft|ua3f\.yaml|devices\.json|boot-mode)$' "$r1b_root/export-list.txt"; then
    ok "R8 export stays under the temporary root and uses restore roots"
  else
    bad "R8 export stays under the temporary root and uses restore roots"
  fi
else
  bad "R8 actual export runs against a temporary root"
  cat "$r1b_root/export.out"
fi
if [ -n "$r1b_id" ] && [ -f "$r1b_export" ]; then
  r1b_external_stub_ok=0
  if PATH="$r1b_bin:$PATH" GR_RESTORE_ROOT="$r1b_live" GR_RESTORE_TMPDIR="$TASK_TMP" \
      GR_RESTORE_LOG="$r1b_root/restore.log" GR_BACKUP_BIN="$ROOT/Ubuntuflie/bin/grayrouter-backup.sh" \
      GR_HARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-harden.sh" \
      GR_UNHARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-unharden.sh" \
      GR_UA3F_TEMPLATE="$r1b_live/opt/grayrouter/etc/ua3f.yaml" GR_SANDBOX=1 \
      MOCK_EXTERNAL_LOG="$MOCK_EXTERNAL_LOG" "$r1b_root/usr/local/bin/grayrouter-restore.sh" "$r1b_export" > "$r1b_root/restore.out" 2>&1 &&
      grep -q hotspot "$r1b_live/etc/grayrouter/boot-mode" &&
    grep -q 'user-agent: "R1b Test Agent"' "$r1b_live/etc/grayrouter/ua3f.yaml" &&
    grep -q '^ipid: false$' "$r1b_live/etc/grayrouter/ua3f.yaml" &&
    grep -q '^[[:space:]]*ipid: true$' "$r1b_live/etc/grayrouter/ua3f.yaml" &&
      ! grep -q 'UNTRUSTED_UA3F_SENTINEL\|UNTRUSTED_TTL_SENTINEL' "$r1b_live/etc/grayrouter/ua3f.yaml" "$r1b_live/etc/grayrouter/ttl.nft" &&
      grep -q LIVE_CONFIG_SENTINEL=keep "$r1b_live/etc/grayrouter/config.env" &&
      grep -q ordinary-setting=restored "$r1b_live/etc/grayrouter/user-data.conf" &&
      python3 - "$r1b_live/etc/grayrouter/devices.json" <<'PY'
import json
import sys

devices = json.load(open(sys.argv[1], encoding="utf-8"))["devices"]
assert devices["aa:bb:cc:dd:ee:ff"]["blocked"] is True
assert "archive_marker" not in devices
PY
  then
    ok "R1-b supported intent regenerates generated files in a temporary root"
    if grep -q '^nft ' "$MOCK_EXTERNAL_LOG" && grep -q "$r1b_live/etc/grayrouter/ttl.nft" "$MOCK_EXTERNAL_LOG"; then
      r1b_external_stub_ok=1
    fi
  else
    bad "R1-b supported intent regenerates generated files in a temporary root"
    cat "$r1b_root/restore.out"
  fi
else
  bad "R1-b supported intent regenerates generated files in a temporary root"
fi

# Unknown intent versions must not affect intent-owned files or the other archive areas.
if [ -n "$r1b_id" ] && [ -f "$r1b_export" ]; then
  mkdir -p "$r1b_root/unknown"
  tar -xzf "$r1b_export" -C "$r1b_root/unknown"
  if [ ! -f "$r1b_root/unknown/intent.json" ]; then
    bad "R1-b unknown intent version skips intent and restores other areas"
  else
  python3 - "$r1b_root/unknown/intent.json" <<'PY'
import json
import sys

path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["version"] = 999
json.dump(data, open(path, "w", encoding="utf-8"))
PY
  # 此用例专测旧包的意图兼容性，修改意图后去掉已失效的校验清单。
  rm -f "$r1b_root/unknown/meta/manifest.json"
  tar -czf "$r1b_root/unknown.tar.gz" -C "$r1b_root/unknown" etc-grayrouter dnsmasq-shared.d connections meta intent.json
  mkdir -p "$r1b_root/unknown-live/etc/grayrouter"
  echo UNKNOWN_TTL_MUST_REMAIN > "$r1b_root/unknown-live/etc/grayrouter/ttl.nft"
  echo UNKNOWN_MODE_MUST_REMAIN > "$r1b_root/unknown-live/etc/grayrouter/boot-mode"
  echo UNKNOWN_UA3F_MUST_REMAIN > "$r1b_root/unknown-live/etc/grayrouter/ua3f.yaml"
  echo UNKNOWN_DEVICES_MUST_REMAIN > "$r1b_root/unknown-live/etc/grayrouter/devices.json"
  : > "$MOCK_EXTERNAL_LOG"
  if PATH="$r1b_bin:$PATH" GR_RESTORE_ROOT="$r1b_root/unknown-live" GR_RESTORE_TMPDIR="$TASK_TMP" \
      GR_RESTORE_LOG="$r1b_root/unknown.log" GR_BACKUP_BIN="$ROOT/Ubuntuflie/bin/grayrouter-backup.sh" \
      GR_HARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-harden.sh" \
      GR_UNHARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-unharden.sh" \
      GR_UA3F_TEMPLATE="$r1b_live/opt/grayrouter/etc/ua3f.yaml" GR_SANDBOX=1 \
      MOCK_EXTERNAL_LOG="$MOCK_EXTERNAL_LOG" "$r1b_root/usr/local/bin/grayrouter-restore.sh" "$r1b_root/unknown.tar.gz" > "$r1b_root/unknown.out" 2>&1 &&
      grep -q '999' "$r1b_root/unknown.out" &&
      grep -q ordinary-setting=restored "$r1b_root/unknown-live/etc/grayrouter/user-data.conf" &&
      grep -q UNKNOWN_TTL_MUST_REMAIN "$r1b_root/unknown-live/etc/grayrouter/ttl.nft" &&
      grep -q UNKNOWN_MODE_MUST_REMAIN "$r1b_root/unknown-live/etc/grayrouter/boot-mode" &&
      grep -q UNKNOWN_UA3F_MUST_REMAIN "$r1b_root/unknown-live/etc/grayrouter/ua3f.yaml" &&
      grep -q UNKNOWN_DEVICES_MUST_REMAIN "$r1b_root/unknown-live/etc/grayrouter/devices.json" &&
      ! grep -q '^nft ' "$MOCK_EXTERNAL_LOG"; then
    ok "R1-b unknown intent version skips intent and restores other areas"
  else
    bad "R1-b unknown intent version skips intent and restores other areas"
    cat "$r1b_root/unknown.out"
  fi
  fi
else
  bad "R1-b unknown intent version skips intent and restores other areas"
fi

# Invalid intent fields are reported and skipped individually while valid fields restore.
mkdir -p "$r1b_root/fields"
tar -xzf "$r1b_export" -C "$r1b_root/fields"
python3 - "$r1b_root/fields/intent.json" <<'PY'
import json
import sys

path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["harden"] = "true"
data["ua3f"]["user-agent"] = "line1\nline2"
data["ua3f"]["ipid"] = "false"
data["ua3f"]["l3-rewrite"]["ipid"] = False
data["ua3f"]["l3-rewrite"]["unexpected-nested-field"] = "skip-marker"
data["ua3f"]["unexpected-setting"] = "skip-marker"
data["devices"] = [
    {"mac": "not-a-mac", "name": "bad-mac", "blocked": True},
    {"mac": "aa:bb:cc:dd:ee:01", "name": "bad-type", "blocked": "true"},
    {"mac": "aa:bb:cc:dd:ee:02", "name": "extra-field", "blocked": True, "unexpected-device-field": "skip-marker"},
    {"mac": "aa:bb:cc:dd:ee:04", "name": "valid-device", "blocked": True},
]
data["unexpected-setting"] = "skip-marker"
json.dump(data, open(path, "w", encoding="utf-8"))
PY
# 此用例专测旧包的意图兼容性，修改意图后去掉已失效的校验清单。
rm -f "$r1b_root/fields/meta/manifest.json"
tar -czf "$r1b_root/fields.tar.gz" -C "$r1b_root/fields" etc-grayrouter dnsmasq-shared.d connections meta intent.json
mkdir -p "$r1b_root/fields-live/etc/grayrouter"
echo LIVE_TTL_MUST_REMAIN > "$r1b_root/fields-live/etc/grayrouter/ttl.nft"
echo router > "$r1b_root/fields-live/etc/grayrouter/boot-mode"
printf '%s\n' '{"devices":{"aa:bb:cc:dd:ee:03":{"blocked":false}}}' > "$r1b_root/fields-live/etc/grayrouter/devices.json"
: > "$MOCK_EXTERNAL_LOG"
if PATH="$r1b_bin:$PATH" GR_RESTORE_ROOT="$r1b_root/fields-live" GR_RESTORE_TMPDIR="$TASK_TMP" \
    GR_RESTORE_LOG="$r1b_root/fields.log" GR_BACKUP_BIN="$ROOT/Ubuntuflie/bin/grayrouter-backup.sh" \
    GR_HARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-harden.sh" \
    GR_UNHARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-unharden.sh" \
    GR_UA3F_TEMPLATE="$r1b_live/opt/grayrouter/etc/ua3f.yaml" GR_SANDBOX=1 \
    MOCK_EXTERNAL_LOG="$MOCK_EXTERNAL_LOG" "$r1b_root/usr/local/bin/grayrouter-restore.sh" "$r1b_root/fields.tar.gz" > "$r1b_root/fields.out" 2>&1 &&
    grep -q hotspot "$r1b_root/fields-live/etc/grayrouter/boot-mode" &&
    grep -q 'user-agent: "Mozilla/5.0' "$r1b_root/fields-live/etc/grayrouter/ua3f.yaml" &&
    grep -q '^ipid: true$' "$r1b_root/fields-live/etc/grayrouter/ua3f.yaml" &&
    grep -q '^[[:space:]]*ipid: false$' "$r1b_root/fields-live/etc/grayrouter/ua3f.yaml" &&
    grep -q LIVE_TTL_MUST_REMAIN "$r1b_root/fields-live/etc/grayrouter/ttl.nft" &&
    grep -q 'user-agent' "$r1b_root/fields.out" &&
    grep -q 'unexpected-setting' "$r1b_root/fields.out" &&
    grep -q 'unexpected-nested-field' "$r1b_root/fields.out" &&
    grep -q 'unexpected-device-field' "$r1b_root/fields.out" &&
    ! grep -q '^nft ' "$MOCK_EXTERNAL_LOG" &&
    python3 - "$r1b_root/fields-live/etc/grayrouter/devices.json" <<'PY'
import json
import sys

devices = json.load(open(sys.argv[1], encoding="utf-8"))["devices"]
assert set(devices) == {"aa:bb:cc:dd:ee:04"}
assert devices["aa:bb:cc:dd:ee:04"] == {"name": "valid-device", "blocked": True}
PY
then
  ok "R1-b intent whitelist skips invalid fields and restores valid fields"
else
  bad "R1-b intent whitelist skips invalid fields and restores valid fields"
  cat "$r1b_root/fields.out"
fi

# If every UA3F setting is invalid, keep the live trusted configuration.
mkdir -p "$r1b_root/no-valid-ua3f"
tar -xzf "$r1b_export" -C "$r1b_root/no-valid-ua3f"
python3 - "$r1b_root/no-valid-ua3f/intent.json" <<'PY'
import json
import sys

path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
data["ua3f"]["user-agent"] = "line1\nline2"
data["ua3f"]["ipid"] = "true"
data["ua3f"]["l3-rewrite"]["ipid"] = "false"
json.dump(data, open(path, "w", encoding="utf-8"))
PY
# 此用例专测旧包的意图兼容性，修改意图后去掉已失效的校验清单。
rm -f "$r1b_root/no-valid-ua3f/meta/manifest.json"
tar -czf "$r1b_root/no-valid-ua3f.tar.gz" -C "$r1b_root/no-valid-ua3f" etc-grayrouter dnsmasq-shared.d connections meta intent.json
mkdir -p "$r1b_root/no-valid-ua3f-live/etc/grayrouter"
echo LIVE_UA3F_MUST_REMAIN > "$r1b_root/no-valid-ua3f-live/etc/grayrouter/ua3f.yaml"
cp "$r1b_live/opt/grayrouter/etc/ua3f.yaml" "$r1b_root/no-valid-ua3f-live/etc/grayrouter/ua3f.yaml"
if PATH="$r1b_bin:$PATH" GR_RESTORE_ROOT="$r1b_root/no-valid-ua3f-live" GR_RESTORE_TMPDIR="$TASK_TMP" \
    GR_RESTORE_LOG="$r1b_root/no-valid-ua3f.log" GR_BACKUP_BIN="$ROOT/Ubuntuflie/bin/grayrouter-backup.sh" \
    GR_HARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-harden.sh" \
    GR_UNHARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-unharden.sh" \
    GR_UA3F_TEMPLATE="$r1b_live/opt/grayrouter/etc/ua3f.yaml" GR_SANDBOX=1 \
    MOCK_EXTERNAL_LOG="$MOCK_EXTERNAL_LOG" "$r1b_root/usr/local/bin/grayrouter-restore.sh" "$r1b_root/no-valid-ua3f.tar.gz" > "$r1b_root/no-valid-ua3f.out" 2>&1 &&
    grep -q 'user-agent: "Mozilla/5.0' "$r1b_root/no-valid-ua3f-live/etc/grayrouter/ua3f.yaml" &&
    grep -q '^ipid: true$' "$r1b_root/no-valid-ua3f-live/etc/grayrouter/ua3f.yaml" &&
    grep -q '^[[:space:]]*ipid: true$' "$r1b_root/no-valid-ua3f-live/etc/grayrouter/ua3f.yaml"; then
  ok "R1-b all-invalid UA3F intent preserves the current configuration"
else
  bad "R1-b all-invalid UA3F intent preserves the current configuration"
  cat "$r1b_root/no-valid-ua3f.out"
fi

# Legacy packages preserve their existing generated state and report the required message.
mkdir -p "$r1b_root/legacy/etc-grayrouter" "$r1b_root/legacy/dnsmasq-shared.d" \
  "$r1b_root/legacy/connections" "$r1b_root/legacy/meta" \
  "$r1b_root/legacy-live/etc/grayrouter"
for name in ttl.nft ua3f.yaml devices.json boot-mode; do
  echo UNTRUSTED_LEGACY_SENTINEL > "$r1b_root/legacy/etc-grayrouter/$name"
done
echo ARCHIVE_CONFIG_SENTINEL=must-not-replace > "$r1b_root/legacy/etc-grayrouter/config.env"
echo legacy-setting=restored > "$r1b_root/legacy/etc-grayrouter/legacy.conf"
echo LIVE_CONFIG_SENTINEL=keep > "$r1b_root/legacy-live/etc/grayrouter/config.env"
echo LIVE_TTL_SENTINEL=keep > "$r1b_root/legacy-live/etc/grayrouter/ttl.nft"
echo LIVE_UA3F_SENTINEL=keep > "$r1b_root/legacy-live/etc/grayrouter/ua3f.yaml"
echo router > "$r1b_root/legacy-live/etc/grayrouter/boot-mode"
echo '{"devices":{"aa:bb:cc:dd:ee:ff":{"blocked":false}}}' > "$r1b_root/legacy-live/etc/grayrouter/devices.json"
tar -czf "$r1b_root/legacy.tar.gz" -C "$r1b_root/legacy" etc-grayrouter dnsmasq-shared.d connections meta
if PATH="$r1b_bin:$PATH" GR_RESTORE_ROOT="$r1b_root/legacy-live" GR_RESTORE_TMPDIR="$TASK_TMP" \
    GR_RESTORE_LOG="$r1b_root/legacy.log" GR_BACKUP_BIN="$ROOT/Ubuntuflie/bin/grayrouter-backup.sh" \
    GR_HARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-harden.sh" \
    GR_UNHARDEN_SCRIPT="$r1b_live/opt/grayrouter/bin/grayrouter-unharden.sh" \
    GR_UA3F_TEMPLATE="$r1b_live/opt/grayrouter/etc/ua3f.yaml" GR_SANDBOX=1 \
    MOCK_EXTERNAL_LOG="$MOCK_EXTERNAL_LOG" "$r1b_root/usr/local/bin/grayrouter-restore.sh" "$r1b_root/legacy.tar.gz" > "$r1b_root/legacy.out" 2>&1 &&
    grep -q '旧备份，加固和 UA3F 需手动重设' "$r1b_root/legacy.out" &&
    grep -q legacy-setting=restored "$r1b_root/legacy-live/etc/grayrouter/legacy.conf" &&
    grep -q LIVE_CONFIG_SENTINEL=keep "$r1b_root/legacy-live/etc/grayrouter/config.env" &&
    grep -q LIVE_TTL_SENTINEL=keep "$r1b_root/legacy-live/etc/grayrouter/ttl.nft" &&
    grep -q LIVE_UA3F_SENTINEL=keep "$r1b_root/legacy-live/etc/grayrouter/ua3f.yaml" &&
    grep -q '^router$' "$r1b_root/legacy-live/etc/grayrouter/boot-mode" &&
    ! grep -q UNTRUSTED_LEGACY_SENTINEL "$r1b_root/legacy-live/etc/grayrouter"/*; then
  ok "R1-b legacy package skips generated areas and root-sourced settings"
else
  bad "R1-b legacy package skips generated areas and root-sourced settings"
  cat "$r1b_root/legacy.out"
fi
if [ "${r1b_external_stub_ok:-0}" = 1 ] && ! grep -qE '(^|[[:space:]])/usr/local/bin|(^|[[:space:]])/var/lib' "$r1b_root/restore.log"; then
  ok "R1-b/R8 external commands run through PATH stubs with temporary paths"
else
  bad "R1-b/R8 use temporary paths and PATH stubs for external side effects"
fi
rm -rf "$r1b_root"

# A4: wanfail values reject shell syntax and accept typed values.
expect_reject "A4 injection value" "r1 wanfail-set staticip 1.1.1.1;id"
expect_accept "A4 IPv4 value" "r1 wanfail-set staticip 192.168.42.100"
expect_reject "A4 invalid interface" "r1 wanfail-set prefer eth0\;id"

# Extra ctl parameter coverage requested by the review.
expect_reject "limit-set invalid IP" "r1 limit-set 192.168.bad 1000"
expect_accept "limit-set valid IP" "r1 limit-set 192.168.1.20 1000"
expect_reject "roles-set traversal" "r1 roles-set ../../etc wlan0"
expect_accept "roles-set valid interfaces" "r1 roles-set eth0 wlan0"
expect_reject "drift-check path" "r1 drift-check ../../etc/passwd"
expect_accept "drift-check name" "r1 drift-check snapshot_01"

# A5: the C# installer must use the repository ctl as its embedded source.
expect_contains "A5 embedded ctl resource" "$CSPROJ" 'grayrouter-ctl\.sh'
expect_contains "A5 resource loader" "$ROUTER_CTL" 'GetManifestResourceStream'
expect_contains "R3 service resource included" "$CSPROJ" 'grayrouter-ctl\.service'
expect_contains "R3 path resource included" "$CSPROJ" 'grayrouter-ctl\.path'
expect_contains "R3 service loaded from resource" "$ROUTER_CTL" 'grayrouter-ctl\.service'
expect_contains "R3 path loaded from resource" "$ROUTER_CTL" 'grayrouter-ctl\.path'
expect_contains "R3 unit has no start throttle" "$ROOT/Ubuntuflie/bin/grayrouter-ctl.service" 'StartLimitIntervalSec=0'
expect_contains "R3 path unit has no start throttle" "$ROOT/Ubuntuflie/bin/grayrouter-ctl.path" 'StartLimitIntervalSec=0'

# A6: every queue iteration clears command state before dispatch.
expect_contains "A6 state reset" "$CTL" 'ARGS=""[;[:space:]]+DEVCAP=0[;[:space:]]+SCRIPT=""'
expect_reject "R5 glob interface list" "r1 wanfail-set wans ????"

# 通用化 A：备份导出账号从 ctl.conf / getent 解析，不回退到固定用户名。
expect_absent "A generic backup no fixed account" "$CONFIG_BACKUP" 'zy-star'
expect_absent "A generic ctl no fixed backup account" "$CTL" 'zy-star'
expect_contains "A generic backup whitelist uses detected home" "$CONFIG_BACKUP" 'PANEL_HOME/config\.yaml'

generic_root=$(mktemp -d)
generic_outside_home="$generic_root.outside-home"
generic_bin="$generic_root/bin"
mkdir -p "$generic_bin" "$generic_root/etc/grayrouter" "$generic_root/home/panel" \
  "$generic_root/var/lib/grayrouter/backups" "$generic_outside_home"
printf 'GR_USER="panel"\n' > "$generic_root/etc/grayrouter/ctl.conf"
printf 'config\n' > "$generic_root/home/panel/config.yaml"
generic_id="grayrouter-config-20261128-010203"
mkdir -p "$generic_root/archive/etc/grayrouter"
printf 'sample=1\n' > "$generic_root/archive/etc/grayrouter/sample.conf"
python3 - "$generic_root/archive" <<'PY'
import hashlib, json, sys
from pathlib import Path
root = Path(sys.argv[1])
f = root / "etc/grayrouter/sample.conf"
manifest = {"files": [{"path": "/etc/grayrouter/sample.conf",
                       "sha256": hashlib.sha256(f.read_bytes()).hexdigest(),
                       "mode": "644"}]}
(root / "manifest.json").write_text(
    json.dumps(manifest, ensure_ascii=True, separators=(",", ":")) + "\n", encoding="utf-8")
PY
tar -czf "$generic_root/var/lib/grayrouter/backups/$generic_id.tar.gz" \
  -C "$generic_root/archive" manifest.json etc/grayrouter/sample.conf
cat > "$generic_bin/getent" <<'GETENT'
#!/usr/bin/env bash
if [ "${1:-}" = passwd ] && [ "${2:-}" = panel ]; then
  printf 'panel:x:1000:1000::%s:/bin/bash\n' "${MOCK_GETENT_HOME:-/home/panel}"
  exit 0
fi
exit 2
GETENT
chmod 755 "$generic_bin/getent"
cat > "$generic_bin/jq" <<'JQ'
#!/usr/bin/env python3
import json
import sys

args = sys.argv[1:]
source = next((arg for arg in args if arg.endswith(".json")), None)
if source:
    with open(source, encoding="utf-8") as stream:
        data = json.load(stream)
else:
    data = json.load(sys.stdin)
if ".files[]" in args:
    for item in data.get("files", []):
        print(json.dumps(item, separators=(",", ":")))
elif ".files" in args:
    print(json.dumps(data.get("files", [])))
JQ
chmod 755 "$generic_bin/jq"
if PATH="$generic_bin:$PATH" GR_TEST_ROOT="$generic_root" TMPDIR="$TASK_TMP" MSYS2_ARG_CONV_EXCL=/etc/ SUDO_USER= \
    bash "$CONFIG_BACKUP" export "$generic_id" >/dev/null 2>&1 &&
    [ -f "$generic_root/home/panel/grayrouter-export-$generic_id.tar.gz" ]; then
  ok "A detected account export destination"
else
  bad "A detected account export destination"
fi
if PATH="$generic_bin:$PATH" GR_TEST_ROOT="$generic_root" TMPDIR="$TASK_TMP" \
    MSYS2_ARG_CONV_EXCL=/etc/ SUDO_USER= MOCK_GETENT_HOME="/../$(basename "$generic_outside_home")" \
    bash "$CONFIG_BACKUP" export "$generic_id" panel > "$TASK_TMP/generic-outside-export.out" 2>&1; then
  bad "A fake-root export rejects a home directory outside the temporary root"
elif grep -q '导出目录超出临时根目录' "$TASK_TMP/generic-outside-export.out"; then
  ok "A fake-root export rejects an existing home directory outside the temporary root"
else
  bad "A fake-root export rejects an existing home directory outside the temporary root"
fi
rm -f "$generic_root/etc/grayrouter/ctl.conf"
if PATH="$generic_bin:$PATH" GR_TEST_ROOT="$generic_root" TMPDIR="$TASK_TMP" MSYS2_ARG_CONV_EXCL=/etc/ SUDO_USER= \
    bash "$CONFIG_BACKUP" export "$generic_id" >/dev/null 2>&1; then
  bad "A missing account is rejected"
else
  ok "A missing account is rejected"
fi
rm -rf "$generic_root"
rm -rf "$generic_outside_home"

# 通用化 B：看门狗按接口反查活动连接，失败时不猜连接名。
expect_absent "B watcher no fixed connection" "$WATCH" 'Gray-Router'
expect_absent "B Watchdog no fixed connection" "$WATCHDOG" 'connection up Gray-Router'
expect_contains "B watcher queries device connection" "$WATCH" 'GENERAL\.CONNECTION'
expect_contains "B watcher queries active connections" "$WATCH" 'NAME,DEVICE connection show --active'
expect_contains "B watcher reads configured LAN connection" "$WATCH" 'LAN_CON'
expect_contains "B watcher reports three-part failure" "$WATCH" '现象：看门狗找不到 AP 的活动连接'

watch_root=$(mktemp -d)
watch_bin="$watch_root/bin"
mkdir -p "$watch_bin" "$watch_root/run"
: > "$watch_root/run/mode.request"
: > "$watch_root/run/restart.request"
for command_name in ip iw nmcli; do
  cat > "$watch_bin/$command_name" <<'CMD'
#!/usr/bin/env bash
exit 0
CMD
  chmod 755 "$watch_bin/$command_name"
done
if STATE="$watch_root/run" LOG="$watch_root/watch.log" GR_ETC="$watch_root/etc" \
    PATH="$watch_bin:$PATH" MODE=observe bash "$WATCH" >/dev/null 2>&1; then
  bad "B missing connection is rejected"
else
  ok "B missing connection is rejected"
fi
rm -rf "$watch_root"

# 通用化第 3 批：WAN fail 静态回退不含固定地址，优先用接口现有地址和网关。
expect_absent "C wanfail no fixed static IP" "$WANFAIL" 'STATIC_IP=192\.168\.42\.100'
expect_absent "C wanfail no fixed static gateway" "$WANFAIL" 'STATIC_GW=192\.168\.42\.129'
expect_absent "C wanfail no fixed address comparison" "$WANFAIL" "192\\.168\\.42\\.100"
expect_contains "C wanfail derives fallback" "$WANFAIL" 'resolve_static_fallback'
expect_contains "C wanfail probes gateway" "$WANFAIL" 'gw_of "\$ifc"'
expect_contains "C wanfail reports derivation failure" "$WANFAIL" 'report_static_fallback_error'
expect_accept "C clear static IP" "r1 wanfail-set staticip "

wanfail_root=$(mktemp -d)
mkdir -p "$wanfail_root/run"
printf 'ENABLE=0\n' > "$wanfail_root/wanfail.env"
if CONF="$wanfail_root/wanfail.env" STATE="$wanfail_root/run/state" \
    CNT="$wanfail_root/run/counters" LOG="$wanfail_root/run/log" ROLES="$wanfail_root/missing-roles" \
    bash "$WANFAIL" get 2>/dev/null | grep -qx 'STATIC_IP='; then
  ok "C blank static fallback defaults"
else
  bad "C blank static fallback defaults"
fi
rm -rf "$wanfail_root"

# N1: the clean installer installs tmpfiles before enabling the watcher and fails hard if it fails.
expect_contains "N1 install-extras installs tmpfiles" "$INSTALL_EXTRAS" 'systemd-tmpfiles --create'
expect_contains "N1 install.sh propagates extras failure" "$INSTALL_MAIN" 'install-extras\.sh.*die'
expect_contains "N1 install.sh checks extras file presence" "$INSTALL_MAIN" '\[ -f "\$HERE/install-extras\.sh" \]'
expect_contains "N1 tmpfiles group comes from GR_USER" "$INSTALL_EXTRAS" 'id -gn "\$GR_USER"'
expect_contains "N1 tmpfiles fallback uses SUDO_USER" "$INSTALL_EXTRAS" 'SUDO_USER'
expect_contains "N1 watcher creates mode request at 660" "$INSTALL_WATCH" 'install .* -m 660'
expect_absent "N1 watcher does not require unused restart request" "$INSTALL_WATCH" 'restart\.request'
expect_contains "N1 RouterCtl tmpfiles failure exits" "$ROUTER_CTL" 'systemd-tmpfiles --create /etc/tmpfiles.d/grayrouter.conf \|\|'
expect_contains "N1 devmgr reports missing template" "$INSTALL_DEVMGR" '缺少运行时权限模板'

n1_root=$(mktemp -d)
n1_bin="$n1_root/mock-bin"
mkdir -p "$n1_bin" "$n1_root/etc" "$n1_root/var" "$n1_root/opt" "$n1_root/systemd" \
  "$n1_root/tmpfiles" "$n1_root/run" "$n1_root/watch-etc"

install_extras_guard="$n1_root/install-extras-guard.sh"
if sed -n '/^if \[ -[fx] "\$HERE\/install-extras\.sh" \]; then$/,/^fi$/p' "$INSTALL_MAIN" > "$install_extras_guard" &&
   [ -s "$install_extras_guard" ]; then
  mkdir -p "$n1_root/deploy"
  cat > "$n1_root/deploy/install-extras.sh" <<'EXTRAS'
#!/usr/bin/env bash
printf 'called\n' > "$MOCK_INSTALL_EXTRAS_MARKER"
EXTRAS
  chmod 644 "$n1_root/deploy/install-extras.sh"
  # Git Bash treats .sh files as executable, so model the deployed POSIX 0644 check.
  if [ -f "$n1_root/deploy/install-extras.sh" ] &&
     HERE="$n1_root/deploy" MOCK_INSTALL_EXTRAS_MARKER="$n1_root/extras-invoked" \
       bash -c '
         function [ {
           if [[ "${1:-}" == -x ]]; then return 1; fi
           builtin [ "$@"
         }
         die() { exit 1; }
         source "$1"
       ' _ "$install_extras_guard" &&
     grep -qx 'called' "$n1_root/extras-invoked"; then
    ok "N1 install.sh invokes present non-executable extras"
  else
    bad "N1 install.sh invokes present non-executable extras"
  fi
else
  bad "N1 install.sh invokes present non-executable extras"
fi

printf 'GR_USER="panel"\n' > "$n1_root/etc/ctl.conf"
cat > "$n1_bin/getent" <<'GETENT'
#!/usr/bin/env bash
if [ "${1:-}" = passwd ] && [ "${2:-}" = panel ]; then
  printf 'panel:x:1000:1000::/home/panel:/bin/bash\n'
  exit 0
fi
exit 2
GETENT
cat > "$n1_bin/id" <<'ID'
#!/usr/bin/env bash
if [ "${1:-}" = -u ]; then echo 0; exit 0; fi
if [ "${1:-}" = -gn ] && [ "${2:-}" = panel ]; then echo panelgrp; exit 0; fi
exit 1
ID
cat > "$n1_bin/install" <<'INSTALL'
#!/usr/bin/env bash
printf 'install %s\n' "$*" >> "$MOCK_INSTALL_LOG"
directory=0
mode=
while [ "$#" -gt 0 ]; do
  case "$1" in
    -d) directory=1; shift ;;
    -m|-o|-g) option="$1"; value="$2"; shift 2; [ "$option" = -m ] && mode="$value" ;;
    *) break ;;
  esac
done
if [ "$directory" = 1 ]; then
  mkdir -p "$1"
  [ -z "$mode" ] || chmod "$mode" "$1"
else
  source_file="$1"; target_file="$2"
  mkdir -p "$(dirname "$target_file")"
  cp "$source_file" "$target_file"
  [ -z "$mode" ] || chmod "$mode" "$target_file"
fi
INSTALL
cat > "$n1_bin/chown" <<'CHOWN'
#!/usr/bin/env bash
exit 0
CHOWN
cat > "$n1_bin/systemd-tmpfiles" <<'TMPFILES'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK_TMPFILES_LOG"
[ "${MOCK_TMPFILES_FAIL:-0}" != 1 ]
TMPFILES
cat > "$n1_bin/systemctl" <<'SYSTEMCTL'
#!/usr/bin/env bash
exit 0
SYSTEMCTL
chmod 755 "$n1_bin"/*

if PATH="$n1_bin:$PATH" SUDO_USER=panel MOCK_INSTALL_LOG="$n1_root/install.log" \
    MOCK_TMPFILES_LOG="$n1_root/tmpfiles.log" GR_ETC="$n1_root/etc" \
    GR_VAR="$n1_root/var" GR_OPT="$n1_root/opt" SYSTEMD_DIR="$n1_root/systemd" \
    GR_TMPFILES_DIR="$n1_root/tmpfiles" \
    bash "$INSTALL_EXTRAS" > "$n1_root/extras.out" 2>&1 &&
    grep -q 'd /run/grayrouter 0750 root panelgrp' "$n1_root/tmpfiles/grayrouter.conf" &&
    grep -q 'f /run/grayrouter/mode.request 0660 root panelgrp' "$n1_root/tmpfiles/grayrouter.conf" &&
    grep -q -- '--create ' "$n1_root/tmpfiles.log"; then
  ok "N1 clean extras install renders and creates tmpfiles"
else
  bad "N1 clean extras install renders and creates tmpfiles"
fi

mkdir -p "$n1_root/no-user-etc"
if PATH="$n1_bin:$PATH" SUDO_USER= MOCK_INSTALL_LOG="$n1_root/install.log" \
    MOCK_TMPFILES_LOG="$n1_root/tmpfiles.log" GR_ETC="$n1_root/no-user-etc" \
    GR_VAR="$n1_root/var" GR_OPT="$n1_root/opt" SYSTEMD_DIR="$n1_root/systemd" \
    GR_TMPFILES_DIR="$n1_root/tmpfiles" bash "$INSTALL_EXTRAS" > "$n1_root/no-user.out" 2>&1; then
  bad "N1 install rejects unknown panel account"
else
  if grep -q '现象：' "$n1_root/no-user.out" &&
     grep -q '可能原因：' "$n1_root/no-user.out" &&
     grep -q '怎么解决：' "$n1_root/no-user.out"; then
    ok "N1 install rejects unknown panel account with three-part message"
  else
    bad "N1 install rejects unknown panel account with three-part message"
  fi
fi

if PATH="$n1_bin:$PATH" SUDO_USER=panel MOCK_INSTALL_LOG="$n1_root/install.log" \
    MOCK_TMPFILES_LOG="$n1_root/tmpfiles-fail.log" MOCK_TMPFILES_FAIL=1 \
    GR_ETC="$n1_root/etc" GR_VAR="$n1_root/var" GR_OPT="$n1_root/opt" \
    SYSTEMD_DIR="$n1_root/systemd" GR_TMPFILES_DIR="$n1_root/tmpfiles-fail" \
    bash "$INSTALL_EXTRAS" > "$n1_root/tmpfiles-fail.out" 2>&1; then
  bad "N1 tmpfiles failure aborts extras install"
else
  ok "N1 tmpfiles failure aborts extras install"
fi

printf 'GR_USER="panel"\n' > "$n1_root/watch-etc/ctl.conf"
if PATH="$n1_bin:$PATH" SUDO_USER= MOCK_INSTALL_LOG="$n1_root/watch-install.log" \
    GR_ETC="$n1_root/watch-etc" STATE="$n1_root/run" LOG="$n1_root/watch.log" \
    GR_WATCH_TEST_INIT=1 bash "$INSTALL_WATCH" > "$n1_root/watch.out" 2>&1 &&
    [ -f "$n1_root/run/mode.request" ] &&
    [ ! -e "$n1_root/run/restart.request" ] &&
    grep -q -- '-g panelgrp -m 750' "$n1_root/watch-install.log" &&
    grep -q -- '-g panelgrp -m 660' "$n1_root/watch-install.log"; then
  ok "N1 watcher creates only required mode request as 660"
else
  bad "N1 watcher creates only required mode request as 660"
fi

if PATH="$n1_bin:$PATH" SUDO_USER= MOCK_INSTALL_LOG="$n1_root/watch-fail-install.log" \
    GR_ETC="$n1_root/no-user-etc" STATE="$n1_root/watch-fail-run" \
    LOG="$n1_root/watch-fail.log" GR_WATCH_TEST_INIT=1 \
    bash "$INSTALL_WATCH" > "$n1_root/watch-fail.out" 2>&1; then
  bad "N1 watcher refuses insecure fallback without account"
else
  if grep -q '现象：' "$n1_root/watch-fail.out" &&
     grep -q '可能原因：' "$n1_root/watch-fail.out" &&
     grep -q '怎么解决：' "$n1_root/watch-fail.out"; then
    ok "N1 watcher refuses insecure fallback with three-part message"
  else
    bad "N1 watcher refuses insecure fallback with three-part message"
  fi
fi
rm -rf "$n1_root"

# ---- 组件分区（comp-*）白名单校验 ----
expect_accept "comp-list" "r comp-list"
expect_reject "comp-list 多参数" "r comp-list extra"
expect_accept "comp-detail watch" "r comp-detail watch"
expect_accept "comp-enable 合法 id" "r comp-enable watch"
expect_accept "comp-disable camo" "r comp-disable camo"
expect_accept "comp-reinstall auth" "r comp-reinstall auth"
expect_accept "comp-remove camo" "r comp-remove camo"
expect_reject "comp-enable 大写" "r comp-enable Watch"
expect_reject "comp-enable 太短" "r comp-enable a"
expect_reject "comp-enable 路径穿越" "r comp-enable ../etc"
expect_reject "comp-remove 多参数" "r comp-remove camo --force"
expect_reject "comp-enable 缺 id" "r comp-enable"
expect_reject "comp-disable 未白名单字符" "r comp-disable wa_tch"
expect_contains "ctl 分派 comp-list" "$CTL" 'comp-list\)[[:space:]]+SCRIPT=/usr/local/bin/grayrouter-components.sh'
expect_contains "ctl 分派 comp-remove" "$CTL" 'comp-remove\)[[:space:]]+SCRIPT=/usr/local/bin/grayrouter-components.sh'
expect_contains "ctl 高危不回放含 comp-remove" "$CTL" 'wanfail-switch\|comp-remove\|comp-reinstall'

# ---- 时间校准（time-*）----
expect_accept "time-status" "r time-status"
expect_reject "time-status 多参数" "r time-status x"
expect_accept "time-sync" "r time-sync"
expect_reject "time-sync 多参数" "r time-sync now"
expect_accept "time-setup" "r time-setup"
expect_contains "ctl 分派 time-sync" "$CTL" 'time-sync\)[[:space:]]+SCRIPT=/usr/local/bin/grayrouter-time.sh'

# ---- 只读体检 / 日志（diag, log-*）----
expect_accept "diag" "r diag"
expect_reject "diag 多参数" "r diag x"
expect_accept "log-sources" "r log-sources"
expect_reject "log-sources 多参数" "r log-sources x"
expect_accept "log-tail file" "r log-tail file:grayrouter-watch.log"
expect_accept "log-tail unit" "r log-tail unit:grayrouter-watch.service"
expect_reject "log-tail 无前缀" "r log-tail grayrouter-watch.log"
expect_reject "log-tail 路径穿越" "r log-tail file:../../etc/passwd"
expect_reject "log-tail 空" "r log-tail"
expect_contains "ctl 分派 diag" "$CTL" 'diag\)[[:space:]]+SCRIPT=/usr/local/bin/grayrouter-diagnose.sh'
expect_contains "ctl 分派 log-tail" "$CTL" 'log-tail\)[[:space:]]+SCRIPT=/usr/local/bin/grayrouter-diagnose.sh'

# ---- Docker 管理（docker-*）----
expect_accept "docker-overview" "r docker-overview"
expect_reject "docker-overview 多参数" "r docker-overview x"
expect_accept "docker-logs 默认行数" "r docker-logs napcat"
expect_accept "docker-logs 指定行数" "r docker-logs napcat 200"
expect_reject "docker-logs 行数非法" "r docker-logs napcat 12a"
expect_reject "docker-logs 路径穿越" "r docker-logs ../napcat"
expect_reject "docker-logs 多参数" "r docker-logs napcat 100 extra"
expect_accept "docker-action start" "r docker-action gr-test start"
expect_accept "docker-action restart" "r docker-action gr-test restart"
expect_reject "docker-action 非法动作" "r docker-action gr-test kill"
expect_reject "docker-action 缺动作" "r docker-action gr-test"
expect_accept "docker-remove" "r docker-remove gr-test"
expect_reject "docker-remove 多参数" "r docker-remove gr-test --force"
expect_accept "docker-create token" "r docker-create eyJ2IjoxLCJuYW1lIjoiZ3ItdGVzdCJ9"
expect_reject "docker-create 带等号" "r docker-create eyJ2IjoxfQ=="
expect_accept "docker-image-rm tag" "r docker-image-rm busybox:latest"
expect_accept "docker-image-rm id" "r docker-image-rm 5b3a7e9d0c1f"
expect_reject "docker-image-rm 路径穿越" "r docker-image-rm ../busybox"
expect_contains "ctl 分派 docker-overview" "$CTL" 'docker-overview\)[[:space:]]+SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh'
expect_contains "ctl 分派 docker-create" "$CTL" 'docker-create\)[[:space:]]+SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh'
expect_contains "ctl 分派 docker-image-rm" "$CTL" 'docker-image-rm\)[[:space:]]+SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh'
expect_contains "package-files 含 docker 脚本" "$ROOT/Ubuntuflie/package-files.txt" '^bin/grayrouter-docker\.sh$'

# ---- 能力发现 caps ----
expect_accept "caps" "r caps"
expect_reject "caps 多参数" "r caps x"
expect_contains "ctl 分派 caps" "$CTL" 'caps\)[[:space:]]+SCRIPT=/usr/local/bin/grayrouter-caps.sh'

# ---- 随包组件 comp-call（1.56.0）----
expect_accept "comp-call targets" "r comp-call speedtest targets"
expect_accept "comp-call run 预设" "r comp-call speedtest run speed p:speed-tuna"
expect_accept "comp-call poll" "r comp-call speedtest poll j1a2b3c4d"
expect_accept "comp-call cancel" "r comp-call speedtest cancel j1a2b3c4d"
expect_accept "comp-call 自定义 spec" "r comp-call speedtest run web jeyJraW5kIjoid2ViIn0="
expect_reject "comp-call 缺参数" "r comp-call speedtest"
expect_reject "comp-call 缺组件 id" "r comp-call"
expect_reject "comp-call id 大写" "r comp-call SpeedTest targets"
expect_reject "comp-call 参数带分号" "r comp-call speedtest run speed p:speed-tuna;id"
expect_contains "ctl 分派 comp-call" "$CTL" 'comp-call\)'
expect_contains "ctl 校验组件入口所有权" "$CTL" '组件入口脚本不合法'

# ---- QQBot 控制平面（1.59.0）----
expect_accept "qqbot-catalog" "r qqbot-catalog"
expect_reject "qqbot-catalog 多参数" "r qqbot-catalog x"
expect_accept "qqbot-backends" "r qqbot-backends"
expect_reject "qqbot-backends 多参数" "r qqbot-backends x"
expect_accept "qqbot-status 无参" "r qqbot-status"
expect_accept "qqbot-status id" "r qqbot-status astrbot"
expect_reject "qqbot-status 大写 id" "r qqbot-status AstrBot"
expect_accept "qqbot-diag" "r qqbot-diag"
expect_accept "qqbot-backups id" "r qqbot-backups astrbot"
expect_accept "qqbot-backend-logs" "r qqbot-backend-logs astrbot 200"
expect_reject "qqbot-backend-logs 多参" "r qqbot-backend-logs astrbot 200 x"
expect_reject "qqbot-backend-logs 行数超长" "r qqbot-backend-logs astrbot 1000"
expect_accept "qqbot-install base64url" "r qqbot-install eyJpbnN0YW5jZUlkIjoiYXN0cmJvdCJ9"
expect_reject "qqbot-install 带等号" "r qqbot-install eyJpbnN0YW5jZUlkIjoiYXN0cmJvdCJ9=="
expect_reject "qqbot-install 过短" "r qqbot-install abc"
expect_accept "qqbot-backend-control restart" "r qqbot-backend-control astrbot restart"
expect_reject "qqbot-backend-control 坏动作" "r qqbot-backend-control astrbot pause"
expect_accept "qqbot-backend-backup" "r qqbot-backend-backup astrbot"
expect_accept "qqbot-onebot-connect" "r qqbot-onebot-connect astrbot"
expect_accept "qqbot-onebot-disconnect" "r qqbot-onebot-disconnect astrbot"
expect_reject "qqbot-onebot-connect 大写" "r qqbot-onebot-connect AstrBot"
expect_accept "qqbot-access-save" "r qqbot-access-save astrbot eyJhZG1pbnMiOlsiMTIzNDU2Nzg5Il0sInByaXZhdGVXaGl0ZWxpc3QiOltdLCJncm91cFdoaXRlbGlzdCI6W119"
expect_reject "qqbot-access-save 缺参数" "r qqbot-access-save astrbot"
expect_reject "qqbot-access-save 带等号" "r qqbot-access-save astrbot eyJhZG1pbnMiOltdfQ=="
expect_reject "qqbot-access-save 大写 id" "r qqbot-access-save AstrBot eyJhZG1pbnMiOltdfQ"
expect_reject "qqbot-access-save 三参数" "r qqbot-access-save astrbot eyJhZG1pbnMiOltdfQ extra"
expect_accept "qqbot-backend-restore" "r qqbot-backend-restore astrbot astrbot-20261227-120000.tar.gz"
expect_reject "qqbot-backend-restore 坏文件名" "r qqbot-backend-restore astrbot backup.tar.gz"
expect_accept "qqbot-backend-remove 保留数据" "r qqbot-backend-remove astrbot"
expect_accept "qqbot-backend-remove purge" "r qqbot-backend-remove astrbot purge"
expect_reject "qqbot-backend-remove 坏标记" "r qqbot-backend-remove astrbot delete"
expect_contains "ctl 分派 qqbot-catalog" "$CTL" 'qqbot-catalog\)[[:space:]]+SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot\.sh'
expect_contains "ctl 分派 qqbot-install" "$CTL" 'qqbot-install\)[[:space:]]+SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot\.sh'
expect_contains "ctl 分派 qqbot-onebot-connect" "$CTL" 'qqbot-onebot-connect\)[[:space:]]+SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot\.sh'
expect_contains "ctl 分派 qqbot-access-save" "$CTL" 'qqbot-access-save\)[[:space:]]+SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot\.sh'
expect_contains "package-files 含 qqbot 脚本" "$ROOT/Ubuntuflie/package-files.txt" '^bin/grayrouter-qqbot\.sh$'
expect_contains "package-files 含 qqbot 库" "$ROOT/Ubuntuflie/package-files.txt" '^lib/qqbot/cli\.py$'
expect_contains "package-files 含 astrbot 驱动" "$ROOT/Ubuntuflie/package-files.txt" '^lib/qqbot/astrbot_driver\.py$'
expect_contains "package-files 含 astrbot 清单" "$ROOT/Ubuntuflie/package-files.txt" '^lib/qqbot/manifests/astrbot\.json$'

if [ "$fail" -ne 0 ]; then
  printf '%s checks failed, %s passed\n' "$fail" "$pass" >&2
  exit 1
fi
printf 'all %s checks passed\n' "$pass"
