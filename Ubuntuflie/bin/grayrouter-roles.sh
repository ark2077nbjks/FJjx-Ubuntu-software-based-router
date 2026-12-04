#!/usr/bin/env bash
# ============================================================
#  grayrouter-roles.sh —— 网口角色解析（WAN / LAN-AP）
#    get           输出当前角色（自动探测，或手动指定）
#    set auto      恢复自动
#    set <wan> <lan>  手动指定（写 /etc/grayrouter/roles.env，需 root）
# ============================================================
set -uo pipefail
CONF=${GR_ROLES_CONF:-/etc/grayrouter/roles.env}
MODE=auto; ROLE_WAN=""; ROLE_LAN=""
[ -f "$CONF" ] && . "$CONF" 2>/dev/null

valid_iface() {
  [[ "$1" =~ ^[A-Za-z0-9_.-]{1,64}$ ]] && [ -d "/sys/class/net/$1" ]
}

fail_roles() {
  echo "现象：无法确定 WAN 和 LAN 网口角色。" >&2
  echo "可能原因：没有可用默认路由，或没有检测到 AP/物理网口。" >&2
  echo "怎么解决：在 $CONF 中填写有效的 ROLE_WAN/ROLE_LAN，或接好网线并启动 AP 后重试。" >&2
}

# ---------- 自动探测 ----------
detect_wan() {
  local w
  w=$(ip -o -4 route show default 2>/dev/null | awk '{print $5; exit}')
  if valid_iface "${w:-}"; then echo "$w"; return; fi
  # 没有默认路由：取第一个「插了线的有线口」
  for i in /sys/class/net/*; do
    n=${i##*/}
    [ -e "$i/device" ] || continue
    [ -e "$i/wireless" ] && continue
    [ "$(cat "$i/carrier" 2>/dev/null)" = "1" ] && valid_iface "$n" && { echo "$n"; return; }
  done
}
detect_lan() {
  local n t cn wan_dev
  # 1) 真正的 AP 模式网口（注意 iw dev 输出带缩进）
  for n in $(iw dev 2>/dev/null | sed -n 's/^[[:space:]]*Interface //p'); do
    t=$(iw dev "$n" info 2>/dev/null | awk '/type/{print $2}')
    [ "$t" = "AP" ] && valid_iface "$n" && { echo "$n"; return; }
  done
  # 2) 已激活的共享连接：不依赖某个网段或接口名。
  if command -v nmcli >/dev/null 2>&1; then
    while IFS=: read -r cn n; do
      [ -n "$n" ] || continue
      case "$cn" in
        GrayRouter-LAN|LAN-*) valid_iface "$n" && { echo "$n"; return; } ;;
      esac
    done < <(nmcli -t -f NAME,DEVICE connection show --active 2>/dev/null)
  fi
  # 3) 没有活动连接时，取非默认路由的物理网口作为候选。
  wan_dev=$(ip -o -4 route show default 2>/dev/null | awk '{print $5; exit}')
  for i in /sys/class/net/*; do
    n=${i##*/}
    [ "$n" != "lo" ] || continue
    [ "$n" != "${wan_dev:-}" ] || continue
    [ -e "$i/device" ] || continue
    valid_iface "$n" && { echo "$n"; return; }
  done
}

WAN_AUTO=$(detect_wan); LAN_AUTO=$(detect_lan)
WAN=$WAN_AUTO; LAN=$LAN_AUTO
if [ "$MODE" = "manual" ]; then
  valid_iface "${ROLE_WAN:-}" && WAN=$ROLE_WAN || WAN=""
  valid_iface "${ROLE_LAN:-}" && LAN=$ROLE_LAN || LAN=""
fi

case "${1:-get}" in
  get)
    if ! valid_iface "${WAN:-}" || ! valid_iface "${LAN:-}"; then
      fail_roles
      exit 1
    fi
    echo "MODE=$MODE"
    echo "WAN_IF=$WAN"
    echo "LAN_IF=$LAN"
    echo "WAN_AUTO=$WAN_AUTO"
    echo "LAN_AUTO=$LAN_AUTO"
    # 候选网口：名字|有线/无线|插线(1/0)|AP/STA
    for i in /sys/class/net/*; do
      n=${i##*/}
      [ "$n" = "lo" ] && continue
      case "$n" in docker*|veth*|br-*|virbr*) continue ;; esac
      if [ -e "$i/wireless" ]; then kind=wifi; else kind=wired; fi
      car=$(cat "$i/carrier" 2>/dev/null || echo 0)
      [ "$kind" = "wifi" ] && car=1
      st=$(iw dev "$n" info 2>/dev/null | awk '/type/{print $2}')
      [ -z "$st" ] && st="-"
      ip4=$(ip -4 -o addr show dev "$n" 2>/dev/null | awk '{print $4; exit}')
      echo "IF=$n|$kind|$car|$st|${ip4:-}"
    done
    ;;
  set)
    want="${2:-auto}"
    [ "$(id -u)" -eq 0 ] || { echo "需要 root"; exit 1; }
    mkdir -p /etc/grayrouter
    if [ "$want" = "auto" ]; then
      printf 'MODE=auto\nROLE_WAN=""\nROLE_LAN=""\n' > "$CONF"
      echo "已恢复自动探测"
    else
      w="${2:-}"; l="${3:-}"
      valid_iface "$w" || { echo "没有这个网口：$w"; exit 2; }
      valid_iface "$l" || { echo "没有这个网口：$l"; exit 3; }
      [ "$w" != "$l" ] || { echo "WAN 和 LAN 不能使用同一个网口"; exit 4; }
      printf 'MODE=manual\nROLE_WAN="%s"\nROLE_LAN="%s"\n' "$w" "$l" > "$CONF"
      echo "已设为手动：WAN=$w LAN=$l"
    fi
    ;;
  *) echo "用法: $0 get | set auto | set <wan> <lan>"; exit 1 ;;
esac
