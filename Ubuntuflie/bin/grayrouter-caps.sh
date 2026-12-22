#!/usr/bin/env bash
# ============================================================
#  grayrouter-caps.sh —— 能力发现（只读）
#    输出：CAPS_VERSION=1 / VERSION=<脚本包版本> / CAP=<ctl 命令名> 多行
#    命令清单直接从 grayrouter-ctl.sh 的 case 分支抓（无需再手改探针）
# ============================================================
set -uo pipefail
CTL=${GR_CTL_SCRIPT:-/usr/local/bin/grayrouter-ctl.sh}
VERF=${GR_VERSION_FILE:-/var/lib/grayrouter/VERSION}
echo "CAPS_VERSION=1"
echo "VERSION=$(head -1 "$VERF" 2>/dev/null)"
if [ -r "$CTL" ]; then
  grep -oE '^  [a-z][a-z0-9-]+\)' "$CTL" 2>/dev/null | tr -d ' )' | sort -u | sed 's/^/CAP=/'
fi
