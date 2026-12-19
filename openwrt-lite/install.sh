#!/bin/sh
# ============================================================
#  GrayRouter OpenWrt Lite 安装脚本
#  适用：小米路由器 4A 百兆版（R4AC / MT7628 / mipsel_24kc）
#        已在 OpenWrt 25.12.6 上验证；其他 OpenWrt 版本需自行核对 ABI
#  用法：把整个 openwrt-lite 目录传到路由器，以 root 执行 sh install.sh
# ============================================================
set -eu

BASE_DIR=$(cd "$(dirname "$0")" && pwd)
FILES="$BASE_DIR/files"
DEPS="$BASE_DIR/deps"
GR_ETC=/etc/grayrouter-owrt
WANT_DEPS=0
FORCE_ARCH=0

usage() {
    cat <<'EOF'
用法: sh install.sh [--install-deps] [--force-arch]

  --install-deps  缺少依赖库时，用 deps/*.apk 离线安装（仅适用于匹配的架构/内核）
  --force-arch    不检查 mipsel_24kc 架构（替换了 ua2f 二进制时使用）
  -h, --help      显示本帮助

安装只写入程序文件和默认配置，不会自动开启伪装层或改动网络。
EOF
}

for arg in "$@"; do
    case "$arg" in
        --install-deps) WANT_DEPS=1 ;;
        --force-arch) FORCE_ARCH=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "未知参数: $arg" >&2; usage >&2; exit 2 ;;
    esac
done

[ "$(id -u)" = 0 ] || { echo "错误: 需要 root 权限" >&2; exit 1; }
[ -f /etc/openwrt_release ] || { echo "错误: 未检测到 OpenWrt（缺少 /etc/openwrt_release）" >&2; exit 1; }
[ -d "$FILES" ] || { echo "错误: 找不到 $FILES（请完整解包 openwrt-lite 后运行）" >&2; exit 1; }

# 读取架构
ARCH=$(sed -n "s/^DISTRIB_ARCH='\([^']*\)'/\1/p" /etc/openwrt_release | head -1)
[ -n "${ARCH:-}" ] || ARCH=unknown
if [ "$ARCH" != "mipsel_24kc" ] && [ "$FORCE_ARCH" -ne 1 ]; then
    echo "错误: 内置 UA2F 二进制为 mipsel_24kc（MT7628/R4AC 等）。" >&2
    echo "      当前架构: $ARCH。其他架构请替换 files/usr/bin/ua2f 后加 --force-arch。" >&2
    exit 1
fi

check_libs() {
    missing=""
    for lib in \
        /lib/libc.so \
        /lib/libgcc_s.so.1 \
        /lib/libatomic.so.1 \
        /lib/libuci.so.20250120 \
        /usr/lib/libmnl.so.0 \
        /usr/lib/libnetfilter_conntrack.so.3 \
        /usr/lib/libnetfilter_queue.so.1 \
        /usr/lib/libnfnetlink.so.0
    do
        [ -e "$lib" ] || missing="$missing $lib"
    done
    [ -z "$missing" ]
}

if ! check_libs; then
    if [ "$WANT_DEPS" -eq 1 ] && [ -d "$DEPS" ]; then
        echo "检测到依赖库缺失，尝试离线安装 deps/*.apk ..."
        # 一次传入全部 apk，让 apk 同时解析相互依赖
        if ! apk add --no-network --allow-untrusted "$DEPS"/*.apk; then
            echo "错误: 离线安装失败（可能是内核/架构不匹配）。" >&2
            echo "      请按当前 OpenWrt 版本从官方源安装 libnetfilter-queue1、" >&2
            echo "      libnetfilter-conntrack3、libnfnetlink0、libatomic1 等依赖后重试。" >&2
            exit 1
        fi
    fi
    if ! check_libs; then
        check_libs || true
        echo "错误: 缺少 UA2F 运行所需依赖库:$missing" >&2
        echo "      请先安装 libnetfilter-queue1 libnetfilter-conntrack3 libnfnetlink0" >&2
        echo "      以及 libatomic1（本包不包含 libatomic，R4AC 上已有）。" >&2
        echo "      可运行 sh install.sh --install-deps 尝试用 deps/ 离线安装。" >&2
        exit 1
    fi
fi

# 备份已有文件（仅首次覆盖前）
ts=$(date '+%Y%m%d-%H%M%S')
BKP="$GR_ETC/backup-install-$ts"
for p in /usr/bin/ua2f /etc/init.d/ua2f /etc/init.d/grayrouter-owrt /etc/init.d/grayrouter-srun /usr/sbin/grayrouter-owrt "$GR_ETC/config" "$GR_ETC/srun.yaml"; do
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

mkdir -p /usr/bin /usr/lib/grayrouter-owrt /etc/init.d /usr/sbin "$GR_ETC" /etc/config

cp "$FILES/usr/bin/ua2f" /usr/bin/ua2f
chmod 0755 /usr/bin/ua2f

# 深澜认证程序 bitsrun：9.4MB 解压后超过 R4AC 的 overlay 容量，故以 3.1MB 压缩包存放，
# srun login/auto 时临时解压到 /tmp 执行，用完即删。
[ -f "$FILES/usr/lib/grayrouter-owrt/bitsrun.gz" ] || { echo "错误: 缺少 bitsrun.gz" >&2; exit 1; }
cp "$FILES/usr/lib/grayrouter-owrt/bitsrun.gz" /usr/lib/grayrouter-owrt/bitsrun.gz
chmod 0644 /usr/lib/grayrouter-owrt/bitsrun.gz

cp "$FILES/etc/init.d/ua2f" /etc/init.d/ua2f
chmod 0755 /etc/init.d/ua2f

cp "$FILES/etc/init.d/grayrouter-owrt" /etc/init.d/grayrouter-owrt
chmod 0755 /etc/init.d/grayrouter-owrt

cp "$FILES/etc/init.d/grayrouter-srun" /etc/init.d/grayrouter-srun
chmod 0755 /etc/init.d/grayrouter-srun

cp "$FILES/usr/sbin/grayrouter-owrt" /usr/sbin/grayrouter-owrt
chmod 0755 /usr/sbin/grayrouter-owrt

if [ -f "$GR_ETC/config" ]; then
    echo "保留已有配置: $GR_ETC/config"
else
    cp "$FILES/etc/grayrouter-owrt/config" "$GR_ETC/config"
    chmod 0600 "$GR_ETC/config"
    echo "已写入默认配置: $GR_ETC/config"
fi

if [ -f "$GR_ETC/srun.yaml" ]; then
    chmod 0600 "$GR_ETC/srun.yaml"
    echo "保留已有深澜配置: $GR_ETC/srun.yaml"
else
    cp "$FILES/etc/grayrouter-owrt/srun.yaml" "$GR_ETC/srun.yaml"
    chmod 0600 "$GR_ETC/srun.yaml"
    echo "已写入深澜配置模板: $GR_ETC/srun.yaml（需填入学校门户/账号/密码）"
fi

cat <<EOF

安装完成（架构 $ARCH）。
  UA2F 二进制   : /usr/bin/ua2f
  UA2F 服务     : /etc/init.d/ua2f（当前不随开机自启，camo on 时才启用）
  开机规则服务  : /etc/init.d/grayrouter-owrt（camo on 后开机恢复 TTL/IPID/NTP 规则）
  深澜认证程序  : /usr/lib/grayrouter-owrt/bitsrun.gz（压缩存储，用时解压到 /tmp）
  深澜值守服务  : /etc/init.d/grayrouter-srun（srun auto on 后才启用）
  总控脚本      : /usr/sbin/grayrouter-owrt
  配置          : $GR_ETC/config
  深澜配置      : $GR_ETC/srun.yaml（权限 600，含校园网密码，勿外传）

下一步（均需 root）：
  grayrouter-owrt status      查看状态
  grayrouter-owrt camo on     开启伪装层（UA2F + TTL 128 + 随机 IPID + NTP 服务器/123 劫持）
  grayrouter-owrt camo status 查看伪装层
  grayrouter-owrt router on   切到路由模式（会改 LAN 为 192.168.168.1，180 秒内需 confirm）
  # router 模式且 WAN 接入校园网后，编辑 $GR_ETC/srun.yaml 填入深澜账号：
  grayrouter-owrt srun login  手动认证一次
  grayrouter-owrt srun auto on  开启开机自动认证与掉线重登
EOF
