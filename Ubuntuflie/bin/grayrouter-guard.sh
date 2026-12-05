#!/usr/bin/env bash
# ============================================================
#  grayrouter-guard.sh —— 变更守卫：N 秒内不确认就自动回滚
#    arm <秒> <router|hotspot|wan|roles|band>   改动前布防
#    confirm                     “一切正常，保留改动”
#    fire <id>                   定时器触发：没确认就执行 undo
#    status                      查看当前守卫状态
#  由 grayrouter-ctl.sh 以 root 调用；状态在 /run/grayrouter/
# ============================================================
set -uo pipefail
RUN=${GR_RUN:-/run/grayrouter}
STATE=$RUN/guard.state
LOG=${GR_GUARD_LOG:-/var/log/grayrouter-guard.log}
ETC=${GR_ETC:-/etc/grayrouter}
WAN_CONF=$ETC/wanfail.env
WAN_STATE=$RUN/wanfail.state
ROLE_CONF=$ETC/roles.env
BAND_CONF=$ETC/band.env
umask 077
mkdir -p "$RUN"
[ -r "$ETC/config.env" ] && . "$ETC/config.env" 2>/dev/null || true
WIFI_CON=${LAN_CON:-}
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }
save_file() {
  if [ -f "$1" ]; then cp -p "$1" "$2"
  else : > "$2.absent"; fi
}
restore_file() {
  if [ -f "$1.absent" ]; then rm -f "$2"
  else cp -p "$1" "$2"; fi
}

mode_cmd() {
  case "$1" in
    router)  echo "/usr/local/bin/router-up.sh" ;;
    hotspot) echo "/usr/local/bin/router-down.sh" ;;
    *) echo "" ;;
  esac
}
# 兼容脚本不在 /root 的情况（不写死用户名）
pick() {
  local base; base="$(basename "$1")"
  local home=""; [ -n "${SUDO_USER:-}" ] && home="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
  for p in "$1" "${home:+$home/$base}" "/home/*/$base" "/usr/local/bin/$base"; do
    for q in $p; do [ -f "$q" ] && { echo "$q"; return; }; done
  done
  echo ""
}

arm() {
  local sec="${1:-120}" kind="${2:-}" undo="" id snapshot current
  case "$kind" in
    router|hotspot) undo="$(pick "$(mode_cmd "$kind")")" ;;
    wan|roles|band) : ;;
    *) echo '{"ok":false,"msg":"撤销类型不合法"}'; exit 0 ;;
  esac
  case "$sec" in ''|*[!0-9]*) echo '{"ok":false,"msg":"秒数不合法"}'; exit 0 ;; esac
  [ "$sec" = 120 ] || { echo '{"ok":false,"msg":"变更守卫时长固定为 120 秒"}'; exit 0; }

  if [ -f "$STATE" ]; then
    current="$(sed -n 's/^id=//p' "$STATE")"
    if [ -f "$RUN/guard-$current.ok" ]; then
      systemctl stop "grayrouter-guard-$current.timer" >/dev/null 2>&1 || true
      rm -f "$STATE" "$RUN/guard-$current.ok"
      rm -rf "$RUN/guard-$current"
    else
      echo '{"ok":false,"msg":"已有待确认的变更守卫"}'; exit 0
    fi
  fi

  if { [ "$kind" = router ] || [ "$kind" = hotspot ]; } && [ -z "$undo" ]; then
    echo '{"ok":false,"msg":"找不到回滚脚本"}'; exit 0
  fi

  id="$(date +%s)$$"
  snapshot="$RUN/guard-$id"
  if ! mkdir -m 700 "$snapshot" 2>/dev/null; then
    echo '{"ok":false,"msg":"无法创建守卫状态"}'; exit 0
  fi

  case "$kind" in
    wan)
      save_file "$WAN_CONF" "$snapshot/wanfail.env" && save_file "$WAN_STATE" "$snapshot/wanfail.state" || {
        rm -rf "$snapshot"; echo '{"ok":false,"msg":"无法保存 WAN 配置"}'; exit 0; }
      if ! ip -4 route show default > "$snapshot/default.routes"; then
        rm -rf "$snapshot"
        echo '{"ok":false,"msg":"无法保存默认路由"}'; exit 0
      fi ;;
    roles)
      save_file "$ROLE_CONF" "$snapshot/roles.env" || {
        rm -rf "$snapshot"; echo '{"ok":false,"msg":"无法保存网口角色"}'; exit 0; } ;;
    band)
      [ -n "$WIFI_CON" ] || {
        rm -rf "$snapshot"
        echo '{"ok":false,"msg":"配置中没有 LAN_CON，无法保存无线频段"}'
        exit 0
      }
      local band channel
      band="$(nmcli -g 802-11-wireless.band connection show "$WIFI_CON" 2>/dev/null)"
      channel="$(nmcli -g 802-11-wireless.channel connection show "$WIFI_CON" 2>/dev/null)"
      case "$band" in a|bg) ;; *) rm -rf "$snapshot"; echo '{"ok":false,"msg":"无法读取当前无线频段"}'; exit 0 ;; esac
      case "$channel" in ''|*[!0-9]*) rm -rf "$snapshot"; echo '{"ok":false,"msg":"无法读取当前无线信道"}'; exit 0 ;; esac
      printf '%s\n' "$band" > "$snapshot/band"
      printf '%s\n' "$channel" > "$snapshot/channel"
      save_file "$BAND_CONF" "$snapshot/band.env" || {
        rm -rf "$snapshot"; echo '{"ok":false,"msg":"无法保存频段配置"}'; exit 0; } ;;
  esac

  printf 'id=%s\ndeadline=%s\nkind=%s\nmode=%s\nundo=%s\nsnapshot=%s\n' \
      "$id" "$(( $(date +%s) + sec ))" "$kind" "$kind" "$undo" "$snapshot" > "$STATE.tmp"
  mv -f "$STATE.tmp" "$STATE"
  systemd-run --on-active="$sec" --unit="grayrouter-guard-$id" --collect \
      /usr/local/bin/grayrouter-guard.sh fire "$id" >/dev/null 2>&1 \
      || { rm -f "$STATE"; rm -rf "$snapshot"; echo '{"ok":false,"msg":"排程失败"}'; exit 0; }
  log "布防 id=$id ${sec}s，类型=$kind"
  echo "{\"ok\":true,\"id\":\"$id\",\"seconds\":$sec,\"undo\":\"$kind\"}"
}

confirm() {
  [ -f "$STATE" ] || { echo '{"ok":true,"msg":"没有待确认的守卫"}'; exit 0; }
  local id; id="$(sed -n 's/^id=//p' "$STATE")"
  touch "$RUN/guard-$id.ok"
  log "确认保留 id=$id"
  echo "{\"ok\":true,\"msg\":\"已确认保留\"}"
}

fire() {
  local id="${1:-}" kind undo snapshot route code=0 manual
  [ -f "$STATE" ] || exit 0
  local cur; cur="$(sed -n 's/^id=//p' "$STATE")"
  [ "$cur" = "$id" ] || { log "旧守卫 $id 已作废（当前 $cur）"; exit 0; }
  snapshot="$(sed -n 's/^snapshot=//p' "$STATE")"
  if [ -f "$RUN/guard-$id.ok" ]; then
    log "守卫 $id 已确认，不动作"
    rm -f "$STATE" "$RUN/guard-$id.ok"
    rm -rf "$snapshot"
    exit 0
  fi
  kind="$(sed -n 's/^kind=//p' "$STATE")"
  local undo; undo="$(sed -n 's/^undo=//p' "$STATE")"
  log "守卫 $id 超时未确认 → 执行回滚 $kind"
  case "$kind" in
    router|hotspot)
      [ -n "$undo" ] && bash "$undo" >> "$LOG" 2>&1 || code=$? ;;
    roles) restore_file "$snapshot/roles.env" "$ROLE_CONF" || code=$? ;;
    wan)
      restore_file "$snapshot/wanfail.env" "$WAN_CONF" || code=1
      restore_file "$snapshot/wanfail.state" "$WAN_STATE" || code=1
      if [ -r "$snapshot/default.routes" ]; then
        ip -4 route flush default >> "$LOG" 2>&1 || code=1
        while IFS= read -r route; do
          local -a route_args
          read -r -a route_args <<< "$route"
          if [ "${#route_args[@]}" -gt 0 ]; then
            ip -4 route add "${route_args[@]}" >> "$LOG" 2>&1 || code=1
          fi
        done < "$snapshot/default.routes"
      else
        code=1
      fi ;;
    band)
      if [ -z "$WIFI_CON" ] || [ ! -r "$snapshot/band" ] || [ ! -r "$snapshot/channel" ]; then
        log "守卫 $id 缺少无线配置或快照，无法恢复无线频段"
        code=1
      else
        local band channel
        band="$(cat "$snapshot/band")"; channel="$(cat "$snapshot/channel")"
        if nmcli connection modify "$WIFI_CON" 802-11-wireless.band "$band" 802-11-wireless.channel "$channel" >> "$LOG" 2>&1; then
          nmcli connection down "$WIFI_CON" >> "$LOG" 2>&1 || true
          nmcli connection up "$WIFI_CON" >> "$LOG" 2>&1 || code=1
        else code=$?; fi
        restore_file "$snapshot/band.env" "$BAND_CONF" || code=1
      fi ;;
    *) log "守卫 $id 撤销类型无效"; code=1 ;;
  esac
  if [ "$code" -ne 0 ]; then
    manual="sudo bash /usr/local/bin/grayrouter-guard.sh fire $id"
    if { sed '/^status=/d; /^manual=/d' "$STATE"; printf 'status=rollback_failed\nmanual=%s\n' "$manual"; } > "$STATE.tmp" &&
       mv -f "$STATE.tmp" "$STATE"; then
      :
    else
      rm -f "$STATE.tmp"
      log "守卫 $id 无法写回失败状态"
    fi
    printf '回滚失败，状态与快照已保留。手动恢复：%s\n' "$manual" >> "$snapshot/recovery.txt"
    log "回滚结束 exit=$code；状态与快照保留；手动恢复：$manual"
    echo "{\"ok\":false,\"msg\":\"回滚失败，状态与快照已保留；手动恢复：$manual\"}"
    return "$code"
  fi
  rm -f "$STATE" "$RUN/guard-$id.ok"
  rm -rf "$snapshot"
  log "回滚结束 exit=0"
}

case "${1:-status}" in
  arm)     arm "${2:-120}" "${3:-}" ;;
  confirm) confirm ;;
  fire)    fire "${2:-}" ;;
  status)
    if [ -f "$STATE" ]; then
      echo "{\"armed\":true,$(sed -n 's/^\([a-z]*\)=\(.*\)/"\1":"\2"/p' "$STATE" | paste -sd, -)}"
    else echo '{"armed":false}'; fi ;;
  *) echo '{"ok":false,"msg":"用法: arm 120 <router|hotspot|wan|roles|band> | confirm | fire <id> | status"}' ;;
esac
