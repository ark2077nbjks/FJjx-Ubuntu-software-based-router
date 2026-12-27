# GrayRouter Desk · OpenWrt Lite 桌面端

**FlClash 同款液态玻璃界面**（Flutter + `prism_ui` 设计系统，深色 4 页）的 Windows 桌面客户端：用 Flutter + `dartssh2` **直连路由器 SSH**，
只调用路由器端的 `grayrouter-owrt`（`--json` / 固定文本接口），不依赖 PowerShell、`ssh.exe`、`tar.exe`，
也不需要安装任何客户端。电脑侧 `tools/manage.ps1` 保留为 CLI / 兜底入口。

- 版本：`0.8.4.1`（**纯前端版本**，版本真源是 `lib/core/config.dart` 的 `kAppVersion`；0.8.3.1 起与路由器端组件包版本 `openwrt-lite/VERSION`（0.8.3）解耦——只更新桌面端，路由器端不改不推；`pubspec.yaml` 按 pub 规范只能写三段+构建号 `0.8.4+7`。0.8.1–0.8.3 为维护版本：验证 0.8.0 起的在线更新链路，0.8.2 起安装器追加 `/LOG=<%TEMP%\GrayRouterDeskUpdate\install.log>`，0.8.3 起应用写 `%TEMP%\GrayRouterDeskUpdate\update-trace.log` 排查日志。**注意**：0.8.3 及更早的客户端只认三段 tag，看不到 `openwrt-lite-v0.8.3.1`，需手动装一次 0.8.3.1 或本版；0.8.3.1 起在线更新同时识别三/四段 tag。0.8.4 新增 设置 → 外观：液态玻璃档位（关闭/标准/极致）与页面切换动画；0.8.4.1 把页面切换动画改为 FlClash 同款三档：无 / 平滑（默认，整页滑动：窄窗底部导航左右滑、桌面侧栏布局上下滑）/ 淡出（交叉淡化），旧偏好自动迁移）
- 发布物：`grayrouter-desk-0.8.4.1-windows-x64-setup.exe`（**安装版**：Inno Setup 安装到 `%LOCALAPPDATA%\Programs\GrayRouterDesk`，带卸载器与快捷方式；设置 → 软件更新 的「桌面端在线更新」可一键下载、静默更新并自动重启）、`grayrouter-desk-0.8.4.1-windows-x64.zip`（**便携版**：前端 + 后端一体包，内置路由器端安装包 v0.8.3，解压后双击 `grayrouter_desk.exe`；便携版不自动替换文件，在线更新时打开发布页）。纯前端版本不重发路由器端 `grayrouter-openwrt-lite-0.8.3.tar.gz`（0.8.3 的仍有效）
- 页面：0.7.8 起为 **4 页**——仪表盘 / 组件（伪装+深澜并入，折叠式配置+导出导入）/ 体检 / 设置（顶部 6 段切换：连接与信任 / 认证日志 / 诊断信息 / 深澜体检 / 软件更新 / 外观）
- 许可：**GNU GPL-3.0**（见仓库根 `LICENSE` / `openwrt-lite/LICENSE`；0.7.2–0.8.3 曾为 MIT+NOCLAUDE，2026-12-22 起统一为 GPL-3.0）；prism_ui / FlClash 图标 GPL-3.0，随包全文见 `assets/licenses/`
- 路由器端要求：`grayrouter-owrt` **0.5.0+**（`capabilities --json`、`component list/status --json`、
  `check-config --json`、`component update --from ... --expect-version ... --json`）。0.7.1 起仪表盘卡片右上角「>」详情面板的内存细分 / 进程占用 / 逐接口字节需路由器端 **0.7.1+**（旧版对应行显示「—」）。
  若路由器上还是 0.4.x（没有这些机读接口），概览页会显示「未安装基础组件」，点「上传安装包并安装」即可升级到内置版本。

## 4 个页面（0.7.8 起：日志并入设置，顶部 5 段切换）

| 页面 | 做什么 |
|---|---|
| 仪表盘 | FlClash 实机布局：Hero 玻璃卡（状态胶囊 + 大 IP + 大圆伪装开关）、上传/下载双卡（右上角「>」右侧滑出详情面板）、伪装/深澜快速开关卡、内网 IP（含 AP/Router 模式 SegmentedControl）、存储/内存进度卡、服务状态/运行状态/网络信息卡；卡片右上角「>」打开右侧详情面板 |
| 组件 | `base` / `camo` / `srun` 三张分组卡：安装、修复（重装）、卸载（可选删除账号配置）、开关；伪装配置（总开关 + `camo status` 实时输出 + 四层原理）与深澜配置（门户域名、学号、运营商、密码经 stdin 写入、门户自动检测、测试登录、自动认证、深澜体检）**内嵌在对应卡里**；维护卡：重新校验 / **导出配置 / 导入配置**（含深澜账号，明文，提示妥善保管） |
| 体检 | `check-config --json` 12 项逐项结果（通过 / 警告 / 不足 / 提示）、修复建议、版本对比（路由器端 vs 内置包） |
| 设置 | 顶部 6 段平铺切换（单层不嵌套）：**连接与信任**（连接主机 / 端口 / 用户 / 私钥或密码、自动探测路由器、TOFU 指纹与重置、打开 OpenWrt 原生网页（LuCI）、本工具不管的原生功能提示、关于（许可 MIT+NOCLAUDE / 第三方见 THIRD_PARTY.md））· **认证日志**（认证结果、认证输出（脱敏）、自动守护日志；刷新 / 复制）· **诊断信息**（`grayrouter-owrt diag`）· **深澜体检**（`srun check`）· **软件更新**（0.8.0 起顶部为「桌面端在线更新」：检查更新 → 下载 setup → sha256 校验 → 静默安装并重启，仅安装版可一键更新、便携版打开发布页；其下为路由器端更新：版本对比 → 上传内置 `openwrt-lite.tar.gz` 到 `/tmp/gr-pkg` → `component update --expect-version ... [--force] --json` → 展示 `verify` / `components` / `restored`；同版本可「强制重装 / 修复」）· **外观**（0.8.4 起：液态玻璃 关闭/标准/极致；0.8.4.1 起页面切换动画为 FlClash 同款三档 无/平滑/淡出，平滑在窄窗底部导航左右滑、桌面侧栏布局上下滑；实时生效，存 `ui_prefs.json`） |

## 界面：FlClash 同款 `prism_ui` 液态玻璃

0.6.0 起全部界面（`lib/main.dart`、`lib/ui/*`、8 个页面）改用 FlClash 及其子模块 **prism_ui**（`chen08209/prism_ui` 0.1.3，GPL-3.0）的设计系统与组件，不再依赖 `material_ui` / `cupertino_icons`：

- **外壳**：`PrismApp(liquidGlass: …)`（默认 `LiquidGlassQuality.ultra`，0.8.4 起由 设置 → 外观 动态提供；种子色 `0xFF007AFF` + `ColorStyle.vivid`，中文本地化由 `lib/ui/l10n.dart` 的 `GrUiLocalizations` 提供），`builder` 里注入 `ViewScope(size, isMobile: <600)`；深色页面底色 `SurfaceLevel.page` + 环境光层（左上/右上/右下三团低透明蓝紫径向光晕，为玻璃面板提供折射/高光素材）。
- **侧栏**：`NavigationSidebar`（紧凑 48 / 展开 220，250ms 动画；`SidebarDestination` 使用 FlClash 自绘 `AppGlyphs` 图标，复制自 `lib/ui/glyphs.dart`）；底部浮一块 `LiquidGlass(style: LiquidGlassStyle.regular)` 状态卡（连接状态点、主机、OpenWrt 版本、刷新/打开网页）。
- **窄窗底部导航（0.7.9）**：窗口 <600px 隐藏侧栏，底部悬浮 FlClash 同款液态玻璃 `NavigationDock`（prism_ui 原生悬浮胶囊 dock：选中透镜放大 / 拖拽果冻 / 悬停磁吸 / 按压弹性；玻璃由 `PrismApp(liquidGlass: ultra)` 提供的 `LiquidGlassScope` 开启），内容从玻璃下方滚过被折射；滚动底部留白 `grPageBottomInset`（窄窗 = `NavigationDock.insetOf + 8`，宽窗仍 34）。
- **顶栏**：`AppTextStyle.pageTitle` 标题 + `footnote` 副标题 + 忙碌 `ActivityIndicator`；右侧按钮包在 `TonalButtonTheme(glass: true, size: bar)` 里成为玻璃按钮；忙碌时标题栏下显示 3px 进度条。
- **卡片与文字**：`GrCard`（`SurfaceLevel.card` 填充 + `AppShape.all(24–32)` + `PressSurface`；`glass: true` 时改用 `LiquidGlass` 真实液态玻璃）为默认容器；`GrIconBox`（圆角 0.3×size、16% 同色底 + `GlyphIcon`）做图标；`StatusPill` 用 `TonalChip`；文字统一用 `AppTextStyle.{title1,title2,title3,headline,body,callout,subheadline,footnote,caption1}`。
- **表单与弹窗**：`TextField`、`Chip`（运营商）、`Switch`（总开关/自动认证）、`Checkbox`（记住密码）、`SegmentedControl`（日志标签、登录方式）；确认弹窗 `showFloatingDialog` + `AlertDialog(destructive: ...)`；操作结果用 `BannerHost.maybeOf(context)?.show(...)`（iOS 风格顶部横幅）。
- **等宽输出**：`MonoBox` 用 `SurfaceLevel.inset` 底色 + `SelectableText`，字体 `JetBrainsMono`（`assets/fonts/JetBrainsMono-Regular.ttf`，OFL-1.1，回退 Consolas）。
- **许可**：`prism_ui` 与 FlClash 的 `AppGlyphs` 均为 GPL-3.0，许可证全文已随桌面端放入 `assets/licenses/prism_ui-GPL-3.0.txt`、`assets/licenses/FlClash-GPL-3.0.txt`（见 `openwrt-lite/THIRD_PARTY.md`）。

### 按钮 / 选项 / 开关（与 FlClash 控件一一对应，0.6.1）

- **按钮分级**：主操作（安装、保存并连接、保存账号、上传并更新、开启伪装、查看体检、重新体检等）用 `FilledButton.icon`（主色胶囊，操作行内包 `TonalButtonTheme(size: TonalButtonSize.section)` 统一 36 高）；次要操作（修复安装、关闭伪装、断开连接、测试登录、重置信任指纹、浏览、打开 OpenWrt 网页、强制重装 / 修复、重新校验状态等）用 FlClash 的 `TonalButton`（raised surface 中性胶囊 + 图标 + 文字，尺寸 `section`），不再使用主色描边的 `OutlinedButton`；破坏性操作（卸载）为红色 `TextButton.icon`（`colorScheme.destructive`），弹窗内为最后一个 `AlertDialog(destructive: true)` 红色文字按钮。
- **顶栏与区块操作**：外壳顶栏「刷新 / 打开 OpenWrt 网页」是 `TonalButtonTheme(glass: true)` + `TonalButtonGroup(size: bar)` 的单块液态玻璃胶囊按钮组；设置页-日志页签「刷新 / 复制」为同款 `bar` 玻璃图标按钮组（44 高，与 `SegmentedControl` 齐平）；伪装页 / 深澜页区块刷新为 `GrGlassIconButton`（`compact` 32 玻璃圆按钮）。
- **多选一 / 三选一**：设置页顶部六段（连接与信任 / 认证日志 / 诊断信息 / 深澜体检 / 软件更新 / 外观）与「登录方式」二选一用 FlClash 同款 `SegmentedControl<T>`（44 高、选中主色胶囊、250ms 滑动）；深澜运营商四选一（移动 / 联通 / 电信 / 其他）用 `prism_ui` 的 `Chip` 可选胶囊（选中主色实心）；卸载深澜的三选一弹窗为 `AlertDialog` + 三个 `TextButton`（取消 / 仅卸载保留账号 / 卸载并删除账号，最后一个红色）。
- **开 / 关**：所有开关用 `GrSwitch`（与 FlClash `DashboardSwitch` 相同的 `SizedBox(52×32) + OverflowBox` 包装，避免按下伸缩撑高行）；伪装总开关、深澜自动认证均为「整张卡片可点 + 右侧 `Switch` + 图标盒在开启时变为主色」的 FlClash 仪表盘开关卡；「记住密码」为 FlClash 表单行样式（标题在左、`Checkbox` 在右、整行可点）；密码框显示/隐藏沿用 FlClash 的 `MinIconButtonTheme + IconButton(eye/eyeOff)`。

### 动画（0.6.2 补齐）

- **侧栏展开/收起**：`NavigationSidebar` 内建 250ms `Easing.standard` 宽度动画（48 ↔ 220），外壳再用同参数 `TweenAnimationBuilder` 驱动布局宽度。
- **页面切换**：0.8.4.1 起 `shell.dart` 用 `AnimatedSwitcher` + `GrPageMotion`（`ui/page_motion.dart`），按 设置 → 外观 的动画档位（默认平滑）：平滑 = FlClash `TabAnimation.slide` 同款整页滑动（300ms `Curves.easeOut`，窄窗底部导航 `Axis.horizontal` 左右滑、桌面侧栏布局 `Axis.vertical` 上下滑）；淡出 = FlClash「淡入」/ prism_ui `fadeTabDuration`·`fadeTabCurve` 同款交叉淡化（220ms `Curves.easeInOut`）；无 = 0ms 瞬间切换。
- **其余动画**：`PressSurface` 按压/悬停、`TonalButton` / `SegmentedControl`（250ms 滑块）、`Switch` / `Checkbox`、`AlertDialog`（404ms 弹簧缩放）、`BannerHost`（顶部横幅进出）、`LiquidGlass` 按下高光，全部沿用 prism_ui 内建实现。
- **发布包合规**：`pubspec.yaml` 将 `assets/licenses/README.md`、两份 GPL-3.0 全文和 `assets/fonts/OFL.txt` 一并打进 `flutter_assets`，解压即可离线查阅。

### 外观设置：液态玻璃与页面切换动画档位（0.8.4 / 0.8.4.1，FlClash 同款）

- **数据层**：`lib/core/ui_prefs.dart` 的 `UiPrefs`（ChangeNotifier）存 `%APPDATA%\GrayRouterDesk\ui_prefs.json`（`version/glass/motion`；不随 `config.json` 导出导入、不含连接信息，损坏或未知值回落默认）。默认 `GlassMode.ultra` + `MotionMode.smooth`（极致液态玻璃 + 平滑切换）。`AppState.uiPrefs` 启动时加载（`AppState._init`），供 `main.dart` / `shell.dart` / `detail_panel.dart` / `settings_page.dart` 读取并监听。0.8.4.1 起 `version: 2`；0.8.4 写下的旧档位读入自动迁移（`off→none`、`subtle→fade`、`standard→smooth`、`soft→smooth`），未知值回落默认。
- **液态玻璃档位**：`GlassMode.off/standard/ultra` → `UiPrefs.prismLiquidGlass` 返回 `null` / `LiquidGlassQuality.standard` / `LiquidGlassQuality.ultra`，`main.dart` 的 `GrayRouterApp`（0.8.4 起 StatefulWidget，监听偏好）把它传给 `PrismApp(liquidGlass:)`；`off` 时 `LiquidGlassScope.enabled=false`，`GrCard(glass: true)` 检测到后走普通实色卡分支，`LiquidGlassHost` 停用（不跑 `liquid_glass.frag`）。
- **页面切换动画档位（0.8.4.1）**：`MotionMode.none/smooth/fade` → `pageDuration` 0/300/220ms、`GrPageMotion`（`lib/ui/page_motion.dart`）做整页位移或交叉淡化：`smooth` 300ms `Curves.easeOut`（对齐 FlClash `kTabScrollDuration` + `Curves.easeOut`），`direction` 随侧栏页签顺序（去往更靠后页签新页从右/下进、旧页向左/上出），轴随导航布局——`shell.dart` 按 `ViewScope.isMobileOf(context)`（<600，底部 `NavigationDock`）传 `Axis.horizontal`、桌面侧栏布局传 `Axis.vertical`；`fade` 220ms `Curves.easeInOut`（对齐 prism_ui `fadeTabDuration`/`fadeTabCurve`，旧页淡出、新页淡入）；`none` 0ms 并在 `main.dart` 的 `PrismApp.builder` 注入 `MediaQuery(disableAnimations: true)`（prism_ui 内部动效归零），`scale()` 把详情面板 250ms 等界面动效归零，平滑/淡出保持 250ms 基准。`AnimatedSwitcher` 的 `transitionBuilder` 只换过渡参数、控件结构恒定，切档不重建页面子树（设置页仍停在「外观」）。
- **界面**：`settings_page.dart` 顶部 6 段新增「外观」（`_appearanceCard`）：两个 `SegmentedControl`（`GlassMode` / `MotionMode`：无 / 平滑 / 淡出）、当前档位说明（含平滑的横/纵方向规则）、默认/已自定义 `StatusPill`、「恢复默认外观」按钮（`UiPrefs.resetDefaults`，回 极致 + 平滑）；`main_preview.dart` 的 `GR_PREVIEW_TAB` 可取 0..5。
- **测试**：`test/core_test.dart` 的 `UiPrefs 外观偏好（0.8.4 / 0.8.4.1）` 4 项（默认值、`version:2` 往返与旧档位迁移/非法值回落、档位映射、写盘与恢复默认并还原原文件）；`test/appearance_test.dart` 5 项界面装配测试（GrayRouterApp 档位映射与仅 none 注入 disableAnimations；设置 → 外观 三档控件、点击切换不丢页签与「恢复默认外观」；Shell 切换时长/方向/轴；`GrPageMotion` 三档位移与透明度；窄窗底部导航左右滑 vs 桌面侧栏上下滑），用 `UiPrefs.debugFilePath` 把偏好落盘指到临时目录（不碰真实 %APPDATA%，可与其他测试文件并行）。`flutter test` 共 44 项通过。

### 存储与内存进度条（0.6.5，FlClash 同款）

- **数据**：路由器端 `capabilities --json` 新增 `overlay_used_kb` / `overlay_total_kb` / `mem_total_kb`（旧版脚本无这些字段时前端显示 `-`，条为纯剩余色）；内存已用 = `mem_total_kb - mem_avail_kb`。

> **0.6.10 起桌面端是唯一管理入口**：原命令行 manage.ps1 / srun-setup.ps1 已移除（19 个 Action 全部有 GUI 对应页面，另含自动探测路由器与门户检测）；路由器端脚本文案同步改为引导使用桌面软件。
- **自动探测路由器（0.6.6）**：设置页「自动探测路由器」按钮 + 显式连接失败自动探测一次。候选顺序与 manage.ps1 一致（当前配置 → 192.168.60.2 → 192.168.168.1 → 本机 IPv4 网段的 .1/.2），每个候选 SSH 连接 8 秒超时并用 `probeOs` 验证是 OpenWrt；找到后写入 `config.host`（持久化）并自动连接，全程 busyLabel 提示进度。探测用 TOFU 信任新主机（与首次连接一致）。

### 深澜账号：校园网选项与门户自动检测（0.6.7）

- **运营商「校园网」**：与原 Ubuntu 项目 `CampusLogin.cs` 约定一致（unicom / cmcc / telecom / **空 = 校园网**）；深澜页运营商胶囊首位为「校园网」（user_type 写空字符串），路由器端 `srun set` 已允许空值。
- **门户自动检测**：路由器端新增 `srun detect [--json]`——在默认路由接口向 `connect.rom.miui.com/generate_204` 发 HTTP 请求（路由器无 curl/wget，用 nc 手写）：`204`=已直连、`3xx` 取 `Location` 提取门户地址（`portal_host`）、`200`=门户页；桌面端深澜页「自动检测门户」按钮调用 `RouterApi.srunDetect()`，重定向门户自动填入 domain 输入框，AP 模式提示结果仅作参考。

### 仪表盘（0.6.8，FlClash 同款响应式网格）

- **布局**：4 列（≥880px）/ 2 列（≥560）/ 1 列，导航第一项改名「仪表盘」。卡片：服务状态（绿，占 2 格：系统/SSH/校验/组件版本/运行时长）、伪装组件（玻璃卡占 2 格：`GrSwitch` 大开关 + UA2F/TTL/IPID/NTP 分项状态点，从 `camo status` 文本解析）、网络信息（模式/出口/LAN/网关/DNS/WAN）、运行内存（紫条）、存储 overlay（橙条）、运行状态（CPU 占用率、负载、连接数、在线设备、进程数、温度如实标注"设备无传感器"）、玻璃快捷操作条。
- **数据**：capabilities 新增 `gateway/dns/load1/5/15/uptime_s/procs/conntrack/leases/stat_idle/stat_total`；CPU 占用率由桌面端对 `/proc/stat` jiffies 两次刷新做差分（`AppState.cpuPercent`，首刷为 `—`）。
- **边界**：对 OpenWrt 原生功能只读不接管；伪装开关即 `camo on/off`。

### 仪表盘 v2（0.6.9，按 FlClash 实机截图排版）

- **Hero 全宽玻璃卡**：状态胶囊（伪装/模式/校验）+ **大号当前 IP**（router 模式显示 WAN，AP 显示 LAN）+ 设备/运行时长/出口 + 右侧 **84px 大圆形按钮**（闪电图标，点击切换伪装开关，运行=绿）。
- **上传/下载双卡**：图标 + 累计流量 + 大号平均速度（capabilities 新增 `net_iface/net_rx_bytes/net_tx_bytes`，桌面端对两次刷新差分换算 B/s）。
- **开关卡对**：伪装层 / 深澜自动认证（内嵌 `GrSwitch`，未填账号时禁用并提示）。
- **内网 IP 卡**：大字 IP + 玻璃复制按钮 + 出口/网关/DNS/WAN 明细行；**存储/内存**为进度卡；服务状态与运行状态（CPU/负载/连接/设备/温度如实标注）保留。
- **视觉**：`widgets.dart GrBar` 复刻 FlClash `_MemoryBar`——`ClipRRect(999)`、8 高、分段间 2px 间隔、`TweenAnimationBuilder` 按整百分比 `Expanded(flex:)` 变宽（250ms `Easing.standard`，两次轮询漂移不重放动画）；概览页 `_ResBarBlock` = 彩点 + 名称 + 百分比 / 进度条 / 明细行；胶囊显示「存储充足 · 内存充足」等阈值状态（≥90% 或余 <1MB 紧张，≥80% 或 <2MB 偏紧）。

### 仪表盘上传/下载实时流量曲线（0.8.3.1，FlClash 同款）

- **曲线组件**：直接复用已集成的 `prism_ui` 0.1.3 自带 `LineChart`（与 FlClash 仪表盘曲线同源：2px 描边 + 约 14% 面积填充 + 高斯平滑、滑动窗口贴底基线）；参数对齐 FlClash `trafficSampleLength = 30` / `_minSpeedScale = 8 KiB/s`（`lib/core/traffic_meter.dart` 的 `kTrafficWindow` / `kTrafficMinScale`）。上传卡主色、下载卡成功色。
- **数据来源**：`TrafficMeter` 走现有 `dartssh2` 通道执行 `cat /proc/net/dev`（路由器上约 0.01s），解析 `capabilities.net_iface` 指向接口的 rx/tx 累计字节，相邻 1Hz 样本差分得 B/s；不调 `capabilities --json`（单次 1.4s+），**路由器端零改动**（组件包 0.8.3 即可用）。超过 2.5s 的采样间隔（忙碌/暂停后恢复）只重取基线不补点，避免尖刺；断开/出错清空窗口。
- **采样生命周期**：仅仪表盘挂载时（`OverviewPage` initState → `traffic.watch()`）启动 1Hz 定时器，离开仪表盘 / 应用退出自动 `unwatch()`；断开、连接中、忙碌时不采样。
- **界面**：上传/下载卡（`_SpeedInner`）标题行加「峰值 X/s」（窗口内最高值）、大号实时速率、小字「累计 X · 接口 Y」；`GrCard(clip: true)` 让曲线按圆角裁切；通知走独立 `TrafficMeter`（`AnimatedBuilder` 局部重建），不触发 Shell 根部的整页重建。详情面板（`_speedDetailSpec`）同步显示实时速率（1Hz）与新增「窗口峰值」行。
- **实测（2026-12-22）**：Release 构建连 R4AC（192.168.60.2，AP 模式）后，仪表盘上传/下载卡分别出现蓝色/绿色曲线并随流量抬升（制造下载流量后：上传峰值 1.7 KB/s、下载峰值 529 B/s，累计 4.2 MB / 77.2 MB · 接口 br-lan），侧栏底部 `v0.8.3.1 · 包 v0.8.3`，窄/宽布局无溢出。

### 无边框窗口（0.6.4，FlClash 同款）

- **隐藏原生标题栏**：`window_manager 0.4.0`（刻意固定该版本：0.5+ 依赖本项目已移除的 `nativeapi`，不回引），`main.dart` 里 `WindowOptions(titleBarStyle: TitleBarStyle.hidden, minimumSize: Size(1020, 680))` + `waitUntilReadyToShow`；窗口可拖拽边缘缩放由插件保留的 WS_THICKFRAME 提供。
- **顶栏即标题栏**：标题区按住拖动窗口、双击最大化/还原（`onPanStart` → `startDragging`）；右上角为原生 Windows 风格的 `WindowCaptionButton`（最小化 / 最大化·还原 / 关闭），最大化状态实时切换图标，关闭按钮悬停红色（Windows 11 惯例）。

### 进度反馈（0.6.3）

- **确定性上传进度**：`RouterClient.uploadBytes` 增加 `onProgress(sent, total)` 回调，按 32KB 分块发送时上报；`PackageOps.uploadPackage / installComponent / installFromScratch / update` 透传到 `AppState.busyProgress`（0..1）。
- **顶栏显示**：忙碌时标题栏下 3px 进度条，上传类操作为 `LinearProgressIndicator(value: busyProgress)`（主色填充）+ 标题栏右侧百分比数字；其余短操作（刷新状态、开关伪装、保存账号等）保持不定进度动画。

### 桌面端在线更新（0.8.0，FlClash 同款「安装版 + 静默接替」方案）

- **入口**：设置 → 软件更新 顶部「桌面端在线更新（GrayRouter Desk 本机）」卡（`lib/ui/pages/update_page.dart` 的 `DeskUpdateCard`）。只做**手动检查**（点「检查更新」才联网，启动不检查、不弹窗）。
- **检查**（`lib/core/app_update.dart`）：匿名 `GET https://api.github.com/repos/<repo>/releases`，在非 draft / 非 prerelease、tag 为 `openwrt-lite-v*` 且带 `grayrouter-desk-<ver>-windows-x64-setup.exe` 的发布里取版本最高者；与 `kAppVersion` 语义比较，只有更新才提示「发现新版本」（含更新说明与发布页入口）。
- **安装版一键更新**：exe 目录存在 `unins000.exe` 即安装版——下载 setup 到 `%TEMP%\GrayRouterDeskUpdate\`（流式进度）→ 下载同发布 `.sha256` 并用 `crypto` 流式校验（不符即删文件报错，可重试）→ `Process.start(setup, ['/SILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-','/updatefrom=<pid>'])` → `windowManager.destroy()` 退出应用。安装器随后等旧进程退出、结束 `{app}` 目录内残留进程、覆盖安装并自动重启。
- **便携版**：没有 `unins000.exe`（zip 解压）→ 不自动替换文件，主按钮为「打开发布页下载」；失败兜底同样可打开发布页。
- **安装器**：`windows/packaging/exe/inno_setup.iss`（Inno Setup 6，参考 FlClash `inno_setup.iss`：`WaitForUpdatingApp` / `KillProcesses` / `PrepareToInstall` / `[Run] ... Check: IsAppUpdate`；`PrivilegesRequired=lowest` 装到 `{localappdata}\Programs\GrayRouterDesk`，免 UAC；界面用官方 `ChineseSimplified.isl`）。配置在 `%APPDATA%\GrayRouterDesk\config.json`，覆盖安装不丢。
- **安全**：只信任 `github.com` / `api.github.com` 的 HTTPS 响应；安装包必须通过 sha256 才启动；不自动重启应用以外的任何东西。
- **诊断日志（0.8.2 / 0.8.3）**：启动安装器时追加 `/LOG=<%TEMP%\GrayRouterDeskUpdate\install.log>`（`windowsUpdateArguments(pid, logPath: ...)`）；应用侧用 `updateTrace()` 把「检查/下载完成/sha256 校验/启动安装器参数/退出」各步写入 `%TEMP%\GrayRouterDeskUpdate\update-trace.log`，自动更新失败时先看这两个日志。
- **实测（2026-12-21）**：0.8.2 安装版 → 0.8.3 在线升级全链路走通——检查更新 → 发现 `openwrt-lite-v0.8.3` → 下载 setup → sha256 校验 → 启动安装器（`install.log` 记录命令行 `/SILENT /SUPPRESSMSGBOXES /NORESTART /SP- /updatefrom=31028 /LOG=...`）→ 等旧进程退出 → 21:19:56 开始覆盖安装、21:20:04 完成并 `Exec` 重启 → 新实例为 0.8.3（`VERSION`=0.8.3，路由器连接与配置保留）。
- **测试注意（非产品缺陷）**：从带 kill-on-close 行为的 Job 对象进程树里启动应用（如自动化用的 WorkBuddy Bash 工具/ConPTY 会话）时，应用退出会**连带结束仍在同一 Job 里的 setup 子进程**——现象是「窗口消失但没装成、不生成 install.log（0.4 秒内 setup 进程消失）」；用开始菜单/资源管理器/WMI `Win32_Process.Create` 等独立方式启动的安装版不受影响。自动化验证更新时请用独立方式启动应用。

## 安全模型

- **密码不落明文**：勾选「记住密码」时写入 Windows 凭据管理器（`Credential Manager`，通用凭据
  `GrayRouterDesk:<user>@<host>`，`lib/core/credential_store.dart` 通过 `advapi32` FFI 调用）；配置文件只存主机、端口、用户、登录方式、私钥路径、已信任指纹。
- **私钥本机使用**：私钥只从本机路径读取并交给 `dartssh2`；私钥口令只在本次运行的内存里。
- **主机指纹 TOFU**：首次连接自动记录 SSH 主机密钥指纹（`SHA256:...`，写入 `.config.json` 的 `hostKey` 并提示），
  之后指纹变化会**拒绝连接**，防止中间人攻击；确认路由器重刷/换机后可在「设置 → 重置信任指纹」。
- **输出脱敏**：`maskSecrets()` 把 `password:` / `passwd:` 之后的值替换为 `******`（日志、登录输出、写入回显都经过它）。
- **参数转义**：所有拼进远端命令行的参数都过 `shellQuote()`（单引号包裹 + 单引号转义），密码只走 stdin（`--password-stdin`）。
- **默认不改网络**：桌面端只调用 `grayrouter-owrt`；不切路由模式、不代理流量、不改防火墙以外的系统配置，任何破坏性操作（卸载、强制重装、重置指纹）都有中文确认弹窗。

配置文件：`%APPDATA%\GrayRouterDesk\config.json`（不含密码）。

## 架构

```
lib/
  main.dart                    入口（PrismApp + 主题 + 本地化 + 外壳）
  core/                        核心层（可单测；ui_prefs.dart 依赖 flutter/foundation 与 prism_ui 的 LiquidGlassQuality 枚举）
    models.dart                与 grayrouter-owrt --json / KV 输出一一对应的模型与解析
    config.dart                AppConfig（%APPDATA%\GrayRouterDesk\config.json）+ kAppVersion
    credential_store.dart      Windows 凭据管理器 FFI 封装（其它平台返回 false/null）
    router_client.dart         RouterClient 抽象 + SshRouterClient（dartssh2，串行队列、TOFU、上传）
    router_api.dart            RouterApi：probeOs / capabilities / status / listComponents / checkConfig /
                               camo / srun / logs / diag / componentInstall / componentRemove + maskSecrets
    package_ops.dart           内置包定位、上传解包、component install / update
    app_state.dart             AppState（ChangeNotifier）：连接、刷新、所有操作的忙碌状态与提示
    app_update.dart            桌面端在线更新（0.8.0）：GitHub Releases 查询 / setup 资产挑选 / 下载 /
                               sha256 校验 / Inno 静默接替（/updatefrom=<pid>）；0.8.3.1 起 tag 识别 3~4 段版本
    traffic_meter.dart         仪表盘流量曲线计量（0.8.3.1）：/proc/net/dev 解析 + 1Hz 采样 + 30 点滑窗（FlClash 同参数），
                               独立 ChangeNotifier，不触发 AppState 整页通知
    ui_prefs.dart              外观偏好（0.8.4 / 0.8.4.1）：GlassMode（液态玻璃 关闭/标准/极致）与 MotionMode（页面切换
                               动画 无/平滑/淡出），ui_prefs.json 读写（version 2，旧档位迁移）+ PrismApp 档位/时长映射
  ui/
    theme.dart                 buildGrTheme：ColorScheme.fromSeed(0xFF007AFF, vivid) + 字体回退
    l10n.dart                  GrUiLocalizations：prism_ui 所需的 20 个中英文字符串
    glyphs.dart                AppGlyphs 自绘图标库（来自 FlClash v0.9.3，GPL-3.0）
    widgets.dart               GrCard(LiquidGlass) / StatusPill / SectionTitle / GrIconBox / MonoBox /
                               InfoBanner / EmptyHint / confirmDialog / showGrBanner
    page_motion.dart           GrPageMotion（0.8.4.1）：页面切换动画（平滑整页位移 / 淡出交叉淡化 / 无），按
                               mobile 轴（窄窗左右、桌面上下）与页签顺序方向驱动 AnimatedSwitcher 过渡
    shell.dart                 NavigationSidebar（可收起）+ 环境光 + 玻璃顶栏 + 8 页切换 + 通知横幅
    pages/*.dart               overview / components / camo / srun / check / update / logs / settings
assets/pkg/                    构建时生成的内置安装包（openwrt-lite.tar.gz + VERSION），不入库
assets/fonts/                  JetBrainsMono-Regular.ttf + OFL.txt
assets/licenses/               prism_ui / FlClash 的 GPL-3.0 许可证全文
tool/
  build_pkg_asset.py           把 openwrt-lite 打包进 assets/pkg/
  pack_release.py              发版打包（0.8.0+）：zip + tar.gz + Inno setup.exe + .sha256 → _release/；
                               0.8.3.1 起 --desktop-only（或 kAppVersion≠VERSION）为纯前端模式，只打桌面端资产、跳过 tar.gz
  probe_router.dart            核心层真机联调脚本（不依赖 GUI）
test/core_test.dart            核心层单元测试（39 项，含在线更新 / 四段版本识别 / TrafficMeter 流量计量 5 项 / UiPrefs 外观偏好 4 项）
test/appearance_test.dart      外观（0.8.4 / 0.8.4.1）界面装配测试（5 项：GrayRouterApp 档位映射与仅 none 注入 disableAnimations /
                               设置→外观 三档交互与恢复默认 / Shell 切换时长与方向 / GrPageMotion 三档位移与透明度 /
                               窄窗底部导航左右滑 vs 桌面侧栏上下滑）
windows/                       Flutter Windows runner（窗口标题/尺寸/居中/最小尺寸由 Win32 设置）
windows/packaging/exe/         Inno Setup 安装器脚本（inno_setup.iss + ChineseSimplified.isl，0.8.0）
```

设计取舍：**业务规则只在路由器端一份**（`grayrouter-owrt`），桌面端只做类型化调用、解析、展示与确认；
不引入 `window_manager` / `nativeapi`（自带 C++ 原生钩子，构建更重），窗口标题、1240×800、居中、
最小 1020×680 直接写在 `windows/runner/main.cpp` + `win32_window.cpp`（纯 Win32）。
`tools/manage.ps1` 冻结为 CLI / 兜底；rpcd/ubus 留给 0.6。

## 构建与测试

```powershell
cd openwrt-lite\desktop

# 1. 生成内置安装包（VERSION / install.sh / uninstall.sh / bootstrap.sh / files / deps → assets/pkg/openwrt-lite.tar.gz）
python tool\build_pkg_asset.py

# 2. 依赖、静态检查、单元测试
flutter pub get
flutter analyze          # 0 issues
flutter test             # 44 项通过（core_test 39 + appearance_test 5）

# 3. 构建发布版
flutter build windows --release
# 产物：build\windows\x64\runner\Release\（grayrouter_desk.exe + flutter_windows.dll + data\，约 35 MB）
# 内置包随 Flutter asset 打进 data\flutter_assets\assets\pkg\，运行时自动定位

# 4. 打 Release 资产（0.8.0+）：zip 便携版 + tar.gz 路由器端包 + Inno Setup 安装版 + 三份 .sha256 → 仓库根 _release\
python tool\pack_release.py

# 4'. 纯前端版本（0.8.3.1+，只更新桌面端、路由器端组件包保持 openwrt-lite\VERSION 不动）：
#     kAppVersion 写桌面端版本（如 0.8.4.1 或四段 0.8.3.1）、pubspec 写前三段+构建号（0.8.4+7），然后
python tool\pack_release.py --desktop-only   # 只出桌面端 setup/zip + 两份 .sha256，跳过 tar.gz
```

- 安装版需要 Inno Setup 6（`ISCC.exe`）：`pack_release.py` 会依次找环境变量 `ISCC`、PATH、`%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe`、`C:\Program Files (x86)\Inno Setup 6\ISCC.exe`。也可单独编译：`cd windows\packaging\exe && ISCC.exe /DAppVersion=<ver> inno_setup.iss`（产物写到仓库根 `_release\`；iss 文件必须是 UTF-8 with BOM，否则中文会乱码）。

### Android 构建（0.9.0 基线新增，实验）

前置：JDK 17、Android SDK（`platforms/android-36`、`build-tools/36.0.0`、`platform-tools`、NDK `28.2.13676358`、CMake `3.22.1`）、Flutter 3.50+。

```powershell
cd openwrt-lite\desktop
python tool\build_pkg_asset.py       # 生成内置更新包 assets/pkg/（不入库）
flutter pub get
flutter build apk --release          # 产物 build\app\outputs\flutter-apk\app-release.apk
```

- **Flutter SDK 路径必须是 ASCII**：Android 的 Flutter Gradle 插件用 ISO-8859-1 读 `local.properties`，SDK 路径含中文/全角字符时 Gradle 报 `native_plugin_loader.gradle.kts ... does not exist`。用 `subst X: "<Flutter SDK 路径>"` 后用 `X:\bin\flutter.bat build apk --release` 即可（`android/settings.gradle.kts` 已按 UTF-8 读 `local.properties`；`android/gradle.properties` 已关 Kotlin 增量编译，避开 Windows 上 `Could not close incremental caches`）。
- Android 端与 Windows 的差异：配置/偏好/凭据在应用私有目录（`path_provider`，凭据存私有 `credentials.json`）；私钥用系统文件选择器选后复制到私有目录；导出配置写到应用外部目录 `Android/data/<包名>/files/export/`（`file_selector_android` 未实现保存对话框）；窗口相关（`window_manager`）在 Android 上全部跳过。
- 安卓一键更新：Release 带 `grayrouter-desk-<版本>-android.apk`（及其 `.sha256`）时，更新页查到新版后点「下载并更新」→ App 下载 APK、sha256 校验、调系统安装器弹安装界面（首次需允许「安装未知应用」，会先跳系统设置）；没带 APK 的版本仍走「打开发布页下载」手动安装。CI 的 `android` job 负责出 APK 资产（`python tool/pack_release.py --android`）。
- 发布签名固定为仓库内公用 keystore（`android/keystore/grayrouter-release.jks`，本地与 CI 共用，密码见该目录 README）：安卓一键更新要求新旧 APK 同一签名，**不要替换它**，否则已装旧版无法覆盖升级。

注意：

- **Flutter SDK 路径不要含中文 / 全角字符**（例如 `D:\Flutter SDK（stable）`）。否则 `impellerc` 编译 shader 时会报
  `Included file not found ... flutter/runtime_effect.glsl`，`flutter test` / `flutter build` 都会失败。
  可以在 ASCII 路径建目录联接绕过：`mklink /J D:\flutter_sdk "D:\Flutter SDK（stable）"`，然后用 `D:\flutter_sdk\bin\flutter.bat`。
- 需要 VS 2026（MSVC + Windows SDK 10.0.26100 + CMake）与 Flutter 3.50+；开发者模式仅在需要调试/热重载时有用，发布构建不依赖。
- `windows/runner` 的 C++ 源码只使用 ASCII 注释（MSVC 在 GBK 代码页下会把 UTF-8 中文注释当 C4819 错误）。

## 真机联调

- 核心层（连接、TOFU、`capabilities/status/list/check-config/verify`、`camo`/`srun` 检查、日志、诊断、上传/解包、强制重装更新）已用 R4AC（`192.168.60.2`，AP 模式，OpenWrt 25.12.6）实测通过。
- GUI 8 页已在实际窗口中逐页打开核对（概览、组件、伪装、深澜、体检、更新、日志、设置），显示的是路由器实时数据；0.6.0 改用 `prism_ui` 液态玻璃界面后已重新逐页核对（`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功）。
- 更新链路（`PackageOps.update(force: true)`，与界面「强制重装 / 修复」同一代码路径）实测：`ok=true updated=true from=0.5.0 to=0.5.0 verify=ok components=[camo, srun]`，更新后 `camo` 仍在运行、`check-config` 结果不变。

## 已知限制

- 桌面端因使用 GPL-3.0 的 `prism_ui` 与 FlClash 图标库（`AppGlyphs`），二进制发布物按 GPL-3.0 分发；源码即本仓库 `openwrt-lite/desktop/`。

- 只提供 Windows 的构建脚本与发布包（凭据管理器也是 Windows 专用）；Flutter 代码本身不依赖 Windows API（除 `credential_store.dart`，Android 已改为私有文件版，见「Android 构建」）。Android 版为 0.9.0 基线新增（实验），尚未真机验收。
- **在线更新只覆盖安装版**：便携 zip 版（exe 旁没有 `unins000.exe`）不会自动替换文件，「检查更新」后主按钮是「打开发布页下载」；用一次 setup 安装版即可一键静默更新。
- `camo` / `srun` 组件二进制目前只有 `mipsel_24kc`（R4AC / MT7628）版本；其它架构由路由器端 `component list --json` 给出 `supported=false` 与原因，桌面端据此禁用按钮并展示原因。
- 真实学校深澜门户登录与 `router` 模式切换需要现场接校园网验证；桌面端在 AP 模式下会阻止「测试登录」并给出切换提示。
- 更新页展示 `restored` 字段依赖路由器端返回该键；当前 0.5.0 省略空值时不显示（不影响结果判断，以 `verify=ok` 为准）。
