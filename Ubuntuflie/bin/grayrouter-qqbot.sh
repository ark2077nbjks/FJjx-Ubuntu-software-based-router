#!/usr/bin/env bash
# grayrouter-qqbot.sh —— QQBot 控制平面（AstrBot 容器 + NapCat OneBot 接线）
#   ctl 调用（root）：catalog/status/backends/diag/logs/backups/install/control/backup/restore/onebot-connect/onebot-disconnect/access-save/remove
#   SSH 直连（面板账号）：pull-image [后端] [tag]（不进 ctl 队列，最长约 10 分钟）
#   输出：单行 JSON 信封（schemaVersion/protocol/ok/code/msg/revision/data）
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
LIB="${GR_QQBOT_LIB:-$HERE/../lib/qqbot}"
exec /usr/bin/python3 "$LIB/cli.py" "$@"
