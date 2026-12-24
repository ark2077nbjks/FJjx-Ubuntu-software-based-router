#!/usr/bin/env bash
# 卸载：删 payload 与运行时目录（$VAR/<id>）；动作脚本与清单保留 → 组件页显示未安装，可重装恢复。
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ID=$(basename "$COMP_DIR")
ETC=${GR_ETC:-/etc/grayrouter}
VAR=${GR_VAR:-/var/lib/grayrouter}
STATE_DIR="$VAR/$ID"
if [ -d "$STATE_DIR" ]; then
  for pf in "$STATE_DIR"/*.pid; do
    [ -f "$pf" ] || continue
    pid=$(cat "$pf" 2>/dev/null || true)
    if [ -n "${pid:-}" ] && [[ $pid =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
      kill -TERM "$pid" 2>/dev/null || true
      sleep 0.1
      kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
    fi
  done
  sleep 0.2
  rm -rf "$STATE_DIR"
fi
rm -rf "$COMP_DIR/payload"
rm -f "$ETC/$ID.off"
echo "组件已卸载：$ID（点重装可恢复）"
exit 0
