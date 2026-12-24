#!/usr/bin/env bash
# 开启：删掉关闭标志文件。
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ID=$(basename "$COMP_DIR")
ETC=${GR_ETC:-/etc/grayrouter}
rm -f "$ETC/$ID.off"
echo "组件已开启：$ID"
