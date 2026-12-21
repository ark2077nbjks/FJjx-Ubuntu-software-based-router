#!/usr/bin/env bash
# ============================================================
#  grayrouter-nm-restart.sh —— 安全重启 NetworkManager
#    起因：NetworkManager 停的时候偶尔不回收 shared 连接的 dnsmasq 子进程
#          （systemd 记 "Unit process … (dnsmasq) remains running after unit stopped"），
#          残留占着 53 端口 → 新 NM 的 dnsmasq bind 失败 → shared 连接 activating/failed 死循环。
#    做法：stop NM → 清掉 NM 风格（--conf-file=/dev/null）的 dnsmasq 残留 → start NM。
# ============================================================
set -uo pipefail
LOG=/var/log/grayrouter-nm-restart.log
say() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null || true; }
PAT='^/usr/sbin/dnsmasq .*--conf-file=/dev/null'

if [ "$(id -u)" -ne 0 ]; then echo "需要 root" >&2; exit 1; fi

say "stop NetworkManager"
systemctl stop NetworkManager

# 清 NM 起的 dnsmasq 残留（没有就跳过）；最多等 3 秒
i=0
while [ "$i" -lt 3 ] && pgrep -f "$PAT" >/dev/null 2>&1; do
  say "reap leftover dnsmasq: $(pgrep -f "$PAT" | tr '\n' ' ')"
  pkill -f "$PAT" 2>/dev/null || true
  sleep 1
  i=$((i+1))
done

say "start NetworkManager"
systemctl start NetworkManager
rc=$?
say "done rc=$rc"
exit $rc
