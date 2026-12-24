#!/usr/bin/env bash
# 卸载「网络测速」：结束正在跑的任务，删引擎/预设/运行时结果与开关标志。
# 动作脚本与清单保留 → 组件页显示「未安装」，点「重装」从组件备份恢复。
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ETC=${GR_ETC:-/etc/grayrouter}
VAR=${GR_VAR:-/var/lib/grayrouter}
STATE_DIR="$VAR/speedtest"
if [ -d "$STATE_DIR" ]; then
  for pf in "$STATE_DIR"/j*.pid; do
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
rm -f "$COMP_DIR/engine.py" "$COMP_DIR/targets.json"
rm -f "$ETC/speedtest.off"
echo "测速引擎已卸载（点重装可恢复）"
exit 0
