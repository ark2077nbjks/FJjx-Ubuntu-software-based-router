#!/usr/bin/env bash
# ------------------------------------------------------------
# 通用版：参数全部从 /etc/grayrouter/config.env 读取
# 可用环境变量覆盖，便于调试：GR_ETC=/tmp/x ./router-status.sh
# ------------------------------------------------------------
set -u
GR_ETC=${GR_ETC:-/etc/grayrouter}
GR_OPT=${GR_OPT:-/opt/grayrouter}
[ -r "$GR_ETC/config.env" ] && . "$GR_ETC/config.env"

TOPO=${TOPO:-A}
WAN_IF=${WAN_IF:-}
LAN_IF=${LAN_IF:-}
LAN_TYPE=${LAN_TYPE:-wifi-ap}
LAN_IP=${LAN_IP:-192.168.50.1}
SSID=${SSID:-Gray-Router}
LAN_CON=${LAN_CON:-GrayRouter-LAN}

# 网口角色：保留 config.env 覆盖，缺少时按自动探测
if [ -z "${WAN_IF:-}" ] || [ -z "${LAN_IF:-}" ]; then
  _roles=$(/usr/local/bin/grayrouter-roles.sh get 2>/dev/null || true)
  [ -z "${WAN_IF:-}" ] && WAN_IF=$(printf '%s\n' "$_roles" | sed -n 's/^WAN_IF=//p')
  [ -z "${LAN_IF:-}" ] && LAN_IF=$(printf '%s\n' "$_roles" | sed -n 's/^LAN_IF=//p')
fi
if [ -z "$LAN_IF" ]; then
  echo "现象：无法确定 LAN 网卡。可能原因：配置未填写 LAN_IF，且自动角色检测未找到 LAN 网卡。怎么解决：检查 /etc/grayrouter/config.env 或运行 grayrouter-roles.sh set 设置网卡角色。" >&2
  exit 1
fi

# 拉起软路由：LAN/AP + 转发
C_G=$'\033[32m'; C_R=$'\033[31m'; C_N=$'\033[0m'
[ "$(id -u)" -ne 0 ] && { echo "需要 root：sudo $0"; exit 2; }

echo "启动 $LAN_CON ..."
sysctl -q -w net.ipv4.ip_forward=1 || true
nmcli connection up "$LAN_CON" >/dev/null 2>&1 || { printf "${C_R}LAN 启动失败${C_N}\n"; exit 1; }
[ -r "$GR_ETC/ttl.nft" ] && nft -f "$GR_ETC/ttl.nft" 2>/dev/null || true
# 伪装层：服务拉起 + 引流规则
systemctl start ua3f >/dev/null 2>&1 || true
[ -x "$GR_OPT/bin/ua3f-rules.sh" ] && bash "$GR_OPT/bin/ua3f-rules.sh" apply >/dev/null 2>&1 || true
sleep 1
mkdir -p "$GR_ETC" 2>/dev/null || true
echo router > "$GR_ETC/boot-mode" 2>/dev/null || true
printf "${C_G}已启动${C_N}：$(ip -4 -br addr show "$LAN_IF" 2>/dev/null | awk '{print $3}')\n"
