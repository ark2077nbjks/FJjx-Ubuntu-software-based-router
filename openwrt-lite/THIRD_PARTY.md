# 第三方组件与许可说明

**许可（2026-12-22 起）**：本仓库原创部分（grayrouter-owrt 脚本、install.sh 等脚本、desktop/ Flutter 桌面端原创代码、文档）以 **GNU GPL-3.0** 发布，全文见仓库根 [`LICENSE`](../LICENSE) 与本目录 [`LICENSE`](LICENSE)（0.7.2–0.8.3 曾为 MIT + NOCLAUDE 附加条款，现已统一改为 GPL-3.0）。下表第三方组件均保留其原始许可，不随本许可变更。

`openwrt-lite/` 随包分发以下第三方二进制/安装包，均为未修改的上游构建产物：

| 组件 | 版本 | 来源 | 许可 | 仓库内位置 |
|---|---|---|---|---|
| UA2F | 4.10.2（上游 release v5.2.0） | <https://github.com/Zxilly/UA2F/releases/tag/v5.2.0>，18 个 ipk（9 架构 × 23.05.5 / 24.10.0 两桶，明细见下） | GPL-3.0-only | `bin/ua2f/<arch>/ua2f-<bucket>`（自 ipk 提取 `./usr/bin/ua2f`，未修改）；`files/etc/init.d/ua2f` 为自写服务包装 |
| bitsrun（BitSrunLoginGo） | 1.6.8 | <https://github.com/Mmx233/BitSrunLoginGo/releases/tag/v1.6.8>，6 个 ABI 的 `bitsrun_linux_*.tar.gz`（Go 静态编译，明细见下） | AGPL-3.0 | `bin/srun/<abi>/bitsrun.gz`（上游 `bitsrun` 二进制原样 gzip 重压，未修改） |
| libnetfilter-queue1 | 1.0.5-r4 | OpenWrt 25.12.6 `mipsel_24kc/packages` | LGPL-2.1 | `deps/libnetfilter-queue1-1.0.5-r4.apk` |
| libnetfilter-conntrack3 | 1.1.0-r1 | OpenWrt 25.12.6 `mipsel_24kc/base` | LGPL-2.1 | `deps/libnetfilter-conntrack3-1.1.0-r1.apk` |
| libnfnetlink0 | 1.0.2-r1 | OpenWrt 25.12.6 `mipsel_24kc/base` | LGPL-2.1 | `deps/libnfnetlink0-1.0.2-r1.apk` |
| kmod-nf-conntrack-netlink | 6.12.112-r1 | OpenWrt 25.12.6 `ramips/mt76x8` kmods（内核 6.12.112） | GPL-2.0 | `deps/kmod-nf-conntrack-netlink-6.12.112-r1.apk` |

## 上游二进制明细（0.10.0 起由 `bin/manifest.json` 机器可读维护）

机器可读的唯一事实源是 [`bin/manifest.json`](bin/manifest.json)（含每项 `url`、`size`、`sha256`、`extract`、提取后
`bin_sha256`/`gz_sha256`）；`python openwrt-lite/desktop/tool/fetch_binaries.py --check` 会逐项核对仓库内文件与清单一致
（24 项）。下表为上游资产的 `sha256`（下载校验值），便于离线复核。

### UA2F（上游 release v5.2.0，`https://github.com/Zxilly/UA2F/releases/download/v5.2.0/<资产名>`）

| 架构 | 桶 | 上游资产（ipk） | 上游 ipk sha256 | 仓库内文件 |
|---|---|---|---|---|
| mipsel_24kc | 2305 | `ua2f_4.10.2-1_mipsel_24kc-23.05.5.ipk` | `f8cb73ded39c27fb2bf61f0e9f79f5817eaee784e8c6c7cda43588efac8409f6` | `bin/ua2f/mipsel_24kc/ua2f-2305` |
| mipsel_24kc | 2410 | `ua2f_4.10.2-r1_mipsel_24kc-24.10.0.ipk` | `a9828fa08b3e83bf2b47aad2519225fed9217a6107a60373ba03e888587a41a0` | `bin/ua2f/mipsel_24kc/ua2f-2410` |
| mips_24kc | 2305 | `ua2f_4.10.2-1_mips_24kc-23.05.5.ipk` | `f1846d4e4336bd4040a915e9f466377f02c42998cb56bee8cfef098762e38fcc` | `bin/ua2f/mips_24kc/ua2f-2305` |
| mips_24kc | 2410 | `ua2f_4.10.2-r1_mips_24kc-24.10.0.ipk` | `6a3efde28f9fc288c8fdbf81f5e95e925b838ea99503fa7d47e2b0a60b47cea8` | `bin/ua2f/mips_24kc/ua2f-2410` |
| aarch64_cortex-a53 | 2305 | `ua2f_4.10.2-1_aarch64_cortex-a53-23.05.5.ipk` | `37cb46c1e81540d1d90f58235dbfdbb2411feb7be3b7a9c1e97f6381dc38afbc` | `bin/ua2f/aarch64_cortex-a53/ua2f-2305` |
| aarch64_cortex-a53 | 2410 | `ua2f_4.10.2-r1_aarch64_cortex-a53-24.10.0.ipk` | `f4b94cc16f6d20866e426b3356da0dc811258fcc965c649fd25c99db9647c099` | `bin/ua2f/aarch64_cortex-a53/ua2f-2410` |
| aarch64_cortex-a72 | 2305 | `ua2f_4.10.2-1_aarch64_cortex-a72-23.05.5.ipk` | `8210d42073c636f9a09c8cb1ecfe98e939718384eaa9945699fd50cfc3dc1b63` | `bin/ua2f/aarch64_cortex-a72/ua2f-2305` |
| aarch64_cortex-a72 | 2410 | `ua2f_4.10.2-r1_aarch64_cortex-a72-24.10.0.ipk` | `77dc2697b3d1042667754dff372bfe9c3bd23fb47170e7da55f1327915622bff` | `bin/ua2f/aarch64_cortex-a72/ua2f-2410` |
| aarch64_generic | 2305 | `ua2f_4.10.2-1_aarch64_generic-23.05.5.ipk` | `d3f762b2b058b74047d6f808129b8852d901e40620455f58b206821d6e3fc2fe` | `bin/ua2f/aarch64_generic/ua2f-2305` |
| aarch64_generic | 2410 | `ua2f_4.10.2-r1_aarch64_generic-24.10.0.ipk` | `8541937d1bcc30ccd316079aa286b7209d2a8281a02010387f301125638a3b02` | `bin/ua2f/aarch64_generic/ua2f-2410` |
| arm_cortex-a7_neon-vfpv4 | 2305 | `ua2f_4.10.2-1_arm_cortex-a7_neon-vfpv4-23.05.5.ipk` | `f1420e4d935e5d68891fc35190a05714d1a21c63f154fd9ae51f80b1662d1c15` | `bin/ua2f/arm_cortex-a7_neon-vfpv4/ua2f-2305` |
| arm_cortex-a7_neon-vfpv4 | 2410 | `ua2f_4.10.2-r1_arm_cortex-a7_neon-vfpv4-24.10.0.ipk` | `33dc37ba30b36e08acee2ef41af3bc0951a7a8329aba402cff775c967068c92c` | `bin/ua2f/arm_cortex-a7_neon-vfpv4/ua2f-2410` |
| arm_cortex-a9_vfpv3-d16 | 2305 | `ua2f_4.10.2-1_arm_cortex-a9_vfpv3-d16-23.05.5.ipk` | `4380ef6d2127c4c75efede748711781ab5b4faae3895998876d2d64fad454bd7` | `bin/ua2f/arm_cortex-a9_vfpv3-d16/ua2f-2305` |
| arm_cortex-a9_vfpv3-d16 | 2410 | `ua2f_4.10.2-r1_arm_cortex-a9_vfpv3-d16-24.10.0.ipk` | `365706c5318a80183547124066d1cb837dbb9d62e5d72e19c99e4a7a0ba4fbdd` | `bin/ua2f/arm_cortex-a9_vfpv3-d16/ua2f-2410` |
| arm_cortex-a15_neon-vfpv4 | 2305 | `ua2f_4.10.2-1_arm_cortex-a15_neon-vfpv4-23.05.5.ipk` | `cf1ed7628533e3e94f365fbec94cd4cb5952ea27014a4c27e207b3697029b067` | `bin/ua2f/arm_cortex-a15_neon-vfpv4/ua2f-2305` |
| arm_cortex-a15_neon-vfpv4 | 2410 | `ua2f_4.10.2-r1_arm_cortex-a15_neon-vfpv4-24.10.0.ipk` | `442ae524e3a2c90b73ecb154d910d6286ceeffeafc13ec0e3470dfcfb29e2c88` | `bin/ua2f/arm_cortex-a15_neon-vfpv4/ua2f-2410` |
| x86_64 | 2305 | `ua2f_4.10.2-1_x86_64-23.05.5.ipk` | `ee9e394828c633696f5ec7a4feee5dd4086396dbd6192cd48d4c6b83d466849c` | `bin/ua2f/x86_64/ua2f-2305` |
| x86_64 | 2410 | `ua2f_4.10.2-r1_x86_64-24.10.0.ipk` | `703f8c962eec28200b3c4068081c1479cb2eb6877583cbe38f55cec0e93d36a8` | `bin/ua2f/x86_64/ua2f-2410` |

### bitsrun（上游 release v1.6.8，`https://github.com/Mmx233/BitSrunLoginGo/releases/download/v1.6.8/<资产名>`）

| ABI | 上游资产（tar.gz） | 上游 tar.gz sha256 | 仓库内文件 |
|---|---|---|---|
| mipsle_softfloat | `bitsrun_linux_mipsle_softfloat.tar.gz` | `3379048f9150eadda7c343d317146c8aa0f8ea3da2bfd1fb9d66d809b6c0dd0f` | `bin/srun/mipsle_softfloat/bitsrun.gz` |
| mips_softfloat | `bitsrun_linux_mips_softfloat.tar.gz` | `b5181987ecf1492127f71d42666c9cae39210ac2caadd573587d503353a0b7a5` | `bin/srun/mips_softfloat/bitsrun.gz` |
| arm64 | `bitsrun_linux_arm64.tar.gz` | `1dc2fad455db0a6eb4a4d1ee357b35e76b02bf9f1a09366e582b85d15e060c7c` | `bin/srun/arm64/bitsrun.gz` |
| arm_v7 | `bitsrun_linux_arm_v7.tar.gz` | `34c537107460dd8435b4bc11bfea3f9cf2283fc3137b8fa082775f2ff24a3646` | `bin/srun/arm_v7/bitsrun.gz` |
| amd64 | `bitsrun_linux_amd64.tar.gz` | `56d96735c236c4ee23ad325befd90f2b91d5c6fb8182c23f339bafd198f400b0` | `bin/srun/amd64/bitsrun.gz` |
| riscv64 | `bitsrun_linux_riscv64.tar.gz` | `442ab7b64dcc6d4c18e0ce1eb3e1c953b8a8e736feba9705ca694010145c8c62` | `bin/srun/riscv64/bitsrun.gz` |

分发形态：各架构 / ABI 的二进制只随「对应切片」（桌面端 / 安卓端内置 `assets/pkg/<arch>-<bucket>.tar.gz`）或
Release 整包 `grayrouter-openwrt-lite-0.8.6.tar.gz` 一起分发，运行路径仍为 `/usr/bin/ua2f` 与
`/usr/lib/grayrouter-owrt/bitsrun.gz`。

## AGPL 合规（bitsrun）

bitsrun 以 **AGPL-3.0** 授权，许可证全文见 [`licenses/BitSrunLoginGo-AGPL-3.0.txt`](licenses/BitSrunLoginGo-AGPL-3.0.txt)。
本包分发的是上游 release `v1.6.8` 上述 6 个 ABI 构建产物的 `bitsrun` 可执行文件原样 gzip 重压
（未修改二进制）；对应的上游源码可从 <https://github.com/Mmx233/BitSrunLoginGo/tree/v1.6.8>
获取（<https://github.com/Mmx233/BitSrunLoginGo>）。本适配层通过命令行调用该独立可执行文件
执行深澜登录，许可证与源码链接随包附带；如对合规有更高要求，请同时保留上游源码包或取得
作者许可。

## GPL 合规

UA2F 以 GPL-3.0-only 授权，许可证全文见 [`licenses/UA2F-GPL-3.0.txt`](licenses/UA2F-GPL-3.0.txt)。
对应的上游源码可从 <https://github.com/Zxilly/UA2F> 获取（release v5.2.0 / 对应 tag 的源码，上游 tag `v5.2.0`）。
`files/` 下除 `etc/init.d/ua2f` 外的 UA2F 相关文件均为本仓库自写。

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
