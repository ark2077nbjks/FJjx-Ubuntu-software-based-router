#!/usr/bin/env bash
# ============================================================
#  grayrouter-ctl.sh —— 面板遥控入口（只认 3 个命令）
#    请求文件：/run/grayrouter/request   内容 "<id> <命令>"
#    结果文件：/run/grayrouter/result.json
#  由 grayrouter-ctl.path 监听请求文件变化后触发，root 运行
# ============================================================
set -uo pipefail

REQ=/run/grayrouter/request
RES=/run/grayrouter/result.json
RDIR=/run/grayrouter/res
SEEN=/run/grayrouter/ctl.seen
LOG=/var/log/grayrouter-ctl.log
CTL_CONF=/etc/grayrouter/ctl.conf

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

valid_name() {
  [ -n "${1:-}" ] || return 1
  [ "${#1}" -le 40 ] || return 1
  case "$1" in .|..) return 1 ;; esac
  [[ "$1" =~ ^[A-Za-z0-9_.+-]+$ ]]
}

valid_iface() {
  [ -n "${1:-}" ] || return 1
  [ "${#1}" -le 64 ] || return 1
  case "$1" in .|..) return 1 ;; esac
  [[ "$1" =~ ^[A-Za-z0-9_.-]+$ ]]
}

valid_ipv4() {
  local part
  local -a octets
  IFS=. read -r -a octets <<< "${1:-}"
  [ "${#octets[@]}" -eq 4 ] || return 1
  for part in "${octets[@]}"; do
    [[ "$part" =~ ^[0-9]{1,3}$ ]] || return 1
    [ "$((10#$part))" -le 255 ] || return 1
  done
}

valid_kbit() {
  [[ "${1:-}" =~ ^[0-9]{1,6}$ ]] || return 1
  [ "$1" = "0" ] || [ "$1" -ge 64 ]
}

valid_iface_list() {
  [ -n "${1:-}" ] || return 1
  local item
  local -a items
  read -r -a items <<< "$1"
  [ "${#items[@]}" -gt 0 ] || return 1
  for item in "${items[@]}"; do valid_iface "$item" || return 1; done
}

valid_restore_path() {
  local path=${1:-}
  case "$path" in *..*|*//* ) return 1 ;; esac
  [[ "$path" =~ ^/home/[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*\.tar\.gz$ ]]
}

valid_wanfail_set() {
  local value=${1:-} key val
  key=${value%% *}
  if [ "$key" = "$value" ]; then val=""; else val=${value#"$key"}; val=${val# }; fi
  case "$key" in
    enable|disable) [ -z "$val" ] ;;
    prefer) [ "$val" = "auto" ] || valid_iface "$val" ;;
    wans|prio) valid_iface_list "$val" ;;
    staticip|staticgw) [ -z "$val" ] || valid_ipv4 "$val" ;;
    checkip) valid_ipv4 "$val" ;;
    failn|okn) [[ "$val" =~ ^[0-9]{1,3}$ ]] ;;
    *) return 1 ;;
  esac
}

# comp-call：<组件id> <子命令> [参数…]；id 按组件清单规范，参数只允许安全字符、不能含空格
valid_comp_call() {
  local rest=${1:-}
  [[ "$rest" =~ ^[a-z][a-z0-9-]{1,31}[[:space:]]+[A-Za-z0-9_.:@+=/-]+([[:space:]]+[A-Za-z0-9_.:@+=/-]+)*$ ]]
}

validate_request() {
  local raw=${1:-} rid cmd rest ip kb down up extra a b note
  rid=$(printf '%s' "$raw" | awk '{print $1}')
  cmd=$(printf '%s' "$raw" | awk '{print $2}')
  rest=$(printf '%s' "$raw" | cut -d' ' -f3- | tr -d '\r')
  [[ "$rid" =~ ^[A-Za-z0-9_-]{1,40}$ ]] || return 2
  case "$cmd" in
    dev-block|dev-unblock)
      [[ "$rest" =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]] ;;
    dev-unblock-all|dev-list|lease-list|lease-apply|limit-list|limit-clear) [ -z "$rest" ] ;;
    wifi-scan) [ -z "$rest" ] ;;
    rescue|panic|restore-scripts)
      [ -z "$rest" ] ;;
    backup-save|backup-list) [ -z "$rest" ] ;;
    time-status|time-sync|time-setup|diag|log-sources|caps) [ -z "$rest" ] ;;
    log-tail) [[ "$rest" =~ ^(file|unit):[A-Za-z0-9@._-]{1,64}$ ]] ;;
    comp-list) [ -z "$rest" ] ;;
    comp-detail|comp-enable|comp-disable|comp-reinstall|comp-remove)
      [[ "$rest" =~ ^[a-z][a-z0-9-]{1,31}$ ]] ;;
    comp-call) valid_comp_call "$rest" ;;
    docker-overview) [ -z "$rest" ] ;;
    docker-logs)
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -z "${extra:-}" ] && [[ "$a" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$ ]] &&
        { [ -z "${b:-}" ] || [[ "$b" =~ ^[0-9]{1,3}$ ]]; } ;;
    docker-action)
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -n "$b" ] && [ -z "${extra:-}" ] &&
        [[ "$a" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$ ]] &&
        [[ "$b" =~ ^(start|stop|restart)$ ]] ;;
    docker-remove)
      [[ "$rest" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$ ]] ;;
    docker-create)
      [ "${#rest}" -ge 16 ] && [ "${#rest}" -le 6000 ] && [[ "$rest" =~ ^[A-Za-z0-9_-]+$ ]] ;;
    docker-image-rm)
      [[ "$rest" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.:/-]{0,200}$ ]] ;;
    qqbot-catalog|qqbot-backends) [ -z "$rest" ] ;;
    qqbot-status|qqbot-diag|qqbot-backups)
      [ -z "$rest" ] || [[ "$rest" =~ ^[a-z][a-z0-9-]{1,23}$ ]] ;;
    qqbot-backend-logs)
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -z "${extra:-}" ] && [[ "$a" =~ ^[a-z][a-z0-9-]{1,23}$ ]] &&
        { [ -z "${b:-}" ] || [[ "$b" =~ ^[0-9]{1,3}$ ]]; } ;;
    qqbot-install)
      [ "${#rest}" -ge 16 ] && [ "${#rest}" -le 6000 ] && [[ "$rest" =~ ^[A-Za-z0-9_-]+$ ]] ;;
    qqbot-access-save)
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -n "$b" ] && [ -z "${extra:-}" ] &&
        [[ "$a" =~ ^[a-z][a-z0-9-]{1,23}$ ]] &&
        [ "${#b}" -ge 16 ] && [ "${#b}" -le 6000 ] && [[ "$b" =~ ^[A-Za-z0-9_-]+$ ]] ;;
    qqbot-backend-control)
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -n "$b" ] && [ -z "${extra:-}" ] &&
        [[ "$a" =~ ^[a-z][a-z0-9-]{1,23}$ ]] && [[ "$b" =~ ^(start|stop|restart)$ ]] ;;
    qqbot-backend-backup|qqbot-onebot-connect|qqbot-onebot-disconnect)
      [[ "$rest" =~ ^[a-z][a-z0-9-]{1,23}$ ]] ;;
    qqbot-backend-restore)
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -n "$b" ] && [ -z "${extra:-}" ] &&
        [[ "$a" =~ ^[a-z][a-z0-9-]{1,23}$ ]] && [[ "$b" =~ ^[a-z][a-z0-9-]{1,23}-[0-9]{8}-[0-9]{6}\.tar\.gz$ ]] ;;
    qqbot-backend-remove)
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -z "${extra:-}" ] && [[ "$a" =~ ^[a-z][a-z0-9-]{1,23}$ ]] &&
        { [ -z "${b:-}" ] || [ "$b" = purge ]; } ;;
    backup-export|backup-restore)
      [[ "$rest" =~ ^grayrouter-config-[0-9]{8}-[0-9]{6}(-[0-9]{2})?$ ]] ;;
    script-update)
      [ "$rest" = preview ] || [ "$rest" = "apply --dry-run" ] ;;
    script-rollback)
      [ "$rest" = previous ] || [[ "$rest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ;;
    scriptpack-version-set)
      [ "$rest" = unknown ] || [[ "$rest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ;;
    lease-set)
      read -r a b note extra <<< "$rest"
      [ -n "$a" ] && [ -n "$b" ] && [ -z "${extra:-}" ] &&
        { [ -z "${note:-}" ] || [[ "$note" =~ ^[[:alnum:]_.+-]{1,32}$ ]]; } &&
        [[ "$a" =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]] && valid_ipv4 "$b" ;;
    lease-del)
      [[ "$rest" =~ ^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$ ]] ;;
    restore-file) valid_restore_path "$rest" ;;
    wanfail-set) valid_wanfail_set "$rest" ;;
    wanfail-switch) [ -z "$rest" ] || [ "$rest" = auto ] || [ "$rest" = primary ] || valid_iface "$rest" ;;
    roles-set)
      if [ "$rest" = auto ]; then return 0; fi
      read -r a b extra <<< "$rest"
      [ -n "$a" ] && [ -n "$b" ] && [ -z "${extra:-}" ] && valid_iface "$a" && valid_iface "$b" ;;
    limit-set)
      read -r ip down up extra <<< "$rest"
      [ -n "$ip" ] && [ -n "$down" ] && [ -z "${extra:-}" ] || return 1
      [ -n "${up:-}" ] || up=0
      valid_ipv4 "$ip" && valid_kbit "$down" && valid_kbit "$up" ;;
    limit-del) valid_ipv4 "$rest" ;;
    drift-check) [ -z "$rest" ] || valid_name "$rest" ;;
    *) return 0 ;;
  esac
}

if [ "${GRAYROUTER_CTL_VALIDATE:-0}" = "1" ]; then
  [ "${1:-}" = "--validate" ] || exit 2
  validate_request "${2:-}"
  exit $?
fi

# 安装时写入的用户（面板登录的那个账号），脚本都放在它的家目录
GR_USER=""
[ -r "$CTL_CONF" ] && GR_USER=$(sed -nE 's/^GR_USER="?([A-Za-z_][A-Za-z0-9_.-]*)"?$/\1/p' "$CTL_CONF" | head -1)
if ! getent passwd "${GR_USER:-}" >/dev/null 2>&1; then GR_USER=root; fi
GR_GROUP=$(id -gn "$GR_USER" 2>/dev/null || printf '%s' root)
HOMEDIR=$(getent passwd "${GR_USER:-root}" 2>/dev/null | cut -d: -f6)
[ -n "$HOMEDIR" ] || HOMEDIR=/root

[ "$(id -u)" -eq 0 ] || exit 0

mkdir -p /run/grayrouter 2>/dev/null
chown root:"$GR_GROUP" /run/grayrouter 2>/dev/null || true
chmod 750 /run/grayrouter 2>/dev/null || true
[ -f "$REQ" ] || : > "$REQ"
chown root:"$GR_GROUP" "$REQ" 2>/dev/null || true
chmod 660 "$REQ" 2>/dev/null || true

# ---------- 队列化：mv 抢占请求文件，处理完再检查有没有新请求 ----------
exec 9>/run/grayrouter/ctl.lock 2>/dev/null || true
if [ -e /proc/self/fd/9 ]; then
  flock -n 9 2>/dev/null || { echo "$(date '+%F %T') WARN: 另一个 ctl 实例在跑，本次跳过" >> "$LOG"; exit 0; }
else
  echo "$(date '+%F %T') WARN: 打不开锁文件，继续执行（不防并发）" >> "$LOG"
fi

# 上次异常退出残留的请求：高危命令不自动重放（防把执行到一半的还原/重启再来一遍）
if [ -s "$REQ.proc" ]; then
  precmd=$(tr -d "\r\n" < "$REQ.proc" 2>/dev/null | awk '{print $2}')
  case "${precmd:-}" in
    backup-restore|restore-file|snapshot-restore|snapshot-restore-soft|restore-scripts|panic|script-update|script-rollback|sys-restart|sys-power|mode-router|mode-hotspot|roles-set|wifi-5g|wifi-2g|wanfail-set|wanfail-switch|comp-remove|comp-reinstall)
      echo "$(date '+%F %T') WARN: 残留高危命令 $precmd，不自动重放" >> "$LOG"
      rm -f "$REQ.proc" ;;
    *)
      mv "$REQ.proc" "$REQ" 2>/dev/null && chown root:"$GR_GROUP" "$REQ" 2>/dev/null && chmod 660 "$REQ" 2>/dev/null || true ;;
  esac
fi

while :; do
  ARGS=""; DEVCAP=0; SCRIPT=""; guard_type=""; guard_id=""; guard_notice=""
  [ -s "$REQ" ] || { sleep 0.2; [ -s "$REQ" ] || break; }
  mv "$REQ" "$REQ.proc" 2>/dev/null || break
  # mv 走后立刻重建 request；目录 750、面板账号组可写权限由 tmpfiles 预建，
  # 不重建的话普通用户（面板）下次写入会「权限不够」
  : > "$REQ" 2>/dev/null
  chown root:"$GR_GROUP" "$REQ" 2>/dev/null || true
  chmod 660 "$REQ" 2>/dev/null || true
  raw=$(tr -d "\r\n" < "$REQ.proc" 2>/dev/null || true)
  rm -f "$REQ.proc" 2>/dev/null || true
  [ -z "${raw// /}" ] && continue


rid=$(printf '%s' "$raw" | awk '{print $1}')
cmd=$(printf '%s' "$raw" | awk '{print $2}')
arg=$(printf '%s' "$raw" | awk '{print $3}')
rest=$(printf '%s' "$raw" | cut -d' ' -f3- | tr -d '\r')
  case "${arg:-}" in ''|*[!0-9]*) arg="" ;; esac

  if ! validate_request "$raw"; then
    log "拒绝请求：id=$rid cmd=$cmd"
    continue
  fi

# 注：队列化后每个请求被 mv 消费一次，天然只处理一次。
# 原来的 SEEN 去重已删除——它会把「崩溃残留后恢复」的请求当重复吞掉，让重放机制失效。

## 把执行结果写成 JSON 给面板读（同时写 result.json 和 res/<id>.json）
## 副作用：会写 /run/grayrouter/ 下的结果文件（原子写，先 tmp 再 rename）
## @param $1 状态：running / done / error / unknown
## @param $2 退出码
## @param $3 给面板看的消息
## @return 0
write_res() {   # $1=state  $2=exit  $3=msg
  STATE="$1" CODE="$2" RID="$rid" CMD="$cmd" MSG="$3"
  export STATE CODE RID CMD MSG RES RDIR
  mkdir -p "$RDIR" 2>/dev/null
  chown root:"$GR_GROUP" "$RDIR" 2>/dev/null || true
  chmod 750 "$RDIR" 2>/dev/null || true
  python3 - <<'PY' 2>/dev/null || echo "{\"state\":\"$1\",\"exit\":$2}" > "$RES"
import json, os, tempfile, time
d = {"state": os.environ["STATE"], "exit": int(os.environ["CODE"]),
     "id": os.environ["RID"], "cmd": os.environ["CMD"],
     "msg": os.environ["MSG"], "ts": int(time.time())}
for p in (os.environ["RES"], os.path.join(os.environ["RDIR"], os.environ["RID"] + ".json")):
    tmp = None
    try:
        fd, tmp = tempfile.mkstemp(prefix=".ctl-", dir=os.environ["RDIR"])
        os.fchmod(fd, 0o640)
        with os.fdopen(fd, "w") as f:
            json.dump(d, f, ensure_ascii=False)
        os.replace(tmp, p)
    except Exception:
        if tmp:
            try: os.unlink(tmp)
            except OSError: pass
PY
  chown root:"$GR_GROUP" "$RES" "$RDIR/$rid.json" 2>/dev/null || true
  chmod 640 "$RES" "$RDIR/$rid.json" 2>/dev/null
  # 只留最近 40 份，别把 /run 塞满
  ls -t "$RDIR"/*.json 2>/dev/null | tail -n +41 | xargs -r rm -f 2>/dev/null
}

# 设备命令的参数只允许 MAC / 数字，防止被塞奇怪的东西
case "$cmd" in
  dev-block|dev-unblock)
    printf '%s' "$rest" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || {
      write_res "error" 65 "MAC 格式不对：$rest"; log "拒绝 MAC: $rest"; continue; } ;;
  sqm-apply)
    printf '%s' "$rest" | grep -qE '^[0-9]{1,4} [0-9]{1,4}$' || {
      write_res "error" 65 "带宽参数不对：$rest"; log "拒绝 sqm-apply: $rest"; continue; } ;;
  sys-restart)
    printf '%s' "$rest" | grep -qE '^[a-zA-Z0-9@._-]+\.service$' || { write_res "error" 65 "单元名不合法：$rest"; log "拒绝 sys-restart: $rest"; continue; } ;;
  sys-power)
    case "$rest" in net-restart|reboot|shutdown) : ;; *) write_res "error" 65 "电源动作不允许：$rest"; continue ;; esac ;;
  dev-*) : ;;
esac

log "收到请求 id=$rid cmd=$cmd"

case "$cmd" in
  scriptpack-version-set)
    mkdir -p /var/lib/grayrouter || { write_res "error" 78 "无法创建版本目录"; continue; }
    version_tmp="/var/lib/grayrouter/.VERSION.$rid"
    if ! printf '%s\n' "$rest" > "$version_tmp" || ! chmod 644 "$version_tmp" || ! mv -f "$version_tmp" /var/lib/grayrouter/VERSION; then
      rm -f "$version_tmp"
      write_res "error" 79 "无法保存脚本包版本"
      continue
    fi
    write_res "done" 0 "脚本包版本已记录：$rest"
    continue ;;
esac

case "$cmd" in
  mode-router)   SCRIPT=/usr/local/bin/router-up.sh ;;
  mode-hotspot)  SCRIPT=/usr/local/bin/router-down.sh ;;
  harden)        SCRIPT=/usr/local/bin/grayrouter-harden.sh ;;
  wifi-5g)       SCRIPT=/usr/local/bin/set-band.sh; ARGS="5g ${arg:-36}" ;;
  wifi-2g)       SCRIPT=/usr/local/bin/set-band.sh; ARGS="2g ${arg:-6}" ;;
  wifi-scan)     SCRIPT=/opt/grayrouter/bin/grayrouter-wifi-scan.sh; ARGS=""; DEVCAP=1 ;;
  dev-block)     SCRIPT=/usr/local/bin/grayrouter-devices.sh; ARGS="block $rest"; DEVCAP=1 ;;
  dev-unblock)   SCRIPT=/usr/local/bin/grayrouter-devices.sh; ARGS="unblock $rest"; DEVCAP=1 ;;
  dev-unblock-all) SCRIPT=/usr/local/bin/grayrouter-devices.sh; ARGS="unblock-all"; DEVCAP=1 ;;
  dev-apply)     SCRIPT=/usr/local/bin/grayrouter-devices.sh; ARGS="apply"; DEVCAP=1 ;;
  dev-list)      SCRIPT=/usr/local/bin/grayrouter-devices.sh; ARGS="list"; DEVCAP=1 ;;
  dev-names)     SCRIPT=/usr/local/bin/grayrouter-devices.sh; ARGS="names"; DEVCAP=1 ;;
  roles-get)     SCRIPT=/usr/local/bin/grayrouter-roles.sh; ARGS="get"; DEVCAP=1 ;;
  roles-set)     SCRIPT=/usr/local/bin/grayrouter-roles.sh; ARGS="set ${rest:-auto}"; DEVCAP=1 ;;
  rescue)        SCRIPT=/usr/local/bin/grayrouter-rescue.sh; ARGS=""; DEVCAP=1 ;;
  panic)         SCRIPT=/usr/local/bin/grayrouter-panic.sh; ARGS="manual"; DEVCAP=1 ;;
  restore-scripts) SCRIPT=/usr/local/bin/grayrouter-restore-scripts.sh; ARGS="restore latest --yes"; DEVCAP=1 ;;
  script-update)
    SCRIPT=/usr/local/bin/grayrouter-update.sh; DEVCAP=1
    case "$rest" in
      preview) ARGS="preview" ;;
      "apply --dry-run") ARGS="apply --dry-run" ;;
    esac ;;
  script-rollback) SCRIPT=/usr/local/bin/grayrouter-rollback.sh; ARGS="$rest --yes"; DEVCAP=1 ;;
  auth-now)      SCRIPT=/usr/local/bin/grayrouter-auth.sh; ARGS=""; DEVCAP=1 ;;
  acct-status)   SCRIPT=/usr/local/bin/grayrouter-acct.sh; ARGS="status"; DEVCAP=1 ;;
  acct-apply)    SCRIPT=/usr/local/bin/grayrouter-acct.sh; ARGS="apply"; DEVCAP=1 ;;
  snapshot-save)  SCRIPT=/usr/local/bin/grayrouter-snapshot.sh; ARGS="save panel"; DEVCAP=1 ;;
  snapshot-list)  SCRIPT=/usr/local/bin/grayrouter-snapshot.sh; ARGS="list"; DEVCAP=1 ;;
  snapshot-restore-soft) SCRIPT=/usr/local/bin/grayrouter-snapshot.sh; ARGS="restore-soft ${rest:-latest}"; DEVCAP=1
                 printf '%s' "${rest:-latest}" | grep -Eq '^[A-Za-z0-9_.+-]+$' || {
                   write_res "error" 72 "快照名不合法：$rest"; continue; } ;;
  snapshot-restore) SCRIPT=/usr/local/bin/grayrouter-snapshot.sh; ARGS="restore ${rest:-latest}"; DEVCAP=1
                 # ⚠️ 必须校验快照名：请求文件是 666 权限，任何本地用户都能写。
                 # 名字里带 / 会被当成任意文件路径传给 snapshot.sh，那里以 root 跑 tar -C /，
                 # 等于本地提权 + 任意文件写入（qwen 审查发现，和 snapshot-restore-soft 对齐）
                 printf '%s' "${rest:-latest}" | grep -Eq '^[A-Za-z0-9_.+-]+$' || {
                   write_res "error" 72 "快照名不合法：$rest"; log "拒绝 snapshot-restore: $rest"; continue; } ;;
  usbnet-now)    SCRIPT=/usr/local/bin/grayrouter-usbnet-now.sh; ARGS=""; DEVCAP=1 ;;
  wanfail-get)   SCRIPT=/usr/local/bin/grayrouter-wanfail.sh; ARGS="get"; DEVCAP=1 ;;
  wanfail-set)   SCRIPT=/usr/local/bin/grayrouter-wanfail.sh; ARGS="set ${rest:-}"; DEVCAP=1 ;;
  wanfail-switch) SCRIPT=/usr/local/bin/grayrouter-wanfail.sh; ARGS="switch ${rest:-primary}"; DEVCAP=1 ;;
  sqm-stats)     SCRIPT=/usr/local/bin/grayrouter-sqm.sh; ARGS="stats"; DEVCAP=1 ;;
  traffic-report) SCRIPT=/usr/local/bin/grayrouter-usage.sh; ARGS="${arg:-30}"; DEVCAP=1 ;;
  snap-list)     SCRIPT=/usr/local/bin/grayrouter-snapshot.sh; ARGS="list"; DEVCAP=1 ;;
  snap-diff)     SCRIPT=/usr/local/bin/grayrouter-snapshot.sh; ARGS="diff $rest"; DEVCAP=1
                 printf '%s' "$rest" | grep -Eq '^[A-Za-z0-9_.+-]+[[:space:]]+[A-Za-z0-9_.+-]+$' || {
                   write_res "error" 71 "快照名不合法：$rest"; continue; } ;;
  netdiag-trace) SCRIPT=/usr/local/bin/grayrouter-netdiag.sh; ARGS="trace ${rest:-223.5.5.5}"; DEVCAP=1
                 printf '%s' "${rest:-}" | grep -Eq '^[A-Za-z0-9.:_-]*$' || {
                   write_res "error" 69 "主机名不合法：$rest"; log "拒绝 netdiag: $rest"; continue; } ;;
  netdiag-mtu)   SCRIPT=/usr/local/bin/grayrouter-netdiag.sh; ARGS="mtu ${rest:-223.5.5.5}"; DEVCAP=1
                 printf '%s' "${rest:-}" | grep -Eq '^[A-Za-z0-9.:_-]*$' || {
                   write_res "error" 70 "主机名不合法：$rest"; log "拒绝 netdiag: $rest"; continue; } ;;
  lease-list)    SCRIPT=/usr/local/bin/grayrouter-lease.sh; ARGS="list"; DEVCAP=1 ;;
  lease-set)     SCRIPT=/usr/local/bin/grayrouter-lease.sh; ARGS="set $rest"; DEVCAP=1
                 printf '%s' "$rest" | grep -Eqi '^([0-9a-f]{2}:){5}[0-9a-f]{2} +([0-9]{1,3}\.){3}[0-9]{1,3}' || {
                   write_res "error" 66 "参数要 MAC IP [备注]：$rest"; log "拒绝 lease-set: $rest"; continue; } ;;
  lease-del)     SCRIPT=/usr/local/bin/grayrouter-lease.sh; ARGS="del $rest"; DEVCAP=1
                 printf '%s' "$rest" | grep -Eqi '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || {
                   write_res "error" 67 "参数要 MAC：$rest"; log "拒绝 lease-del: $rest"; continue; } ;;
  lease-apply)   SCRIPT=/usr/local/bin/grayrouter-lease.sh; ARGS="apply"; DEVCAP=1 ;;
  lease-clear)   SCRIPT=/usr/local/bin/grayrouter-lease.sh; ARGS="clear"; DEVCAP=1 ;;
  drift-check)   SCRIPT=/usr/local/bin/grayrouter-drift.sh; ARGS="${rest:-}"; DEVCAP=1 ;;
  restore-file)  SCRIPT=/usr/local/bin/grayrouter-restore.sh; ARGS="$rest"; DEVCAP=1
                 printf '%s' "$rest" | grep -Eq '^/home/[A-Za-z0-9._/-]+\.tar\.gz$' || {
                   write_res "error" 68 "参数要备份包绝对路径：$rest"; log "拒绝 restore-file: $rest"; continue; } ;;
  cron-get)      SCRIPT=/usr/local/bin/grayrouter-cron.sh; ARGS="get"; DEVCAP=1 ;;
  cron-set)      SCRIPT=/usr/local/bin/grayrouter-cron.sh; ARGS="set $rest"; DEVCAP=1 ;;
  cron-off)      SCRIPT=/usr/local/bin/grayrouter-cron.sh; ARGS="off"; DEVCAP=1 ;;
  dhcp-leases)   SCRIPT=/usr/local/bin/grayrouter-dhcpleases.sh; ARGS=""; DEVCAP=1 ;;
  limit-list)    SCRIPT=/usr/local/bin/grayrouter-limit.sh; ARGS="list"; DEVCAP=1 ;;
  limit-set)     SCRIPT=/usr/local/bin/grayrouter-limit.sh; read -r ip down up <<< "$rest"; ARGS="set $ip $down ${up:-0}"; DEVCAP=1 ;;
  limit-del)     SCRIPT=/usr/local/bin/grayrouter-limit.sh; ARGS="del $rest"; DEVCAP=1 ;;
  limit-clear)   SCRIPT=/usr/local/bin/grayrouter-limit.sh; ARGS="clear"; DEVCAP=1 ;;
  traffic-now)   SCRIPT=/usr/local/bin/grayrouter-traffic.sh; ARGS="now ${arg:-30}"; DEVCAP=1 ;;
  traffic-summary) SCRIPT=/usr/local/bin/grayrouter-traffic.sh; ARGS="summary ${arg:-30}"; DEVCAP=1 ;;
  traffic-reset) SCRIPT=/usr/local/bin/grayrouter-traffic.sh; ARGS="reset"; DEVCAP=1 ;;
  sqm-get)       SCRIPT=/usr/local/bin/grayrouter-sqm.sh; ARGS="json"; DEVCAP=1 ;;
  sqm-apply)     SCRIPT=/usr/local/bin/grayrouter-sqm.sh; ARGS="apply ${rest}"; DEVCAP=1 ;;
  sqm-clear)     SCRIPT=/usr/local/bin/grayrouter-sqm.sh; ARGS="clear"; DEVCAP=1 ;;
  sqm-measure)   SCRIPT=/usr/local/bin/grayrouter-sqm.sh; ARGS="measure"; DEVCAP=1 ;;
  opt-status)    SCRIPT=/usr/local/bin/grayrouter-opt.sh; ARGS="status"; DEVCAP=1 ;;
  opt-apply)     SCRIPT=/usr/local/bin/grayrouter-opt.sh; ARGS="apply"; DEVCAP=1 ;;
  opt-rollback)  SCRIPT=/usr/local/bin/grayrouter-opt.sh; ARGS="rollback"; DEVCAP=1 ;;
  guard-arm)     SCRIPT=/usr/local/bin/grayrouter-guard.sh; ARGS="arm ${rest}"; DEVCAP=1
                 printf '%s' "$rest" | grep -qE '^[0-9]{2,3} (router|hotspot|wan|roles|band)$' || {
                   write_res "error" 66 "守卫参数不合法：$rest"; continue; } ;;
  guard-ok)      SCRIPT=/usr/local/bin/grayrouter-guard.sh; ARGS="confirm"; DEVCAP=1 ;;
  sys-restart)   SCRIPT=/usr/local/bin/grayrouter-sys.sh; ARGS="restart ${rest}"; DEVCAP=1 ;;
  sys-power)     SCRIPT=/usr/local/bin/grayrouter-sys.sh; ARGS="power ${rest}"; DEVCAP=1 ;;
  # ---- 配置备份 / 还原（grayrouter-backup.sh，与面板的备份按钮对接）----
  backup-save)   SCRIPT=/usr/local/bin/grayrouter-configbackup.sh; ARGS="save panel"; DEVCAP=1 ;;
  backup-list)   SCRIPT=/usr/local/bin/grayrouter-configbackup.sh; ARGS="list"; DEVCAP=1 ;;
  backup-export) SCRIPT=/usr/local/bin/grayrouter-configbackup.sh; ARGS="export $rest $GR_USER"; DEVCAP=1
                 printf '%s' "$rest" | grep -Eq '^grayrouter-config-[0-9]{8}-[0-9]{6}(-[0-9]{2})?$' || {
                   write_res "error" 73 "备份 id 不合法：$rest"; log "拒绝 backup-export: $rest"; continue; } ;;
  backup-restore) SCRIPT=/usr/local/bin/grayrouter-configbackup.sh; ARGS="restore $rest --yes"; DEVCAP=1
                 printf '%s' "$rest" | grep -Eq '^grayrouter-config-[0-9]{8}-[0-9]{6}(-[0-9]{2})?$' || {
                   write_res "error" 74 "备份 id 不合法：$rest"; log "拒绝 backup-restore: $rest"; continue; } ;;
  # ---- 时间校准（grayrouter-time.sh，HTTP Date）----
  time-status)     SCRIPT=/usr/local/bin/grayrouter-time.sh; ARGS="status"; DEVCAP=1 ;;
  time-sync)       SCRIPT=/usr/local/bin/grayrouter-time.sh; ARGS="sync"; DEVCAP=1 ;;
  time-setup)      SCRIPT=/usr/local/bin/grayrouter-time.sh; ARGS="setup"; DEVCAP=1 ;;
  # ---- 能力发现（grayrouter-caps.sh）----
  caps)            SCRIPT=/usr/local/bin/grayrouter-caps.sh; ARGS=""; DEVCAP=1 ;;
  # ---- 只读体检 / 日志（grayrouter-diagnose.sh）----
  diag)            SCRIPT=/usr/local/bin/grayrouter-diagnose.sh; ARGS="report"; DEVCAP=1 ;;
  log-sources)     SCRIPT=/usr/local/bin/grayrouter-diagnose.sh; ARGS="sources"; DEVCAP=1 ;;
  log-tail)        SCRIPT=/usr/local/bin/grayrouter-diagnose.sh; ARGS="tail $rest"; DEVCAP=1 ;;
  # ---- 组件分区（grayrouter-components.sh）----
  comp-list)       SCRIPT=/usr/local/bin/grayrouter-components.sh; ARGS="list"; DEVCAP=1 ;;
  comp-detail)     SCRIPT=/usr/local/bin/grayrouter-components.sh; ARGS="detail $rest"; DEVCAP=1 ;;
  comp-enable)     SCRIPT=/usr/local/bin/grayrouter-components.sh; ARGS="enable $rest"; DEVCAP=1 ;;
  comp-disable)    SCRIPT=/usr/local/bin/grayrouter-components.sh; ARGS="disable $rest"; DEVCAP=1 ;;
  comp-reinstall)  SCRIPT=/usr/local/bin/grayrouter-components.sh; ARGS="reinstall $rest"; DEVCAP=1 ;;
  comp-remove)     SCRIPT=/usr/local/bin/grayrouter-components.sh; ARGS="remove $rest"; DEVCAP=1 ;;
  # ---- 组件调用（comp-call <id> <子命令> [参数…] → /opt/grayrouter/components/<id>/cli.sh）----
  comp-call)
    if ! valid_comp_call "$rest"; then
      write_res "error" 67 "comp-call 参数不合法：$rest"; log "拒绝 comp-call: $rest"; continue
    fi
    cid=${rest%% *}
    cargs=${rest#* }
    SCRIPT="/opt/grayrouter/components/$cid/cli.sh"; ARGS="$cargs"; DEVCAP=1 ;;
  # ---- Docker 管理（grayrouter-docker.sh：不重启 dockerd、不自动 prune、不删 volume）----
  docker-overview) SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh; ARGS="overview"; DEVCAP=1 ;;
  docker-logs)     SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh; ARGS="logs $rest"; DEVCAP=1 ;;
  docker-action)   SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh; ARGS="action $rest"; DEVCAP=1 ;;
  docker-remove)   SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh; ARGS="remove $rest"; DEVCAP=1 ;;
  docker-create)   SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh; ARGS="create $rest"; DEVCAP=1 ;;
  docker-image-rm) SCRIPT=/opt/grayrouter/bin/grayrouter-docker.sh; ARGS="image-rm $rest"; DEVCAP=1 ;;
  # ---- QQBot 控制平面（grayrouter-qqbot.sh；pull-image 走 SSH 直连不进 ctl）----
  qqbot-catalog)   SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="catalog"; DEVCAP=1 ;;
  qqbot-status)    SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="status $rest"; DEVCAP=1 ;;
  qqbot-backends)  SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="backends"; DEVCAP=1 ;;
  qqbot-diag)      SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="diag $rest"; DEVCAP=1 ;;
  qqbot-backend-logs) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="logs $rest"; DEVCAP=1 ;;
  qqbot-backups)   SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="backups $rest"; DEVCAP=1 ;;
  qqbot-install)   SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="install $rest"; DEVCAP=1 ;;
  qqbot-backend-control) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="control $rest"; DEVCAP=1 ;;
  qqbot-backend-backup) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="backup $rest"; DEVCAP=1 ;;
  qqbot-backend-restore) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="restore $rest"; DEVCAP=1 ;;
  qqbot-onebot-connect) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="onebot-connect $rest"; DEVCAP=1 ;;
  qqbot-onebot-disconnect) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="onebot-disconnect $rest"; DEVCAP=1 ;;
  qqbot-access-save) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="access-save $rest"; DEVCAP=1 ;;
  qqbot-backend-remove) SCRIPT=/opt/grayrouter/bin/grayrouter-qqbot.sh; ARGS="remove $rest"; DEVCAP=1 ;;
  *)
    write_res "unknown" 64 "不认识的命令：$cmd"
    log "拒绝：$cmd"
    continue
    ;;
esac

case "$cmd" in
  mode-router)   guard_type=hotspot ;;
  mode-hotspot)  guard_type=router ;;
  roles-set)     guard_type=roles ;;
  wifi-5g|wifi-2g) guard_type=band ;;
  wanfail-switch) guard_type=wan ;;
  wanfail-set)
    case "${rest%% *}" in
      enable|disable|prefer|wans|prio|staticip|staticgw) guard_type=wan ;;
    esac ;;
esac

if [ ! -f "$SCRIPT" ]; then
  write_res "error" 66 "找不到脚本：$SCRIPT"
  log "找不到 $SCRIPT"
  continue
fi
if [ "$cmd" = comp-call ]; then
  # 组件入口必须是 root 所有的普通文件、非软链（请求文件是 666 权限，任何本地用户都能写）
  if [ -L "$SCRIPT" ] || [ "$(stat -c %u "$SCRIPT" 2>/dev/null)" != "0" ]; then
    write_res "error" 66 "组件入口脚本不合法（需 root 普通文件、非软链）：$SCRIPT"
    log "comp-call 拒绝脚本：$SCRIPT"
    continue
  fi
fi

if [ -n "$guard_type" ]; then
  guard_ready=0
  if { [ "$cmd" = mode-router ] || [ "$cmd" = mode-hotspot ]; } && [ -f /run/grayrouter/guard.state ]; then
    existing_kind=$(sed -n 's/^kind=//p' /run/grayrouter/guard.state)
    existing_undo=$(sed -n 's/^undo=//p' /run/grayrouter/guard.state)
    existing_id=$(sed -n 's/^id=//p' /run/grayrouter/guard.state)
    if [ "$existing_kind" = "$guard_type" ] && [ -n "$existing_undo" ] && [ ! -f "/run/grayrouter/guard-$existing_id.ok" ]; then
      guard_ready=1
      guard_id=$existing_id
    fi
  fi
  if [ "$guard_ready" -eq 0 ]; then
    guard_out=$(bash /usr/local/bin/grayrouter-guard.sh arm 120 "$guard_type" 2>&1)
    guard_id=$(printf '%s' "$guard_out" | sed -n 's/.*"id":"\([A-Za-z0-9_-]*\)".*/\1/p')
    if [ -z "$guard_id" ]; then
      write_res "error" 75 "无法为 $cmd 布防：$guard_out"
      log "守卫布防失败 cmd=$cmd：$guard_out"
      continue
    fi
  fi
  guard_notice="守卫已布防 id=$guard_id seconds=120，待确认保留。"
  log "守卫已布防 id=$guard_id cmd=$cmd"
fi

write_res "running" 0 "开始执行 $cmd ${ARGS:-}"
if [ "${DEVCAP:-0}" = "1" ]; then
  errf=$(mktemp)
  out=$(bash "$SCRIPT" ${ARGS:-} 2>"$errf")
  code=$?
  err=$(cat "$errf" 2>/dev/null); rm -f "$errf"
  printf '%s\n' "$out" >> "$LOG"
  if [ -n "$err" ]; then printf '%s\n' "$err" >> "$LOG"; fi
  if [ "$code" -eq 0 ]; then tailmsg=$out; else tailmsg="$out"$'\n'"$err"; fi
else
  bash "$SCRIPT" ${ARGS:-} >> "$LOG" 2>&1
  code=$?
  tailmsg=$(tail -n 4 "$LOG" | tr '\n' ' ' | cut -c1-300)
fi

[ -n "$guard_notice" ] && tailmsg="$guard_notice $tailmsg"

if [ "$code" -eq 0 ]; then
  write_res "done" 0 "$tailmsg"
  log "完成 $cmd (exit 0)"
else
  write_res "error" "$code" "$tailmsg"
  log "失败 $cmd (exit $code)"
fi


done
