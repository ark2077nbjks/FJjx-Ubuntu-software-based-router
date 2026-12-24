#!/usr/bin/env bash
# 关闭：写关闭标志文件。
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ID=$(basename "$COMP_DIR")
ETC=${GR_ETC:-/etc/grayrouter}
mkdir -p "$ETC"
: > "$ETC/$ID.off"
chmod 644 "$ETC/$ID.off" 2>/dev/null || true
echo "组件已关闭：$ID"
