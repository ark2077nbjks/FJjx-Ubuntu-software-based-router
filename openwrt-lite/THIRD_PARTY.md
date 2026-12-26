# 第三方组件与许可说明

**许可（2026-12-22 起）**：本仓库原创部分（grayrouter-owrt 脚本、install.sh 等脚本、desktop/ Flutter 桌面端原创代码、文档）以 **GNU GPL-3.0** 发布，全文见仓库根 [`LICENSE`](../LICENSE) 与本目录 [`LICENSE`](LICENSE)（0.7.2–0.8.3 曾为 MIT + NOCLAUDE 附加条款，现已统一改为 GPL-3.0）。下表第三方组件均保留其原始许可，不随本许可变更。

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

## 桌面端（GrayRouter Desk）第三方组件

| 组件 | 版本 | 来源 | 许可 | 仓库内位置 |
|---|---|---|---|---|
| prism_ui | 0.1.3 | <https://github.com/chen08209/prism_ui> | GPL-3.0 | pub 依赖（随桌面端二进制分发）；许可证全文 `openwrt-lite/desktop/assets/licenses/prism_ui-GPL-3.0.txt` |
| AppGlyphs 图标库（来自 FlClash） | FlClash v0.9.3 | <https://github.com/chen08209/FlClash> | GPL-3.0 | `openwrt-lite/desktop/lib/ui/glyphs.dart`；许可证全文 `openwrt-lite/desktop/assets/licenses/FlClash-GPL-3.0.txt` |
| JetBrains Mono | Regular | <https://github.com/JetBrains/JetBrainsMono> | OFL-1.1 | `openwrt-lite/desktop/assets/fonts/JetBrainsMono-Regular.ttf` + `OFL.txt` |
| dartssh2 / ffi 等 pub 依赖 | 见 `pubspec.lock` | pub.dev | 各自开源许可（MIT/BSD 等） | 构建时拉取，不单独入库 |

`prism_ui` 与 FlClash 均以 GPL-3.0 授权；桌面端二进制发布物按 GPL-3.0 分发，对应源码即本仓库 `openwrt-lite/desktop/`。
GPL-3.0 许可证全文见 <https://www.gnu.org/licenses/gpl-3.0.txt>，随桌面端放入 `assets/licenses/`。

## 主题预设配色来源（0.9.1.1 起）

`openwrt-lite/desktop/lib/core/theme_presets.dart` 的 8 套主题预设只存「种子色 + 调色风格」，界面实际颜色由 prism_ui 的 `seededColorScheme` 以种子色现场生成；除默认「海峡蓝」外，各预设的种子色取自以下开源配色项目，**只取用配色数值，不包含其代码或素材**，也不逐色还原原色板（界面标「取色自」，不标「还原」）：

| 预设 | 种子色 | 取色来源 | 来源许可 | 项目仓库 |
|---|---|---|---|---|
| 极光青 `aurora_cyan` | `#88C0D0` | Nord（Frost / nord8） | MIT | <https://github.com/nordtheme/nord> |
| 暮紫 `dusk_purple` | `#CBA6F7` | Catppuccin Mocha（Mauve） | MIT | <https://github.com/catppuccin/catppuccin> |
| 樱粉 `sakura_pink` | `#F5C2E7` | Catppuccin Mocha（Pink） | MIT | <https://github.com/catppuccin/catppuccin> |
| 落日橙 `sunset_orange` | `#FFB86C` | Dracula（Orange） | MIT | <https://github.com/dracula/dracula-theme> |
| 琥珀 `amber` | `#D79921` | Gruvbox（bright yellow） | MIT/X11（仓库 README 声明，仓库未附独立 LICENSE 文件） | <https://github.com/morhetz/gruvbox> |
| 苔绿 `moss_green` | `#A6E3A1` | Catppuccin Mocha（Green） | MIT | <https://github.com/catppuccin/catppuccin> |

- 默认「海峡蓝」`#007AFF` 取自 FlClash 默认主色（见上表 FlClash 条目）；「石墨」为中性灰单色风格（种子 `#8E8E93`），无外部取色。
- 以上许可均为宽松许可，仅取色值无需随附全文；为免疑义仍在此署名。
