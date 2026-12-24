#!/usr/bin/env bash
# 组件「网络测速」状态：按需工具型（无常驻进程）。
# 装好（engine.py + targets.json 都在）且没被开关关掉 → INSTALLED=1 / ENABLED=1 / RUNNING=1（可用）。
# 开关文件：/etc/grayrouter/speedtest.off 存在 = 已关闭。
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ETC=${GR_ETC:-/etc/grayrouter}
if [ -f "$COMP_DIR/engine.py" ] && [ -f "$COMP_DIR/targets.json" ]; then
  echo "INSTALLED=1"
  if [ -e "$ETC/speedtest.off" ]; then
    echo "ENABLED=0"
    echo "RUNNING=0"
  else
    echo "ENABLED=1"
    echo "RUNNING=1"
  fi
else
  echo "INSTALLED=0"
  echo "ENABLED=0"
  echo "RUNNING=0"
fi
echo "VER=1.0.0"
