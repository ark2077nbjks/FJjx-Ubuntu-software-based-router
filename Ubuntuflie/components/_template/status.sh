#!/usr/bin/env bash
# 通用「按需工具型」组件模板：本目录改名成 components/<id> 即可直接用（id 取目录名，不用改脚本）。
# 约定：payload=组件本体（放到本目录下的 payload，文件或目录都行）；开关文件 /etc/grayrouter/<id>.off。
set -u
COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ID=$(basename "$COMP_DIR")
ETC=${GR_ETC:-/etc/grayrouter}
if [ -e "$COMP_DIR/payload" ]; then
  echo "INSTALLED=1"
  if [ -e "$ETC/$ID.off" ]; then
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
