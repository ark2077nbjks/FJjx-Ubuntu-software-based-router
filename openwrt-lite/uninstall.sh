#!/bin/sh
# ============================================================
#  GrayRouter OpenWrt Lite 组件卸载脚本（v0.6.3）
#  用法（root）：
#    sh uninstall.sh                               # 整体卸载（等同 --component all）
#    sh uninstall.sh --component camo              # 只卸载伪装组件（UA2F/规则）
#    sh uninstall.sh --component srun              # 只卸载深澜认证组件（保留账号配置）
#    sh uninstall.sh --component srun --purge-config   # 同时删除 srun.yaml 账号密码
#    sh uninstall.sh --component base              # 只卸载基础组件（需先卸 camo/srun）
#    sh uninstall.sh --component all --purge-config    # 整体卸载并删除配置目录
#  其他选项：
#    --yes          不回问（保留给自动化调用，本脚本本身不交互提问）
#    --force-all    总控脚本缺失/过旧时，仍按“全部组件”强制清理残留文件
#
#  说明：卸载会停用对应服务、移除程序文件与规则；不会卸载 libnetfilter-* 等
#        系统依赖库，也不会改动网络/IP/Wi-Fi 配置。当前 router 模式下整体卸载
#        （all/base）会被拒绝，请先 grayrouter-owrt router off 恢复 AP。
# ============================================================
set -eu

GR_ETC=/etc/grayrouter-owrt
COMPONENT=all
PURGE=0
FORCE_ALL=0

usage() {
    cat <<'EOF'
用法: sh uninstall.sh [--component all|camo|srun|base] [--purge-config] [--yes] [--force-all]

  --component X    卸载哪些组件（默认 all）：
                     all   全部卸载（伪装 + 深澜 + 基础）
                     camo  只卸载伪装组件（UA2F、UA2F 服务/配置、4 张伪装 nft 表）
                     srun  只卸载深澜认证组件（bitsrun 压缩程序、值守服务、运行日志）
                     base  只卸载基础组件（总控脚本、开机规则服务、默认配置）
  --purge-config   卸载 srun / all 时同时删除 /etc/grayrouter-owrt/srun.yaml（含账号密码）
                   默认保留 srun.yaml，方便以后重装组件后直接使用
  --yes            不询问（供自动化/组件管理器调用）
  --force-all      总控脚本不在或版本过旧时，强制按全部组件清理残留
  -h, --help       显示本帮助
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --component)
            [ $# -ge 2 ] || { echo "错误: --component 需要参数" >&2; exit 2; }
            COMPONENT=$2; shift 2 ;;
        --component=*)
            COMPONENT=${1#*=}; shift ;;
        --purge-config) PURGE=1; shift ;;
        --yes|-y) shift ;;
        --force-all) FORCE_ALL=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "错误: 未知参数: $1" >&2; usage >&2; exit 2 ;;
    esac
done

case "$COMPONENT" in
    all|camo|srun|base) ;;
    *) echo "错误: --component 只支持 all|camo|srun|base（当前: $COMPONENT）" >&2; exit 2 ;;
esac

[ "$(id -u)" = 0 ] || { echo "错误: 需要 root 权限" >&2; exit 1; }

# ---------- 优先使用路由器上的总控脚本（0.3.0+ 支持组件卸载） ----------
if [ -x /usr/sbin/grayrouter-owrt ] && /usr/sbin/grayrouter-owrt help 2>&1 | grep -q 'component status'; then
    if [ "$PURGE" -eq 1 ]; then
        exec /usr/sbin/grayrouter-owrt component remove "$COMPONENT" --purge-config
    else
        exec /usr/sbin/grayrouter-owrt component remove "$COMPONENT"
    fi
fi

# ---------- 兜底：总控脚本不存在（异常情况）或版本过旧 ----------
if [ "$COMPONENT" != "all" ] && [ "$FORCE_ALL" -ne 1 ]; then
    echo "错误: 路由器上的 grayrouter-owrt 总控不存在或版本过旧（不支持组件管理）。" >&2
    echo "      请先用当前安装包执行 sh install.sh 更新，再卸载指定组件；" >&2
    echo "      或加 --force-all 强制清理全部残留文件。" >&2
    exit 1
fi

[ -f /etc/openwrt_release ] || { echo "错误: 未检测到 OpenWrt" >&2; exit 1; }
if [ -d "$GR_ETC" ] && [ -f "$GR_ETC/mode" ] && [ "$(cat "$GR_ETC/mode")" = "router" ]; then
    echo "错误: 当前为 router 模式。请先执行 grayrouter-owrt router off 恢复 AP 后再卸载。" >&2
    exit 1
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

# 恢复 NTP 服务开关（若之前记录过原值）
if [ -f "$GR_ETC/ntp_server.orig" ]; then
    ntp_restore=$(cat "$GR_ETC/ntp_server.orig" 2>/dev/null || echo 0)
    case "$ntp_restore" in 0|1) ;; *) ntp_restore=0 ;; esac
    uci -q set system.ntp.enable_server="$ntp_restore" 2>/dev/null || true
    uci -q commit system 2>/dev/null || true
    [ -x /etc/init.d/sysntpd ] && /etc/init.d/sysntpd restart >/dev/null 2>&1 || true
fi

rm -f /tmp/gr_guard_ok /tmp/gr_guard.pid /tmp/grayrouter-owrt-router.log /tmp/grayrouter-owrt-ap.log /tmp/grayrouter-owrt-ua2f.log
rm -f /tmp/.grayrouter-bitsrun /tmp/grayrouter-srun.log /tmp/grayrouter-srun.last /tmp/grayrouter-srun-watch.log /tmp/grayrouter-srun-watch.log.tmp
rmdir /tmp/.grayrouter-srun.lock 2>/dev/null || true

if [ "$PURGE" -eq 1 ]; then
    rm -f /lib/upgrade/keep.d/grayrouter-owrt
    rm -rf "$GR_ETC"
    echo "已卸载 GrayRouter OpenWrt Lite 全部组件，并删除配置目录 $GR_ETC（含 srun.yaml 账号密码）。"
else
    rm -f "$GR_ETC/config" "$GR_ETC/camo_enabled" "$GR_ETC/ntp_server.orig" "$GR_ETC/mode" "$GR_ETC/srun_auto" "$GR_ETC/version" "$GR_ETC/manifest.sha256"
    if [ -f "$GR_ETC/srun.yaml" ]; then
        echo "注意：保留了深澜账号配置 $GR_ETC/srun.yaml（含密码，权限 600）。如需删除请加 --purge-config。"
    fi
    echo "已卸载 GrayRouter OpenWrt Lite 全部组件（程序文件、UA2F 配置、nft 伪装规则）。"
fi
echo "网络配置未改动；系统依赖库（libnetfilter-* 等）保留。"
