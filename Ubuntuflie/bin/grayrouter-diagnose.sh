#!/usr/bin/env bash
# ============================================================
#  grayrouter-diagnose.sh —— 只读体检 / 日志查看（不碰网络、不写配置）
#    report          一键体检/诊断报告（纯文本）
#    sources         可用日志源：id|title|size_bytes|mtime
#    tail <id>       某源最后 200 行（id: file:<grayrouter-*.log> 或 unit:<unit>）
#  说明：全部本地只读；不做任何网络请求（不 curl / 不 ping）。
# ============================================================
set -uo pipefail

LOGDIR=${GR_LOG_DIR:-/var/log}
STATE=${GR_STATE:-/var/lib/grayrouter}
LIMIT=200

src_list() {
  local f n sz mt u
  for f in "$LOGDIR"/grayrouter-*.log; do
    [ -f "$f" ] || continue
    n=${f##*/}
    sz=$(stat -c %s "$f" 2>/dev/null || echo 0)
    mt=$(stat -c %y "$f" 2>/dev/null | cut -d. -f1)
    printf 'file:%s|%s|%s|%s\n' "$n" "$n" "$sz" "$mt"
  done
  if command -v systemctl >/dev/null 2>&1; then
    for u in $(systemctl list-unit-files --no-pager --no-legend 2>/dev/null | awk '{print $1}' | grep -E '^(grayrouter|ua3f)' | head -40); do
      case "$u" in *.service|*.timer|*.path) printf 'unit:%s|%s|0|journal\n' "$u" "$u" ;; esac
    done
  fi
}

do_report() {
  local u
  echo "== 基本信息"
  echo "TIME=$(date '+%F %T %Z')"
  echo "VERSION=$(head -1 "$STATE/VERSION" 2>/dev/null)"
  echo "HOST=$(hostname 2>/dev/null)"
  echo "KERNEL=$(uname -r 2>/dev/null)"
  echo "UPTIME_S=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
  echo "LOAD=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)"
  echo
  echo "== 网络（只读）"
  nmcli -t -f NAME,DEVICE,STATE connection show --active 2>/dev/null | head -12 | sed 's/^/CONN=/'
  ip route show default 2>/dev/null | head -2 | sed 's/^/ROUTE=/'
  grep -E '^nameserver' /etc/resolv.conf 2>/dev/null | head -3 | sed 's/^/DNS=/'
  echo
  echo "== 单元（is-active | is-enabled）"
  for u in $(systemctl list-unit-files --no-pager --no-legend 2>/dev/null | awk '{print $1}' | grep -E '^(grayrouter|ua3f)' | head -40); do
    printf 'UNIT=%s|%s|%s\n' "$u" "$(systemctl is-active "$u" 2>/dev/null | head -1)" "$(systemctl is-enabled "$u" 2>/dev/null | head -1)"
  done
  echo "FAILED=$(systemctl --failed --no-pager --no-legend 2>/dev/null | grep -c .)"
  echo
  echo "== 监听端口（前 30 行）"
  ss -lntup 2>/dev/null | head -30 || echo "（ss 不可用）"
  echo
  echo "== 防火墙表"
  nft list tables 2>/dev/null | head -12 || echo "（nft 不可用）"
  echo "UA3F_TPROXY_RULES=$(nft list table ip gray_ua3f 2>/dev/null | grep -c tproxy)"
  echo
  echo "== 组件（comp-list）"
  if [ -f /usr/local/bin/grayrouter-components.sh ]; then
    bash /usr/local/bin/grayrouter-components.sh list 2>/dev/null | head -20
  else
    echo "（无 grayrouter-components.sh）"
  fi
  echo
  echo "== 时间"
  echo "NOW=$(date '+%F %T')"
  echo "TIME_LAST=$(head -1 "$STATE/time.last" 2>/dev/null)"
  timedatectl show -p NTPSynchronized -p NTPService 2>/dev/null | sed 's/^/TD=/'
  echo
  echo "== 日志摘要（最后 5 行）"
  local n f
  for n in watch ctl audit; do
    f="$LOGDIR/grayrouter-$n.log"
    [ -f "$f" ] || continue
    echo "-- $n"
    tail -n 5 "$f" 2>/dev/null
  done
}

do_tail() {
  local id=${1:-} kind name f
  if ! [[ "$id" =~ ^(file|unit):[A-Za-z0-9@._-]{1,64}$ ]]; then
    echo "日志 id 不合法：${id:-（空）}"
    exit 65
  fi
  kind=${id%%:*}
  name=${id#*:}
  if [ "$kind" = file ]; then
    case "$name" in
      grayrouter-*.log) ;;
      *) echo "不认识的日志：$name"; exit 65 ;;
    esac
    f="$LOGDIR/$name"
    if [ ! -f "$f" ]; then echo "（没有这个日志：$name）"; exit 0; fi
    tail -n "$LIMIT" "$f" 2>/dev/null
  else
    if ! command -v journalctl >/dev/null 2>&1; then echo "（本机没有 journalctl）"; exit 0; fi
    journalctl -u "$name" -n "$LIMIT" --no-pager -o short-iso 2>/dev/null | tail -n "$LIMIT"
  fi
}

case "${1:-report}" in
  report)  do_report ;;
  sources) src_list ;;
  tail)    do_tail "${2:-}" ;;
  *) echo "用法：$0 report | sources | tail <id>"; exit 2 ;;
esac
