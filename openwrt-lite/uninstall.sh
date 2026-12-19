#!/bin/sh
# ============================================================
#  GrayRouter OpenWrt Lite 卸载脚本
#  用法（root）：sh uninstall.sh
#  不会卸载 libnetfilter-* 等系统依赖库，只移除本适配层文件与规则。
# ============================================================
set -eu

GR_ETC=/etc/grayrouter-owrt

[ "$(id -u)" = 0 ] || { echo "错误: 需要 root 权限" >&2; exit 1; }

if [ -f "$GR_ETC/mode" ] && [ "$(cat "$GR_ETC/mode")" = "router" ]; then
    echo "错误: 当前为 router 模式。请先执行 grayrouter-owrt router off 恢复 AP 后再卸载。" >&2
    exit 1
fi

if [ -x /usr/sbin/grayrouter-owrt ]; then
    /usr/sbin/grayrouter-owrt camo off >/dev/null 2>&1 || true
fi

if [ -x /etc/init.d/ua2f ]; then
    /etc/init.d/ua2f stop >/dev/null 2>&1 || true
    /etc/init.d/ua2f disable >/dev/null 2>&1 || true
fi
if [ -x /etc/init.d/grayrouter-owrt ]; then
    /etc/init.d/grayrouter-owrt stop >/dev/null 2>&1 || true
    /etc/init.d/grayrouter-owrt disable >/dev/null 2>&1 || true
fi
if [ -x /etc/init.d/grayrouter-srun ]; then
    /etc/init.d/grayrouter-srun stop >/dev/null 2>&1 || true
    /etc/init.d/grayrouter-srun disable >/dev/null 2>&1 || true
fi

rm -f /etc/init.d/ua2f /etc/init.d/grayrouter-owrt /etc/init.d/grayrouter-srun /usr/bin/ua2f /usr/sbin/grayrouter-owrt /etc/config/ua2f
rm -f /usr/lib/grayrouter-owrt/bitsrun.gz
rmdir /usr/lib/grayrouter-owrt 2>/dev/null || true

# 清理可能残留的 nft 表
for t in "inet ua2f" "ip grayrouter_ttl" "ip grayrouter_ipid" "ip grayrouter_ntp"; do
    nft delete table $t >/dev/null 2>&1 || true
done

# 如果当前没有开启 NTP 服务，确保 system.ntp.enable_server 不为 1
if [ -f /etc/config/system ] && [ "$(uci -q get system.ntp.enable_server 2>/dev/null || echo 0)" = "1" ]; then
    # 仅当仍在监听劫持留下的值且没有原始记录时，保守保持现状并提示
    echo "提示: system.ntp.enable_server 仍为 1；如不需要 OpenWrt 提供 NTP 服务可手动设回 0。"
fi

rm -rf "$GR_ETC"
rm -f /tmp/gr_guard_ok /tmp/gr_guard.pid /tmp/grayrouter-owrt-router.log /tmp/grayrouter-owrt-ap.log /tmp/grayrouter-owrt-ua2f.log
rm -f /tmp/.grayrouter-bitsrun /tmp/.grayrouter-srun.lock /tmp/grayrouter-srun.log /tmp/grayrouter-srun.last /tmp/grayrouter-srun-watch.log /tmp/grayrouter-srun-watch.log.tmp
rmdir /tmp/.grayrouter-srun.lock 2>/dev/null || true

echo "已卸载 GrayRouter OpenWrt Lite：程序文件（含 bitsrun 压缩包）、UA2F 配置、nft 伪装规则和状态目录已移除。"
echo "注意：$GR_ETC 已整体删除，其中的 srun.yaml（深澜账号密码）也已删除。"
echo "网络配置未改动；系统依赖库（libnetfilter-* 等）保留。"
