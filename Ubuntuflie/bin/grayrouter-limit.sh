#!/usr/bin/env bash
# grayrouter-limit.sh —— 按设备 IPv4 分别限制 LAN 下载和上传。
# 下载在 LAN egress 按目的 IP 分类，上传从 LAN ingress 重定向到 IFB 后按源 IP 分类。
# 用法：list | set <IP> <down-kbit> <up-kbit> | del <IP> | clear | apply
set -u

CONF=/etc/grayrouter/limits.conf       # 每行：IP down-kbit up-kbit
IFB=gr-ifb0
WAN_IF=$(/usr/local/bin/grayrouter-roles.sh get 2>/dev/null | sed -n 's/^WAN_IF=//p')

need_root() { [ "$(id -u)" = "0" ] || { echo "需要 root：sudo bash $0 $*" >&2; exit 1; }; }

valid_ip() {
  local part
  local -a octets
  [[ "${1:-}" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
  IFS=. read -r -a octets <<< "$1"
  for part in "${octets[@]}"; do
    [ "$((10#$part))" -le 255 ] || return 1
  done
}

valid_kbit() {
  [[ "${1:-}" =~ ^[0-9]{1,6}$ ]] || return 1
  [ "$1" = "0" ] || [ "$1" -ge 64 ]
}

lan_ifs() {
  local name dev type method out=""
  while IFS=: read -r name dev type; do
    [ -n "${dev:-}" ] || continue
    [ "$dev" != "${WAN_IF:-}" ] || continue
    case "$type" in 802-11-wireless|802-3-ethernet|802-11-wireless-mesh) ;; *) continue ;; esac
    method=$(nmcli -g ipv4.method connection show "$name" 2>/dev/null | head -1)
    [ "$method" = "shared" ] && out="$out $dev"
  done < <(nmcli -t -f NAME,DEVICE,TYPE connection show --active 2>/dev/null)

  if [ -n "${out// /}" ]; then
    printf '%s\n' "$out" | tr ' ' '\n' | grep -v '^$' | sort -u
    return
  fi

  ip -4 -o addr show scope global 2>/dev/null \
    | awk '$4 ~ /^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)/ {print $2}' \
    | grep -vE '^(docker|veth|br-|lo)' \
    | grep -vx "${WAN_IF:-__none__}" \
    | sort -u
}

drop_all() {
  local ifc
  while IFS= read -r ifc; do
    [ -n "$ifc" ] || continue
    tc qdisc del dev "$ifc" root 2>/dev/null || true
    tc filter del dev "$ifc" parent ffff: pref 49152 2>/dev/null || true
  done < <(lan_ifs)
  tc qdisc del dev "$IFB" root 2>/dev/null || true
}

validate_conf() {
  local ip down up extra
  [ -r "$CONF" ] || return 0
  while read -r ip down up extra; do
    [ -n "${ip:-}" ] || continue
    if [ -z "${up:-}" ]; then up=0; fi
    valid_ip "$ip" && valid_kbit "${down:-}" && valid_kbit "$up" && [ -z "${extra:-}" ] || {
      echo "限速配置格式无效：$ip ${down:-} ${up:-}${extra:+ $extra}" >&2
      return 1
    }
  done < "$CONF"
}

do_list() {
  if [ ! -r "$CONF" ] || [ ! -s "$CONF" ]; then echo "没有限速规则"; return 0; fi
  validate_conf || return 1
  printf '%-16s %10s %10s\n' "IP" "下载kbit" "上传kbit"
  while read -r ip down up; do
    [ -n "${ip:-}" ] || continue
    printf '%-16s %10s %10s\n' "$ip" "$down" "${up:-0}"
  done < "$CONF"
}

do_clear() {
  drop_all
  mkdir -p "$(dirname "$CONF")"
  : > "$CONF"
  echo "已清除全部设备限速"
}

ensure_ifb() {
  modprobe ifb numifbs=1 2>/dev/null || modprobe ifb 2>/dev/null || true
  ip link show dev "$IFB" >/dev/null 2>&1 || ip link add "$IFB" type ifb || return 1
  ip link set dev "$IFB" up
}

do_apply() {
  local ifc ip down up idx down_idx=10 up_idx=10 has_down=0 has_up=0 added_down=0 added_up=0
  [ -r "$CONF" ] || { drop_all; echo "没有规则，已清空"; return 0; }
  validate_conf || return 1

  while read -r ip down up; do
    [ -n "${ip:-}" ] || continue
    [ -n "${up:-}" ] || up=0
    [ "$down" = "0" ] || has_down=1
    [ "$up" = "0" ] || has_up=1
  done < "$CONF"

  drop_all
  [ "$has_up" -eq 0 ] || ensure_ifb || { echo "创建上传整形接口 $IFB 失败" >&2; return 1; }

  if [ "$has_up" -eq 1 ]; then
    tc qdisc add dev "$IFB" root handle 2: htb default 99 || return 1
    tc class add dev "$IFB" parent 2: classid 2:99 htb rate 1000mbit ceil 1000mbit || return 1
  fi

  while IFS= read -r ifc; do
    [ -n "$ifc" ] || continue
    if [ "$has_down" -eq 1 ]; then
      tc qdisc add dev "$ifc" root handle 1: htb default 99 || { drop_all; echo "创建 $ifc 下载整形队列失败" >&2; return 1; }
      tc class add dev "$ifc" parent 1: classid 1:99 htb rate 1000mbit ceil 1000mbit || { drop_all; echo "创建 $ifc 默认下载类别失败" >&2; return 1; }
      down_idx=10
      while read -r ip down up; do
        [ -n "${ip:-}" ] || continue
        [ "$down" = "0" ] && continue
        tc class add dev "$ifc" parent 1: classid "1:$down_idx" htb rate "${down}kbit" ceil "${down}kbit" || { drop_all; echo "创建 $ip 下载类别失败" >&2; return 1; }
        tc filter add dev "$ifc" parent 1: protocol ip prio 1 u32 match ip dst "$ip/32" flowid "1:$down_idx" || { drop_all; echo "添加 $ip 下载分类失败" >&2; return 1; }
        down_idx=$((down_idx + 1)); added_down=$((added_down + 1))
      done < "$CONF"
    fi

    if [ "$has_up" -eq 1 ]; then
      tc qdisc add dev "$ifc" handle ffff: ingress 2>/dev/null ||
        tc qdisc show dev "$ifc" | grep -q 'qdisc ingress ffff:' || { drop_all; echo "创建 $ifc ingress 队列失败" >&2; return 1; }
      tc filter add dev "$ifc" parent ffff: protocol ip pref 49152 u32 match u32 0 0 \
        action mirred egress redirect dev "$IFB" || { drop_all; echo "重定向 $ifc 上传流量失败" >&2; return 1; }
    fi
  done < <(lan_ifs)

  if [ "$has_up" -eq 1 ]; then
    while read -r ip down up; do
      [ -n "${ip:-}" ] || continue
      [ -n "${up:-}" ] || up=0
      [ "$up" = "0" ] && continue
      tc class add dev "$IFB" parent 2: classid "2:$up_idx" htb rate "${up}kbit" ceil "${up}kbit" || { drop_all; echo "创建 $ip 上传类别失败" >&2; return 1; }
      tc filter add dev "$IFB" parent 2: protocol ip prio 1 u32 match ip src "$ip/32" flowid "2:$up_idx" || { drop_all; echo "添加 $ip 上传分类失败" >&2; return 1; }
      up_idx=$((up_idx + 1)); added_up=$((added_up + 1))
    done < "$CONF"
  fi

  echo "已应用：下载 $added_down 条、上传 $added_up 条（LAN：$(lan_ifs | tr '\n' ' ')）"
}

do_set() {
  local ip="${1:-}" down="${2:-}" up="${3:-}" tmp old_ip old_down old_up extra
  valid_ip "$ip" || { echo "IPv4 地址无效：$ip" >&2; return 2; }
  valid_kbit "$down" && valid_kbit "$up" || { echo "带宽需为 0 或 64 至 999999 kbit/s" >&2; return 2; }
  validate_conf || return 1

  mkdir -p "$(dirname "$CONF")"
  tmp=$(mktemp "${CONF}.XXXXXX") || return 1
  if [ -r "$CONF" ]; then
    while read -r old_ip old_down old_up extra; do
      [ -n "${old_ip:-}" ] || continue
      [ "$old_ip" = "$ip" ] && continue
      printf '%s %s %s\n' "$old_ip" "$old_down" "${old_up:-0}" >> "$tmp"
    done < "$CONF"
  fi
  printf '%s %s %s\n' "$ip" "$down" "$up" >> "$tmp"
  mv "$tmp" "$CONF" || { rm -f "$tmp"; return 1; }
  do_apply || return $?
  echo "已设置：$ip 下载 ${down}kbit、上传 ${up}kbit（0 表示该方向不限速，规则仍保留）"
}

do_del() {
  local ip="${1:-}" tmp old_ip down up extra
  valid_ip "$ip" || { echo "IPv4 地址无效：$ip" >&2; return 2; }
  [ -r "$CONF" ] || { echo "没有规则"; return 0; }
  validate_conf || return 1
  tmp=$(mktemp "${CONF}.XXXXXX") || return 1
  while read -r old_ip down up extra; do
    [ -n "${old_ip:-}" ] || continue
    [ "$old_ip" = "$ip" ] && continue
    printf '%s %s %s\n' "$old_ip" "$down" "${up:-0}" >> "$tmp"
  done < "$CONF"
  mv "$tmp" "$CONF" || { rm -f "$tmp"; return 1; }
  do_apply || return $?
  echo "已清除：$ip"
}

case "${1:-list}" in
  list) do_list ;;
  set) need_root; do_set "${2:-}" "${3:-}" "${4:-0}" ;;
  del) need_root; do_del "${2:-}" ;;
  clear) need_root; do_clear ;;
  apply) need_root; do_apply ;;
  *) echo "用法：$0 list|set <IP> <down-kbit> <up-kbit>|del <IP>|clear|apply"; exit 2 ;;
esac
