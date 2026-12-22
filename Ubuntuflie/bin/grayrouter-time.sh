#!/usr/bin/env bash
# ============================================================
#  grayrouter-time.sh —— HTTP 对时（校园网封 UDP 123 时用）
#    status   只读：SYNC=1|0|-1  OFFSET=<秒>  SOURCE=<url>  NOW=..  LAST=..
#    sync     取 HTTPS Date 头 → 偏差 ≥1s 才 date -s → hwclock -w
#    setup    安装 / 启用 grayrouter-time.timer（开机 2 分钟后 + 每小时 sync）
#  说明：只发 HTTPS GET，不碰 netplan / NetworkManager / nft / 路由 / DNS。
# ============================================================
set -uo pipefail

LOG=${GR_TIME_LOG:-/var/log/grayrouter-time.log}
LAST=${GR_TIME_LAST:-/var/lib/grayrouter/time.last}
UNIT_DIR=${GR_UNIT_DIR:-/etc/systemd/system}
BIN=${GR_TIME_BIN:-/usr/local/bin/grayrouter-time.sh}
# 可选配置：/etc/grayrouter/time.conf 里写 GR_TIME_SOURCES="https://... https://..."
[ -r /etc/grayrouter/time.conf ] && . /etc/grayrouter/time.conf 2>/dev/null
SOURCES=${GR_TIME_SOURCES:-"https://www.baidu.com https://www.qq.com https://www.aliyun.com"}

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$LOG" 2>/dev/null || true; }

# 依次问 HTTP Date 头；成功 echo "<epoch> <url>"
fetch_epoch() {
  local u h d
  for u in $SOURCES; do
    h=$(curl -sI --max-time 5 "$u" 2>/dev/null | tr -d '\r' | sed -n 's/^[Dd]ate: //p' | head -1)
    [ -n "$h" ] || continue
    d=$(LC_ALL=C date -d "$h" +%s 2>/dev/null) || continue
    [ -n "$d" ] || continue
    printf '%s %s\n' "$d" "$u"
    return 0
  done
  return 1
}

do_status() {
  local now r epoch u off sync
  now=$(date +%s)
  if r=$(fetch_epoch); then
    epoch=${r%% *}; u=${r#* }
    off=$((now - epoch))
    if [ "${off#-}" -le 1 ]; then sync=1; else sync=0; fi
    echo "SYNC=$sync"
    echo "OFFSET=$off"
    echo "SOURCE=$u"
  else
    echo "SYNC=-1"
    echo "OFFSET="
    echo "SOURCE="
  fi
  echo "NOW=$(date '+%F %T')"
  echo "LAST=$(cat "$LAST" 2>/dev/null | head -1)"
}

do_sync() {
  [ "$(id -u)" -eq 0 ] || { echo "需要 root"; exit 1; }
  local now r epoch u off
  now=$(date +%s)
  if ! r=$(fetch_epoch); then
    echo "现象：取不到 HTTP Date（外网不通或被拦截）。"
    echo "可能原因：WAN 不可达 / 出站 HTTPS 被封 / 时间漂移太大导致 TLS 失败。"
    echo "怎么解决：先确认外网正常（curl https://www.baidu.com），再试一次。"
    exit 1
  fi
  epoch=${r%% *}; u=${r#* }
  off=$((now - epoch))
  if [ "${off#-}" -le 1 ]; then
    echo "时间已准（偏差 ${off}s，来源 $u），不用改。"
    date '+%F %T' > "$LAST" 2>/dev/null || true
    return 0
  fi
  if ! date -s "@$epoch" >/dev/null 2>&1; then
    echo "× date -s 失败（无法设置系统时钟）"
    exit 1
  fi
  command -v hwclock >/dev/null 2>&1 && hwclock -w >/dev/null 2>&1 || true
  date '+%F %T' > "$LAST" 2>/dev/null || true
  log "sync off=${off}s src=$u now=$(date '+%F %T')"
  echo "√ 已对时：调整 ${off}s（来源 $u），现在 $(date '+%F %T')"
}

do_setup() {
  [ "$(id -u)" -eq 0 ] || { echo "需要 root"; exit 1; }
  mkdir -p "$UNIT_DIR" || exit 1
  cat > "$UNIT_DIR/grayrouter-time.service" <<EOF
[Unit]
Description=GrayRouter 时间校准（HTTPS Date，UDP 123 被封时用）
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=$BIN sync
EOF
  cat > "$UNIT_DIR/grayrouter-time.timer" <<'EOF'
[Unit]
Description=GrayRouter 定时对时（开机 2 分钟后 + 每小时）

[Timer]
OnBootSec=2min
OnUnitActiveSec=1h
AccuracySec=1min

[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload || true
  systemctl enable --now grayrouter-time.timer >/dev/null 2>&1 || {
    echo "× 启用 grayrouter-time.timer 失败"
    exit 1
  }
  echo "√ 已启用 grayrouter-time.timer（active=$(systemctl is-active grayrouter-time.timer 2>/dev/null)）"
}

case "${1:-status}" in
  status) do_status ;;
  sync)   do_sync ;;
  setup)  do_setup ;;
  *) echo "用法：$0 status | sync | setup"; exit 2 ;;
esac
