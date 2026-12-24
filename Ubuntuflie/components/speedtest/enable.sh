#!/usr/bin/env bash
# 开启「网络测速」：删掉关闭标志文件。
set -u
ETC=${GR_ETC:-/etc/grayrouter}
rm -f "$ETC/speedtest.off"
echo "测速组件已开启"
