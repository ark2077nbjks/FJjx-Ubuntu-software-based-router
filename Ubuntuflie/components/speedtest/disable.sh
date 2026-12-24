#!/usr/bin/env bash
# 关闭「网络测速」：写关闭标志文件（正在跑的任务不受影响，跑完照常出结果）。
set -u
ETC=${GR_ETC:-/etc/grayrouter}
mkdir -p "$ETC"
: > "$ETC/speedtest.off"
chmod 644 "$ETC/speedtest.off" 2>/dev/null || true
echo "测速组件已关闭"
