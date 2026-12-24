#!/usr/bin/env bash
# 重装「网络测速」：从最近的、确实含引擎的组件备份里恢复 engine.py + targets.json，并清掉关闭标志。
# （frameworks 在每次动作前也会做备份；卸载后那次备份不含引擎，所以要跳过它找更早的。）
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ID=speedtest
ETC=${GR_ETC:-/etc/grayrouter}
BK=${GR_VAR:-/var/lib/grayrouter}/comp-backup
if [ ! -f "$COMP_DIR/engine.py" ] || [ ! -f "$COMP_DIR/targets.json" ]; then
  found=""
  for b in $(ls -1t "$BK/$ID-"*.tar.gz 2>/dev/null); do
    if tar tzf "$b" 2>/dev/null | grep -qx "opt/grayrouter/components/$ID/engine.py"; then
      found=$b
      break
    fi
  done
  if [ -z "$found" ]; then
    echo "没找到含引擎的组件备份（$BK/$ID-*.tar.gz）；请回脚本包目录执行 sudo bash install.sh 重新铺装"
    exit 1
  fi
  tar xzf "$found" -C / "opt/grayrouter/components/$ID/engine.py" "opt/grayrouter/components/$ID/targets.json" || exit 1
fi
rm -f "$ETC/speedtest.off"
if [ ! -f "$COMP_DIR/engine.py" ] || [ ! -f "$COMP_DIR/targets.json" ]; then
  echo "重装失败：引擎或预设仍缺失"
  exit 1
fi
python3 -I - "$COMP_DIR/engine.py" <<'PY' || { echo "重装失败：引擎语法检查不通过"; exit 1; }
import sys
with open(sys.argv[1], "rb") as fh:
    compile(fh.read(), sys.argv[1], "exec")
PY
echo "测速组件引擎已恢复"
exit 0
