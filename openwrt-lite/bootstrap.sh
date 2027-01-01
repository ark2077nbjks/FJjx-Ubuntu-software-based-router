#!/bin/sh
# ============================================================
#  GrayRouter OpenWrt Lite - 路由器侧一键部署（从 GitHub Release 拉取）
#
#  在 OpenWrt 路由器上以 root 执行：
#    wget -O /tmp/gr-bootstrap.sh <raw-url>/openwrt-lite/bootstrap.sh
#    sh /tmp/gr-bootstrap.sh
#
#  或指定镜像/离线包地址：
#    sh bootstrap.sh --url http://<PC>:<port>/grayrouter-openwrt-lite-<组件包版本>.tar.gz
#
#  只装某个组件：
#    sh bootstrap.sh --component camo    # 只装/修复伪装组件
#    sh bootstrap.sh --component srun    # 只装/修复深澜认证组件
#    sh bootstrap.sh --component all     # 默认：全部组件
#
#  说明：设备访问 GitHub 可能较慢；电脑与路由器在同一网络时，优先用 PC 侧的
#        openwrt-lite/deploy.sh（只上传本机架构的二进制，体积小）或桌面端。
#        整包约 24 MB（解包约 32 MB），请确保 /tmp 有足够空间。
# ============================================================
set -eu

# 路由器端组件包版本（tar.gz 名）与发布 tag 分离：0.10.0 起桌面/发行 tag 与组件包版本解耦
PKG_VERSION=0.8.6
TAG="openwrt-lite-v0.10.0"
REPO=ark2077nbjks/FJjx-Ubuntu-software-based-router
PKG="grayrouter-openwrt-lite-$PKG_VERSION.tar.gz"
URL="https://github.com/$REPO/releases/download/$TAG/$PKG"
COMPONENT=all
DO_CAMO=1
DO_DEPS=1
TMP=/tmp/grayrouter-owrt-install

usage() {
    cat <<EOF
用法: sh bootstrap.sh [选项]

  --url URL           安装包地址，默认:
                      $URL
  --component X       安装哪些组件：all（默认）/ camo / srun / base
  --no-camo           安装全部组件但不自动开启伪装层（仅对 all/camo 有效）
  --no-deps           不自动安装伪装依赖库（离线 deps/*.apk + 在线 apk/opkg）
  -h, --help          显示本帮助

当前组件包: $PKG_VERSION（Release $TAG）
整包约 24 MB / 解包约 32 MB，低内存设备请确保 /tmp 空间足够（或改用 deploy.sh / 桌面端）
不会切换 router 模式，不会修改 IP / Wi-Fi / 网络配置。
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --url)
            [ $# -ge 2 ] || { echo "错误: --url 需要参数" >&2; exit 2; }
            URL=$2; shift 2 ;;
        --component)
            [ $# -ge 2 ] || { echo "错误: --component 需要参数" >&2; exit 2; }
            COMPONENT=$2; shift 2 ;;
        --no-camo) DO_CAMO=0; shift ;;
        --no-deps) DO_DEPS=0; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "错误: 未知参数 $1" >&2; usage >&2; exit 2 ;;
    esac
done

case "$COMPONENT" in
    all|camo|srun|base) ;;
    *) echo "错误: --component 只支持 all|camo|srun|base（当前: $COMPONENT）" >&2; exit 2 ;;
esac

[ "$(id -u)" = 0 ] || { echo "错误: 需要 root 权限" >&2; exit 1; }
[ -f /etc/openwrt_release ] || { echo "错误: 未检测到 OpenWrt（缺少 /etc/openwrt_release）" >&2; exit 1; }

TGZ="$TMP/pkg.tar.gz"
rm -rf "$TMP"
mkdir -p "$TMP"

echo "[1/3] 下载安装包: $URL"
if command -v wget >/dev/null 2>&1; then
    wget -T 60 -O "$TGZ" "$URL" || { echo "错误: 下载失败。可用 --url 指定镜像或本地 HTTP 地址。" >&2; exit 1; }
elif command -v uclient-fetch >/dev/null 2>&1; then
    uclient-fetch -T 60 -O "$TGZ" "$URL" || { echo "错误: 下载失败。可用 --url 指定镜像或本地 HTTP 地址。" >&2; exit 1; }
elif command -v curl >/dev/null 2>&1; then
    curl -fsSL --max-time 120 -o "$TGZ" "$URL" || { echo "错误: 下载失败。可用 --url 指定镜像或本地 HTTP 地址。" >&2; exit 1; }
else
    echo "错误: 没有 wget / uclient-fetch / curl，无法下载。" >&2
    exit 1
fi

echo "[2/3] 校验并解包安装"
if command -v sha256sum >/dev/null 2>&1; then
    if wget -q -T 30 -O "$TGZ.sha256" "$URL.sha256" 2>/dev/null; then
        WANT=$(awk '{print $1}' "$TGZ.sha256")
        GOT=$(sha256sum "$TGZ" | awk '{print $1}')
        if [ -n "$WANT" ] && [ "$WANT" != "$GOT" ]; then
            echo "错误: sha256 校验失败（期望 $WANT，实际 $GOT）。" >&2
            exit 1
        fi
        echo "      sha256 校验通过"
    else
        echo "      未取到 .sha256，跳过校验"
    fi
fi
tar -xzf "$TGZ" -C "$TMP" 2>/dev/null || gzip -dc "$TGZ" | tar -xf - -C "$TMP" || {
    echo "错误: 解包失败，请确认下载地址指向 $PKG（不是 HTML 页面）。" >&2
    exit 1
}
[ -f "$TMP/install.sh" ] || { echo "错误: 包内缺少 install.sh，下载内容可能不是安装包。" >&2; exit 1; }
cd "$TMP"
INSTALL_ARGS="--component $COMPONENT"
[ "$DO_DEPS" -eq 1 ] && INSTALL_ARGS="$INSTALL_ARGS --install-deps"
# shellcheck disable=SC2086
sh install.sh $INSTALL_ARGS

echo "[3/3] 检查组件状态"
case "$COMPONENT" in
    all|camo)
        if [ "$DO_CAMO" -eq 1 ]; then
            grayrouter-owrt camo on
            grayrouter-owrt camo status
            # L3 伪装无 UA 后端也能生效（如 base-only / 未知架构）；UA 后端未运行只提示不失败
            grayrouter-owrt camo status | grep -q '运行中' || \
                echo "提示: UA 改写后端未运行（无后端或启动失败），L3 伪装仍已开启；查看 logread -e ua2f" >&2
        fi
        ;;
    srun)
        echo "已按 --component $COMPONENT 安装深澜认证组件（未开启伪装层）。"
        echo "下一步：填 /etc/grayrouter-owrt/srun.yaml 后执行 grayrouter-owrt srun login 或 srun auto on。"
        ;;
    base)
        echo "已按 --component base 仅安装基础组件。"
        ;;
esac
grayrouter-owrt status
cd /
rm -rf "$TMP"
echo "部署完成（OpenWrt Lite 组件包 $PKG_VERSION / $TAG，组件 $COMPONENT）。"
echo "提示：AP 模式下伪装只对路由器自身流量生效；下游设备需在可现场操作时执行"
echo "      grayrouter-owrt router on 并在 180 秒内执行 grayrouter-owrt router confirm。"
