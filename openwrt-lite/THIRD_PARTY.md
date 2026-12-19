# 第三方组件与许可说明

`openwrt-lite/` 随包分发以下第三方二进制/安装包，均为未修改的上游构建产物：

| 组件 | 版本 | 来源 | 许可 | 仓库内位置 |
|---|---|---|---|---|
| UA2F | 4.10.2（上游 release v5.2.0） | <https://github.com/Zxilly/UA2F>，资产 `ua2f_4.10.2-r1_mipsel_24kc-24.10.0.ipk` | GPL-3.0 | `files/usr/bin/ua2f`、`files/etc/init.d/ua2f` |
| bitsrun（BitSrunLoginGo） | 1.6.8 | <https://github.com/Mmx233/BitSrunLoginGo>，资产 `bitsrun_linux_mipsle_softfloat.tar.gz`（Go 静态编译，mipsle softfloat） | AGPL-3.0 | `files/usr/lib/grayrouter-owrt/bitsrun.gz`（二进制原样 gzip 压缩） |
| libnetfilter-queue1 | 1.0.5-r4 | OpenWrt 25.12.6 `mipsel_24kc/packages` | LGPL-2.1 | `deps/libnetfilter-queue1-1.0.5-r4.apk` |
| libnetfilter-conntrack3 | 1.1.0-r1 | OpenWrt 25.12.6 `mipsel_24kc/base` | LGPL-2.1 | `deps/libnetfilter-conntrack3-1.1.0-r1.apk` |
| libnfnetlink0 | 1.0.2-r1 | OpenWrt 25.12.6 `mipsel_24kc/base` | LGPL-2.1 | `deps/libnfnetlink0-1.0.2-r1.apk` |
| kmod-nf-conntrack-netlink | 6.12.112-r1 | OpenWrt 25.12.6 `ramips/mt76x8` kmods（内核 6.12.112） | GPL-2.0 | `deps/kmod-nf-conntrack-netlink-6.12.112-r1.apk` |

## AGPL 合规（bitsrun）

bitsrun 以 **AGPL-3.0** 授权，许可证全文见 [`licenses/BitSrunLoginGo-AGPL-3.0.txt`](licenses/BitSrunLoginGo-AGPL-3.0.txt)。
本包分发的是上游 release `v1.6.8` 的 `bitsrun_linux_mipsle_softfloat` 构建产物原样 gzip 压缩
（未修改二进制）；对应的上游源码可从 <https://github.com/Mmx233/BitSrunLoginGo/tree/v1.6.8>
获取（<https://github.com/Mmx233/BitSrunLoginGo>）。本适配层通过命令行调用该独立可执行文件
执行深澜登录，许可证与源码链接随包附带；如对合规有更高要求，请同时保留上游源码包或取得
作者许可。

## GPL 合规

UA2F 以 GPL-3.0 授权，许可证全文见 [`licenses/UA2F-GPL-3.0.txt`](licenses/UA2F-GPL-3.0.txt)。
对应的上游源码可从 <https://github.com/Zxilly/UA2F> 获取（release v5.2.0 / 对应 tag 的源码）。

OpenWrt 各 APK 的源码与完整许可证信息见 OpenWrt 源码树
（<https://github.com/openwrt/openwrt>、<https://github.com/openwrt/packages>）及对应版本 tag。
`deps/` 中的 APK 仅用于与 R4AC / OpenWrt 25.12.6 / 内核 6.12.112 匹配的环境离线安装；
其他内核/架构请勿直接混用。

`libatomic.so.1` 由 R4AC 原系统镜像提供，未随本包分发。
