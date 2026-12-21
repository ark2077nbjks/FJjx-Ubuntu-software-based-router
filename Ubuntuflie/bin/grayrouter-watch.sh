#!/usr/bin/env bash
# ============================================================
#  grayrouter-watch.sh v2 —— 本地自愈看门狗（60 秒一轮）
#    只在本机跑，不依赖面板/网络连接
#    检查：LAN IP / AP 模式 / SSH 22 / 默认路由 / 外网 204 / 假在线
#    自愈：重启热点 → 重启 ssh → 跑 rescue → 重启 NetworkManager → 回滚快照
#    模式：MODE=observe 只看；MODE=act 真动手（默认 act）
# ============================================================
## 看门狗一轮完整检查 + 自愈（由 grayrouter-watch.timer 每分钟调用）
## 检查项：LAN IP / AP 模式 / SSH 22 / 默认路由 / 外网 204 / 假在线
## 副作用：**可能重启热点、重启 ssh、跑 rescue、重启 NetworkManager、回滚快照**
##        这些都会造成短暂断网，是它存在的意义（自愈），但也意味着不要手动频繁触发
## 模式：MODE=observe 只看不动手；MODE=act（默认）真自愈
set -u
STATE="${STATE:-/run/grayrouter}"
LOG="${LOG:-/var/log/grayrouter-watch.log}"
OUT=$STATE/watch.json
FAILS=$STATE/watch.fails

log() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null; logger -t grayrouter-watch "$*" 2>/dev/null; }

panel_group() {
  local conf="${GR_ETC:-/etc/grayrouter}/ctl.conf" user="" group=""
  if [ -r "$conf" ]; then
    user=$(sed -nE 's/^GR_USER="?([A-Za-z_][A-Za-z0-9_.-]*)"?$/\1/p' "$conf" | head -1)
  fi
  [ -n "$user" ] || user="${SUDO_USER:-}"
  if [ -z "$user" ] || ! getent passwd "$user" >/dev/null 2>&1; then
    echo "现象：看门狗缺少 mode.request，无法确定面板账号。可能原因：ctl.conf 没有有效 GR_USER，且没有 SUDO_USER。怎么解决：先在 /etc/grayrouter/ctl.conf 配置 GR_USER，再重启看门狗。" >&2
    return 1
  fi
  group=$(id -gn "$user" 2>/dev/null) || {
    echo "现象：看门狗无法读取面板账号主组。可能原因：账号或 NSS 组查询失败。怎么解决：检查面板账号和主组后重启看门狗。" >&2
    return 1
  }
  [[ "$group" =~ ^[A-Za-z_][A-Za-z0-9_.-]*$ ]] || {
    echo "现象：看门狗读取到无效的面板主组名称。可能原因：系统账户数据库配置异常。怎么解决：修正主组名称后重启看门狗。" >&2
    return 1
  }
  printf '%s\n' "$group"
}

if [ ! -d "$STATE" ] || [ ! -f "$STATE/mode.request" ]; then
  GR_GROUP=$(panel_group) || {
    echo "$(date '+%F %T') 看门狗无法安全创建 mode.request。可能原因：无法读取面板账号主组。怎么解决：检查 /etc/grayrouter/ctl.conf 和账号组配置。" >> "$LOG" 2>/dev/null || true
    exit 1
  }
  if ! install -d -o root -g "$GR_GROUP" -m 750 "$STATE"; then
    echo "$(date '+%F %T') 现象：看门狗无法创建状态目录。可能原因：/run 不可写。怎么解决：检查运行时文件系统权限后重试。" >> "$LOG" 2>/dev/null || true
    exit 1
  fi
  if [ ! -f "$STATE/mode.request" ]; then
    if ! install -o root -g "$GR_GROUP" -m 660 /dev/null "$STATE/mode.request"; then
      echo "$(date '+%F %T') 现象：看门狗无法创建 mode.request。可能原因：状态目录不可写。怎么解决：检查 /run/grayrouter 权限后重试。" >> "$LOG" 2>/dev/null || true
      exit 1
    fi
  fi
fi

if [ "${GR_WATCH_TEST_INIT:-0}" = "1" ]; then
  exit 0
fi

MODE="${MODE:-act}"
MREQ="$STATE/mode.request"
if [ -s "$MREQ" ]; then
  _m=$(tr -d ' \r\n' < "$MREQ" 2>/dev/null)
  case "$_m" in act|observe) MODE="$_m" ;; esac
  : > "$MREQ"
fi

# --- 角色 ---
GR_ETC="${GR_ETC:-/etc/grayrouter}"
CFG="$GR_ETC/config.env"
if [ -r "$CFG" ]; then
  [ -n "${LAN_IF:-}" ] || LAN_IF=$(sed -nE 's/^LAN_IF="?([^"#]+)"?$/\1/p' "$CFG" | head -1)
  [ -n "${WAN_IF:-}" ] || WAN_IF=$(sed -nE 's/^WAN_IF="?([^"#]+)"?$/\1/p' "$CFG" | head -1)
  [ -n "${LAN_IP:-}" ] || LAN_IP=$(sed -nE 's/^LAN_IP="?([^"#]+)"?$/\1/p' "$CFG" | head -1)
fi
LAN="${LAN_IF:-}"; WAN="${WAN_IF:-}"
if [ -z "$LAN" ] && [ -x /usr/local/bin/grayrouter-roles.sh ]; then
  _r=$(/usr/local/bin/grayrouter-roles.sh get 2>/dev/null)
  LAN=$(echo "$_r" | sed -n 's/^LAN_IF=//p')
  WAN=$(echo "$_r" | sed -n 's/^WAN_IF=//p')
fi
if [ -z "$LAN" ]; then
  echo "现象：看门狗无法确定 LAN 网卡。可能原因：config.env 未设置 LAN_IF，且自动角色检测未找到 LAN 网卡。怎么解决：修正 /etc/grayrouter/config.env 或运行 grayrouter-roles.sh set 设置 LAN 网卡。" >&2
  log "现象：看门狗无法确定 LAN 网卡。可能原因：config.env 未设置 LAN_IF，且自动角色检测未找到 LAN 网卡。怎么解决：修正 /etc/grayrouter/config.env 或运行 grayrouter-roles.sh set 设置 LAN 网卡。"
  exit 1
fi
EXPECT_IP="${EXPECT_IP:-${LAN_IP:-}}"
if [ -z "$EXPECT_IP" ]; then
  echo "现象：看门狗无法确定 LAN 地址。可能原因：config.env 未设置 LAN_IP。怎么解决：在 /etc/grayrouter/config.env 填写 LAN_IP 后重启看门狗。" >&2
  log "现象：看门狗无法确定 LAN 地址。可能原因：config.env 未设置 LAN_IP。怎么解决：在 /etc/grayrouter/config.env 填写 LAN_IP 后重启看门狗。"
  exit 1
fi

detect_ap_connection() {
  local iface="${LAN:-}" name="" route_dev="" conf="${GR_ETC:-/etc/grayrouter}/config.env"
  if [ -n "$iface" ] && command -v nmcli >/dev/null 2>&1; then
    name=$(nmcli -g GENERAL.CONNECTION dev show "$iface" 2>/dev/null | sed '/^--$/d' | head -1)
  fi
  if [ -z "$name" ] && command -v ip >/dev/null 2>&1 && command -v nmcli >/dev/null 2>&1; then
    route_dev=$(ip route show default 2>/dev/null | awk '$1 == "default" {print $5; exit}')
    [ -n "$route_dev" ] && name=$(nmcli -g GENERAL.CONNECTION dev show "$route_dev" 2>/dev/null | sed '/^--$/d' | head -1)
  fi
  if [ -z "$name" ] && command -v nmcli >/dev/null 2>&1; then
    name=$(nmcli -t -f NAME,DEVICE connection show --active 2>/dev/null |
      awk -F: -v d="$iface" '$2 == d {print $1; exit}')
  fi
  if [ -z "$name" ] && [ -r "$conf" ]; then
    name=$(sed -nE 's/^LAN_CON="?([^"#]+)"?$/\1/p' "$conf" | head -1)
  fi
  printf '%s\n' "$name"
}

AP_CON="${AP_CON:-$(detect_ap_connection)}"
if [ -z "$AP_CON" ] || [ "$AP_CON" = "--" ]; then
  echo "现象：看门狗找不到 AP 的活动连接。可能原因：AP 接口未激活，或 /etc/grayrouter/config.env 没有 LAN_CON。怎么解决：先启动 AP，或在配置中填写实际的 LAN_CON 后重试。" >> "$LOG" 2>/dev/null || true
  exit 1
fi

# --- 首次开机的宽限期 ---
UP=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 9999)
if [ "${UP:-9999}" -lt 120 ]; then
  echo "{\"ts\":\"$(date '+%F %T')\",\"skip\":\"boot\",\"uptime\":$UP}" > "$OUT"
  exit 0
fi

# --- 检查 ---
ip_ok=false
ip -4 -o addr show dev "$LAN" 2>/dev/null | grep -q "$EXPECT_IP/" && ip_ok=true

ap_ok=false
if command -v iw >/dev/null 2>&1; then
  [ "$(iw dev "$LAN" info 2>/dev/null | awk '/type/{print $2}')" = "AP" ] && ap_ok=true
fi

ssh_ok=false
ss -lnt 2>/dev/null | grep -qE '[:.]22[[:space:]]' && ssh_ok=true

route_ok=false
ip route show default 2>/dev/null | grep -q '^default' && route_ok=true

net_ok=false
if [ "$route_ok" = true ]; then
  c=$(curl -s -m 4 -o /dev/null -w '%{http_code}' http://connect.rom.miui.com/generate_204 2>/dev/null)
  [ "$c" = "204" ] && net_ok=true
fi

stations=0
command -v iw >/dev/null 2>&1 && stations=$(iw dev "$LAN" station dump 2>/dev/null | grep -c '^Station')
rx=$(cat "/sys/class/net/$LAN/statistics/rx_bytes" 2>/dev/null || echo 0)
tx=$(cat "/sys/class/net/$LAN/statistics/tx_bytes" 2>/dev/null || echo 0)
LASTF="$STATE/last.txt"; prev_ts=0; prev_rx=0; prev_tx=0
[ -f "$LASTF" ] && read -r prev_ts prev_rx prev_tx < "$LASTF"
now=$(date +%s); echo "$now $rx $tx" > "$LASTF"
span=$(( now - ${prev_ts:-0} )); delta=0
[ "${prev_ts:-0}" -gt 0 ] && delta=$(( (rx + tx) - (prev_rx + prev_tx) ))

# --- 保险：有线 LAN 互访规则（nft 表在内存里，重启会丢；不依赖 systemd 单元）---
if [ -x /usr/local/bin/grayrouter-acct.sh ]; then
  nft list table inet gray_acct >/dev/null 2>&1 || /usr/local/bin/grayrouter-acct.sh apply >/dev/null 2>&1
fi
if [ -x /usr/local/bin/lan-usb.sh ]; then
  nft list table inet gray_lan2 >/dev/null 2>&1 || /usr/local/bin/lan-usb.sh rules >/dev/null 2>&1
fi

# --- 判定 ---
verdict=ok
[ "$ip_ok" = false ] && verdict=lan-down
[ "$verdict" = ok ] && [ "$ap_ok" = false ] && verdict=ap-down
[ "$verdict" = ok ] && [ "$ssh_ok" = false ] && verdict=ssh-down
[ "$verdict" = ok ] && [ "$route_ok" = false ] && verdict=no-route
[ "$verdict" = ok ] && [ "$net_ok" = false ] && verdict=no-internet
[ "$verdict" = ok ] && [ "$stations" -gt 0 ] && [ "${prev_ts:-0}" -gt 0 ] && [ "$span" -ge 180 ] && [ "$delta" -eq 0 ] && verdict=stalled

# --- 连续失败计数（假在线单独算，不参与升级）---
if [ "$verdict" = ok ]; then
  echo 0 > "$FAILS"
  fails=0
else
  fails=$(( $(cat "$FAILS" 2>/dev/null || echo 0) + 1 ))
  echo "$fails" > "$FAILS"
fi

acted=""
if [ "$MODE" = act ]; then
  case "$verdict" in
    lan-down|ap-down)
      log "[$verdict] 重启热点连接 $AP_CON（第 $fails 次）"
      nmcli connection up "$AP_CON" >/dev/null 2>&1 && acted="up-ap"
      ;;
    ssh-down)
      log "[ssh-down] 重启 sshd（第 $fails 次）"
      systemctl restart ssh >/dev/null 2>&1 || systemctl restart sshd >/dev/null 2>&1
      acted="restart-ssh"
      ;;
    no-route|no-internet)
      tsfile="$STATE/watch.rescue.ts"; last=$(cat "$tsfile" 2>/dev/null || echo 0)
      if [ $(( now - last )) -ge 600 ]; then
        was_on=0
        [ -f /etc/grayrouter/wanfail.env ] && grep -q '^ENABLE=1' /etc/grayrouter/wanfail.env && was_on=1
        log "[$verdict] 跑 rescue 自愈（第 $fails 次）"
        [ -x /usr/local/bin/grayrouter-rescue.sh ] && /usr/local/bin/grayrouter-rescue.sh >/dev/null 2>&1
        [ "$was_on" = 1 ] && /usr/local/bin/grayrouter-wanfail.sh set enable >/dev/null 2>&1
        echo "$now" > "$tsfile"
        acted="rescue"
      else
        acted="rescue-skipped"
      fi
      ;;
    stalled)
      if [ "$fails" -le 3 ]; then
        log "[stalled] 假在线（第 $fails 次），重启热点"
        nmcli connection up "$AP_CON" >/dev/null 2>&1 && acted="up-ap"
        echo "$now 0 0" > "$LASTF"
      fi
      ;;
  esac

  # 升级：连续 4 轮没修好 → 重启 NetworkManager
  if [ "$verdict" != ok ] && [ "$fails" -ge 4 ] && [ "$fails" -lt 6 ]; then
    log "[升级] 连续 $fails 轮异常，重启 NetworkManager"
    /usr/local/bin/grayrouter-nm-restart.sh >/dev/null 2>&1
    acted="$acted,restart-nm"
  fi
  # 再升级：连续 6 轮 → 回滚上一份配置快照（每小时最多一次）
  if [ "$verdict" != ok ] && [ "$fails" -ge 6 ]; then
    tsfile="$STATE/watch.restore.ts"; last=$(cat "$tsfile" 2>/dev/null || echo 0)
    if [ $(( now - last )) -ge 3600 ] && [ -x /usr/local/bin/grayrouter-snapshot.sh ]; then
      log "[升级] 连续 $fails 轮异常，回滚上一份快照"
      /usr/local/bin/grayrouter-snapshot.sh restore latest >/dev/null 2>&1
      echo "$now" > "$tsfile"
      acted="$acted,restore"
    fi
  fi
else
  [ "$verdict" != ok ] && log "[观察] $verdict（模式=observe，第 $fails 次）"
fi

ts=$(date '+%F %T')
cat > "$OUT.tmp" <<JSON
{"ts":"$ts","iface":"$LAN","ip_ok":$ip_ok,"ap_ok":$ap_ok,"ssh_ok":$ssh_ok,"route_ok":$route_ok,"net_ok":$net_ok,"stations":$stations,"span":$span,"delta":$delta,"verdict":"$verdict","mode":"$MODE","fails":$fails,"acted":"$acted"}
JSON
mv -f "$OUT.tmp" "$OUT" 2>/dev/null; chmod 644 "$OUT" 2>/dev/null
exit 0
