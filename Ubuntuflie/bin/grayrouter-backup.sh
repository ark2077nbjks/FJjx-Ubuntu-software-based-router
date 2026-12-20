#!/bin/bash
# ============================================================
#  grayrouter-backup.sh —— 导出配置备份（只读，不改任何设置）
#
#  用法：grayrouter-backup.sh [输出目录]
#  产物：grayrouter-backup-<时间>.tar.gz
#
#  打包内容：
#    /etc/grayrouter/*            模式标记、SQM/多WAN/角色配置
#    dnsmasq-shared.d/*           静态 DHCP 租约（有的话）
#    connections/*.txt            每个 NetworkManager 连接的完整参数
#    meta/*                       网卡、路由、整形状态、系统版本、单元清单
#
#  恢复：解包后把 etc-grayrouter 放回 /etc/grayrouter，连接参数按 txt 重建
# ============================================================
set -euo pipefail
umask 077
ROOT=${GR_RESTORE_ROOT:-}
DEST_DIR=${1:-${HOME:-/root}}
mkdir -p -- "$DEST_DIR"
TMP=$(mktemp -d)
PART=''
trap 'rm -rf -- "$TMP"; if [ -n "$PART" ]; then rm -f -- "$PART"; fi' EXIT
mkdir -p "$TMP/meta" "$TMP/connections"
for dir in etc/grayrouter etc/NetworkManager/dnsmasq-shared.d; do
  if [ -e "$ROOT/$dir" ] || [ -L "$ROOT/$dir" ]; then
    [ -d "$ROOT/$dir" ] && [ ! -L "$ROOT/$dir" ] || exit 1
    name=${dir##*/}; [ "$name" != grayrouter ] || name=etc-grayrouter
    cp -a -- "$ROOT/$dir" "$TMP/$name"
    diff -qr -- "$ROOT/$dir" "$TMP/$name" >/dev/null
  fi
done
if [ -z "$ROOT" ]; then
  # 3) NetworkManager 连接（纯文本，便于人工核对）
  nmcli -t -f NAME connection show 2>/dev/null | while IFS= read -r c; do
    [ -z "$c" ] && continue
    safe=$(printf '%s' "$c" | tr '/ ' '__')
    nmcli connection show "$c" > "$TMP/connections/$safe.txt" 2>/dev/null
  done

  # 4) 运行态快照（只读）
  ip -br addr    > "$TMP/meta/ip.txt"    2>/dev/null
  ip route       > "$TMP/meta/route.txt" 2>/dev/null
  uname -a       > "$TMP/meta/uname.txt" 2>/dev/null
  cat /etc/os-release >> "$TMP/meta/uname.txt" 2>/dev/null
  systemctl list-units 'grayrouter*' --all --no-pager > "$TMP/meta/units.txt" 2>/dev/null
  bash /usr/local/bin/grayrouter-sqm.sh status > "$TMP/meta/sqm.txt" 2>/dev/null || true
  bash /usr/local/bin/grayrouter-wanfail.sh get > "$TMP/meta/wanfail.txt" 2>/dev/null || true

fi
PART=$(mktemp "$DEST_DIR/.grayrouter-backup.XXXXXX")
OUT="$DEST_DIR/grayrouter-backup-$(date +%Y%m%d_%H%M%S)-$(basename "$PART" | cut -d. -f3).tar.gz"
tar czf "$PART" -C "$TMP" .
tar tzf "$PART" >/dev/null
chmod 600 "$PART"
mv -T -- "$PART" "$OUT"
PART=''
echo "$OUT"
