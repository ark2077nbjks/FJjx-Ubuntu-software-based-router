#!/bin/sh
# ============================================================
#  GrayRouter OpenWrt Lite - PC 侧一键部署
#  通过 SSH 把 openwrt-lite 打包上传到 OpenWrt 路由器，
#  解包 -> 安装 -> 开启伪装层 -> 输出状态。
#
#  依赖：本机有 POSIX sh / tar / ssh（Git Bash、Linux、macOS 均可）。
#  注意：OpenWrt 的 Dropbear 通常没有 scp 子系统，所以这里用
#        tar 流 + `ssh "cat > 文件"` 传输，不依赖 scp。
#
#  用法示例：
#    sh openwrt-lite/deploy.sh root@192.168.60.2 -i ~/.ssh/id_rsa_r4ac
# ============================================================
set -eu

BASE_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
TARGET="root@192.168.60.2"
PORT=22
KEY=""
DO_CAMO=1
DO_DEPS=1
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new"

usage() {
    cat <<'EOF'
用法: sh deploy.sh [选项] [user@host]

  user@host      目标路由器，默认 root@192.168.60.2（R4AC 示例）
  -i, --key PATH SSH 私钥路径（不填则用 ssh-agent / 默认密钥）
  -p, --port N   SSH 端口，默认 22
  --no-camo      只安装，不开启伪装层（UA2F/TTL/IPID/NTP）
  --no-deps      不自动安装伪装依赖库（先离线 deps/*.apk，再按缺失库在线 apk/opkg 安装）
  -h, --help     显示本帮助

部署流程：连通性检查 -> 打包 -> SSH 上传 -> sh install.sh
          -> grayrouter-owrt camo on -> grayrouter-owrt status
不会切换 router 模式，不会修改 IP / Wi-Fi / 网络配置。
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        -i|--key)
            [ $# -ge 2 ] || { echo "错误: $1 需要参数" >&2; exit 2; }
            KEY=$2; shift 2 ;;
        -p|--port)
            [ $# -ge 2 ] || { echo "错误: $1 需要参数" >&2; exit 2; }
            PORT=$2; shift 2 ;;
        --no-camo) DO_CAMO=0; shift ;;
        --no-deps) DO_DEPS=0; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "错误: 未知参数 $1" >&2; usage >&2; exit 2 ;;
        *) TARGET=$1; shift ;;
    esac
done

for f in install.sh files/usr/sbin/grayrouter-owrt bin/manifest.json; do
    [ -e "$BASE_DIR/$f" ] || { echo "错误: 缺少 $BASE_DIR/$f，请在完整 openwrt-lite 目录内运行" >&2; exit 1; }
done

do_ssh() {
    # shellcheck disable=SC2086
    if [ -n "$KEY" ]; then
        ssh $SSH_OPTS -i "$KEY" -p "$PORT" "$TARGET" "$@"
    else
        ssh $SSH_OPTS -p "$PORT" "$TARGET" "$@"
    fi
}

echo "[1/4] 检查 SSH 与 OpenWrt: $TARGET:$PORT"
if ! do_ssh '[ -f /etc/openwrt_release ]' >/dev/null 2>&1; then
    echo "错误: 无法以 root 登录 $TARGET:$PORT，或对端不是 OpenWrt。" >&2
    echo "      请检查：SSH 密钥（-i）、端口（-p）、路由器 IP，以及当前电脑与路由器是否在同一网络。" >&2
    exit 1
fi
ARCH=$(do_ssh "sed -n \"s/^DISTRIB_ARCH='\\([^']*\\)'/\\1/p\" /etc/openwrt_release | head -1" 2>/dev/null | tr -d '\r')
echo "      已连接，架构: ${ARCH:-unknown}"

echo "[2/4] 打包 openwrt-lite（含依赖 APK）"
ARCHIVE_LOCAL=$(mktemp "${TMPDIR:-/tmp}/grayrouter-openwrt-lite.XXXXXX")
ARCHIVE=$ARCHIVE_LOCAL
# Git Bash / MSYS 下 tar 会把 "C:/..." 当成远程主机，转换成 POSIX 路径
if command -v cygpath >/dev/null 2>&1; then
    ARCHIVE=$(cygpath -u "$ARCHIVE_LOCAL")
fi
trap 'rm -f "$ARCHIVE"' EXIT HUP INT TERM
# 只带本机架构用得到的二进制（bin/ 全量约 30 MB，全带会撑爆低内存设备的 /tmp）
SRUN_ABI=""
case "$ARCH" in
    mipsel*) SRUN_ABI=mipsle_softfloat ;;
    mips*) SRUN_ABI=mips_softfloat ;;
    x86_64) SRUN_ABI=amd64 ;;
    aarch64*) SRUN_ABI=arm64 ;;
    arm_cortex-a7*|arm_cortex-a9*|arm_cortex-a15*) SRUN_ABI=arm_v7 ;;
    riscv64*) SRUN_ABI=riscv64 ;;
esac
PKG_FILES="install.sh uninstall.sh VERSION files deps bin/manifest.json"
if [ -d "$BASE_DIR/bin/ua2f/$ARCH" ]; then PKG_FILES="$PKG_FILES bin/ua2f/$ARCH"; fi
if [ -n "$SRUN_ABI" ] && [ -d "$BASE_DIR/bin/srun/$SRUN_ABI" ]; then PKG_FILES="$PKG_FILES bin/srun/$SRUN_ABI"; fi
# shellcheck disable=SC2086
tar -czf "$ARCHIVE" -C "$BASE_DIR" $PKG_FILES
echo "      包大小: $(wc -c < "$ARCHIVE") 字节"

echo "[3/4] 上传并安装（不改网络配置、不开启 router 模式）"
do_ssh 'cat > /tmp/grayrouter-openwrt-lite.tar.gz' < "$ARCHIVE"

INSTALL_ARGS=""
[ "$DO_DEPS" -eq 1 ] && INSTALL_ARGS="$INSTALL_ARGS --install-deps"
REMOTE="set -e
rm -rf /tmp/grayrouter-openwrt-lite
mkdir -p /tmp/grayrouter-openwrt-lite
cd /tmp/grayrouter-openwrt-lite
tar -xzf /tmp/grayrouter-openwrt-lite.tar.gz || gzip -dc /tmp/grayrouter-openwrt-lite.tar.gz | tar -xf -
sh install.sh $INSTALL_ARGS"
if [ "$DO_CAMO" -eq 1 ]; then
    REMOTE="$REMOTE
grayrouter-owrt camo on
grayrouter-owrt camo status
grayrouter-owrt camo status | grep -q '运行中' || echo '提示: UA 改写后端未运行（无后端或启动失败），L3 伪装仍已开启；查看 logread -e ua2f' >&2"
fi
REMOTE="$REMOTE
grayrouter-owrt status
rm -rf /tmp/grayrouter-openwrt-lite /tmp/grayrouter-openwrt-lite.tar.gz"
do_ssh "$REMOTE"

echo "[4/4] 部署完成（OpenWrt Lite $(cat "$BASE_DIR/VERSION" 2>/dev/null || echo unknown)）"
echo "      提示：当前若为 AP 模式，伪装规则只对路由器自身流量生效；"
echo "      要对下游设备生效，需在可现场操作时执行 grayrouter-owrt router on 并 180 秒内 confirm。"
