#!/bin/sh
# ============================================================
#  GrayRouter OpenWrt Lite 组件安装脚本
#  适用：标准 OpenWrt（apk 系统 25.12+，或 opkg 系统 24.10 / 23.05）
#  核心组件（base）不挑硬件；伪装 / 深澜是否可装，取决于当前安装包是否内置了本机
#  架构的二进制（桌面端下发的切片按架构内置；Release 整包从 bin/ 按架构选取）。
#  用法：把整个 openwrt-lite 目录传到路由器，以 root 执行
#        sh install.sh [--component all|camo|srun|base]
#
#  组件划分：
#    base  基础组件：总控脚本 grayrouter-owrt、开机规则服务、默认配置、后端参数 camo.env
#    camo  伪装组件：UA2F 程序与服务（搭配总控的 TTL/IPID/NTP 规则）
#    srun  深澜认证组件：bitsrun 压缩程序、值守服务、srun.yaml 配置模板
#    all   全部组件（默认，等同原完整安装；切片缺失的组件会自动跳过并标注 SKIPPED）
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
  --install-deps  缺少伪装组件依赖库时自动安装：先试 deps/*.apk 离线（仅 apk 系统且内核匹配），
                  仍缺再按缺失库对应的包名在线安装（apk / opkg）
  --force-arch    跳过切片内置二进制检查（手动替换了 ua2f / bitsrun 二进制时使用）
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

# ---------- 伪装后端参数（camo.env，由 build_pkg_asset.py 按 bin/manifest.json 生成） ----------
CAMO_ENV_SRC="$FILES/usr/lib/grayrouter-owrt/camo.env"
CAMO_PROVIDER=ua2f
CAMO_FILES="/usr/bin/ua2f /etc/init.d/ua2f"
CAMO_SVC=ua2f
CAMO_PROC=ua2f
CAMO_CFG=/etc/config/ua2f
CAMO_TABLES="inet ua2f"
CAMO_PORTS=10110
CAMO_LOG=/tmp/grayrouter-owrt-ua2f.log
# shellcheck disable=SC1090
[ -f "$CAMO_ENV_SRC" ] && . "$CAMO_ENV_SRC"

# ---------- 上游二进制来源解析 ----------
# 布局 1（桌面端下发的切片）：二进制已平铺在 files/usr/bin/ua2f、files/usr/lib/grayrouter-owrt/bitsrun.gz
# 布局 2（Release 整包，含 bin/manifest.json）：按本机架构与系统版本从 bin/ 里选对应文件
# 解析结果：SRC_UA2F / SRC_BITS；为空表示当前安装包未内置本机架构可用的二进制
SRC_UA2F=""
SRC_BITS=""
[ -x "$FILES/usr/bin/ua2f" ] && SRC_UA2F="$FILES/usr/bin/ua2f"
[ -f "$FILES/usr/lib/grayrouter-owrt/bitsrun.gz" ] && SRC_BITS="$FILES/usr/lib/grayrouter-owrt/bitsrun.gz"

# 系统版本桶：>= 24.10 → 2410，其余（<= 23.05）→ 2305；解析失败按 2410
rel_bucket() {
    rel=$(sed -n "s/^DISTRIB_RELEASE='\([^']*\)'/\1/p" /etc/openwrt_release | head -1)
    major=${rel%%.*}
    rest=${rel#*.}
    minor=${rest%%.*}
    case "$major" in ''|*[!0-9]*) echo 2410; return ;; esac
    case "$minor" in ''|*[!0-9]*) minor=0 ;; esac
    if [ "$major" -gt 24 ] || { [ "$major" -eq 24 ] && [ "$minor" -ge 10 ]; }; then
        echo 2410
    else
        echo 2305
    fi
}

# 架构 → bitsrun 通用包名（与 bin/manifest.json 的 map 一致；仅 Release 整包兜底用）
srun_abi_for() {
    case "$1" in
        mipsel*) echo mipsle_softfloat ;;
        mips*) echo mips_softfloat ;;
        x86_64) echo amd64 ;;
        aarch64*) echo arm64 ;;
        arm_cortex-a7*|arm_cortex-a9*|arm_cortex-a15*) echo arm_v7 ;;
        riscv64*) echo riscv64 ;;
        *) echo "" ;;
    esac
}

if [ -f "$BASE_DIR/bin/manifest.json" ]; then
    REL_BUCKET=$(rel_bucket)
    if [ -z "$SRC_UA2F" ] && [ -f "$BASE_DIR/bin/ua2f/$ARCH/ua2f-$REL_BUCKET" ]; then
        SRC_UA2F="$BASE_DIR/bin/ua2f/$ARCH/ua2f-$REL_BUCKET"
    fi
    if [ -z "$SRC_BITS" ]; then
        SRUN_ABI=$(srun_abi_for "$ARCH")
        if [ -n "$SRUN_ABI" ] && [ -f "$BASE_DIR/bin/srun/$SRUN_ABI/bitsrun.gz" ]; then
            SRC_BITS="$BASE_DIR/bin/srun/$SRUN_ABI/bitsrun.gz"
        fi
    fi
fi

# ---------- 组件可用性检查（按「当前切片是否内置本机架构的二进制」，不再维护架构名单） ----------
if [ "$FORCE_ARCH" -ne 1 ]; then
    if [ "$WANT_CAMO" -eq 1 ] && [ -z "$SRC_UA2F" ]; then
        if [ "$COMPONENT" = "all" ]; then
            echo "提示: 本切片未内置 camo（arch=$ARCH），已跳过伪装组件（SKIPPED）。"
            WANT_CAMO=0
        else
            echo "错误: 本切片未内置 camo（arch=$ARCH），请换用完整切片" >&2
            exit 3
        fi
    fi
    if [ "$WANT_SRUN" -eq 1 ] && [ -z "$SRC_BITS" ]; then
        if [ "$COMPONENT" = "all" ]; then
            echo "提示: 本切片未内置 srun（arch=$ARCH），已跳过深澜认证组件（SKIPPED）。"
            WANT_SRUN=0
        else
            echo "错误: 本切片未内置 srun（arch=$ARCH），请换用完整切片" >&2
            exit 3
        fi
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

is_mips_arch() {
    case "$ARCH" in
        mips*|mipsel*) return 0 ;;
        *) return 1 ;;
    esac
}

check_libs() {
    missing=""
    libs="libc.so libgcc_s.so.1 libmnl.so.0 libuci.so libnetfilter_conntrack.so.3 libnetfilter_queue.so.1 libnfnetlink.so.0"
    # libatomic 只在 mips/mipsel 需要（其它架构的 UA2F 构建不依赖）
    if is_mips_arch; then
        libs="$libs libatomic.so.1"
    fi
    for lib in $libs; do
        has_lib "$lib" || missing="$missing $lib"
    done
    [ -z "$missing" ]
}

# 缺失库 → 在线安装包名（libuci / libmnl 默认镜像必有，缺了只提示）
lib_pkg_for() {
    case "$1" in
        libnetfilter_conntrack.so.3) echo libnetfilter-conntrack3 ;;
        libnetfilter_queue.so.1) echo libnetfilter-queue1 ;;
        libnfnetlink.so.0) echo libnfnetlink0 ;;
        libatomic.so.1) echo libatomic1 ;;
        *) echo "" ;;
    esac
}
KMOD_PKGS="kmod-nf-conntrack-netlink kmod-nft-queue kmod-nft-tproxy"

pkg_mgr() {
    if command -v apk >/dev/null 2>&1 && [ -s /lib/apk/db/installed ]; then
        echo apk
    elif command -v opkg >/dev/null 2>&1; then
        echo opkg
    else
        echo none
    fi
}

if [ "$WANT_CAMO" -eq 1 ] && ! check_libs; then
    TRIED=""
    CORE_PKGS=""
    if [ "$WANT_DEPS" -eq 1 ]; then
        PM=$(pkg_mgr)
        # 1) 离线：仅 apk 系统可用 deps/*.apk（内核/架构匹配时有效）；失败不退出，继续尝试在线
        if [ "$PM" = "apk" ] && [ -d "$DEPS" ]; then
            echo "检测到伪装组件依赖库缺失，先尝试离线安装 deps/*.apk ..."
            TRIED="deps/*.apk"
            if ! apk add --no-network --allow-untrusted "$DEPS"/*.apk; then
                echo "提示: 离线安装未成功（可能内核/架构不匹配或空间不足），继续尝试在线安装 ..."
            fi
        fi
        # 2) 在线：按缺失库映射包名。核心库批次必须成功；kmod 批次失败只警告（UA2F 仍可能运行）
        if ! check_libs; then
            for lib in $missing; do
                pkg=$(lib_pkg_for "$lib")
                [ -n "$pkg" ] && CORE_PKGS="$CORE_PKGS $pkg"
            done
            case "$PM" in
                apk|opkg)
                    echo "尝试在线安装依赖库（$PM）..."
                    TRIED="$TRIED $CORE_PKGS $KMOD_PKGS"
                    if [ "$PM" = "apk" ]; then
                        apk update || true
                        CORE_OK=1
                        [ -n "$CORE_PKGS" ] && { apk add $CORE_PKGS || CORE_OK=0; }
                        if [ "$CORE_OK" -eq 1 ]; then
                            apk add $KMOD_PKGS || echo "警告: kmod 依赖（$KMOD_PKGS）未全部装上，UA2F 仍可能正常运行。"
                        fi
                    else
                        opkg update || true
                        CORE_OK=1
                        [ -n "$CORE_PKGS" ] && { opkg install $CORE_PKGS || CORE_OK=0; }
                        if [ "$CORE_OK" -eq 1 ]; then
                            opkg install $KMOD_PKGS || echo "警告: kmod 依赖（$KMOD_PKGS）未全部装上，UA2F 仍可能正常运行。"
                        fi
                    fi
                    ;;
                *)
                    echo "提示: 未找到 apk/opkg 包管理器，无法在线安装依赖。"
                    ;;
            esac
        fi
    fi
    if ! check_libs; then
        echo "错误: 缺少伪装组件（UA2F）运行所需依赖库:$missing" >&2
        if [ -n "$TRIED" ]; then
            echo "      本次已尝试安装:$TRIED" >&2
        fi
        echo "      请对照以下常见原因排查：" >&2
        echo "        1) 设备没有外网或软件源不可用（可改用离线 deps/*.apk：仅 apk 系统且内核匹配时有效）" >&2
        echo "        2) 自编译固件未开启内核选项 CONFIG_NF_CONNTRACK_NETLINK 等" >&2
        echo "        3) overlay 空间不足" >&2
        if [ -n "$CORE_PKGS" ]; then
            echo "      也可手动安装后重试：apk add $CORE_PKGS $KMOD_PKGS（opkg 系统换 opkg install）" >&2
        else
            echo "      可运行 sh install.sh --component camo --install-deps 尝试自动安装依赖。" >&2
        fi
        echo "      或只安装核心/深澜组件（--component base / srun）。" >&2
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
    [ -n "$SRC_UA2F" ] || { echo "错误: 缺少伪装组件二进制（本切片未内置 camo，arch=$ARCH）" >&2; exit 1; }
    for f in $CAMO_FILES; do
        case "$f" in
            /usr/bin/ua2f)
                [ -n "$SRC_UA2F" ] || { echo "错误: 缺少伪装组件二进制 $f" >&2; exit 1; } ;;
            *)
                [ -f "$FILES$f" ] || { echo "错误: 缺少 files$f" >&2; exit 1; } ;;
        esac
    done
}
[ "$WANT_SRUN" -eq 1 ] && {
    [ -n "$SRC_BITS" ] || { echo "错误: 缺少深澜认证组件二进制（本切片未内置 srun，arch=$ARCH）" >&2; exit 1; }
    [ -f "$FILES/etc/init.d/grayrouter-srun" ] || { echo "错误: 缺少 files/etc/init.d/grayrouter-srun" >&2; exit 1; }
}

# 备份已有文件（仅首次覆盖前）
ts=$(date '+%Y%m%d-%H%M%S')
BKP="$GR_ETC/backup-install-$ts"
BACKUP_LIST=""
[ "$WANT_BASE" -eq 1 ] && BACKUP_LIST="$BACKUP_LIST /etc/init.d/grayrouter-owrt /usr/sbin/grayrouter-owrt $GR_ETC/config $GR_ETC/version"
if [ "$WANT_CAMO" -eq 1 ]; then
    for f in $CAMO_FILES; do BACKUP_LIST="$BACKUP_LIST $f"; done
fi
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

mkdir -p /etc/init.d /usr/sbin /usr/lib/grayrouter-owrt "$GR_ETC"

# ---------- 基础组件 ----------
if [ "$WANT_BASE" -eq 1 ]; then
    cp "$FILES/usr/sbin/grayrouter-owrt" /usr/sbin/grayrouter-owrt
    chmod 0755 /usr/sbin/grayrouter-owrt
    cp "$FILES/etc/init.d/grayrouter-owrt" /etc/init.d/grayrouter-owrt
    chmod 0755 /etc/init.d/grayrouter-owrt

    # 伪装后端参数（camo.env）：总控按它找后端文件/服务/表；缺了总控会回退内置默认值
    if [ -f "$FILES/usr/lib/grayrouter-owrt/camo.env" ]; then
        cp "$FILES/usr/lib/grayrouter-owrt/camo.env" /usr/lib/grayrouter-owrt/camo.env
        chmod 0644 /usr/lib/grayrouter-owrt/camo.env
    fi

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
    # 安装前二进制自检：能跑通 --version 才说明与系统版本匹配
    # （桶选错 / 系统过旧时动态链接器会直接报 "Error loading shared library libuci.so.xxxxx" 之类）
    if ! UA2F_VER_OUT=$("$SRC_UA2F" --version 2>&1); then
        echo "错误: 伪装组件二进制无法在本系统运行（$SRC_UA2F --version 失败）：" >&2
        printf '%s\n' "$UA2F_VER_OUT" | sed 's/^/      /' >&2
        echo "      二进制与系统版本不匹配（桶选错/系统过旧），请换用与当前 OpenWrt 版本匹配的安装包。" >&2
        exit 4
    fi
    for f in $CAMO_FILES; do
        src="$FILES$f"
        # Release 整包布局：/usr/bin/ua2f 没平铺在 files/，用按架构解析出的 SRC_UA2F
        if [ ! -f "$src" ] && [ "$f" = "/usr/bin/ua2f" ]; then
            src="$SRC_UA2F"
        fi
        if [ ! -f "$src" ]; then
            echo "错误: 缺少伪装组件文件 $f" >&2
            exit 1
        fi
        mkdir -p "$(dirname "$f")"
        cp "$src" "$f"
        chmod 0755 "$f"
    done
fi

# ---------- 深澜认证组件 ----------
# bitsrun 解压后 9.4MB 超过小容量 overlay，故以 3MB 级压缩包存放，
# srun login/auto 时临时解压到 /tmp 执行，用完即删。
if [ "$WANT_SRUN" -eq 1 ]; then
    if command -v gzip >/dev/null 2>&1 && ! gzip -t "$SRC_BITS" 2>/dev/null; then
        echo "错误: 深澜认证组件压缩包校验失败（$SRC_BITS），安装包可能损坏。" >&2
        exit 4
    fi
    mkdir -p /usr/lib/grayrouter-owrt
    cp "$SRC_BITS" /usr/lib/grayrouter-owrt/bitsrun.gz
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
    cat > /lib/upgrade/keep.d/grayrouter-owrt <<KEEPEOF
/etc/grayrouter-owrt/
$CAMO_CFG
KEEPEOF
    chmod 0644 /lib/upgrade/keep.d/grayrouter-owrt
    echo "已写入 sysupgrade 保留清单: /lib/upgrade/keep.d/grayrouter-owrt"
fi
MANIFEST="$GR_ETC/manifest.sha256"
if command -v sha256sum >/dev/null 2>&1; then
    : > "$MANIFEST.tmp"
    for f in /usr/sbin/grayrouter-owrt /etc/init.d/grayrouter-owrt $CAMO_FILES /usr/lib/grayrouter-owrt/bitsrun.gz /etc/init.d/grayrouter-srun; do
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
    伪装后端      : $CAMO_PROVIDER
    后端文件      : $CAMO_FILES
    后端服务      : /etc/init.d/$CAMO_SVC（当前不随开机自启，camo on 时才启用）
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
  grayrouter-owrt l3 on        开启 L3 伪装（TTL 128 + 随机 IPID + NTP 服务器/123 劫持）
  grayrouter-owrt ua on        开启 UA 改写（$CAMO_PROVIDER）
  grayrouter-owrt camo on      一键开启 L3 + UA（兼容旧命令）
EOF
fi
cat <<EOF
  grayrouter-owrt router on    切到路由模式（swconfig 设备会改 LAN 为 192.168.168.1，180 秒内需 confirm）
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
