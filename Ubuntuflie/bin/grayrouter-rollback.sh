#!/usr/bin/env bash
# 仅调用部署时安装的受信程序；不从面板可写目录加载代码。
set -eu
umask 077
exec python3 -I /opt/grayrouter/lib/scriptpack.py rollback "$@"
