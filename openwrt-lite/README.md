# GrayRouter OpenWrt Lite 后端适配

[![OpenWrt Lite CI](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/actions/workflows/openwrt-lite.yml/badge.svg)](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/actions/workflows/openwrt-lite.yml)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](../LICENSE)

> 本目录包含**路由器端组件包**（`grayrouter-owrt` 等，组件化安装 / 更新 / 伪装 / 深澜认证）与 **GrayRouter Desk 桌面端**（[`desktop/`](desktop/README.md)，Windows，Android 版 0.9.0 基线新增（实验），Flutter + prism_ui 液态玻璃界面），
> 由 `openwrt-lite-v*` Release 发布（setup 安装版 / zip 便携版 / sha256；纯前端版本只更新桌面端）。桌面端说明与构建见 [`desktop/README.md`](desktop/README.md)，逐版记录见 [`CHANGELOG.md`](CHANGELOG.md)。

面向**标准 OpenWrt 路由器**的轻量后端（0.10.0 起通用化；最初面向小米路由器 4A 百兆版 R4AC / MT7628 / `mipsel_24kc` 开发，该设备仍是当前唯一人工实测基线）。
不依赖 NetworkManager、systemd、apt、netplan，使用 OpenWrt 原生组件：

- `uci`、`procd`/`rc.common`、`busybox`
- `nftables`（使用独立表保存伪装规则，不改写 `fw4` 表）
- 系统自带 `sysntpd`
- 第三方 UA2F 4.10.2（上游 release v5.2.0 的 18 个 ipk 提取二进制，9 架构 × 23.05/24.10 两桶，按本机架构与系统版本选片）
- 第三方 bitsrun / BitSrunLoginGo 1.6.8（6 个 ABI 静态二进制，按架构映射选用，用于深澜 srun 校园网认证）

最初实测环境：OpenWrt 25.12.6 r33311，内核 6.12.112，`R4AC-AP`，同网段 AP（`192.168.60.2/24`）。

当前版本（2027-01-01）：路由器端组件包 `0.8.6` · Windows / 安卓桌面端 `0.10.0`（全量通用化版本）。最新 Release：[`openwrt-lite-v0.10.0`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/openwrt-lite-v0.10.0)。

## 通用化与支持范围（0.10.0 / 路由器端 0.8.6）

- **系统**：OpenWrt 23.05（opkg）、24.10（opkg）、25.12+（apk）——安装脚本同时适配 `apk` 与 `opkg`，按 `/etc/openwrt_release` 的 `DISTRIB_ARCH` / `DISTRIB_RELEASE` 选切片。
- **内置 UA 改写后端（UA2F）架构**：`mipsel_24kc`、`mips_24kc`、`aarch64_cortex-a53`、`aarch64_cortex-a72`、`aarch64_generic`、`arm_cortex-a7_neon-vfpv4`、`arm_cortex-a9_vfpv3-d16`、`arm_cortex-a15_neon-vfpv4`、`x86_64`；每架构分 `2305`（≤23.05）/ `2410`（≥24.10）两桶。
- **内置深澜认证程序（bitsrun）ABI**：`mipsle_softfloat`、`mips_softfloat`、`arm64`、`arm_v7`、`amd64`、`riscv64`（`mipsel*`→mipsle_softfloat、`mips*`→mips_softfloat、`aarch64*`→arm64、`arm_cortex-a7/a9/a15*`→arm_v7、`x86_64`→amd64、`riscv64`→riscv64）。
- **分发方式**：桌面端 / 安卓端内置 `assets/pkg/index.json` + 切片（`<arch>-<bucket>.tar.gz`，共 20 个）+ `base-only.tar.gz` 兜底；连接后按路由器 `capabilities --json` 上报的 `os.arch` 与 `os.release` 自动选片，未知架构或切片缺失时退 base-only（只装基础组件 + L3 伪装，UA 改写显示「未安装（无后端）」）。不再随包分发写死 mipsel 的单份 `openwrt-lite.tar.gz`；命令行用户可下载 Release 里的 `grayrouter-openwrt-lite-0.8.6.tar.gz`（整包，含 `bin/manifest.json` + `bin/`，路由器上 `install.sh` 自己按架构选文件）。
- **能力拆分**：`l3 on|off|status`（TTL / IPID / NTP，独立、无需任何 UA 后端）；`ua on|off|status`（UA 改写后端插槽，按 `/usr/lib/grayrouter-owrt/camo.env` 的 `CAMO_*` 变量，首版实现 ua2f，后续可接 ua3f）；`camo on|off|status` 保留为兼容入口（= l3 + ua）。`mode_switch` 识别 `swconfig` / `dsa` / `none`：DSA 一期只识别不自动切换（`router on|off --json` 返回 `switched:false`，WAN 配好即可认证）；`srun` 不再强制 router 模式（有可用 IPv4 的接口即可登录）。
- **边界**：R4AC（mipsel_24kc / 25.12）为人工实测基线；`x86_64` 另有 QEMU 冒烟（`desktop/tool/qemu_smoke.py`：25.12 apk / 24.10 opkg / base-only / 断网降级 4 用例，GitHub Actions `workflow_dispatch` 的 `qemu-smoke` job）；其它架构与 DSA 设备需真机反馈。

## 界面预览

| 仪表盘（上传/下载实时流量曲线） | 设置 → 软件更新（在线更新） |
|---|---|
| ![仪表盘](docs/screenshots/dashboard-traffic-curve.png) | ![软件更新](docs/screenshots/settings-update.png) |

> **⚠️ 0.6.10 起命令行组件管理器（manage.ps1 / srun-setup.ps1 / 组件管理器.cmd）已移除，全部功能并入桌面端 GrayRouter Desk：** 状态→仪表盘与体检页；组件安装/修复/卸载→「组件」页；伪装开关→「伪装」页；深澜账号/测试登录/自动认证→「深澜」页（支持门户自动检测）；更新→「更新」页；日志与诊断→「日志」页；打开 LuCI→「设置」页。下文历史章节中涉及命令行的内容仅为存档参考。

0.6.11：仪表盘移除中部快捷按钮栏。0.6.12：修复无边框窗口边缘拖拽缩放（DragToResizeArea）。
0.7.1：仪表盘卡片行为全面分级为 FlClash 仪表盘同款——卡片右上角固定「>」玻璃按钮，点击后仪表盘压上黑色 45% 遮罩（250ms 渐入）、液态玻璃详情面板从右侧滑入（easeOutCubic 250ms），左侧导航不遮不暗；×/点遮罩/ESC/再点「>」四种方式关闭；窄窗（<600px）面板自动改为底部升起。内存/存储、运行状态、上传/下载、服务状态四张卡接入详情面板：内存面板为 FlClash 内存卡同款分组（应用=进程 RSS 合计 / 内核 slab / 缓存 / 缓冲 / 可用）+「进程占用 Top」；服务状态卡原 inline 展开（基础组件 4 项说明）迁移进面板；capabilities 新增 `mem_cached_kb`/`mem_buffers_kb`/`mem_slab_kb`、`procs_detail`（/proc/*/statm 进程内存 Top6）、`net_devs`（/proc/net/dev 逐接口收发字节），旧版本路由器端对应行显示「—」。
0.7.2：①**伪装页与深澜页并入组件页**（导航 8 → 6：仪表盘/组件/体检/更新/日志/设置），伪装总开关+生效情况+四层原理、深澜账号表单+门户检测+测试登录+自动认证+体检全部内嵌在对应组件卡里；②新增 **config export/import**（`grayrouter-owrt config export` 把 /etc/grayrouter-owrt 与 ua2f 配置打成 tar.gz 直接输出 stdout——R4AC busybox 无 base64，桌面端传输层新增 execBytes 读原始字节；`config import --from` 恢复并按当前安装状态重启伪装与守护，导入前自动备份到 /tmp），桌面端组件页维护卡「导出配置/导入配置」（file_selector 系统对话框，导出含深澜账号并提示妥善保管）；③仪表盘网络模式改 **FlClash 出站模式同款 SegmentedControl**（AP 桥接|Router 路由，切另一段弹危险确认，Router 模式再点当前段=确认不回滚），删除原两颗切换按钮与重复说明；④视觉对齐走查（FlClash 实机截图对照，prism_ui 同源组件继承观感）；⑤**许可改为双层**：原创部分 MIT + NOCLAUDE 附加条款（禁 Claude 训练/生成/代理执行，见 LICENSE），第三方组件保留原许可（prism_ui/FlClash 图标/UA2F GPL-3.0、bitsrun AGPL-3.0、JetBrains Mono OFL）。
0.7.3：**仪表盘按开源热门方案调研重排（信息零重复）**——调研 FlClash（唯一主开关、信息只出现一次）、UniFi（先结论再分栏、低频收二级）、1Panel/linux-dash（资源监控首屏中部）、B 端 Dashboard 设计指南（概览只放最关注指标、低频收抽屉）后因地制宜：①**资源三卡上移**（运行状态 CPU/负载 + 内存 + 存储 一行，放第二屏；宽屏三卡/中屏两卡/窄屏单列）；②**伪装层卡去开关**（Hero 大圆是唯一伪装开关，卡片只留运行状态 + UA2F/TTL/IPID/NTP 分项点）；③**内网 IP 卡去重**（删大字 IP / 出口接口 / 复制按钮——Hero 已有，只留网关/DNS/WAN IPv4 + 模式分段控件）；④**服务状态卡去重**（删校验/运行时长/型号——Hero 已有，只留系统版本·内核 / SSH 连接 / 组件版本），卡片右上角只剩唯一「>」，**「打开体检页」入口挪进详情面板顶部**（GrDetailSpec 新增 action 主按钮能力）；⑤后端零改动，纯桌面端发布。
0.7.5：**仪表盘完整移植 FlClash 桌面尺寸体系**——4 列网格、列宽 min(room/4,440) 封顶、固定行高 top208/control64/middle176/summary120、每卡 SizedBox 宽高锁死、宽<860 走 flow 配对；行结构：Hero+上传下载合体卡 / 模式分段+深澜开关 tile / 伪装层/运行/内存/存储四小卡 / 网络信息+服务状态横排卡。
0.7.6：修复缩小窗口 Hero 状态卡消失（flow 布局补回置顶 Hero）。
0.7.4：**仪表盘内容总宽封顶居中（FlClash 同款）**——FlClash 源码做法是每列宽度封顶（`_maxColumnWidth=440`），超出部分变成两侧留白居中，卡片不随窗口无限拉宽；我们的卡片此前全是 `Expanded` 铺满行宽，窗口多宽卡片就多宽。现仪表盘内容加 `ConstrainedBox(maxWidth: 1100)` + `Center`，超宽窗口下卡片停止变宽、整体居中（真机 1500 宽窗口截图验证）。后端零改动。
0.7.0 体验版：①窄窗口（<600px）导航自动移到底部 NavigationBar（FlClash 手机版同款），最小窗口放宽 520×640；②网络信息卡新增 AP/Router 模式切换（玻璃按钮 + 危险确认弹窗：180 秒确认/自动回滚/切回 AP/确认模式）；③卡片点击分级——服务状态卡可展开"基础组件包含什么"（总控/开机服务/ua2f/配置逐项说明）、运行状态卡可展开温度与 DNS/网关明细，CPU 与负载 1/5/15 进度条化（阈值变色）；④伪装分项按 `camo modules --json` 模块注册表动态渲染（未来新增伪装能力登记即出现在界面）；⑤精简重复提示（伪装页 AP 横幅、Flash Cookie 行、设置页重复按钮）。
定位：独立的 OpenWrt **轻量后端/移植适配层**（CLI + procd 服务 + nftables 规则 + UA2F + 深澜认证，附离线依赖），
不是 LuCI 网页插件，也不是 Ubuntu 后端的子功能；原 `Ubuntuflie/` 与 Windows 面板未改动。
0.3.0 起程序按**组件**管理：基础组件 / 伪装组件 / 深澜认证组件可单独安装、修复、卸载，
并附带中文界面的电脑端“组件管理器”（`tools/manage.ps1`）。
0.3.1 起组件管理器会精确检测目标系统是否为 OpenWrt（`/etc/openwrt_release` 中 `DISTRIB_ID='OpenWrt'`），
横幅显示 `系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）`，不是 OpenWrt 则拒绝操作。
0.4.0 起组件管理器新增：**组件存在性预检**（每个操作前先查所需组件是否已安装，缺组件直接中文提示，防止硬执行报错）、
**overlay 空间预检**、**更新 OpenWrt Lite**（菜单 `u` / `-Action update`，把路由器端更新到本电脑安装包版本，保留账号与配置）、
**配置体检**（菜单 `c` / `-Action check-config`，检测账号/模式/网口/空间/内存够不够并给出结论）；
路由器端记录安装版本（`/etc/grayrouter-owrt/version`、`grayrouter-owrt version`、`component status` 的 `ver=`）。

0.5.0 起路由器端新增**机读接口**并做了**通用化**：`grayrouter-owrt capabilities [--json]`（后端/模式/系统/架构/内核/型号/包管理器/WAN 接口与 IPv4/LAN IP/overlay 余量/可用内存/工具探测）、`component status --json`、`component list --json`（组件支持矩阵：已安装/运行中/是否支持本机架构及原因/所需空间/说明）、`component verify --json`、`check-config [--json] [--expect-version V]`（12 项固定 id 的 `{id,name,status,text,hint}` + `pass/warn/fail/info` 汇总，有 fail 时返回 1）、`component update --from DIR --expect-version V [--force] --json`（同版本返回 `updated:false,reason:"same-version"`；版本不符/降级/空间不足/缺包/包校验失败分别给出中文 reason 并返回 1；成功返回 `from/to/ver/components/camo/camo_run/srun/srun_cfg/srun_auto/watch/verify/restored/log`）。`install.sh` 增加**架构守卫**（`--component all` 在非 `mipsel` 设备自动跳过 camo/srun；显式指定 camo/srun 则拒绝并提示，`--force-arch` 可覆盖）并同时适配 OpenWrt 25.12 的 `apk` 与旧版 `opkg`；AP 桥接模式下 `check-config` 的「运行模式」「认证接口」两项改为提示（info）而非不足（fail）。

0.5.0 起新增电脑端 **GrayRouter Desk 桌面端**（`openwrt-lite/desktop/`，Flutter + `dartssh2` 直连路由器 SSH，Windows 发布包 `grayrouter-desk-0.5.0-windows-x64.zip`）：FlClash 风格深色侧栏 8 页（概览 / 组件 / 伪装 / 深澜 / 体检 / 更新 / 日志 / 设置），业务规则仍只在路由器端一份，桌面端只做类型化调用（`--json`）、解析、展示与确认；内置更新包随安装包分发，更新时自动上传到路由器 `/tmp/gr-pkg` 解包并调用 `component update --json`；密码存入 Windows 凭据管理器（不落明文）、SSH 主机指纹 TOFU（首次信任、变化即拒绝）、输出脱敏、参数 `shellQuote` 转义；窗口由 Win32 runner 设置（1240×800、居中、最小 1020×680）。`tools/manage.ps1` 全部动作新增 `-Json` 机读输出，保留为 CLI / 兜底入口。详见 [`desktop/README.md`](desktop/README.md)。

0.6.0 起桌面端 **GrayRouter Desk** 前端整体改用 FlClash 同款 **prism_ui** 设计系统（`prism_ui ^0.1.3`，GPL-3.0，含 `shaders/liquid_glass.frag` 液态玻璃着色器）：`PrismApp`（`LiquidGlassQuality.ultra`）+ 可收起 `NavigationSidebar`（48/220 宽）+ 环境光背景 + `LiquidGlass` 玻璃面板 + `TonalButtonTheme(glass: true)` 玻璃按钮 + `TonalChip` 状态胶囊 + `GlyphIcon` 自绘图标 + `SegmentedControl` / `Chip` / `Switch` + `BannerHost` 顶部通知横幅 + `showFloatingDialog` 弹窗；8 页（概览 / 组件 / 伪装 / 深澜 / 体检 / 更新 / 日志 / 设置）全部重写为 FlClash 仪表盘风格（`SurfaceLevel.page/card/block/inset`、卡片圆角 24–32、等宽输出区 `SurfaceLevel.inset` + JetBrains Mono）。路由器端脚本与桌面端核心层逻辑不变（本版为界面与版本号升级，内置安装包同步重建为 0.6.0，安全模型不变）。

0.6.1 起桌面端的交互控件与 FlClash 对齐：次要操作统一用 `TonalButton`（raised surface 中性胶囊按钮，替代主色描边的 `OutlinedButton`），主操作仍用 `FilledButton`（主色胶囊），破坏性操作为 `AlertDialog(destructive: true)` 的最后一个红色文字按钮；顶栏/日志页操作按钮用 `TonalButtonTheme(glass: true)` + `TonalButtonGroup`（单块液态玻璃胶囊）；所有开关统一 `GrSwitch`（FlClash `DashboardSwitch` 同款尺寸包装）且整卡可点（伪装总开关、深澜自动认证），「记住密码」复选框改为 FlClash 表单行（标题在左、`Checkbox` 在右、整行可点）；三选一/二选一页签（日志三标签、登录方式）保持 `SegmentedControl`，深澜运营商四选一保持 `prism_ui Chip` 可选胶囊。
0.6.2：桌面端页面切换加入 FlClash `FadePageRoute` 同款 200ms 淡入淡出（侧栏 250ms 展开/收起与各 prism 组件内建动画保持不变）；修复发布包未随附 GPL-3.0 / OFL-1.1 许可证文本的问题——`pubspec.yaml` 现把 `assets/licenses/` 与字体许可打包进 `flutter_assets`，并附 `assets/licenses/README.md` 说明源码获取地址。路由器端脚本无功能改动。
桌面包（`grayrouter-desk-*.zip`）为**前端 + 后端一体包**：内置路由器端安装包（`data/flutter_assets/assets/pkg/openwrt-lite.tar.gz`），GUI 安装/更新无需单独下载 tar.gz；单独 tar.gz 仅供命令行 / `manage.ps1` 用户。
0.6.3：桌面端上传安装包（更新 / 组件安装 / 首次安装）时，顶栏进度条改为确定性百分比（`uploadBytes` 增加 `onProgress` 回调 → `AppState.busyProgress` → `LinearProgressIndicator(value:)` + 顶栏百分比数字），其余短操作保持不定进度。
0.6.4：桌面端窗口改为 FlClash 同款无边框样式——隐藏原生标题栏（`window_manager 0.4.0`，固定该版本：0.5+ 依赖本项目已移除的 `nativeapi`，不回引），顶栏标题区可拖拽、双击最大化/还原，右上角为原生 Windows 风格自绘按钮（最小化 / 最大化·还原 / 关闭，关闭悬停红色）。
0.6.5：概览页「存储与内存」改为 FlClash 内存卡同款分段进度条（`GrBar`：整圆角 8 高、分段 2px 间隔、250ms Easing.standard 动画）；为此路由器端 `capabilities --json` 新增 `overlay_used_kb` / `overlay_total_kb` / `mem_total_kb` 字段（旧版脚本仍兼容，显示 `-`）。阈值：已用 ≥90% 或剩余 <1MB 为紧张，≥80% 或 <2MB 为偏紧。
0.6.6：桌面端补上与命令行一致的**自动探测路由器**——设置页新增「自动探测路由器」按钮（候选顺序：当前配置 → 192.168.60.2（AP）→ 192.168.168.1（router）→ 本机网段 .1/.2），逐个 SSH 连接并验证 OpenWrt；找到后写入配置并自动连接；显式连接失败时也会自动探测一次。路由器端无改动。
0.6.7：深澜账号管理对齐原 Ubuntu 项目约定——运营商新增「校园网」（user_type 空，原项目 `CampusLogin.cs` 注释明确 unicom/cmcc/telecom/空=校园网），`srun set` 允许空 user_type；新增 `srun detect [--json]` 门户自动检测（在默认路由接口探测 generate_204：204=已直连、3xx 重定向给出 Location 门户地址、200=门户页），桌面端深澜页加「自动检测门户」按钮，重定向门户自动填入 domain。路由器无 curl/wget，用 nc 手写 HTTP 请求实现。
0.6.8：概览页整页重排为 FlClash 仪表盘同款响应式网格（4/2/1 列）并改名「仪表盘」——服务状态（绿）、伪装组件（玻璃卡 + 玻璃开关 + UA2F/TTL/IPID/NTP 分项状态点）、网络信息（模式/出口/LAN/网关/DNS/WAN）、运行内存（紫）、存储 overlay（橙）、运行状态（CPU 占用率双采样差分、负载 1/5/15、连接数、在线设备、进程数；R4AC 无温度传感器，如实标注）、玻璃快捷操作条；对 OpenWrt 原生功能只读不接管。为此路由器端 capabilities 新增 gateway/dns/load1/5/15/uptime_s/procs/conntrack/leases/stat_idle/stat_total 字段（电脑端做 CPU 差分）。
0.6.9：仪表盘按 **FlClash v0.9.3 实机截图**重排版——全宽玻璃 Hero（状态胶囊 + 大号当前 IP + 设备/运行/出口 + 大圆形伪装开关）、上传/下载双卡（累计流量 + 两次刷新平均速度）、伪装层/深澜自动认证两张开关卡、内网 IP 卡（大字 + 复制 + 网关/DNS/WAN）、存储/内存进度卡；capabilities 新增 net_iface/net_rx_bytes/net_tx_bytes（电脑端差分算速度）。

## 一键部署

### 方式 A：电脑通过 SSH 部署（推荐）

在仓库根目录（或任意目录）执行，脚本会自动打包 `openwrt-lite/`、通过 SSH 上传（不依赖 scp，
兼容 Dropbear）、执行 `install.sh --install-deps`、开启伪装并输出状态：

```sh
sh openwrt-lite/deploy.sh root@192.168.60.2 -i <SSH私钥路径>
```

- 默认目标 `root@192.168.60.2`，可用 `-p` 指定 SSH 端口；
- `--no-camo` 只安装不开启伪装；`--no-deps` 跳过离线依赖安装；
- 不会切换 router 模式，不会改 IP / Wi-Fi / 网络配置。

### 方式 B：路由器上从 GitHub Release 拉取

```sh
wget -O /tmp/gr-bootstrap.sh https://raw.githubusercontent.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/main/openwrt-lite/bootstrap.sh
sh /tmp/gr-bootstrap.sh
```

或从 Release Assets 下载 `grayrouter-openwrt-lite-0.8.6.tar.gz` 传到路由器，解包后 `sh install.sh --install-deps`
（也可加 `--component camo|srun|base` 只装某个组件；`bootstrap.sh` 同样支持 `--component`）。
`bootstrap.sh` 支持 `--url <镜像/局域网地址>`；校验 `.sha256` 存在时自动核对。整包内含 `bin/manifest.json` 与各架构二进制，`install.sh` 会按本机架构与系统版本自动选取。

AI 代理可通过 [`AI_DEPLOY.md`](AI_DEPLOY.md) 按固定步骤完成部署与验收。

## 安装

把整个 `openwrt-lite/` 目录传到路由器（例如 `/tmp/openwrt-lite`），以 root 执行：

```sh
sh install.sh                          # 默认 all：基础 + 伪装 + 深澜认证（等同旧版完整安装）
sh install.sh --component camo         # 只安装/修复伪装组件（自动带基础组件）
sh install.sh --component srun         # 只安装/修复深澜认证组件（自动带基础组件）
sh install.sh --component base         # 只安装基础组件
```

组件划分（0.3.0 新增）：

| 组件 | 包含 | 说明 |
|---|---|---|
| 基础组件 `base` | `/usr/sbin/grayrouter-owrt`、`/etc/init.d/grayrouter-owrt`、`/etc/grayrouter-owrt/config` | 总控命令、开机规则服务、默认配置；`camo` / `srun` 都依赖它，安装时会自动带上 |
| 伪装组件 `camo` | `/usr/bin/ua2f`、`/etc/init.d/ua2f`（+ 总控里的 TTL/IPID/NTP 规则） | 依赖 libnetfilter-*；只装深澜组件时不需要这些库 |
| 深澜认证组件 `srun` | `/usr/lib/grayrouter-owrt/bitsrun.gz`、`/etc/init.d/grayrouter-srun`、`/etc/grayrouter-owrt/srun.yaml` | 上游 bitsrun 压缩程序、值守服务、账号配置模板 |

安装写入：

| 路径 | 说明 |
|---|---|
| `/usr/bin/ua2f` | 【伪装组件】UA2F 二进制（758 KB，动态链接） |
| `/etc/init.d/ua2f` | 【伪装组件】UA2F 的 procd 服务脚本 |
| `/etc/init.d/grayrouter-owrt` | 开机恢复 TTL/IPID/NTP nft 规则、后台 HTTP 校时 |
| `/usr/lib/grayrouter-owrt/bitsrun.gz` | bitsrun 静态二进制（压缩后 3.1 MB，解压后 9.4 MB；调用时临时解压到 `/tmp`） |
| `/etc/init.d/grayrouter-srun` | 深澜自动认证 procd 服务（`srun auto on` 后才启用） |
| `/usr/sbin/grayrouter-owrt` | 总控命令 |
| `/etc/grayrouter-owrt/config` | 配置（已存在时保留） |
| `/etc/grayrouter-owrt/srun.yaml` | 深澜认证配置模板（已存在时保留；含校园网密码，权限 600） |

安装脚本本身**不会**开启伪装、启用服务或改动网络。安装时会备份同名的既有文件到
`/etc/grayrouter-owrt/backup-install-<时间>/`。

> 电脑侧脚本都留在电脑上运行、不安装进路由器：[`tools/manage.ps1`](tools/manage.ps1) 是 0.3.0 新增的中文**组件管理器**（安装/卸载组件 + 填账号 + 测试登录 + 自动认证开关），[`tools/srun-setup.ps1`](tools/srun-setup.ps1) 是 0.2.1 的纯深澜填写助手（仍可用）。

### 组件化安装与卸载（0.3.0 新增）

路由器端提供组件管理命令（中文输出）：

```sh
grayrouter-owrt component status                         # 组件状态：基础/伪装/深澜认证（安装、运行、账号、auto）
grayrouter-owrt component install camo|srun|all          # 安装/修复组件（需路由器本地有安装包，如 /tmp/openwrt-lite）
grayrouter-owrt component remove camo|srun|base|all [--purge-config]
                                                         # 随时卸载组件
sh uninstall.sh --component camo                         # 等价于 component remove camo
sh uninstall.sh --component srun [--purge-config]        # 卸载深澜组件，默认保留 srun.yaml
```

- 卸载**伪装组件**：停止并删除 UA2F 程序/服务/配置，删除 4 张伪装 nft 表，恢复 `system.ntp.enable_server` 原值；
  保留基础组件与深澜组件。
- 卸载**深澜认证组件**：删除 `bitsrun.gz`、`grayrouter-srun` 服务与运行日志；**默认保留 `srun.yaml` 账号配置**，
  加 `--purge-config` 才删除（会删密码）；重装组件后原账号可继续用。
- 卸载**基础组件**需先卸载 `camo` 与 `srun`（且没有 `srun.yaml`，或带 `--purge-config`）；`all` 整体卸载在 router 模式下会被拒绝。
- `component install` 需要安装包在路由器上（自动查找 `/tmp/openwrt-lite`、`/tmp/gr-pkg/openwrt-lite`、`/tmp/grayrouter-owrt-install`）；
  电脑端组件管理器的“安装/修复”会自动上传包到 `/tmp/gr-pkg` 再调用它，用完删除。
- 安装/卸载组件都不会切换 router 模式、不会改 IP/Wi-Fi；系统依赖库（`libnetfilter-*`）保留。

### 中文组件管理器（电脑双击 `组件管理器.cmd`）

`tools/manage.ps1` 是 0.3.0 新增的电脑端**全中文菜单**工具；桌面启动器 `组件管理器.cmd` 会自动带上 SSH 私钥调用它：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\manage.ps1 -Key "D:\path\to\id_rsa_r4ac"
```

- 自动探测路由器（AP `192.168.60.2` / router `192.168.168.1`），顶部中文摘要显示：系统版本、**程序版本**（路由器端 / 电脑安装包，是否一致、能否更新）、
  当前模式、伪装组件（未安装 / 已安装·未开启 / 运行中）、深澜认证组件（未安装 / 账号未填 / 账号已填）、自动认证开关、WAN 接口与在线探测；
- **系统检测（0.3.1）**：探测时远程读取 `/etc/openwrt_release`，精确要求 `DISTRIB_ID='OpenWrt'` 才认定为 OpenWrt（不再只是 `grep OpenWrt`），
  横幅显示 `系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）    （检测通过：/etc/openwrt_release 中 DISTRIB_ID=OpenWrt）`；
  目标有响应但不是 OpenWrt 时直接拒绝操作（错误提示第 4 条说明），不会上传或改动任何文件；
- **组件存在性预检（0.4.0）**：每个操作执行前先检测所需组件是否已安装（基础 / 伪装 / 深澜），缺组件时不硬执行，
  直接中文提示「× XX 组件未安装，无法执行…→ 请先选菜单 X 安装/修复」；菜单中未安装组件的条目会标注 `← 未安装（先选 1 / 5）`。
  路由器端同样加了守卫：组件缺失时 `camo on`、`srun set|login|auto on` 等给出中文错误并返回 1，`camo off`/`srun auto off` 提示“无需关闭”返回 0，
  不会写出半截配置或清掉 NTP 原值；
- **overlay 空间预检（0.4.0）**：安装/更新前读取 `/overlay` 剩余空间；全新安装按组件估算（基础 300KB / 伪装 1MB / 深澜 3.3MB / 全部 4.2MB），
  覆盖更新只需少量余量（已安装组件按 200KB 计）；不够时拒绝并提示先卸载不用的组件（退出码 1）。路由器端 `install.sh` 在空间偏紧时也会打印警告；
- 菜单（全中文）：
  - 【伪装组件】`1` 安装/修复，`2` 开启伪装（camo on），`3` 关闭伪装（camo off），`4` 卸载伪装组件；
  - 【深澜认证组件】`5` 安装/修复，`6` 填写/修改深澜账号，`7` 测试深澜登录，`8` 开启/关闭自动认证，`9` 卸载深澜认证组件；
  - 【查看与维护】`s` 全部状态，`l` 深澜日志（自动脱敏），`d` 诊断信息，`c` **配置体检**，`u` **更新 OpenWrt Lite**，`0` 退出；
- **配置体检 `c`（0.4.0）**：逐项给出 `[通过]/[警告]/[不足]/[提示]` 与修复建议——系统、基础/伪装/深澜组件、深澜账号（门户是否示例值 / 学号 / 运营商 / 密码）、
  是否 router 模式、认证接口 IPv4、联网状态、自动认证、overlay、内存、版本一致性；末尾给出结论「配置足够，可以登录校园网」或「配置还不够，共缺 N 项：…」；
  非交互 `-Action check-config` 退出码 0=足够、1=不够；
- **更新 `u`（0.4.0）**：把路由器端更新到本电脑安装包版本（读 `openwrt-lite/VERSION`）。只更新已安装的组件（基础总在；已装 `camo`/`srun` 则覆盖，
  全新未安装时安装全部），保留 `srun.yaml` 与 `config`，旧文件备份到 `/etc/grayrouter-owrt/backup-install-*`，不改网络/IP/Wi-Fi/模式；
  版本一致时需再确认才重装/修复（非交互 `-Yes` 只确认、重装还需 `-Force`）；电脑安装包比路由器旧时警告并拒绝（除非 `-Force`）；
  更新后此前在运行的伪装层会自动恢复（必要时补 `camo on`）、自动认证守护会重启；非交互 `-Action update -Yes`（重装加 `-Force`）；
- 版本记录（0.4.0）：`install.sh` 把安装包 `VERSION` 写入 `/etc/grayrouter-owrt/version`；`component status` 机读行末尾 `ver=...`，
  中文标题显示 `组件状态（GrayRouter OpenWrt Lite 0.4.0）`；新增 `grayrouter-owrt version` 命令；
- 选 `6` 会先打印“深澜认证怎么用（照着做）”：接线 → `router on` → 填门户/学号/运营商/密码 → 测试登录 → 开自动认证，
  并显示**运营商选项**：`1) 中国移动 cmcc`、`2) 中国联通 cucc`、`3) 中国电信 ctcc`、`4) 其他（学校自定义值）`；
  密码不回显、输两次确认，经 SSH 标准输入写入，不进命令行、不在本地落盘；
- 安装/更新组件时把本地 `openwrt-lite` 打包上传到路由器 `/tmp/gr-pkg`，执行 `install.sh --component ... --install-deps` 后删除；
  卸载由路由器总控直接完成（不上传包）；
- 非交互（供自动化/测试）：`-Action status|components|install-camo|remove-camo|camo-on|camo-off|install-srun|remove-srun|srun-check|srun-fill|srun-login|srun-auto-on|srun-auto-off|logs|diag|check-config|update`；
  `srun-fill` 配合 `-Domain -Username -UserType -Password` 写入；`remove-srun -PurgeConfig` 同时删除账号配置；`check-config` 退出码 0/1 表示配置够/不够；
- 依赖：Windows 10/11 自带 `ssh.exe` 与 `tar.exe`（或 Git for Windows 的 tar）；私钥权限需仅当前用户（见下）。

### 依赖

UA2F 动态链接以下库：

- 已内置：`libc`、`libgcc_s.so.1`、`libuci.so.20250120`（各系统自带对应版本）、`libmnl.so.0`
- 需要安装：`libnetfilter-queue1`、`libnetfilter-conntrack3`、`libnfnetlink0`
- 另需：`libatomic.so.1`（目标系统若没有，会一并按缺失提示）

缺依赖时运行 `sh install.sh --install-deps`：先试本目录 `deps/*.apk` 离线安装（仅 apk 系统且内核/架构匹配时有效，R4AC / OpenWrt 25.12.6 / 内核 6.12.112 的 4 个 APK：`libnetfilter-queue1-1.0.5-r4.apk`、`libnetfilter-conntrack3-1.1.0-r1.apk`、`libnfnetlink0-1.0.2-r1.apk`、`kmod-nf-conntrack-netlink-6.12.112-r1.apk`），仍缺则按缺失库对应的包名在线安装（`apk add` / `opkg update && opkg install`，包名 `libnetfilter-queue1`、`libnetfilter-conntrack3`、`libnfnetlink0`、`kmod-nf-conntrack-netlink`）。在线装不上（无外网、软件源不可用、缺 `CONFIG_NF_CONNTRACK_NETLINK`、空间不足等）时会列出缺失库、原因与处理提示，并以非 0 退出，不会静默成功。`deps/` 只是「内核匹配时」的离线快捷缓存，其他架构/内核走在线源即可。

## 命令

```sh
grayrouter-owrt status                  # 模式、LAN/WAN、时间、伪装层、资源
grayrouter-owrt camo on                 # 开启伪装层并设为开机恢复（= l3 on + ua on）
grayrouter-owrt camo off                # 关闭并清理 nft 规则/UA2F 服务
grayrouter-owrt camo status             # 仅查看伪装层
grayrouter-owrt camo rules              # 仅重载 nft 规则（开机服务调用）
grayrouter-owrt l3 on|off|status        # 仅 TTL/IPID/NTP（独立，不依赖 UA 后端）
grayrouter-owrt ua on|off|status        # 仅 UA 改写后端（按 camo.env 插槽，首版 ua2f）
grayrouter-owrt capabilities --json     # 机读能力（os.arch/os.release/components/mode_switch/providers 等）
grayrouter-owrt timesync                # 用 HTTP Date 头校准系统时间
grayrouter-owrt router on|off|confirm   # 切换路由模式 / 恢复 AP 模式 / 确认不回滚
grayrouter-owrt srun status             # 深澜认证状态（不显示密码）
grayrouter-owrt srun check              # 体检：模式/WAN IPv4/是否在线(204)/配置/auto/建议（只读）
grayrouter-owrt srun set --domain D --username U [--user-type T] --password-stdin
                                        # 写入/更新 srun.yaml 的 form 字段（密码走 stdin，不进命令行）
grayrouter-owrt srun login [--iface IF] [--auto] [--debug]
                                        # 手动认证一次（需 router 模式且 WAN 有 IPv4）
grayrouter-owrt srun auto on|off        # 开机自动认证 + 掉线重登守护
grayrouter-owrt version                 # 显示路由器端 OpenWrt Lite 版本（0.4.0）
grayrouter-owrt component status        # 组件状态（基础/伪装/深澜；含程序版本；中文）
grayrouter-owrt component install camo|srun|all|base   # 安装/修复/更新组件（需本地安装包）
grayrouter-owrt component remove camo|srun|base|all [--purge-config]  # 卸载组件
grayrouter-owrt diag                    # 排障信息
```

配置在 `/etc/grayrouter-owrt/config`，常用项：

- `GR_TTL=128`
- `GR_UA2F_PORT=10110`
- `GR_IPID_RANDOMIZE=1`
- `GR_NTP_REDIRECT=1`
- `GR_HTTP_TIMESYNC=1`、`GR_TIME_URLS="http://www.baidu.com http://www.qq.com"`
- `GR_LAN_IP=192.168.168.1`（仅 router 模式使用）
- `GR_SRUN_INTERVAL=60`、`GR_SRUN_IFACE=`（深澜自动认证检查间隔、认证网卡；留空自动取 `network.wan.device`）

## 深澜（srun）认证（0.2.0 新增，0.2.1 填写助手，0.3.0 组件化管理）

`openwrt-lite/` 现在自带深澜认证，实现方式是 **上游 `bitsrun`（BitSrunLoginGo v1.6.8）静态二进制 + 本适配层的
轻量 shell 封装**，不是重写 srun 协议：

- 为什么用上游：原 Ubuntu 项目也是调用 `bitsrun`（`Ubuntuflie/bin/grayrouter-auth.sh`、Windows 面板
  `CampusLogin.cs`），协议久经使用；R4AC 上没有 `base64` / `sha1sum` / `openssl` / `curl`，
  纯 shell 重写 srun 加密与签名不现实。
- 为什么选 `mipsle_softfloat`：MT7628AN 无硬件浮点，上游默认 `linux_mipsle` 版实测
  `Illegal instruction`；`bitsrun_linux_mipsle_softfloat.tar.gz` 可正常运行。

### 傻瓜式填写：电脑侧助手 `tools/srun-setup.ps1`（或组件管理器菜单 6）

> 0.3.0 起推荐直接双击桌面 `组件管理器.cmd` → 选 `6` 填写深澜账号（全中文、带运营商菜单，并能安装/卸载组件）。
> `tools/srun-setup.ps1` 保留为纯深澜填写助手，适合只做“填账号”这一件事；两者都调用路由器上的 `srun set/check`。

Windows PowerShell 5.1+ 脚本（需要本机自带 OpenSSH 客户端 `ssh.exe`），一条命令完成“找路由器 → 看状态 → 填账号 → 写配置 → 试登录”：

```powershell
# 在仓库根目录；-Key 为登录 R4AC 的 RSA 私钥（Dropbear 不接受 ed25519）
powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\srun-setup.ps1 -Key "D:\path\to\id_rsa_r4ac"
```

脚本流程：

1. **自动探测路由器**：默认尝试 `192.168.60.2`（AP 模式）与 `192.168.168.1`（router 模式），按本机网段优先；也可 `-Router` 指定；
2. **显示 `srun check` 体检**：当前模式、认证接口 IPv4、联网探测（HTTP 204）、配置是否已填、auto/watch、最近一次结果；
3. **交互填写**：`domain`（学校门户，回车沿用原值）、`username`（学号）、`user_type`（菜单选 1=cmcc 移动 / 2=cucc 联通 / 3=ctcc 电信 / 4=其他）、密码（不回显、输两次确认）；
4. 调用路由器 `grayrouter-owrt srun set ... --password-stdin` 写入 `/etc/grayrouter-owrt/srun.yaml`（权限 600，旧文件备份为 `srun.yaml.bak`）；密码经 SSH 标准输入传输，不出现在命令行与本地临时文件；
5. **router 模式**：询问是否立刻 `srun login --debug` 测试；失败可再用 `--auto`（自动探测 acid/enc）重试；成功后询问 `srun auto on`；
   **AP 模式**：提示无法真登录，只保存配置，并询问是否先开启自动认证（切到 router 模式后自动接管）；
6. 最后再显示一次体检与结论。

非交互（给 AI/自动化）：`-Yes -Domain <D> -Username <U> -UserType <T> -Password <P>`（`-Password` 会留在命令行历史，日常请用交互输入）；`-NoTest` 跳过登录测试。

> Windows 自带 OpenSSH 要求私钥文件权限仅当前用户可读，否则报 `Bad permissions`。首次使用可执行：
> `icacls "<key路径>" /inheritance:r /grant:r "<你的Windows用户名>:F"`（Git Bash 的 ssh 不受影响）。
> 注意：`srun-setup.ps1` 需在路由器已部署 0.2.1+（含 `srun set` / `srun check`）后使用；密码不会显示，但请勿把 `srun.yaml` 或日志发到公开渠道。

### 配置（手动方式）

```sh
# 1) 切到 router 模式，WAN 口（原 WAN 口 / eth0.2）接校园网并拿到 IPv4
grayrouter-owrt router on
grayrouter-owrt router confirm          # 180 秒内确认

# 2) 填配置：最快是把原 Ubuntu 上已验证的 ~/Config.yaml 覆盖过来
#    （注意路由器路径是 /etc/grayrouter-owrt/srun.yaml，权限必须是 600）
vi /etc/grayrouter-owrt/srun.yaml
#    至少填 form.domain（学校深澜门户域名/IP）、form.username、form.password；
#    user_type / acid / enc 按学校实际情况，默认值来自 bitsrun 示例。

# 3) 手动认证一次（acid/enc 不确定时可加 --auto 自动嗅探）
grayrouter-owrt srun login
grayrouter-owrt srun login --auto --debug

# 4) 确认没问题后开启自动认证（开机 + 每 60 秒检查）
grayrouter-owrt srun auto on
grayrouter-owrt srun status
```

- 自动流程：`grayrouter-srun` 服务运行 `grayrouter-owrt srun watch`（纯 shell 循环，内存很小）；
  只有 **router 模式 + WAN 有 IPv4** 时才动作；先用 `nc` 探测 `connect.rom.miui.com/generate_204`，
  不是 204 才调用 bitsrun 登录（一次性执行，失败返回非 0）。
- bitsrun 不做常驻 guardian：每次登录时从 `/usr/lib/grayrouter-owrt/bitsrun.gz` 解压到
  `/tmp/.grayrouter-bitsrun`（9.4 MB tmpfs），执行完立即删除；失败不会留下临时二进制。
- 日志：`/tmp/grayrouter-srun.log`（最近输出）、`/tmp/grayrouter-srun.last`（最近一次时间/接口/返回码）、
  `/tmp/grayrouter-srun-watch.log`（自动守护记录）。

### 已知限制（必须知道）

- **未在真实学校门户上验证登录成功**：当前路由器在有线实验网络中（上游是 Ubuntu 软路由），
  没有学校 srun 门户与账号；已验证的是二进制兼容性、配置解析、失败路径、日志、守护服务启停。
- 需要 router 模式且有真实校园网 WAN 才能端到端登录；AP 模式下 `srun login` 不带 `--iface` 会拒绝执行，
  `srun auto` 也不会登录。
- 不支持注销：上游 bitsrun 只做登录；注销请用学校门户/原 Windows 面板。
- 不支持 PPPoE / 802.1X；`router on` 的 WAN 仍是 DHCP。
- 资源紧张：bitsrun 运行 RSS 约 8 MB，叠加 9.4 MB `/tmp` 解压占用，登录瞬间需要约 17 MB；R4AC 64 MB 内存下
  建议只做一次性登录 + 低频检查，不要手动常驻 guardian，也不建议在 router 模式下叠加更多服务。
- 若门户参数不匹配，用 `srun login --auto --debug` 排查；配置里保持
  `settings.guardian.enable: false`、`settings.backoff.enable: false`（否则 one-shot 可能不退出）。

## 5 项伪装能力现状

| # | 检测面 | 轻量版实现 | 说明 |
|---|---|---|---|
| 1 | 反 UA 检测 | UA2F `REDIRECT` 透明代理 + `nft` 表 `inet ua2f` | 只处理明文 HTTP；HTTPS 不处理（不解密、不装证书）。UA2F 为保持包长，会把自定义 UA 截断/空格补齐到原 UA 长度：原 UA 很短（如 wget/某些 App）时结果是不完整 UA，这是 UA2F 的设计限制，不是完整统一 UA。 |
| 2 | 反 IPID 检测 | `nft` 表 `ip grayrouter_ipid`：postrouting 对未分片 IPv4 包 `ip id set numgen random mod 65536` | 轻量替代 `rkp-IPid`/UA3F 的 IPID 选项，不依赖内核模块。仅对经过本机路由/NAT 的转发流量有效；分片包不处理，避免破坏重组。不是 `rkp-IPid`。 |
| 3 | 反 TTL 检测 | `nft` 表 `ip grayrouter_ttl`：postrouting `ip ttl set 128` | 替代 `kmod-iptables-ipopt`（OpenWrt 25.12 默认无 iptables）。仅路由/NAT 转发路径有效。 |
| 4 | 反 Flash Cookie 检测 | **未实现** | 没有通用规则可直接套用；需要先在学校 AC/网关侧抓包确认 Flash Cookie 的流量特征，再写定向规则。本适配层不做 MitM/HTTPS 解密。 |
| 5 | 反时间戳 / NTP | OpenWrt 自带 `sysntpd` 开启 NTP 服务器（`system.ntp.enable_server=1`，监听 123/udp）；`nft` 表 `ip grayrouter_ntp` 将 `br-lan` 的 123/udp DNAT 到本机 LAN IP:123；额外提供 `timesync`（HTTP Date 校时） | 当前实测网络出站 UDP 123 不可达，`sysntpd` 回复 `LI=3 / Stratum=16`（未同步），普通 NTP 客户端可能拒绝。`timesync` 只能校准系统时钟，不能让 `sysntpd` 获得有效上游同步。实际使用需要 router 模式下 WAN 能访问可用 NTP 源，或在上游软路由提供可达的 NTP 服务器。 |

> 重要：AP 模式下本机是二层桥接，客户端经 Wi-Fi/交换机转发的帧不进入本机 netfilter 的
> `prerouting/postrouting` 链路，第 1–3、5 项仅对本机自身发起的流量生效。
> 要对下游共享设备生效，必须切到 `router` 模式（NAT/L3 转发）。

## 性能开销（R4AC 实测，2026-12-19）

测试环境：R4AC（MT7628AN 单核 580 MHz，64 MB RAM，100M 网口），OpenWrt 25.12.6，AP 模式，`camo on`。

| 指标 | 实测值 |
|---|---|
| 空闲内存 | 总 57,984 KB；已用约 20–21 MB；可用约 16.7–17.4 MB |
| UA2F 进程 | RSS 约 1.1–2.1 MB，常驻 3 线程，监听 10110/tcp |
| sysntpd（NTP 服务器） | RSS 约 1.4 MB |
| UA2F 空闲 CPU | 启动后约 33 分钟累计 `utime=1, stime=4`（0.05 s），空闲接近 0 |
| Overlay 占用 | 8.8 MB 中已用 1.4 MB，剩余约 7.4 MB（0.1.0）；装入 bitsrun.gz 后已用 4.7 MB、剩余约 4.1 MB（0.2.0）；0.3.0 实测已用约 4.5 MB、剩余约 4.3 MB（只保留 1 份安装备份，组件增删后不变）；0.4.0 更新后实测已用约 4.5 MB、剩余约 4.4 MB（多 1 个版本文件） |
| 16 MB 明文 HTTP 下载（路由器发起，本机 100M 链路） | 绕过 UA2F：3 s / 3 s；经 UA2F：3 s / 4 s；UA2F 额外 CPU 约 0.28–1.0 s/16 MB |
| bitsrun（深澜登录一次性执行） | 运行 RSS 约 8 MB；仅认证瞬间存在，约 6 秒内结束（失败路径实测）；`/tmp` 临时解压 9.4 MB |

结论：

- **当前 AP 模式**：下游设备流量是二层桥接，不进入本机 L3/nft 规则，伪装层目前只影响路由器
  自身发起的流量，对手机/电脑上网基本无感。
- **router 模式**：TTL/IPID 是每包一条 nft 规则，开销很小；NTP 劫持只匹配 udp 123；
  UA2F 会把除 22/443 外的所有 TCP 重定向到用户态（明文 HTTP 及其它非 443 端口），
  大流量 HTTP 下载会有可见的 CPU 占用和少量吞吐下降；HTTPS 直接放行，不经过 UA2F。
  真正瓶颈仍是 MT7628AN 的 NAT/转发能力和 100M 口，普通网页/视频使用问题不大，
  不建议在这台设备上跑大流量明文 HTTP 下载或叠加更多重型服务。
- 以上为 AP 模式下的路由器本机测试，**router 模式下下游客户端吞吐尚未实测**。

## 许可证

**GPL-3.0（2026-12-22 起）**：本仓库原创部分（grayrouter-owrt 脚本、脚本工具、桌面端原创代码、文档）以
**GNU GPL-3.0** 发布，全文见仓库根 [`LICENSE`](../LICENSE) 与本目录 [`LICENSE`](LICENSE)；
0.7.2–0.8.3 曾使用 MIT + NOCLAUDE 附加条款，2026-12-22 起统一为 GPL-3.0（桌面端链接的 prism_ui 本身即 GPL-3.0）。
第三方组件保留原许可：UA2F 4.10.2 来自 <https://github.com/Zxilly/UA2F>（GPL-3.0，许可证全文见
[`licenses/UA2F-GPL-3.0.txt`](licenses/UA2F-GPL-3.0.txt)）；`deps/` 为 OpenWrt 25.12.6 官方
`mipsel_24kc` 构建产物。bitsrun / BitSrunLoginGo 1.6.8 来自 <https://github.com/Mmx233/BitSrunLoginGo>
（AGPL-3.0，许可证全文见 [`licenses/BitSrunLoginGo-AGPL-3.0.txt`](licenses/BitSrunLoginGo-AGPL-3.0.txt)）。
prism_ui 设计系统与 FlClash 图标为 GPL-3.0（见 `desktop/assets/licenses/`）。
完整清单、来源与许可见 [`THIRD_PARTY.md`](THIRD_PARTY.md)。

## router 模式切换（未在真机执行验证）

`grayrouter-owrt router on` 会：

1. 将当前 AP 的 `/etc/config/{network,firewall,dhcp,system,wireless}` 备份到
   `/etc/grayrouter-owrt/backup-ap/`；
2. 用 `swconfig` 的 switch_vlan 将 VLAN1 设为 LAN（`4 2 6t`）、VLAN2 设为 WAN（`0 6t`），
   WAN 口设备 `eth0.2`，`network.wan` 为 DHCP 客户端；
3. 将 LAN 地址改为 `192.168.168.1/24`，开启 LAN DHCPv4，关闭 LAN DHCPv6/RA/NDP；
4. 新建 firewall `wan` zone 和 `lan→wan` forwarding（masq + mtu_fix）；
5. 若伪装层已开启，自动把 NTP 劫持目标更新为新 LAN IP；
6. **180 秒自动回滚保护**：后台等待 180 秒，期间若未执行 `grayrouter-owrt router confirm`，
   自动执行 `router off --no-guard` 恢复 AP 配置。

`grayrouter-owrt router off` 从备份恢复 5 个配置并关闭伪装层，然后重启网络、重启 Wi-Fi。
**该流程尚未在真机上实际切换验证**，因为切换后会改 LAN 网段并短暂失联，需要现场可接
R4AC Wi-Fi 或 LAN 口才能恢复。执行前请确认现场可操作，并先保存一份完整配置备份
（`sysupgrade -b`）。

## 验证记录（2026-12-19，R4AC-AP / AP 模式）

已完成：

- `sh deploy.sh root@192.168.60.2 -i <key>` 电脑侧一键部署实测通过（2026-12-19 19:39 / 19:42）：
  Git Bash 下打包上传、备份旧文件（只保留最近 1 份）、保留已有配置、`camo on`、状态输出正常，退出码 0；
- `bootstrap.sh` 通过局域网 HTTP 模拟 Release 下载实测通过（19:41）：下载 360 KB 安装包、
  `.sha256` 校验通过、解包、安装、`camo on`，退出码 0；
- `sh install.sh` 安装成功，备份既有文件，配置权限 `600`，服务默认未启用；
- `grayrouter-owrt camo on` 后 UA2F 进程运行，日志：
  `Starting in REDIRECT mode on listen port 10110`；
- nft 表全部建立：`inet ua2f`、`ip grayrouter_ttl`、`ip grayrouter_ipid`、`ip grayrouter_ntp`；
- 路由器发起本机 HTTP 请求时 TTL/IPID 规则计数器递增；
- 临时开启 `handle_intranet=1` 向本机 HTTP 回显服务器发请求：原 UA `FinalProbeRewrite`（17 字节）
  被改写为 `Mozilla/5.0 (Wind`（等长截断，符合 UA2F 设计）；恢复 `handle_intranet=0` 后
  内网请求正常放行不拦截；
- 公网 HTTP（`http://www.baidu.com`）与 HTTPS（`https://www.baidu.com`）从路由器均访问成功
  （HTTPS 未被劫持/破坏）；
- `grayrouter-owrt timesync` 用百度 HTTP Date 将路由器时间从落后 1188 秒校准为当前时间；
- NTP 服务器监听 123/udp，PC 发送 SNTP 请求收到 48 字节响应；当前回复 `LI=3, Stratum=16`
  （见第 5 项限制）；
- `camo off` 后 UA2F 停止、nft 自定义表清空、服务停用、`enable_server` 恢复原值；
  `camo on` 重新全部建立；
- 模拟开机：手工删除三张自定义 nft 表后执行 `/etc/init.d/grayrouter-owrt start`，三表恢复。
- 0.2.0 深澜认证（2026-12-19 20:36）：上游 `bitsrun_linux_mipsle` 在 R4AC 上 `Illegal instruction`，
  换 `bitsrun_linux_mipsle_softfloat` 后 `--help` / 配置生成 / one-shot 均正常；`deploy.sh` 装机后
  overlay 余 4.1 MB；`srun status` 正确识别配置未完成；AP 模式不带 `--iface` 拒绝登录；
  用本地假门户（`192.168.60.52:18080` 未监听）验证提取→执行→返回 rc=1（6 秒）→删除临时二进制与锁；
  `srun auto on/off` 正确启停 `grayrouter-srun` 服务与 rc.d 链接，`watch进程` 检测已修正并验证；
  测试后恢复 `srun.yaml` 模板（`username` 未填）与 auto=off 状态。
- 0.2.1 填写助手与 srun set/check（2026-12-19 21:22–21:28）：
  `deploy.sh` 部署 0.2.1 成功（overlay 仍余 4.1 MB）；`srun check` 输出机读首行 `CHECK ...` 与中文体检/建议；
  `srun set --password-stdin` 用含 `"` `\` `#` `@` 的假密码写入，生成 `password: "p@ss\"w\\rd#1"` 且权限 600、
  旧文件备份为 `srun.yaml.bak`，`form_val` 与新配置可被 bitsrun 正常解析（假门户返回 DNS/连接失败 rc=1）；
  Windows PowerShell 5.1 + OpenSSH 9.5 实测 `tools/srun-setup.ps1` 非交互（`-Yes`，AP 模式）可自动找到
  `192.168.60.2`、读写配置并开启 auto；桌面 `.cmd` 启动器调用链通过；测试后恢复模板（md5 一致）、auto=off、
  删除 `.bak` 与测试日志。Windows OpenSSH 需要私钥 ACL 仅当前用户（`icacls ... /inheritance:r /grant:r <user>:F`），
  本机已完成并验证 Git Bash ssh 与 Windows ssh 均正常。
- 0.3.0 组件化与中文组件管理器（2026-12-19 22:00–22:10）：
  `deploy.sh` 部署 0.3.0 成功（overlay 余 4.3 MB，`camo on` 正常）；`component status` 输出机读 `COMPONENTS ...` 与中文组件状态；
  `component remove srun` 删除 `bitsrun.gz`/`grayrouter-srun`/日志并保留 `srun.yaml`（md5 不变）、伪装不受影响；
  `component remove srun --purge-config` 同时删除 `srun.yaml` 与 `.bak`；重装组件后模板恢复（md5 与基线一致）；
  `component remove camo` 停 UA2F、删 3 个文件、删除 4 张伪装 nft 表（只剩 `inet fw4`）、`system.ntp.enable_server` 从 1 恢复为 0，
  此时 `camo on` 返回 1 并提示未安装；重装后 `camo on` 恢复 UA2F running + 4 表；
  管理脚本非交互实测（PowerShell 5.1 + OpenSSH）：`-Action components / install-srun / install-camo / camo-on / remove-srun / remove-srun -PurgeConfig / srun-fill` 均通过；
  `srun-fill` 用假账号（含 `"` `\` `#` `@` 的密码）写入后 `component status` 显示“运营商 中国电信 (ctcc)”；
  测试后恢复 `srun.yaml` 模板（md5 一致）、`auto=off`、`camo on`，清理 `/tmp` 上传包与日志。
- 0.3.1 组件管理器精确系统检测（2026-12-19 23:03）：
  `tools/manage.ps1` PowerShell 5.1 语法检查 0 错误；`-Action status` 实测横幅显示
  `系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）    （检测通过：/etc/openwrt_release 中 DISTRIB_ID=OpenWrt）`，
  探活输出 `GR_PROBE_OK` + `GR_OS=25.12.6,r33311-981c978eff,mipsel_24kc`；
  在路由器上用临时伪造的 release 文件（`DISTRIB_ID='NotOpenWrt'`）验证探测命令的拒绝分支输出 `GR_NOT_OPENWRT`（临时文件已删）；
  路由器端文件未改动，无需重新部署。
- 0.4.0 组件预检 / 更新 / 配置体检（2026-12-19 23:29–23:45）：
  `manage.ps1` 语法检查 0 错误；**更新**：`-Action update`（无 `-Yes`）返回 0 且不改动；`-Action update -Yes` 从旧版（无版本记录）
  更新到 0.4.0（`camo` + `srun` 依次 `install.sh --component`，`srun.yaml` md5 保持 `bffbc756…`，`config` 保留，`camo` 运行中未中断）；
  路由器端 `grayrouter-owrt version` 输出 `OpenWrt Lite 0.4.0`，`component status` 首行含 `ver=0.4.0`，`/etc/grayrouter-owrt/version` 为 `0.4.0`；
  版本一致时 `-Action update -Yes` 不加 `-Force` 返回 0 且提示“已是最新”；加 `-Force` 强制重装成功（`camo` 仍在运行）；
  更新时 overlay 预检曾误按全量估算拒绝（调为“覆盖更新只需约 200KB/组件”后通过）；
  **配置体检**：`-Action check-config` 在 0.3.1 状态给出 3 项不足（账号未填 username / 不是 router 模式 / eth0.2 无 IPv4）退出 1；
  `srun-fill` 写入假账号后显示「[通过] 深澜账号已填完整：门户 demo.srun.edu.cn / 学号 20240009 / 运营商 中国电信 (ctcc) / 密码已设置」，
  仍因 AP 模式与无 IPv4 判 2 项不足退出 1；最终恢复模板后显示 3 项不足、overlay 余 4.4 MB、内存可用 17.1 MB；
  **组件守卫**：卸载 `srun` 后 `-Action srun-auto-on / srun-check / srun-login / srun-fill` 均返回 1 并提示未安装，
  `srun-auto-off` 返回 0 提示无需关闭，再次 `remove-srun` 提示本来就未安装；路由器端 `srun auto on`、`srun set`、`srun login` 返回 1 并输出中文未安装提示，
  `srun check` 输出 `srun_ok=no` 与「组件：未安装」「建议：先安装深澜认证组件」；卸载 `camo` 后 `-Action camo-on` 返回 1、`camo-off` 返回 0，
  路由器端 `camo off` 输出无需关闭、`camo on` 返回 1、`camo status` 显示未安装；重装并 `camo on` 后 UA2F running、4 张伪装表、`system.ntp.enable_server=1`；
  `remove-srun -PurgeConfig` 删除 `srun.yaml` 后重装恢复模板（md5 `bffbc756…`）；测试后恢复：`camo on`、`srun.yaml` 模板、`auto=off`、`/tmp` 仅 ua2f 日志。

未验证 / 已知限制：

- **深澜认证真实登录成功未验证**（无学校门户/账号；仅在假门户上验证失败路径与封装逻辑）；
- 组件管理器**交互菜单**未做人工逐项点击验证（数字/字母选择、密码二次确认、确认提示）；其调用的安装/卸载/填账号/体检函数已用 `-Action` 同路径非交互实测；
- 系统检测的“非 OpenWrt 设备拒绝”分支仅在路由器 shell 上用伪造 release 文件核对过探测逻辑，未接真实非 OpenWrt 设备（如小米原厂固件）做 SSH 端到端验证；
- 0.4.0 新增功能的未验证部分：`update`、`check-config` 与组件守卫均用 `-Action` 非交互实测，**交互菜单里的 `c`、`u` 未人工按键点击**；
  `update` 的“全新安装全部（未安装任何组件时）”“只装基础组件时只更新基础”分支未在真机走到；overlay 空间不足的**拒绝分支**在调整阈值前实测触发过一次
  （返回 1 并提示空间不够），阈值调低后未在真实低空间下复测；`-Force` 降级保护未构造旧安装包实测；
- 真机 `router on/off/confirm` 流程及 180 秒自动回滚；
- 真实重启后的开机规则恢复（仅模拟了 init 脚本 start；未实际重启）；
- router 模式下下游客户端的 UA/TTL/IPID/NTP 劫持端到端效果；
- 上游 NTP 可达性（当前测试网络 UDP 123 出站均超时，NTP 回复未同步）；
- 反 Flash Cookie；
- 原始 `Ubuntuflie/` 后端未改动，Windows 面板未接线到本适配层；
- 本适配层仅在 R4AC（mipsel_24kc / 25.12.6）上验证，其他 OpenWrt 版本需核对 UA2F ABI 与内核。

## 卸载

```sh
sh uninstall.sh                                   # 整体卸载（all：基础 + 伪装 + 深澜）
sh uninstall.sh --component camo                  # 只卸载伪装组件
sh uninstall.sh --component srun                  # 只卸载深澜认证组件（默认保留 srun.yaml）
sh uninstall.sh --component srun --purge-config   # 连 srun.yaml 账号密码一起删
sh uninstall.sh --component all --purge-config    # 整体卸载并删除配置目录
```

- 指定组件卸载会转交路由器上的 `grayrouter-owrt component remove ...`（0.3.0+）；总控缺失或版本过旧时，
  只有 `all` 或加 `--force-all` 才会强制清理全部残留。
- 整体卸载（`all` / `base`）要求当前处于 AP 模式（router 模式需先 `grayrouter-owrt router off`）。
  卸载会停止并禁用 UA2F / 开机服务 / 深澜值守服务，删除本适配层程序（含 `bitsrun.gz`）、清理自定义 nft 表并恢复 NTP 服务开关原值。
- `all` 默认**保留** `/etc/grayrouter-owrt/srun.yaml`（账号密码），方便以后重装组件直接继续用；
  要彻底删除请加 `--purge-config`。
- **不会**卸载 `libnetfilter-*` 等系统依赖库，也不改动网络配置。

0.7.7：①仪表盘新增**连接设备卡**（后端 `devices [--json]`：iw 关联站点 + ARP 邻居按 MAC 合并 + Router 模式 dhcp.leases 主机名；AP 模式如实标注数据范围）；②**组件页三卡默认折叠**（chevron+AnimatedSize 展开；基础卡展开=基础组件 4 项逐条功能说明+校验）；③**更新页并入日志页**第四页签「软件更新」（UpdatePanel），**导航 6→5**：仪表盘/组件/体检/日志/设置。

0.7.8：**日志页并入设置页**——导航 **5→4**：仪表盘/组件/体检/设置；设置页顶部 5 段 SegmentedControl 平铺切换「连接与信任（原设置四卡）/ 认证日志 / 诊断信息 / 深澜体检 / 软件更新」，原日志页四页签逻辑原样迁入（单层不嵌套），刷新/复制按钮仅在日志段显示；`logs_page.dart` 并入 `settings_page.dart` 后删除，仪表盘「连接设置」跳转索引同步 4→3。

0.7.9：**窄窗底部导航改为 FlClash 同款液态玻璃悬浮 dock**——窗口 <600px 时隐藏侧栏，底部由普通 `NavigationBar` 换成 prism_ui 原生 `NavigationDock`（悬浮胶囊：选中透镜放大 / 拖拽果冻 / 悬停磁吸 / 按压弹性；玻璃由 `PrismApp(liquidGlass: ultra)` 的 `LiquidGlassScope` 开启），内容从玻璃下方滚过被折射；`PageScroll` 与仪表盘网格滚动新增 `grPageBottomInset`（窄窗 = `NavigationDock.insetOf + 8`，宽窗不变 34）。路由器端无功能改动，版本号同步 0.7.9。

0.8.0：**设置 → 软件更新新增「桌面端在线更新」**（FlClash 同款安装版方案，参考其 app_update.dart / inno_setup.iss）：手动点「检查更新」查询 GitHub 最新正式版（`openwrt-lite-v*`、非 draft/prerelease、带 `grayrouter-desk-<ver>-windows-x64-setup.exe` 资产；启动不联网）；安装版（exe 旁有 `unins000.exe`）下载 setup + `.sha256` 校验后以 `/SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=<pid>` 启动 Inno 安装器、应用退出、安装器等旧进程退出后静默覆盖安装并自动重启；便携 zip 版改为打开发布页。新增发布物 `grayrouter-desk-0.8.0-windows-x64-setup.exe`、`lib/core/app_update.dart`、`windows/packaging/exe/inno_setup.iss` 与 `tool/pack_release.py`；桌面端新增依赖 `crypto`（sha256 校验）；路由器端无功能改动，版本号同步 0.8.0。

0.8.1：**维护版本**——无功能改动，仅版本号同步 0.8.1（给 0.8.0 安装版一个可检查到的「新版」目标，用于实测在线更新链路）。

0.8.2：维护版本——桌面端在线更新启动安装器时追加 `/LOG=<%TEMP%\GrayRouterDeskUpdate\install.log>`（安装器日志，仅用于排查自动更新失败，静默接替流程不变）；路由器端无功能改动，版本号同步 0.8.2。**实测（2026-12-21）**：0.8.2 安装版在线升级到 0.8.3 成功——检查更新 → 下载 setup → sha256 校验 → `/updatefrom=<pid>` 静默接替 → 21:20:04 自动重启为 0.8.3，`install.log` 全程记录，路由器连接与配置保留。注：从带 kill-on-close Job 的终端/工具链启动应用时，应用退出会连带杀掉同 Job 里的 setup（无 install.log、未安装）；从开始菜单/资源管理器等独立启动不受影响。

0.8.3：维护版本——桌面端在线更新新增排查日志 `%TEMP%\GrayRouterDeskUpdate\update-trace.log`（`updateTrace` 记录检查/下载完成/sha256 校验/启动安装器参数/退出各步骤）；路由器端无功能改动，版本号同步 0.8.3。

0.8.3.1：**纯前端版本（只更新桌面端，路由器端组件包保持 0.8.3，不重发 tar.gz）**——仪表盘上传/下载卡新增 FlClash 同款实时流量曲线：复用已集成的 `prism_ui` 0.1.3 `LineChart`（30 点滑窗、8 KiB/s 最小满量程、2px 描边 + 14% 填充），数据由独立 `TrafficMeter` 走现有 SSH 执行 `cat /proc/net/dev` 1Hz 差分（只用仪表盘可见时采样，路由器端零改动）；卡片显示「峰值 X/s」、大号实时速率、「累计 · 接口」，详情面板加「窗口峰值」；`kAppVersion` 0.8.3.1 与 `openwrt-lite/VERSION`（0.8.3）解耦，`pack_release.py --desktop-only` 只打桌面端资产，在线更新 tag 解析放宽到 3~4 段（`openwrt-lite-v0.8.3.1`）。注意：已装 0.8.3 及更早的客户端只认三段 tag、看不到本版，需手动覆盖安装一次；从本版起可在线升级。发布物 `grayrouter-desk-0.8.3.1-windows-x64-setup.exe` / `.zip`。

0.8.4：**纯前端版本（只更新桌面端，路由器端组件包保持 0.8.3，不重发 tar.gz）**——设置页顶部 6 段新增「外观」：液态玻璃档位（关闭 / 标准 / 极致，映射 `PrismApp(liquidGlass:)` 的 `null` / `standard` / `ultra`，关闭时玻璃卡退回实色且不跑着色器）与页面切换动画档位（关闭 / 精简 100ms / 标准 200ms / 柔和 320ms 淡入+轻微上移；关闭时注入 `MediaQuery(disableAnimations: true)`，外壳、详情面板、侧栏、进度条动效时长归零）；偏好存 `%APPDATA%\GrayRouterDesk\ui_prefs.json`（设备本地，不随 `config.json` 导出，默认=0.8.3.1 观感）。`kAppVersion=0.8.4`（pubspec `0.8.4+6`）。发布物 `grayrouter-desk-0.8.4-windows-x64-setup.exe` / `.zip`。

0.8.4.1：**纯前端版本（只更新桌面端，路由器端组件包保持 0.8.3，不重发 tar.gz）**——设置 → 外观 的页面切换动画改为 FlClash 同款三档「无 / 平滑 / 淡出」（`MotionMode.none/smooth/fade`）：无=0ms + 注入 `disableAnimations`；平滑（默认）=整页滑动 300ms `Curves.easeOut`（对齐 FlClash `TabAnimation.slide`），由 `desktop/lib/ui/page_motion.dart` `GrPageMotion` 实现，方向随导航布局——窄窗（<600 底部 `NavigationDock`）左右滑、桌面侧栏布局上下滑；淡出=交叉淡化 220ms `Curves.easeInOut`（对齐 FlClash「淡入」/ prism_ui `fadeTabDuration`·`fadeTabCurve`）。`ui_prefs.json` 升 `version: 2`，0.8.4 旧档位自动迁移（`off→none` / `subtle→fade` / `standard→smooth` / `soft→smooth`），默认=极致 + 平滑。`kAppVersion=0.8.4.1`（pubspec `0.8.4+7`），`flutter test` 44 项通过。发布物 `grayrouter-desk-0.8.4.1-windows-x64-setup.exe` / `.zip`。
