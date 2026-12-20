#!/bin/sh
# ============================================================
#  GrayRouter OpenWrt Lite 组件安装脚本（v0.6.6）
#  适用：OpenWrt 25.12+（apk）及其他标准 OpenWrt（opkg 仅核心组件通用）
#        核心组件（base）不挑硬件；伪装/深澜二进制目前仅支持 mipsel 架构
#        R4AC（小米 4A 百兆版 / mipsel_24kc / OpenWrt 25.12.6）为完整验证平台
#  用法：把整个 openwrt-lite 目录传到路由器，以 root 执行
#        sh install.sh [--component all|camo|srun|base]
#
#  组件划分：
#    base  基础组件：总控脚本 grayrouter-owrt、开机规则服务、默认配置
#    camo  伪装组件：UA2F 程序与服务（搭配总控的 TTL/IPID/NTP 规则）
#    srun  深澜认证组件：bitsrun 压缩程序、值守服务、srun.yaml 配置模板
#    all   全部组件（默认，等同原完整安装）
#  camo / srun 依赖 base，安装时会自动一并安装 base。
# ============================================================
set -eu

BASE_DIR=$(cd "$(dirname "$0")" && pwd)
FILES="$BASE_DIR/files"
DEPS="$BASE_DIR/deps"
VERSION=unknown
if [ -f "$BASE_DIR/VERSION" ]; then
    VERSION=$(tr -d ' \t\r\n' < "$BASE_DIR/VERSION")
fi
GR_ETC=/etc/grayrouter-owrt
GR_VERSION_FILE=$GR_ETC/version
COMPONENT=all
WANT_DEPS=0
FORCE_ARCH=0

usage() {
    cat <<'EOF'
用法: sh install.sh [--component all|camo|srun|base] [--install-deps] [--force-arch]

  --component X   安装哪些组件（默认 all）：
                    all   基础 + 伪装 + 深澜认证（默认，等同原完整安装）
                    camo  伪装组件（UA2F + TTL/IPID/NTP 规则）；自动带上基础组件
                    srun  深澜认证组件（bitsrun + 值守服务 + 配置模板）；自动带上基础组件
                    base  仅基础组件（总控脚本、开机规则服务、默认配置）
  --install-deps  缺少 UA2F 依赖库时，用 deps/*.apk 离线安装（仅 apk 系统且匹配架构/内核）
  --force-arch    跳过架构检查（替换了 ua2f / bitsrun 二进制时使用）
  -h, --help      显示本帮助

安装只写入程序文件和默认配置，不会自动开启伪装层或改动网络。
已存在的 config / srun.yaml 会保留；被覆盖的旧文件备份到
/etc/grayrouter-owrt/backup-install-<时间>/（只保留最近 1 份）。
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --component)
            [ $# -ge 2 ] || { echo "错误: --component 需要参数" >&2; exit 2; }
            COMPONENT=$2; shift 2 ;;
        --component=*)
            COMPONENT=${1#*=}; shift ;;
        --install-deps) WANT_DEPS=1; shift ;;
        --force-arch) FORCE_ARCH=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数: $1" >&2; usage >&2; exit 2 ;;
    esac
done

case "$COMPONENT" in
    all|camo|srun|base) ;;
    *) echo "错误: --component 只支持 all|camo|srun|base（当前: $COMPONENT）" >&2; exit 2 ;;
esac

WANT_BASE=0; WANT_CAMO=0; WANT_SRUN=0
case "$COMPONENT" in
    all)  WANT_BASE=1; WANT_CAMO=1; WANT_SRUN=1 ;;
    camo) WANT_BASE=1; WANT_CAMO=1 ;;
    srun) WANT_BASE=1; WANT_SRUN=1 ;;
    base) WANT_BASE=1 ;;
esac

[ "$(id -u)" = 0 ] || { echo "错误: 需要 root 权限" >&2; exit 1; }
[ -f /etc/openwrt_release ] || { echo "错误: 未检测到 OpenWrt（缺少 /etc/openwrt_release）" >&2; exit 1; }
[ -d "$FILES" ] || { echo "错误: 找不到 $FILES（请完整解包 openwrt-lite 后运行）" >&2; exit 1; }

# 读取架构
ARCH=$(sed -n "s/^DISTRIB_ARCH='\([^']*\)'/\1/p" /etc/openwrt_release | head -1)
[ -n "${ARCH:-}" ] || ARCH=unknown

if [ "$FORCE_ARCH" -ne 1 ]; then
    if [ "$WANT_CAMO" -eq 1 ] && [ "$ARCH" != "mipsel_24kc" ]; then
        if [ "$COMPONENT" = "all" ]; then
            echo "提示: 当前架构 $ARCH 不支持伪装组件（内置 UA2F 仅 mipsel_24kc），已跳过伪装组件。"
            WANT_CAMO=0
        else
            echo "错误: 伪装组件内置 UA2F 二进制仅支持 mipsel_24kc（当前架构: $ARCH）。" >&2
            echo "      其他架构请替换 files/usr/bin/ua2f 后加 --force-arch，或只安装核心/深澜组件。" >&2
            exit 1
        fi
    fi
    if [ "$WANT_SRUN" -eq 1 ]; then
        case "$ARCH" in
            mipsel*) ;;
            *)
                if [ "$COMPONENT" = "all" ]; then
                    echo "提示: 当前架构 $ARCH 不支持深澜认证组件（内置 bitsrun 仅 mipsel），已跳过深澜组件。"
                    WANT_SRUN=0
                else
                    echo "错误: 深澜认证组件内置 bitsrun 二进制仅支持 mipsel 架构（当前架构: $ARCH）。" >&2
                    echo "      其他架构请替换 files/usr/lib/grayrouter-owrt/bitsrun.gz 后加 --force-arch。" >&2
                    exit 1
                fi ;;
        esac
    fi
fi

has_lib() {
    # 在 /lib 与 /usr/lib 下按通配前缀查找（兼容不同 libuci ABI 版本号与目录布局）
    for d in /lib /usr/lib; do
        for f in "$d/$1"*; do
            [ -e "$f" ] && return 0
        done
    done
    return 1
}

check_libs() {
    missing=""
    for lib in libc.so libgcc_s.so.1 libatomic.so.1 libuci.so libmnl.so.0 libnetfilter_conntrack.so.3 libnetfilter_queue.so.1 libnfnetlink.so.0; do
        has_lib "$lib" || missing="$missing $lib"
    done
    [ -z "$missing" ]
}

if [ "$WANT_CAMO" -eq 1 ] && ! check_libs; then
    if [ "$WANT_DEPS" -eq 1 ] && [ -d "$DEPS" ]; then
        if command -v apk >/dev/null 2>&1; then
            echo "检测到伪装组件依赖库缺失，尝试离线安装 deps/*.apk ..."
            # 一次传入全部 apk，让 apk 同时解析相互依赖
            if ! apk add --no-network --allow-untrusted "$DEPS"/*.apk; then
                echo "错误: 离线安装失败（可能是内核/架构不匹配或空间不足）。" >&2
                echo "      请按当前 OpenWrt 版本从官方源安装依赖后重试：" >&2
                echo "      apk add kmod-nf-conntrack-netlink libnetfilter-queue1 libnetfilter-conntrack3 libnfnetlink0 libatomic1" >&2
                echo "      或只安装核心/深澜组件。" >&2
                exit 1
            fi
        elif command -v opkg >/dev/null 2>&1; then
            echo "错误: 检测到 opkg 系统（OpenWrt 24.10 及更早），deps/ 仅提供 apk 离线包。" >&2
            echo "      请先执行: opkg update && opkg install kmod-nf-conntrack-netlink libnetfilter-queue1 libnetfilter-conntrack3 libnfnetlink0 libatomic1" >&2
            echo "      安装依赖后再重试（或去掉 --install-deps 自行确认依赖已装好）。" >&2
            exit 1
        else
            echo "错误: 未找到 apk/opkg 包管理器，无法自动安装依赖。" >&2
            exit 1
        fi
    fi
    if ! check_libs; then
        check_libs || true
        echo "错误: 缺少伪装组件（UA2F）运行所需依赖库:$missing" >&2
        echo "      请先安装 libnetfilter-queue1 libnetfilter-conntrack3 libnfnetlink0" >&2
        echo "      以及 libatomic1。" >&2
        echo "      可运行 sh install.sh --component camo --install-deps 尝试离线安装。" >&2
        exit 1
    fi
fi

# overlay 剩余空间提示（不足时只警告，不中断安装）
NEED_KB=0
[ "$WANT_BASE" -eq 1 ] && NEED_KB=$((NEED_KB + 100))
[ "$WANT_CAMO" -eq 1 ] && NEED_KB=$((NEED_KB + 800))
[ "$WANT_SRUN" -eq 1 ] && NEED_KB=$((NEED_KB + 3100))
if [ -d /overlay ]; then
    AVAIL_KB=$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')
    case "$AVAIL_KB" in ''|*[!0-9]*) AVAIL_KB=0 ;; esac
    if [ "$AVAIL_KB" -gt 0 ] && [ "$AVAIL_KB" -lt "$NEED_KB" ]; then
        echo "警告: overlay 剩余约 $((AVAIL_KB / 1024)) MB，本次安装约需 $((NEED_KB / 1024)) MB，可能空间不足。" >&2
        echo "      可先卸载不用的组件，或清理旧备份后再试。" >&2
    fi
fi

# 校验待安装组件的源文件
[ "$WANT_BASE" -eq 1 ] && {
    [ -f "$FILES/usr/sbin/grayrouter-owrt" ] || { echo "错误: 缺少 files/usr/sbin/grayrouter-owrt" >&2; exit 1; }
    [ -f "$FILES/etc/init.d/grayrouter-owrt" ] || { echo "错误: 缺少 files/etc/init.d/grayrouter-owrt" >&2; exit 1; }
}
[ "$WANT_CAMO" -eq 1 ] && {
    [ -f "$FILES/usr/bin/ua2f" ] || { echo "错误: 缺少 files/usr/bin/ua2f" >&2; exit 1; }
    [ -f "$FILES/etc/init.d/ua2f" ] || { echo "错误: 缺少 files/etc/init.d/ua2f" >&2; exit 1; }
}
[ "$WANT_SRUN" -eq 1 ] && {
    [ -f "$FILES/usr/lib/grayrouter-owrt/bitsrun.gz" ] || { echo "错误: 缺少 files/usr/lib/grayrouter-owrt/bitsrun.gz" >&2; exit 1; }
    [ -f "$FILES/etc/init.d/grayrouter-srun" ] || { echo "错误: 缺少 files/etc/init.d/grayrouter-srun" >&2; exit 1; }
}

# 备份已有文件（仅首次覆盖前）
ts=$(date '+%Y%m%d-%H%M%S')
BKP="$GR_ETC/backup-install-$ts"
BACKUP_LIST=""
[ "$WANT_BASE" -eq 1 ] && BACKUP_LIST="$BACKUP_LIST /etc/init.d/grayrouter-owrt /usr/sbin/grayrouter-owrt $GR_ETC/config $GR_ETC/version"
[ "$WANT_CAMO" -eq 1 ] && BACKUP_LIST="$BACKUP_LIST /usr/bin/ua2f /etc/init.d/ua2f"
[ "$WANT_SRUN" -eq 1 ] && BACKUP_LIST="$BACKUP_LIST /etc/init.d/grayrouter-srun $GR_ETC/srun.yaml"
for p in $BACKUP_LIST; do
    if [ -f "$p" ]; then
        mkdir -p "$BKP"
        cp "$p" "$BKP/$(echo "$p" | tr '/' '_')"
        echo "已备份: $p -> $BKP/"
    fi
done
# 只保留最近 1 份安装备份，避免小容量 overlay 被反复部署占满
set -- "$GR_ETC"/backup-install-*
if [ -d "$1" ] && [ $# -gt 1 ]; then
    n=$(($# - 1))
    while [ "$n" -gt 0 ]; do
        rm -rf "$1"
        shift
        n=$((n - 1))
    done
fi

mkdir -p /etc/init.d /usr/sbin "$GR_ETC"

# ---------- 基础组件 ----------
if [ "$WANT_BASE" -eq 1 ]; then
    cp "$FILES/usr/sbin/grayrouter-owrt" /usr/sbin/grayrouter-owrt
    chmod 0755 /usr/sbin/grayrouter-owrt
    cp "$FILES/etc/init.d/grayrouter-owrt" /etc/init.d/grayrouter-owrt
    chmod 0755 /etc/init.d/grayrouter-owrt

    if [ -f "$GR_ETC/config" ]; then
        echo "保留已有配置: $GR_ETC/config"
    else
        cp "$FILES/etc/grayrouter-owrt/config" "$GR_ETC/config"
        chmod 0600 "$GR_ETC/config"
        echo "已写入默认配置: $GR_ETC/config"
    fi

    # 记录路由器端程序版本（供组件管理器判断能否更新）
    printf '%s\n' "$VERSION" > "$GR_VERSION_FILE"
    chmod 0644 "$GR_VERSION_FILE"
    echo "程序版本: $VERSION（已写入 $GR_VERSION_FILE）"
fi

# ---------- 伪装组件 ----------
if [ "$WANT_CAMO" -eq 1 ]; then
    mkdir -p /usr/bin
    cp "$FILES/usr/bin/ua2f" /usr/bin/ua2f
    chmod 0755 /usr/bin/ua2f
    cp "$FILES/etc/init.d/ua2f" /etc/init.d/ua2f
    chmod 0755 /etc/init.d/ua2f
fi

# ---------- 深澜认证组件 ----------
# bitsrun 解压后 9.4MB 超过 R4AC 的 overlay 容量，故以 3.1MB 压缩包存放，
# srun login/auto 时临时解压到 /tmp 执行，用完即删。
if [ "$WANT_SRUN" -eq 1 ]; then
    mkdir -p /usr/lib/grayrouter-owrt
    cp "$FILES/usr/lib/grayrouter-owrt/bitsrun.gz" /usr/lib/grayrouter-owrt/bitsrun.gz
    chmod 0644 /usr/lib/grayrouter-owrt/bitsrun.gz
    cp "$FILES/etc/init.d/grayrouter-srun" /etc/init.d/grayrouter-srun
    chmod 0755 /etc/init.d/grayrouter-srun

    if [ -f "$GR_ETC/srun.yaml" ]; then
        chmod 0600 "$GR_ETC/srun.yaml"
        echo "保留已有深澜配置: $GR_ETC/srun.yaml"
    else
        cp "$FILES/etc/grayrouter-owrt/srun.yaml" "$GR_ETC/srun.yaml"
        chmod 0600 "$GR_ETC/srun.yaml"
        echo "已写入深澜配置模板: $GR_ETC/srun.yaml（需填入学校门户/账号/密码）"
    fi
fi

# ---------- sysupgrade 保留清单 + 程序文件校验清单（0.5.0） ----------
# sysupgrade 时 OpenWrt 会保留 /lib/upgrade/keep.d/grayrouter-owrt 列出的路径
if [ "$WANT_BASE" -eq 1 ]; then
    mkdir -p /lib/upgrade/keep.d
    cat > /lib/upgrade/keep.d/grayrouter-owrt <<'KEEPEOF'
/etc/grayrouter-owrt/
/etc/config/ua2f
KEEPEOF
    chmod 0644 /lib/upgrade/keep.d/grayrouter-owrt
    echo "已写入 sysupgrade 保留清单: /lib/upgrade/keep.d/grayrouter-owrt"
fi
MANIFEST="$GR_ETC/manifest.sha256"
if command -v sha256sum >/dev/null 2>&1; then
    : > "$MANIFEST.tmp"
    for f in /usr/sbin/grayrouter-owrt /etc/init.d/grayrouter-owrt /usr/bin/ua2f /etc/init.d/ua2f /usr/lib/grayrouter-owrt/bitsrun.gz /etc/init.d/grayrouter-srun; do
        [ -f "$f" ] && sha256sum "$f" >> "$MANIFEST.tmp" || true
    done
    if [ -s "$MANIFEST.tmp" ]; then
        mv -f "$MANIFEST.tmp" "$MANIFEST"
        chmod 0644 "$MANIFEST"
    else
        rm -f "$MANIFEST.tmp"
    fi
fi

cat <<EOF

安装完成（组件: $COMPONENT，版本: $VERSION，架构 $ARCH）。
EOF
if [ "$WANT_BASE" -eq 1 ]; then
    cat <<EOF
  [基础组件]
    总控脚本      : /usr/sbin/grayrouter-owrt
    开机规则服务  : /etc/init.d/grayrouter-owrt（camo on 后开机恢复 TTL/IPID/NTP 规则）
    配置          : $GR_ETC/config
EOF
fi
if [ "$WANT_CAMO" -eq 1 ]; then
    cat <<EOF
  [伪装组件]
    UA2F 二进制   : /usr/bin/ua2f
    UA2F 服务     : /etc/init.d/ua2f（当前不随开机自启，camo on 时才启用）
EOF
fi
if [ "$WANT_SRUN" -eq 1 ]; then
    cat <<EOF
  [深澜认证组件]
    深澜认证程序  : /usr/lib/grayrouter-owrt/bitsrun.gz（压缩存储，用时解压到 /tmp）
    深澜值守服务  : /etc/init.d/grayrouter-srun（srun auto on 后才启用）
    深澜配置      : $GR_ETC/srun.yaml（权限 600，含校园网密码，勿外传）
EOF
fi
cat <<EOF

下一步（均需 root）：
  grayrouter-owrt status       查看整体状态（含组件与深澜状态）
  grayrouter-owrt component status  查看组件安装/运行状态（中文）
EOF
if [ "$WANT_CAMO" -eq 1 ]; then
    cat <<EOF
  grayrouter-owrt camo on      开启伪装层（UA2F + TTL 128 + 随机 IPID + NTP 服务器/123 劫持）
  grayrouter-owrt camo status  查看伪装层
EOF
fi
cat <<EOF
  grayrouter-owrt router on    切到路由模式（会改 LAN 为 192.168.168.1，180 秒内需 confirm）
EOF
if [ "$WANT_SRUN" -eq 1 ]; then
    cat <<EOF
  # router 模式且 WAN 接入校园网后，编辑 $GR_ETC/srun.yaml 或双击电脑上的组件管理器填账号：
  grayrouter-owrt srun login   手动认证一次
  grayrouter-owrt srun auto on 开启开机自动认证与掉线重登
EOF
fi
cat <<EOF
  grayrouter-owrt component remove camo|srun|all  随时卸载对应组件
EOF
