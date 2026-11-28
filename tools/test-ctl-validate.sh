#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
CTL="$ROOT/Ubuntuflie/bin/grayrouter-ctl.sh"
CONFIG_BACKUP="$ROOT/Ubuntuflie/bin/grayrouter-configbackup.sh"
WATCH="$ROOT/Ubuntuflie/bin/grayrouter-watch.sh"
WATCHDOG="$ROOT/Windowsfile/src/Services/Watchdog.cs"
WANFAIL="$ROOT/Ubuntuflie/bin/grayrouter-wanfail.sh"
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
expect_accept "A2 safe rid" "rid_01 snapshot-list"

# A3: restore paths reject traversal and accept a normal home archive.
expect_reject "A3 restore traversal" "r1 restore-file /home/user/../evil.tar.gz"
expect_accept "A3 restore archive" "r1 restore-file /home/user/backup.tar.gz"
expect_contains "A3 restore excludes ctl.conf" "$ROOT/Ubuntuflie/bin/grayrouter-restore.sh" 'ctl\.conf'
expect_absent "A3 ctl does not source ctl.conf" "$CTL" '\. /etc/grayrouter/ctl\.conf'
expect_contains "R1 restore excludes config.env" "$ROOT/Ubuntuflie/bin/grayrouter-restore.sh" 'config\.env'
expect_contains "R1 restore excludes env files" "$ROOT/Ubuntuflie/bin/grayrouter-restore.sh" '\*\.env'
expect_contains "R1 restore excludes cron.conf" "$ROOT/Ubuntuflie/bin/grayrouter-restore.sh" 'cron\.conf'
expect_contains "R1 restore excludes limits.conf" "$ROOT/Ubuntuflie/bin/grayrouter-restore.sh" 'limits\.conf'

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
generic_bin="$generic_root/bin"
mkdir -p "$generic_bin" "$generic_root/etc/grayrouter" "$generic_root/home/panel" \
  "$generic_root/var/lib/grayrouter/backups"
printf 'GR_USER="panel"\n' > "$generic_root/etc/grayrouter/ctl.conf"
printf 'config\n' > "$generic_root/home/panel/config.yaml"
generic_id="grayrouter-config-20261128-010203"
printf 'backup\n' > "$generic_root/var/lib/grayrouter/backups/$generic_id.tar.gz"
cat > "$generic_bin/getent" <<'GETENT'
#!/usr/bin/env bash
if [ "${1:-}" = passwd ] && [ "${2:-}" = panel ]; then
  printf 'panel:x:1000:1000::/home/panel:/bin/bash\n'
  exit 0
fi
exit 2
GETENT
chmod 755 "$generic_bin/getent"
if PATH="$generic_bin:$PATH" GR_TEST_ROOT="$generic_root" SUDO_USER= \
    bash "$CONFIG_BACKUP" export "$generic_id" >/dev/null 2>&1 &&
    [ -f "$generic_root/home/panel/grayrouter-export-$generic_id.tar.gz" ]; then
  ok "A detected account export destination"
else
  bad "A detected account export destination"
fi
rm -f "$generic_root/etc/grayrouter/ctl.conf"
if PATH="$generic_bin:$PATH" GR_TEST_ROOT="$generic_root" SUDO_USER= \
    bash "$CONFIG_BACKUP" export "$generic_id" >/dev/null 2>&1; then
  bad "A missing account is rejected"
else
  ok "A missing account is rejected"
fi
rm -rf "$generic_root"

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

if [ "$fail" -ne 0 ]; then
  printf '%s checks failed, %s passed\n' "$fail" "$pass" >&2
  exit 1
fi
printf 'all %s checks passed\n' "$pass"
