#!/usr/bin/env bash
# 重装：从最近的、确实含 payload 的组件备份恢复 payload（跳过卸载前那次不含 payload 的备份）。
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ID=$(basename "$COMP_DIR")
ETC=${GR_ETC:-/etc/grayrouter}
BK=${GR_VAR:-/var/lib/grayrouter}/comp-backup
if [ ! -e "$COMP_DIR/payload" ]; then
  found=""
  for b in $(ls -1t "$BK/$ID-"*.tar.gz 2>/dev/null); do
    if tar tzf "$b" 2>/dev/null | grep -qE "^opt/grayrouter/components/$ID/payload(/|$)"; then
      found=$b
      break
    fi
  done
  if [ -z "$found" ]; then
    echo "没找到含 payload 的组件备份（$BK/$ID-*.tar.gz）；请回脚本包目录执行 sudo bash install.sh 重新铺装"
    exit 1
  fi
  # 只解出 payload 相关条目（payload 文件本身，或 payload/ 目录下全部）
  members=$(tar tzf "$found" | grep -E "^opt/grayrouter/components/$ID/payload(/|$)")
  # shellcheck disable=SC2086
  tar xzf "$found" -C / $members || exit 1
fi
rm -f "$ETC/$ID.off"
if [ ! -e "$COMP_DIR/payload" ]; then
  echo "重装失败：payload 仍缺失"
  exit 1
fi
echo "组件 payload 已恢复：$ID"
exit 0
