#!/usr/bin/env bash
# ============================================================
#  grayrouter-components.sh —— 组件管理（组件分区后端）
#    list                         只读：每组件一行  GROUP=..|ID=..|NAME=..|STATE=..|...
#    detail <id>                  只读：该组件细项（unit 状态 / 文件 / 最近操作）
#    enable|disable|reinstall|remove <id>    写（需要 root）
#
#  分组：base（基础）/ auth（认证）/ camo（伪装）/ custom（自定义）
#  状态：running / stopped / missing / broken
#  自定义组件：/etc/grayrouter/components.d/<id>.json + /opt/grayrouter/components/<id>/
#  写动作固定流程：
#    flock → comp.txn → 配置快照 → 组件备份 → 执行 → 校验 → 失败自动回滚 → 清 txn
# ============================================================
set -uo pipefail

GR_ETC=${GR_ETC:-/etc/grayrouter}
GR_OPT=${GR_OPT:-/opt/grayrouter}
GR_STATE=${GR_STATE:-/var/lib/grayrouter}
GR_UNIT_DIR=${GR_UNIT_DIR:-/etc/systemd/system}
GR_COMPONENTS_DIR=${GR_COMPONENTS_DIR:-$GR_ETC/components.d}
GR_CUSTOM_ROOT=${GR_CUSTOM_ROOT:-$GR_OPT/components}
GR_SNAPSHOT=${GR_SNAPSHOT:-/usr/local/bin/grayrouter-snapshot.sh}
GR_SYSTEMCTL=${GR_SYSTEMCTL:-systemctl}
GR_LOCK=${GR_LOCK:-/run/grayrouter/comp.lock}
GR_LOG=${GR_LOG:-/var/log/grayrouter-components.log}
GR_USER_BIN=${GR_USER_BIN:-/usr/local/bin}

TXN="$GR_STATE/comp.txn"
BACKUP_DIR="$GR_STATE/comp-backup"
VERSION_FILE="$GR_STATE/VERSION"
KEEP_BACKUPS=6

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$GR_LOG" 2>/dev/null || true; }
sctl() { $GR_SYSTEMCTL "$@" 2>/dev/null; }
unit_active() { sctl is-active "$1" | head -1; }
unit_enabled() { sctl is-enabled "$1" | head -1; }

# ---------- 内置组件表：id|group|name|desc|kind|units|files ----------
# kind: path=核心（不可动）/ timer=定时器型 / service=服务型 / enabled=一次性(按 enabled 判) /
#       template=模板单元（仅可重装）/ auth=文件型（bitsrun）
COMP_TABLE='core|base|核心脚本包 · ctl|脚本包本体与面板遥控通道（ctl）|path|grayrouter-ctl.path grayrouter-ctl.service|
watch|base|看门狗|定时自检并拉起关键服务|timer|grayrouter-watch.timer grayrouter-watch.service|@OPT@/bin/grayrouter-watch.sh
wanfail|base|多 WAN 切换|外网探测与多 WAN 自动/手动切换|timer|grayrouter-wanfail.timer grayrouter-wanfail.service|@OPT@/bin/grayrouter-wanfail.sh
beacon|base|信标自愈|无线信标定时自愈|timer|grayrouter-beacon.timer grayrouter-beacon.service|@OPT@/bin/grayrouter-beacon-watch.sh
audit|base|配置审计|每小时配置审计，有变化留痕|timer|grayrouter-audit.timer grayrouter-audit.service grayrouter-audit-alert.service|@OPT@/bin/grayrouter-audit.sh
traffic|base|流量统计|每小时采样设备流量并汇总|timer|grayrouter-traffic.timer grayrouter-traffic.service|@OPT@/bin/grayrouter-traffic.sh @OPT@/bin/grayrouter-traffic.py
sqm|base|SQM 限速|智能队列限速（开机恢复）|service|grayrouter-sqm.service|@OPT@/bin/grayrouter-sqm.sh
opt|base|系统优化|系统参数优化（开机应用）|service|grayrouter-opt.service|@OPT@/bin/grayrouter-opt.sh
band|base|频段恢复|开机恢复上次无线频段|service|grayrouter-band.service|@OPT@/bin/grayrouter-band.sh
boot|base|开机自启|开机拉起 LAN/AP 与 TTL/伪装规则|service|grayrouter-boot.service grayrouter.service|@OPT@/bin/grayrouter-boot-up.sh
limit|base|限速恢复|每设备限速（tc）开机重建|enabled|grayrouter-limit.service|@OPT@/bin/grayrouter-limit.sh
devices|base|设备管理|设备列表/黑名单/静态租约应用|service|grayrouter-devices.service|@OPT@/bin/grayrouter-devices.sh
lan2|base|LAN-USB 扩展|USB 网口（LAN-USB）规则与开机恢复|service|grayrouter-lan2.service|@OPT@/bin/lan-usb.sh
usbnet|base|USB 网络共享|USB 共享网络模板单元（按需触发）|template|grayrouter-usbnet@.service|@OPT@/bin/grayrouter-usbnet-up.sh @OPT@/bin/grayrouter-usbnet-now.sh /etc/udev/rules.d/70-grayrouter-usbnet.rules
selftest|base|自检组件|组件管理自检用（不联网、无副作用）|service|grayrouter-selftest.service|@OPT@/bin/grayrouter-selftest.sh
auth|auth|深澜认证|校园网认证：bitsrun + grayrouter-auth.sh（面板「立即认证」用）|auth||
camo|camo|伪装层 UA3F|IPID 重写 + 明文 UA（关闭不影响上网）|service|ua3f.service|@OPT@/bin/ua3f @OPT@/bin/ua3f-rules.sh @ETC@/ua3f.yaml'

BUILTIN_IDS=$(printf '%s\n' "$COMP_TABLE" | awk -F'|' '{print $1}' | tr '\n' ' ')
ID_RE='^[a-z][a-z0-9-]{1,31}$'

# ---------- 内置组件字段 ----------
row_of() { printf '%s\n' "$COMP_TABLE" | awk -F'|' -v id="$1" '$1==id{print; exit}'; }
comp_field() { row_of "$1" | awk -F'|' -v n="$2" '{print $n}'; }
is_builtin() { [ -n "$(row_of "$1")" ]; }
comp_units() { comp_field "$1" 6; }
comp_kind() { comp_field "$1" 5; }
comp_can() {
  # 1.55.0：内置组件全部可 开 / 关 / 重装 / 卸载（core 自锁由 action_exec 特判 + 客户端二次确认兜底）
  printf 'en,dis,re,rm'
}

gr_user() { sed -n 's/^GR_USER="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$GR_ETC/ctl.conf" 2>/dev/null | head -1; }
auth_home() {
  local u h
  u=$(gr_user); [ -n "$u" ] || u=root
  h=$(getent passwd "$u" 2>/dev/null | cut -d: -f6); [ -n "$h" ] || h=/root
  printf '%s\n' "$h"
}

comp_files() {
  local id=$1 raw h
  if [ "$id" = auth ]; then
    h=$(auth_home)
    printf '%s\n' "$h/bitsrun $h/Config.yaml $GR_OPT/bin/grayrouter-auth.sh $GR_USER_BIN/grayrouter-auth.sh"
    return 0
  fi
  raw=$(comp_field "$id" 7)
  raw=${raw//@OPT@/$GR_OPT}
  raw=${raw//@ETC@/$GR_ETC}
  printf '%s\n' "$raw"
}

# 备份/恢复要碰的所有路径：单元文件 + 组件文件（自定义组件：清单 + 整个组件目录）
comp_backup_paths() {
  local id=$1 u p
  if ! is_builtin "$id"; then
    printf '%s\n' "$GR_COMPONENTS_DIR/$id.json" "$GR_CUSTOM_ROOT/$id"
    return 0
  fi
  for u in $(comp_units "$id"); do printf '%s\n' "$GR_UNIT_DIR/$u"; done
  for p in $(comp_files "$id"); do printf '%s\n' "$p"; done
}

# enable/disable/reinstall 实际操作的单元：timer 型只动第一个（timer），其余全动
action_units() {
  local id=$1
  if [ "$(comp_kind "$id")" = timer ]; then
    comp_units "$id" | awk '{print $1}'
  else
    comp_units "$id"
  fi
}

# ---------- 自定义组件清单（components.d/<id>.json） ----------
manifest_read() {
  python3 -I - "$1" <<'PY' 2>/dev/null
import json, sys
try:
    sys.stdout.reconfigure(encoding='utf-8')
except Exception:
    pass
try:
    with open(sys.argv[1], encoding='utf-8') as fh:
        d = json.load(fh)
    if not isinstance(d, dict):
        raise ValueError
except Exception:
    print('ERROR=badjson')
    raise SystemExit(0)
def s(k):
    v = d.get(k, '')
    if not isinstance(v, str):
        return ''
    return v.replace('\n', ' ').replace('\r', ' ').strip()
for k in ('name', 'group', 'version', 'desc'):
    print(k.upper() + '=' + s(k))
for k in ('status_cmd', 'enable_cmd', 'disable_cmd', 'reinstall_cmd', 'remove_cmd'):
    print(k.upper() + '=' + s(k))
print('CAN=' + s('can'))
PY
}
manifest_field() { manifest_read "$1" | sed -n "s/^$2=//p" | head -1; }

# cmd 必须在 /opt/grayrouter/components/<id>/ 下、普通文件、root 所有、非软链
valid_cmd() {
  local p=${1:-} id=$2
  [ -n "$p" ] || return 1
  case "$p" in
    "$GR_CUSTOM_ROOT/$id/"*) ;;
    *) return 1 ;;
  esac
  case "$p" in *..*|*' '*) return 1 ;; esac
  [ -f "$p" ] && [ ! -L "$p" ] || return 1
  [ "$(stat -c %u "$p" 2>/dev/null)" = "0" ] || return 1
  return 0
}

can_of() {
  if is_builtin "$1"; then comp_can "$1"; else manifest_field "$GR_COMPONENTS_DIR/$1.json" CAN; fi
}

custom_state() {   # → "<state>|<installed>|<enabled>|<running>"
  local id=$1 mf="$GR_COMPONENTS_DIR/$id.json" st out inst=0 en=0 run=0 k v
  if [ -n "$(manifest_field "$mf" ERROR)" ]; then printf 'broken|0|0|0\n'; return 0; fi
  st=$(manifest_field "$mf" STATUS_CMD)
  if ! valid_cmd "$st" "$id"; then printf 'broken|0|0|0\n'; return 0; fi
  out=$(timeout 5 bash "$st" 2>/dev/null)
  while IFS='=' read -r k v; do
    case "$k" in
      INSTALLED) [ "$v" = 1 ] && inst=1 ;;
      ENABLED) [ "$v" = 1 ] && en=1 ;;
      RUNNING) [ "$v" = 1 ] && run=1 ;;
    esac
  done <<< "$out"
  if [ "$inst" != 1 ]; then
    printf 'missing|%s|%s|%s\n' "$inst" "$en" "$run"
  elif [ "$run" = 1 ]; then
    printf 'running|%s|%s|%s\n' "$inst" "$en" "$run"
  else
    printf 'stopped|%s|%s|%s\n' "$inst" "$en" "$run"
  fi
}

# ---------- 状态 ----------
# → "<state>|<installed>|<enabled>|<running>"
eval_state() {
  local id=$1 kind units primary u inst=0 en=0 run=0 failed=0 e a st h
  if ! is_builtin "$id"; then custom_state "$id"; return 0; fi
  kind=$(comp_kind "$id")
  if [ "$kind" = auth ]; then
    h=$(auth_home)
    if [ -x "$h/bitsrun" ] && [ -f "$GR_OPT/bin/grayrouter-auth.sh" ]; then inst=1; fi
    if [ "$inst" = 1 ] && [ ! -e "$GR_ETC/auth.off" ]; then en=1; run=1; fi
    if [ "$inst" != 1 ]; then st=missing; elif [ "$en" = 1 ]; then st=running; else st=stopped; fi
    printf '%s|%s|%s|%s\n' "$st" "$inst" "$en" "$run"
    return 0
  fi
  units=$(comp_units "$id")
  primary=${units%% *}
  if [ -n "$primary" ] && [ -f "$GR_UNIT_DIR/$primary" ]; then inst=1; fi
  for u in $units; do
    e=$(unit_enabled "$u"); [ "$e" = enabled ] && en=1
    a=$(unit_active "$u"); [ "$a" = failed ] && failed=1
  done
  if [ "$kind" = template ]; then
    # 模板单元（usbnet）没有 [Install]（static）：用 /etc/grayrouter/usbnet.off 当开关
    if [ "$inst" = 1 ] && [ ! -e "$GR_ETC/usbnet.off" ]; then en=1; run=1; fi
  elif [ "$kind" = enabled ]; then
    [ "$inst" = 1 ] && [ "$en" = 1 ] && run=1
  else
    a=$(unit_active "$primary"); [ "$a" = active ] && run=1
  fi
  if [ "$inst" != 1 ]; then st=missing
  elif [ "$failed" = 1 ]; then st=broken
  elif [ "$run" = 1 ]; then st=running
  else st=stopped; fi
  printf '%s|%s|%s|%s\n' "$st" "$inst" "$en" "$run"
}

# ---------- 事务文件 / 备份 ----------
txn_get() { [ -f "$TXN" ] && sed -n "s/^$1=//p" "$TXN" | head -1; }
txn_write() {
  mkdir -p "$GR_STATE" 2>/dev/null || true
  printf 'id=%s\nop=%s\nphase=%s\nts=%s\nbackup=%s\n' "$1" "$2" "$3" "$(date '+%F %T')" "${4:-}" > "$TXN" 2>/dev/null || true
}
txn_clear() { rm -f "$TXN" 2>/dev/null || true; }

latest_backup() { ls -1t "$BACKUP_DIR/$1-"*.tar.gz 2>/dev/null | head -1; }

# 打包组件文件 + unit → $BACKUP_DIR/<id>-<ts>.tar.gz(+.meta)；echo 备份路径
backup_component() {
  local id=$1 op=$2 stamp f tmpf p
  mkdir -p "$BACKUP_DIR" || return 1
  stamp=$(date '+%Y%m%d_%H%M%S')
  f="$BACKUP_DIR/${id}-${stamp}.tar.gz"
  tmpf=$(mktemp) || return 1
  for p in $(comp_backup_paths "$id"); do
    if [ -e "$p" ] || [ -L "$p" ]; then printf '%s\n' "${p#/}" >> "$tmpf"; fi
  done
  if ! tar czf "$f.tmp" -C / --files-from="$tmpf" 2>/dev/null; then
    rm -f "$f.tmp" "$tmpf"; return 1
  fi
  rm -f "$tmpf"
  mv -f "$f.tmp" "$f" || return 1
  {
    printf 'id=%s\nop=%s\nts=%s\n' "$id" "$op" "$(date '+%F %T')"
    local u
    for u in $(comp_units "$id"); do printf 'unit|%s|%s|%s\n' "$u" "$(unit_enabled "$u")" "$(unit_active "$u")"; done
    printf 'flag|%s|%s\n' "$GR_ETC/auth.off" "$([ -e "$GR_ETC/auth.off" ] && echo 1 || echo 0)"
    printf 'flag|%s|%s\n' "$GR_ETC/usbnet.off" "$([ -e "$GR_ETC/usbnet.off" ] && echo 1 || echo 0)"
    if ! is_builtin "$id"; then
      printf 'flag|%s|%s\n' "$GR_ETC/$id.off" "$([ -e "$GR_ETC/$id.off" ] && echo 1 || echo 0)"
    fi
  } > "$f.meta" 2>/dev/null
  chmod 600 "$f" "$f.meta" 2>/dev/null
  ls -1t "$BACKUP_DIR/$id-"*.tar.gz 2>/dev/null | tail -n +$((KEEP_BACKUPS + 1)) | while read -r old; do
    rm -f "$old" "$old.meta" 2>/dev/null
  done
  printf '%s\n' "$f"
}

# 从备份还原：解包回 / → daemon-reload → 按 .meta 恢复 enabled/active（+ auth.off 标志）
restore_backup() {
  local b=$1 tag a b2 c
  [ -f "$b" ] || return 1
  tar xzf "$b" -C / 2>/dev/null || return 1
  $GR_SYSTEMCTL daemon-reload >/dev/null 2>&1
  if [ -f "$b.meta" ]; then
    while IFS='|' read -r tag a b2 c; do
      case "$tag" in
        unit)
          [ -n "${a:-}" ] || continue
          case "${b2:-}" in
            enabled) $GR_SYSTEMCTL enable "$a" >/dev/null 2>&1 ;;
            disabled) $GR_SYSTEMCTL disable "$a" >/dev/null 2>&1 ;;
          esac
          case "${c:-}" in
            active) $GR_SYSTEMCTL start "$a" >/dev/null 2>&1 ;;
            *) $GR_SYSTEMCTL stop "$a" >/dev/null 2>&1 ;;
          esac
          ;;
        flag)
          [ -n "${a:-}" ] || continue
          if [ "${b2:-}" = 1 ]; then : > "$a"; else rm -f "$a"; fi
          ;;
      esac
    done < "$b.meta"
  fi
  return 0
}

# ---------- 各动作执行 ----------
custom_action() {
  local id=$1 op=$2 mf="$GR_COMPONENTS_DIR/$id.json" key cmd
  case "$op" in
    enable) key=ENABLE_CMD ;;
    disable) key=DISABLE_CMD ;;
    reinstall) key=REINSTALL_CMD ;;
    remove) key=REMOVE_CMD ;;
  esac
  cmd=$(manifest_field "$mf" "$key")
  if ! valid_cmd "$cmd" "$id"; then
    echo "该自定义组件没有可用的 $key（清单未配置或命令文件不合法）"
    return 1
  fi
  timeout 120 bash "$cmd" 2>&1
  return $?
}

# 自检组件（selftest）的 unit：script-update 不部署 /etc/systemd/system，这里现场生成
selftest_write_unit() {
  cat > "$GR_UNIT_DIR/grayrouter-selftest.service" <<'UNIT'
[Unit]
Description=GrayRouter selftest component (no-op)
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/bin/grayrouter-selftest.sh
[Install]
WantedBy=multi-user.target
UNIT
  chmod 644 "$GR_UNIT_DIR/grayrouter-selftest.service" 2>/dev/null || true
}

action_exec() {   # $1=id $2=op
  local id=$1 op=$2 kind units rc p need u
  if ! is_builtin "$id"; then
    custom_action "$id" "$op"
    return $?
  fi
  kind=$(comp_kind "$id")
  units=$(action_units "$id")
  case "$op" in
    enable)
      if [ "$kind" = auth ]; then rm -f "$GR_ETC/auth.off"; return 0; fi
      if [ "$kind" = template ]; then rm -f "$GR_ETC/usbnet.off"; return 0; fi
      if [ "$id" = selftest ] && [ ! -f "$GR_UNIT_DIR/grayrouter-selftest.service" ]; then
        selftest_write_unit || return 1
        $GR_SYSTEMCTL daemon-reload >/dev/null 2>&1
      fi
      if [ "$id" = core ]; then
        # 只动 ctl.path：ctl.service 是正在跑本 ctl 脚本的 oneshot，--now 会把自己杀掉
        $GR_SYSTEMCTL enable --now grayrouter-ctl.path
        return $?
      fi
      $GR_SYSTEMCTL enable --now $units
      rc=$?
      if [ "$id" = camo ] && [ "$rc" -eq 0 ]; then
        sleep 2
        [ -f "$GR_OPT/bin/ua3f-rules.sh" ] && bash "$GR_OPT/bin/ua3f-rules.sh" apply
      fi
      return $rc
      ;;
    disable)
      if [ "$kind" = auth ]; then
        : > "$GR_ETC/auth.off"; chmod 644 "$GR_ETC/auth.off" 2>/dev/null || true
        return 0
      fi
      if [ "$kind" = template ]; then
        : > "$GR_ETC/usbnet.off"; chmod 644 "$GR_ETC/usbnet.off" 2>/dev/null || true
        return 0
      fi
      if [ "$id" = core ]; then
        $GR_SYSTEMCTL disable grayrouter-ctl.path >/dev/null 2>&1
        $GR_SYSTEMCTL stop grayrouter-ctl.path >/dev/null 2>&1
        return 0
      fi
      if [ "$id" = camo ] && [ -f "$GR_OPT/bin/ua3f-rules.sh" ]; then bash "$GR_OPT/bin/ua3f-rules.sh" clear; fi
      $GR_SYSTEMCTL disable --now $units
      return $?
      ;;
    reinstall)
      if [ "$id" = selftest ]; then
        if [ ! -f "$GR_OPT/bin/grayrouter-selftest.sh" ]; then
          # 脚本被 remove 删了：从最近的、确实含脚本的组件备份恢复（最新的可能是失败重装留下的空备份）
          for b in $(ls -1t "$BACKUP_DIR/selftest-"*.tar.gz 2>/dev/null); do
            if tar tzf "$b" 2>/dev/null | grep -q '^opt/grayrouter/bin/grayrouter-selftest.sh$'; then
              restore_backup "$b" && break
            fi
          done
        fi
        [ -f "$GR_OPT/bin/grayrouter-selftest.sh" ] || { echo "缺少 /opt/grayrouter/bin/grayrouter-selftest.sh 且没有含脚本的组件备份（可先在系统页做脚本更新重装脚本包）"; return 1; }
        [ -f "$GR_UNIT_DIR/grayrouter-selftest.service" ] || selftest_write_unit || return 1
        $GR_SYSTEMCTL daemon-reload >/dev/null 2>&1
        $GR_SYSTEMCTL enable --now $units
        return $?
      fi
      need=0
      for p in $(comp_backup_paths "$id"); do
        if [ ! -e "$p" ] && [ ! -L "$p" ]; then need=1; break; fi
      done
      if [ "$need" = 1 ]; then
        if [ -z "${PREV_BACKUP:-}" ] || [ ! -f "${PREV_BACKUP:-}" ]; then
          echo "缺少组件文件且没有可用的组件备份（请先用系统页「脚本更新」或 install.sh 重装脚本包）"
          return 1
        fi
        restore_backup "$PREV_BACKUP" || return 1
      fi
      $GR_SYSTEMCTL daemon-reload >/dev/null 2>&1
      if [ "$kind" = auth ]; then rm -f "$GR_ETC/auth.off"; return 0; fi
      if [ "$kind" = template ]; then rm -f "$GR_ETC/usbnet.off"; return 0; fi
      if [ "$id" = core ]; then $GR_SYSTEMCTL enable --now grayrouter-ctl.path; return $?; fi
      $GR_SYSTEMCTL enable --now $units || return 1
      if [ "$id" = camo ]; then
        sleep 2
        [ -f "$GR_OPT/bin/ua3f-rules.sh" ] && bash "$GR_OPT/bin/ua3f-rules.sh" apply
      fi
      return 0
      ;;
    remove)
      if [ "$kind" = auth ]; then
        : > "$GR_ETC/auth.off"; chmod 644 "$GR_ETC/auth.off" 2>/dev/null || true
        for p in $(comp_files "$id"); do rm -f "$p"; done
        return 0
      fi
      if [ "$kind" = template ]; then
        for u in $(comp_units "$id"); do rm -f "$GR_UNIT_DIR/$u"; done
        for p in $(comp_files "$id"); do rm -f "$p"; done
        $GR_SYSTEMCTL daemon-reload >/dev/null 2>&1
        command -v udevadm >/dev/null 2>&1 && udevadm control --reload >/dev/null 2>&1
        return 0
      fi
      if [ "$id" = core ]; then
        $GR_SYSTEMCTL disable grayrouter-ctl.path >/dev/null 2>&1
        $GR_SYSTEMCTL stop grayrouter-ctl.path >/dev/null 2>&1
        rm -f "$GR_UNIT_DIR/grayrouter-ctl.path" "$GR_UNIT_DIR/grayrouter-ctl.service"
        $GR_SYSTEMCTL daemon-reload >/dev/null 2>&1
        return 0
      fi
      if [ "$id" = camo ] && [ -f "$GR_OPT/bin/ua3f-rules.sh" ]; then bash "$GR_OPT/bin/ua3f-rules.sh" clear; fi
      $GR_SYSTEMCTL disable --now $units
      for u in $(comp_units "$id"); do rm -f "$GR_UNIT_DIR/$u"; done
      for p in $(comp_files "$id"); do rm -f "$p"; done
      $GR_SYSTEMCTL daemon-reload >/dev/null 2>&1
      return 0
      ;;
  esac
  return 1
}

# 启完给服务一点稳定时间（ua3f 要起进程后才 active）
settle() {
  local id=$1 op=$2 i
  case "$op" in enable|reinstall) ;; *) return 0 ;; esac
  if [ "$id" = camo ]; then
    for i in 1 2 3 4 5; do
      [ "$(unit_active ua3f.service)" = active ] && break
      sleep 1
    done
  fi
  return 0
}

# ---------- 写动作：锁 → txn → 快照 → 备份 → 执行 → 校验 → 回滚 ----------
do_write() {
  local op=$1 id=$2 can need before before_state after astate want rc out backup prev_backup snapout snapname
  if ! [[ "$id" =~ $ID_RE ]]; then
    echo "组件 id 不合法：${id:-（空）}（小写字母开头，只含 a-z 0-9 -，2-32 位）"
    exit 65
  fi
  if ! is_builtin "$id" && [ ! -f "$GR_COMPONENTS_DIR/$id.json" ]; then
    echo "未知组件：$id"
    exit 65
  fi
  can=$(can_of "$id")
  case "$op" in
    enable) need=en ;;
    disable) need=dis ;;
    reinstall) need=re ;;
    remove) need=rm ;;
  esac
  case ",$can," in
    *",$need,"*) ;;
    *) echo "该组件不允许「$op」操作（CAN=${can:-无}）"; exit 65 ;;
  esac

  [ "$(id -u)" -eq 0 ] || { echo "需要 root：sudo bash $0 $op $id"; exit 1; }

  mkdir -p "$(dirname "$GR_LOCK")" "$GR_STATE" 2>/dev/null || true
  exec 9>"$GR_LOCK" || { echo "打不开锁文件：$GR_LOCK"; exit 1; }
  if ! flock -w 30 9; then
    echo "另一个组件操作正在进行，请稍后再试"
    exit 75
  fi

  if [ -f "$TXN" ]; then
    if [ "$op" != reinstall ] && [ "$op" != remove ]; then
      echo "上次组件操作未完成：$(tr '\n' ' ' < "$TXN" | cut -c1-240)"
      echo "怎么解决：先用 reinstall 恢复该组件（sudo bash $0 reinstall $(txn_get id)），或手工删除 $TXN 后重试。"
      exit 76
    fi
  fi

  before=$(eval_state "$id"); before_state=${before%%|*}

  txn_write "$id" "$op" begin ""
  # ① 配置快照（失败 → 中止，不做任何改动）
  snapout=$(bash "$GR_SNAPSHOT" save "comp-${id}-${op}" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] || [ -z "$snapout" ]; then
    txn_clear
    echo "现象：配置快照失败，已中止 $op $id（未做任何改动）。"
    echo "可能原因：磁盘满，或 $GR_SNAPSHOT 不可用。"
    echo "怎么解决：检查磁盘空间后重试；或 sudo bash $GR_SNAPSHOT list 看快照功能是否正常。"
    exit 70
  fi
  snapname=$(printf '%s' "$snapout" | grep -oE '[0-9]{8}_[0-9]{6}[^ /）]*\.tar\.gz' | head -1)
  snapname=${snapname%.tar.gz}

  # ② 组件备份（失败 → 中止，不做任何改动）
  prev_backup=$(latest_backup "$id")
  backup=$(backup_component "$id" "$op"); rc=$?
  if [ "$rc" -ne 0 ] || [ -z "$backup" ] || [ ! -f "$backup" ]; then
    txn_clear
    echo "现象：组件备份失败，已中止 $op $id（未做任何改动）。"
    echo "可能原因：$BACKUP_DIR 不可写，或 tar 出错。"
    echo "怎么解决：检查磁盘与目录权限后重试。"
    exit 71
  fi
  txn_write "$id" "$op" backed-up "$backup"

  # ③ 执行
  out=$(PREV_BACKUP="$prev_backup" action_exec "$id" "$op" 2>&1); rc=$?
  settle "$id" "$op"
  after=$(eval_state "$id"); astate=${after%%|*}
  case "$op" in
    enable|reinstall) want=running ;;
    disable) want=stopped ;;
    remove) want=missing ;;
  esac

  # ④ 校验通过
  if [ "$rc" -eq 0 ] && [ "$astate" = "$want" ]; then
    txn_clear
    log "comp $id $op ok"
    [ -n "$out" ] && printf '%s\n' "$out"
    echo "✓ 已完成：$op $id（$want）"
    exit 0
  fi

  # ⑤ 校验失败 → 自动回滚
  log "comp $id $op fail state=$astate rc=$rc"
  echo "× $op $id 未成功（期望 $want，实际 $astate，rc=$rc），正在自动回滚…"
  [ -n "$out" ] && printf '%s\n' "$out"
  restore_backup "$backup"
  after=$(eval_state "$id"); astate=${after%%|*}
  if [ "$astate" = "$before_state" ]; then
    txn_clear
    echo "已自动回滚到操作前状态（$before_state）。"
    echo "现象：$op $id 没有生效。"
    echo "可能原因：服务没有起来（见上面输出）。"
    echo "怎么解决：可重试一次；仍失败看 journalctl -u $(action_units "$id" | awk '{print $1}') -n 50，或 sudo bash $0 reinstall $id；配置快照：${snapname:-（无）}"
    exit 1
  fi
  txn_write "$id" "$op" rollback-failed "$backup"
  echo "自动回滚后状态仍不对（期望 $before_state，实际 $astate）——已保留事务与备份。"
  echo "怎么解决：sudo bash $0 reinstall $id；或 sudo bash $GR_SNAPSHOT restore-soft ${snapname:-（无）}；备份：$backup"
  exit 1
}

# ---------- 只读：list / detail ----------
state_line() {
  local id=$1 st state inst en run group name desc can custom=0 ver mf g
  st=$(eval_state "$id")
  IFS='|' read -r state inst en run <<< "$st"
  if is_builtin "$id"; then
    group=$(comp_field "$id" 2); name=$(comp_field "$id" 3); desc=$(comp_field "$id" 4); can=$(comp_can "$id")
  else
    mf="$GR_COMPONENTS_DIR/$id.json"
    group=$(manifest_field "$mf" GROUP); case "$group" in base|auth|camo) ;; *) group=custom ;; esac
    name=$(manifest_field "$mf" NAME); [ -n "$name" ] || name="$id"
    desc=$(manifest_field "$mf" DESC)
    can=$(manifest_field "$mf" CAN)
    custom=1
    if [ -n "$(manifest_field "$mf" ERROR)" ]; then desc="清单损坏：JSON 无法解析（不可操作）"; can=""; fi
  fi
  ver=$(head -1 "$VERSION_FILE" 2>/dev/null | tr -d ' \r\n'); [ -n "$ver" ] || ver='-'
  printf 'GROUP=%s|ID=%s|NAME=%s|STATE=%s|INSTALLED=%s|ENABLED=%s|VER=%s|CAN=%s|CUSTOM=%s|DESC=%s\n' \
    "$group" "$id" "$name" "$state" "$inst" "$en" "$ver" "$can" "$custom" "$desc"
}

do_list() {
  local id f base
  if [ -f "$TXN" ]; then
    printf 'TXN=%s|%s|%s|%s|%s\n' "$(txn_get id)" "$(txn_get op)" "$(txn_get phase)" "$(txn_get ts)" "$(txn_get backup)"
  fi
  for id in $BUILTIN_IDS; do state_line "$id"; done
  if [ -d "$GR_COMPONENTS_DIR" ]; then
    for f in "$GR_COMPONENTS_DIR"/*.json; do
      [ -f "$f" ] || continue
      base=${f##*/}; id=${base%.json}
      is_builtin "$id" && continue
      [[ "$id" =~ $ID_RE ]] || continue
      state_line "$id"
    done
  fi
}

do_detail() {
  local id=${1:-} st state inst en run u p g mf last ver
  [ -n "$id" ] || { echo "用法：$0 detail <id>"; exit 2; }
  if ! is_builtin "$id" && [ ! -f "$GR_COMPONENTS_DIR/$id.json" ]; then
    echo "未知组件：$id"; exit 65
  fi
  st=$(eval_state "$id"); IFS='|' read -r state inst en run <<< "$st"
  ver=$(head -1 "$VERSION_FILE" 2>/dev/null | tr -d ' \r\n'); [ -n "$ver" ] || ver='-'
  if is_builtin "$id"; then
    printf 'ID=%s\nGROUP=%s\nNAME=%s\nDESC=%s\nCUSTOM=0\nKIND=%s\nCAN=%s\n' \
      "$id" "$(comp_field "$id" 2)" "$(comp_field "$id" 3)" "$(comp_field "$id" 4)" "$(comp_kind "$id")" "$(comp_can "$id")"
  else
    mf="$GR_COMPONENTS_DIR/$id.json"
    g=$(manifest_field "$mf" GROUP); case "$g" in base|auth|camo) ;; *) g=custom ;; esac
    printf 'ID=%s\nGROUP=%s\nNAME=%s\nDESC=%s\nCUSTOM=1\nKIND=custom\nCAN=%s\nMANIFEST=%s\n' \
      "$id" "$g" "$(manifest_field "$mf" NAME)" "$(manifest_field "$mf" DESC)" "$(manifest_field "$mf" CAN)" "$mf"
  fi
  printf 'STATE=%s\nINSTALLED=%s\nENABLED=%s\nRUNNING=%s\nVER=%s\n' "$state" "$inst" "$en" "$run" "$ver"
  for u in $(comp_units "$id"); do printf 'UNIT=%s|%s|%s\n' "$u" "$(unit_active "$u")" "$(unit_enabled "$u")"; done
  for p in $(comp_files "$id"); do
    if [ -e "$p" ] || [ -L "$p" ]; then printf 'FILE=%s|ok\n' "$p"; else printf 'FILE=%s|missing\n' "$p"; fi
  done
  last=$(grep " comp $id " "$GR_LOG" 2>/dev/null | tail -1)
  printf 'LAST=%s\n' "$last"
  if [ -f "$TXN" ]; then printf 'TXN=%s|%s|%s\n' "$(txn_get id)" "$(txn_get op)" "$(txn_get phase)"; fi
  return 0
}

# ---------- 入口 ----------
cmd=${1:-list}
case "$cmd" in
  list) do_list ;;
  detail) do_detail "${2:-}" ;;
  enable|disable|reinstall|remove) do_write "$cmd" "${2:-}" ;;
  help|-h|--help) sed -n '2,15p' "$0" ;;
  *) echo "用法：$0 list | detail <id> | enable|disable|reinstall|remove <id>"; exit 2 ;;
esac
