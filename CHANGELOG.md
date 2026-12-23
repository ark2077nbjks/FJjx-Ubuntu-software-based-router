## OpenWrt Lite v0.8.3.1（纯前端版本） · 2026-12-22

### 仪表盘上传/下载实时流量曲线（FlClash 同款）+ 纯前端版本机制

- **流量曲线**：仪表盘上传/下载卡复用 `prism_ui` 0.1.3 自带 `LineChart`（FlClash 同源：2px 描边 + 14% 填充 + 高斯平滑），参数对齐 FlClash `trafficSampleLength=30` / `_minSpeedScale=8 KiB/s`；独立 `TrafficMeter`（`lib/core/traffic_meter.dart`）经现有 SSH 执行 `cat /proc/net/dev` 做 1Hz 差分，只在仪表盘可见时采样，断开/忙碌清空，路由器端零改动。
- **界面**：卡片标题行加「峰值 X/s」、大号实时速率、「累计 · 接口」，`GrCard(clip: true)` 圆角裁切；详情面板实时速率改走同一计量并加「窗口峰值」行；1Hz 只局部重建卡片/已展开面板，不整页刷新。
- **纯前端版本**：`kAppVersion=0.8.3.1` 与 `openwrt-lite/VERSION=0.8.3` 解耦（pubspec `0.8.3+5`）；`pack_release.py --desktop-only` 只打桌面端 setup/zip + sha256、跳过 tar.gz；`desktopVersionFromTag` 放宽到 3~4 段（`openwrt-lite-v0.8.3.1`）。0.8.3 及更早客户端看不到四段 tag，需手动覆盖安装一次，0.8.3.1 起可在线升级。
- **验证**：`flutter analyze` 0 issues、`flutter test` 35 项通过、Release 构建真机连 R4AC 截图确认上传/下载曲线与峰值显示正常。

## OpenWrt Lite v0.7.0（体验版） · 2026-12-20

### 响应式导航 + 模式切换 + 卡片展开 + 伪装模块接口

- **响应式导航**：窗口 <600px 时侧栏消失、底部 `NavigationBar` 出现（8 入口）；最小窗口放宽 520×640。
- **AP/Router 模式切换**：网络信息卡玻璃按钮组——切 Router（危险确认：LAN 变 192.168.168.1、180 秒确认、自动回滚）、Router ✓ 确认、切回 AP；`AppState.routerOn/Off/Confirm`。
- **卡片点击分级**：服务状态卡展开"基础组件包含什么"（总控/开机服务/ua2f/配置 4 项逐条说明）+ 右上跳体检；运行状态卡展开温度/DNS/网关明细；`AppState.onNavigateOf` 钩子。
- **进度条化**：CPU 占用率与负载 1/5/15 全部进度条（阈值变色）。
- **伪装模块接口**：路由器端新增 `camo modules [--json]` 注册表（ua2f/ttl/ipid/ntp 实现，flash 预留）；桌面端分项按注册表动态渲染。
- **精简**：移除伪装页 AP 横幅与 Flash Cookie 行、速度卡冗余小字、设置页重复打开网页按钮。
- **版本**：统一 `0.7.0`；真机部署（camo modules 验证通过、伪装运行），宽/窄双布局截图核对；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.7.0`。

## OpenWrt Lite v0.6.12 · 2026-12-20

### 修复：无边框窗口可拖拽边缘缩放（FlClash 同款逻辑）

- 补上 window_manager 官方的 `DragToResizeArea`（6px 边缘热区）包裹窗口内容——此前隐藏标题栏后没有包这个组件，导致窗口边缘不能手动拖拽调整宽度/高度。
- 行为与 FlClash 一致：上/下/左/右/四角均可拖拽缩放，边缘双击上下边=垂直最大化；鼠标悬停边缘显示缩放光标。
- 版本统一 `0.6.12`；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.12`。

## OpenWrt Lite v0.6.11 · 2026-12-20

### 仪表盘移除快捷按钮栏

- 应要求移除仪表盘中部的「组件 / 体检 / 日志 / 更新」玻璃快捷按钮栏——页面导航走左侧栏即可，仪表盘更简洁。
- 版本统一 `0.6.11`；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.11`：`grayrouter-openwrt-lite-0.6.11.tar.gz` + `grayrouter-desk-0.6.11-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.10 · 2026-12-20

### 命令行组件管理器并入桌面端（CLI 移除）

- **功能核对**：manage.ps1 的 19 个 Action（status / components / install-camo / remove-camo / camo-on|off / install-srun / remove-srun / srun-check|fill|login|auto-on|auto-off / logs / diag / check-config / update / web / native-help）在桌面端 GrayRouter Desk 全部有对应页面与功能，且桌面端另有自动探测路由器、门户自动检测、百分比进度条等增强——CLI 无保留必要。
- **移除**：`openwrt-lite/tools/`（manage.ps1、srun-setup.ps1）删除；电脑侧入口 `组件管理器.cmd`、`srun-fill.cmd` 删除；安装包不再包含 tools/。
- **文案**：路由器端 grayrouter-owrt 全部"组件管理器"引导文案统一改为"桌面软件 GrayRouter Desk 对应页面"。
- **版本**：统一 `0.6.10`；路由器端脚本无逻辑改动。`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.10`：`grayrouter-openwrt-lite-0.6.10.tar.gz` + `grayrouter-desk-0.6.10-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.9 · 2026-12-20

### 仪表盘按 FlClash 实机截图重排

- 启动本机 FlClash v0.9.3 截图对照真实布局后重排仪表盘：**全宽玻璃 Hero**（状态胶囊 + 大号当前 IP + 设备/运行/出口 + 右侧 84px 大圆形伪装开关）、**上传/下载双卡**（累计流量 + 平均速度）、**伪装层 / 深澜自动认证开关卡对**、**内网 IP 卡**（大字 + 复制 + 网关/DNS/WAN）、存储与内存进度卡、服务状态与运行状态卡。
- 路由器端 capabilities 新增 `net_iface / net_rx_bytes / net_tx_bytes`（出口接口累计收发字节），桌面端两次刷新差分换算上传/下载速度（B/s）。
- 版本统一 `0.6.9`，内置安装包重建；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功；真机部署并截图核对。Release `openwrt-lite-v0.6.9`：`grayrouter-openwrt-lite-0.6.9.tar.gz` + `grayrouter-desk-0.6.9-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.8 · 2026-12-20

### 概览页 → FlClash 同款「仪表盘」

- **布局重排**：概览页改名「仪表盘」，整页改为 FlClash 同款响应式网格（4 列 ≥880px / 2 列 ≥560 / 1 列）：服务状态（绿，占 2 格）、伪装组件（玻璃卡占 2 格 + 玻璃开关 + 四分项状态点）、网络信息、运行内存（紫）、存储 overlay（橙）、运行状态、玻璃快捷操作条。
- **运行数据**：路由器端 capabilities 新增 `gateway/dns/load1/5/15/uptime_s/procs/conntrack/leases/stat_idle/stat_total`；CPU 占用率由桌面端两次刷新差分 `/proc/stat` 得出；温度因 R4AC（MT7628）无传感器，如实显示"设备无传感器"。
- **真机**：路由器端已更新 0.6.7→0.6.8（伪装保持运行）；截图确认仪表盘网格、玻璃开关、四分项、网络信息、进度条、运行状态全部渲染正确。`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.8`：`grayrouter-openwrt-lite-0.6.8.tar.gz` + `grayrouter-desk-0.6.8-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.7 · 2026-12-20

### 深澜：校园网运营商 + 门户地址自动检测

- **运营商「校园网」**：对齐原 Ubuntu 项目 `CampusLogin.cs` 的约定（unicom / cmcc / telecom / **空 = 校园网**）；深澜页运营商胶囊新增「校园网」（写入空 user_type），路由器端 `srun set` 允许空值。
- **门户自动检测**：路由器端新增 `srun detect [--json]`——在默认路由接口向 `generate_204` 发探测（路由器无 curl/wget，用 nc 手写 HTTP），`204`=已直连、`3xx` 从 `Location` 提取门户地址（portal_host）、`200`=门户页；usage 同步。桌面端深澜页新增「自动检测门户」按钮：重定向门户自动填入门户地址框，204 提示无需认证，AP 模式提示结果仅作参考。
- **版本**：统一 `0.6.7`，内置安装包重建；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功；真机更新路由器端后实测 `srun detect`。Release `openwrt-lite-v0.6.7`：`grayrouter-openwrt-lite-0.6.7.tar.gz` + `grayrouter-desk-0.6.7-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.6 · 2026-12-20

### 桌面端补齐「自动探测路由器」（与命令行一致）

- **设置页**新增「自动探测路由器」按钮：候选顺序 当前配置 → 192.168.60.2（AP）→ 192.168.168.1（router）→ 本机网段 .1/.2，逐个 SSH 连接（8 秒超时）并 `probeOs` 验证 OpenWrt；找到后写入 config.host（持久化）、回填输入框并自动连接；找不到时横幅报错并保持原配置。
- **连接失败自动兜底**：显式「保存并连接」失败且是连接类错误时，自动探测一次（`allowAutoDiscover` 参数防止递归）；静默刷新与探测内部重连不触发。
- **版本**：统一 `0.6.6`；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.6`：`grayrouter-openwrt-lite-0.6.6.tar.gz` + `grayrouter-desk-0.6.6-windows-x64.zip`（+ `.sha256`）。路由器端无改动（0.6.5 已含全部后端能力）。

## OpenWrt Lite v0.6.5 · 2026-12-20

### 概览页存储/内存 FlClash 同款分段进度条

- **路由器端**：`grayrouter-owrt capabilities --json` 新增 `overlay_used_kb` / `overlay_total_kb` / `mem_total_kb`（df -k /overlay 与 /proc/meminfo MemTotal），文本输出同步「已用/共」格式；旧版脚本兼容（字段缺失时前端显示 `-`）。
- **桌面端**：`widgets.dart` 新增 `GrBar`（FlClash `_MemoryBar` 同款分段进度条：整圆角、8 高、2px 分段间隔、整百分比 `TweenAnimationBuilder` + `Easing.standard` 动画）；概览页「存储与内存」卡改为两条 `_ResBarBlock`（存储 overlay：已用/剩余；运行内存：已用/可用），彩点图例 + 右侧百分比 + 明细行，胶囊阈值状态（紧张/偏紧/充足）。
- **版本**：统一 `0.6.5`，内置安装包重建；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.5`：`grayrouter-openwrt-lite-0.6.5.tar.gz` + `grayrouter-desk-0.6.5-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.4 · 2026-12-20

### GrayRouter Desk：FlClash 同款无边框窗口

- **隐藏原生标题栏**：引入 `window_manager 0.4.0`（刻意固定：0.5+ 依赖已移除的 `nativeapi`，不回引），白色系统标题栏消失，窗口与 FlClash 一样只有界面本体。
- **顶栏即标题栏**：标题区可按住拖动、双击最大化/还原；右上角新增原生 Windows 风格自绘按钮——最小化 / 最大化·还原（跟随窗口状态切图标）/ 关闭（悬停红色），替换原生框上的系统按钮。
- **路由器端**：脚本无功能改动；内置安装包同步 0.6.4 版本号。
- **实测**：真机截图确认无边框效果（右上角 – □ ✕，顶栏深色一体）；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.4`：`grayrouter-openwrt-lite-0.6.4.tar.gz` + `grayrouter-desk-0.6.4-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.3 · 2026-12-20

### GrayRouter Desk：上传进度可视化（确定性百分比进度条）

- `RouterClient.uploadBytes` 增加 `onProgress(sent, total)` 回调（32KB 分块发送时上报）；`PackageOps.uploadPackage / installComponent / installFromScratch / update` 透传到 `AppState.busyProgress`。
- 顶栏忙碌区：上传安装包（更新、组件安装/修复、首次安装）时，3px 进度条变为 `LinearProgressIndicator(value:)` 确定性进度，并在标题栏右侧显示百分比；其余短操作仍为不定进度。
- 版本统一 `0.6.3`（`VERSION` / 脚本头 / `pubspec 0.6.3+1` / `kAppVersion`），内置安装包重建；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.3`：`grayrouter-openwrt-lite-0.6.3.tar.gz` + `grayrouter-desk-0.6.3-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.2 · 2026-12-20

### GrayRouter Desk：页面切换动画 + 发布包许可证合规

- **动画**：`shell.dart` 的 8 页切换改为 `AnimatedSwitcher` + `FadeTransition`（200ms，进入 `Easing.standardDecelerate` / 退出 `Easing.standardAccelerate`），与 prism_ui `FadePageRoute`（FlClash 详情页切换）同款；侧栏 48/220 的 250ms `Easing.standard` 展开/收起与 `PressSurface`、`SegmentedControl`、`Switch`、`AlertDialog` 弹簧、`BannerHost`、`LiquidGlass` 高光等组件内建动画保持不变。
- **版权合规修复**：此前 `assets/licenses/*.txt` 与 `assets/fonts/OFL.txt` 虽在源码中存在，但未列入 `pubspec.yaml` 的 `flutter.assets`，导致 Windows 二进制发布包未随附许可证。0.6.2 已把 `assets/licenses/README.md`（源码地址与组件许可表）、`prism_ui-GPL-3.0.txt`、`FlClash-GPL-3.0.txt`、`OFL.txt` 全部打进 `flutter_assets`，解压即可查看。
- **版本与发布**：`VERSION` / 脚本头注释 / `pubspec.yaml`（`0.6.2+1`）/ `kAppVersion` 统一升到 `0.6.2`，内置安装包重建；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功。Release `openwrt-lite-v0.6.2`：`grayrouter-openwrt-lite-0.6.2.tar.gz` + `grayrouter-desk-0.6.2-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.1 · 2026-12-20

### GrayRouter Desk 控件对齐 FlClash（按钮 / 多选一 / 开关）

- **按钮分级**：主操作保持 `FilledButton.icon`（主色胶囊，操作行包 `TonalButtonTheme(size: section)` 统一 36 高）；次要操作全部改用 FlClash 的 `TonalButton`（raised surface 中性胶囊，替换原 `OutlinedButton`）：组件修复安装 / 关闭伪装 / 重新校验状态、深澜测试登录、设置浏览 / 断开连接 / 重置信任指纹 / 打开 OpenWrt 网页、体检重新体检、更新强制重装 / 修复、未连接页连接设置、概览快捷操作；破坏性卸载为红色 `TextButton.icon`（`destructive`），深澜卸载弹窗改为 `AlertDialog(destructive: true)` 且红色按钮放最后。
- **玻璃按钮组**：顶栏刷新 / 打开网页与日志页刷新 / 复制改为 `TonalButtonTheme(glass: true)` + `TonalButtonGroup`（单块液态玻璃胶囊，日志页 44 高与分段控件齐平）；伪装页 / 深澜页区块刷新改为 `GrGlassIconButton`（compact 32 玻璃圆按钮）。
- **开关**：新增 `GrSwitch`（FlClash `DashboardSwitch` 同款 52×32 包装）；伪装总开关、深澜自动认证卡片整卡可点（`GrCard.onTap`）且图标盒开启时变主色；「记住密码」改为 FlClash 表单行（标题左、`Checkbox` 右、整行可点）。
- **多选一 / 三选一**：日志三标签、登录方式继续用 FlClash `SegmentedControl`；深澜运营商四选一继续用 `prism_ui Chip` 可选胶囊（选中主色实心）。
- **版本与发布**：`VERSION` / 脚本头注释 / `pubspec.yaml`（`0.6.1+1`）/ `kAppVersion` 统一升到 `0.6.1`，内置安装包重建；`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功；实际窗口核对顶栏玻璃胶囊、组件中性胶囊按钮、深澜算子胶囊、日志玻璃按钮组与分段控件、设置分段控件与中性按钮。Release `openwrt-lite-v0.6.1`：`grayrouter-openwrt-lite-0.6.1.tar.gz` + `grayrouter-desk-0.6.1-windows-x64.zip`（+ `.sha256`）。

## OpenWrt Lite v0.6.0 · 2026-12-20

### GrayRouter Desk 前端：FlClash 同款液态玻璃（prism_ui）

- **设计系统替换**：桌面端前端整体改用 FlClash 及其子模块 **prism_ui**（`prism_ui ^0.1.3`，GPL-3.0，含真实液态玻璃着色器 `shaders/liquid_glass.frag`），移除 `material_ui` / `cupertino_icons` 依赖。
- **外壳**：`PrismApp(liquidGlass: LiquidGlassQuality.ultra)` + 种子色 `0xFF007AFF`（`ColorStyle.vivid` 深色）+ `ViewScope`；页面底色 `SurfaceLevel.page` + 三团低透明蓝紫环境光；可收起 `NavigationSidebar`（48/220 宽，250ms 动画）；侧栏底部浮一块 `LiquidGlass` 状态卡（连接状态 / 主机 / OpenWrt 版本 / 刷新 / 打开网页）；顶栏 `TonalButtonTheme(glass: true)` 玻璃按钮 + 3px 进度条。
- **组件**：`lib/ui/l10n.dart`（`GrUiLocalizations` 提供 prism_ui 所需 20 个中英文案）、`lib/ui/glyphs.dart`（复制自 FlClash v0.9.3 的自绘 `AppGlyphs` 图标库，1800 行）；`widgets.dart` 重写为 `GrCard`（`SurfaceLevel.card` 或 `LiquidGlass(style: regular)`）、`StatusPill`（`TonalChip`）、`SectionTitle`、`GrIconBox`、`EmptyHint`、`InfoBanner`、`MonoBox`（`SurfaceLevel.inset` + `JetBrainsMono`）、`confirmDialog`（`showFloatingDialog` + `AlertDialog`）、`showGrBanner`（`BannerHost` 顶部横幅）。
- **8 页全部重写为 FlClash 仪表盘风格**：概览（渐变 Hero 卡 + 6 张统计卡 + 玻璃快捷操作栏）、组件（支持矩阵卡 + 图标/胶囊/按钮组）、伪装（总开关卡 + `camo status` 等宽输出 + 四层原理行）、深澜（账号表单 + `Chip` 运营商 + `Switch` 自动认证 + 体检输出）、体检（汇总卡 + 逐项卡）、更新（版本对比 + 结果/流程卡）、日志（`SegmentedControl` 三标签 + 复制）、设置（连接/TOFU 指纹/原生功能/关于四卡）；业务逻辑、核心层与安全模型不变。
- **资产与许可**：新增 `assets/fonts/JetBrainsMono-Regular.ttf`（OFL-1.1）与 `assets/licenses/prism_ui-GPL-3.0.txt`、`assets/licenses/FlClash-GPL-3.0.txt`；`THIRD_PARTY.md` 增补桌面端第三方组件表（prism_ui / AppGlyphs / JetBrains Mono / dartssh2）。
- **版本**：`openwrt-lite/VERSION`、`install.sh`/`uninstall.sh` 头注释、`desktop/pubspec.yaml`（`0.6.0+1`）、`kAppVersion` 统一升到 `0.6.0`；内置安装包 `assets/pkg/openwrt-lite.tar.gz` 重新打包为 0.6.0；路由器端脚本无功能改动。
- **实测**：`flutter analyze` 0 issues；`flutter test` 22 项通过；`flutter build windows --release` 成功；R4AC（`192.168.60.2`，AP，OpenWrt 25.12.6）实际窗口逐页核对 8 页，液态玻璃/侧栏/卡片/胶囊/等宽输出均正常并显示实时数据；清理 `tmp/` 与 `tmp-api/` 草稿。
- **发布**：GitHub Release `openwrt-lite-v0.6.0`，资产 `grayrouter-openwrt-lite-0.6.0.tar.gz` + `.sha256`、`grayrouter-desk-0.6.0-windows-x64.zip` + `.sha256`。

## OpenWrt Lite v0.5.0 · 2026-12-20

### 机读接口 + 通用化 + GrayRouter Desk 桌面端

- **路由器端机读接口**（`files/usr/sbin/grayrouter-owrt`，约 1765 行）：
  - `capabilities [--json]`：`backend / mode / os{id,release,arch,kernel,model} / pkg / wan_iface / wan_ipv4 / lan_ip / switch / overlay_free_kb / mem_avail_kb / tools{nft,sha256sum,nc,swconfig}`；WAN 接口按 `GR_SRUN_IFACE > uci network.wan.device/ifname > 默认路由 dev` 判定。
  - `component status --json`：`base / camo / camo_run / srun / srun_cfg / srun_auto / watch / mode / iface / has_ipv4 / online / ver / verify`。
  - `component list --json`：组件支持矩阵数组，每项 `{id,name,installed,running,supported,reason,need_kb,desc}`（不支持的架构如实给出原因）。
  - `component verify --json`：按 `/etc/grayrouter-owrt/manifest.sha256` 校验程序文件。
  - `check-config [--json] [--expect-version V]`：12 项固定 id（`system/base/camo/srun/srun_account/mode/iface/online/auto/overlay/memory/version`），JSON `{ok,ver,expect,pass,warn,fail,info,items:[{id,name,status,text,hint}]}`；有 `fail` 时返回码 1（不足不算命令错误）；AP 模式下「运行模式」「认证接口」改为 `info`（提示）。
  - `component update --from DIR --expect-version V [--force] [--json]`：同版本返回 `{ok:true,updated:false,reason:"same-version"}`（rc=0）；`expect-mismatch / downgrade / space / pkg-missing / pkg-invalid / install-failed` 返回 rc=1 并带中文 reason；成功返回 `{ok:true,updated:true,from,to,ver,components[],camo,camo_run,srun,srun_cfg,srun_auto,watch,verify,restored,log}`。
- **通用化（多设备/多系统）**：`install.sh` 增加架构守卫（`--component all` 在非 `mipsel` 设备自动跳过 camo/srun；显式指定 camo/srun 则拒绝并说明；`--force-arch` 可覆盖），包管理器自动识别 OpenWrt 25.12 的 `apk` 与旧版 `opkg`；`component install` 增加 overlay 空间预检与支持矩阵守卫。
- **电脑端 `tools/manage.ps1`**：全部动作新增 `-Json` 机读输出（`status/components/check-config/update/install-*/remove-*/camo-*/srun-*/logs/diag/native-help` 等），保持中文菜单与非交互入口，定位为 CLI / 兜底（功能冻结）。
- **GrayRouter Desk 桌面端**（新增 `openwrt-lite/desktop/`，Flutter + `dartssh2` 直连 SSH，Windows 发布包 `grayrouter-desk-0.5.0-windows-x64.zip`）：
  - FlClash 风格 Material 3 深色侧栏 8 页：概览（设备/状态胶囊/6 张统计卡/快捷操作）、组件（支持矩阵 + 安装/修复/卸载/开关）、伪装（总开关 + `camo status` + 四层原理）、深澜（账号表单 + 测试登录 + 自动认证 + 体检）、体检（12 项逐项 + 建议 + 版本对比）、更新（版本对比 + 上传更新 + 强制重装/修复 + 结果卡）、日志（认证/诊断/深澜体检 + 复制）、设置（连接/TOFU 指纹/OpenWrt 原生网页/关于）。
  - 业务规则只在路由器端一份：桌面端仅调用 `grayrouter-owrt --json` / 固定文本接口（`RouterApi`），不重复实现逻辑。
  - 安全：密码存 Windows 凭据管理器（`advapi32` FFI，配置文件不含密码）；SSH 私钥仅本机读取、口令仅内存；主机密钥指纹 TOFU（首次信任写入 `config.json`，变化即拒绝连接，可在设置中重置）；输出脱敏 `maskSecrets()`；参数 `shellQuote()` 转义、密码只走 stdin。
  - 更新：`tool/build_pkg_asset.py` 把 `VERSION/install.sh/uninstall.sh/bootstrap.sh/files/deps` 打进 `assets/pkg/openwrt-lite.tar.gz`（约 3.3 MB，随 Flutter asset 打包进 `data/flutter_assets/assets/pkg/`）；更新时上传到 `/tmp/gr-pkg` 解包 → `component update --from ... --expect-version ... [--force] --json` → 清理。
  - 窗口：标题 `GrayRouter Desk`、1240×800、工作区居中、最小 1020×680，全部由 `windows/runner` 纯 Win32 设置（不引入 `window_manager`/`nativeapi`，构建链更短；新应用图标）。
  - 依赖：`material_ui`、`dartssh2`、`ffi`、`cupertino_icons`；无其它原生插件。
- 文档：`openwrt-lite/README.md`、`AI_DEPLOY.md`、根 `README.md`、`docs/HANDOFF.md`、新增 `openwrt-lite/desktop/README.md`、桌面文档同步 0.5.0。
- 实测（R4AC，AP 模式，`192.168.60.2`，OpenWrt 25.12.6）：路由器端 0.5.0 已部署，`capabilities / status / list / verify / check-config / component update`（同版本、`--force` 重装、错误分支）均按预期；桌面端核心层真机联调通过（TOFU 指纹 `SHA256:7LlwXMDb…ZQdY`、JSON 解析、上传解包 2524 ms、清理）；`flutter analyze` 0 issues；`flutter test` 22 项通过（含发现并修复 `maskSecrets` 误用 `replaceAll` 的 `$1` 问题）；`flutter build windows --release` 成功（发布目录约 32 MB，内置包在 `data/flutter_assets/assets/pkg/`）；实际窗口逐页核对 8 页显示真机数据；`PackageOps.update(force: true)` 实测 `ok=true updated=true from=0.5.0 to=0.5.0 verify=ok components=[camo, srun]`，更新后 `camo` 仍运行、体检结果不变。
- 未验证 / 限制：桌面端 GUI 上的破坏性操作（卸载、重置指纹、强制重装弹窗确认）未逐个人工点击（其调用的 API 已实测）；Linux/macOS 桌面构建未提供；`camo`/`srun` 二进制仍只有 `mipsel_24kc`（多架构交叉编译留待后续）；rpcd/ubus 接口未做（计划 0.6）；真实学校深澜门户登录与 `router` 模式切换仍需现场验证。另：Flutter SDK 路径含中文/全角字符时 `impellerc` 编译 shader 会失败，需放到纯 ASCII 路径（或建目录联接）。

## OpenWrt Lite v0.4.0 · 2026-12-19

### 组件管理器 · 组件存在性预检 + 更新功能 + 配置体检

- **组件存在性预检**（防止缺组件硬执行报错）：
  - 电脑端 `tools/manage.ps1`：`camo on/off`、卸载、`srun check/login/fill/auto`、`status`、`diag`、`logs` 等每个操作先检测所需组件是否已安装，缺组件时中文提示「× XX 组件未安装，无法执行…→ 请先选菜单 X 安装/修复」并返回 1（无需关闭/卸载的操作返回 0 并说明）；菜单里未安装组件的条目标注 `← 未安装（先选 1 / 5）`；卸载/重装时先判断“本来就未安装”。
  - 路由器端 `grayrouter-owrt`：新增 `camo_installed`/`srun_installed` 守卫——`srun set/login/auto on` 在深澜组件缺失时中文报错退出 1；`srun auto off`、`camo off` 在组件缺失且无运行痕迹时提示“无需关闭”返回 0（避免误改 NTP 原值/清标记）；`srun check` 机读行新增 `srun_ok=yes|no`，中文体检显示「组件：未安装」并优先给出安装建议；`component remove srun` 在组件未安装时如实提示“本来就未安装”，仍支持 `--purge-config` 清理残留 `srun.yaml`；`component install` 支持 `base`。
- **overlay 空间预检**：安装/更新前读取 `/overlay` 剩余空间，全新安装按组件估算（base 300KB / camo 1MB / srun 3.3MB / all 4.2MB）、覆盖更新按已安装组件 200KB 计，不足时中文提示并拒绝（返回 1）；路由器端 `install.sh` 增加空间偏紧警告（不中断）。
- **更新功能**（菜单 `u` / `-Action update`）：路由器端 `install.sh` 把 `VERSION` 写入 `/etc/grayrouter-owrt/version`，`component status` 机读行末尾加 `ver=`、中文标题与基础组件行显示版本，新增 `grayrouter-owrt version`；电脑端 `Update-RouterLite` 比较路由器端与电脑安装包版本，只更新已安装的组件（全新未安装则安装全部），保留 `srun.yaml`/`config`，旧文件备份到 `backup-install-*`；版本一致需确认/`-Force` 才重装，电脑包更旧时警告并拒绝（除非 `-Force`）；更新后自动恢复此前在运行的伪装层并重启自动认证守护；横幅与体检均显示两边版本。
- **配置体检**（菜单 `c` / `-Action check-config`）：逐项输出 `[通过]/[警告]/[不足]/[提示]` 与修复建议——系统、基础/伪装/深澜组件、深澜账号（门户是否示例值/学号/运营商/密码）、router 模式、认证接口 IPv4、联网状态、自动认证、overlay、内存、版本一致性；末尾结论「配置足够，可以登录校园网」或「配置还不够，共缺 N 项」；退出码 0=足够、1=不够。
- 其他：`manage.ps1` 菜单/横幅/文档更新（`-Force` 参数、`-Action check-config|update`）；PowerShell 字符串内弯引号统一改为直角引号（避免 PS 5.1 解析歧义）；`VERSION`=0.4.0（`bootstrap.sh`、`install.sh`、`uninstall.sh` 头注释与打包名同步）；仓库与桌面文档同步。
- 实测（R4AC，AP 模式，2026-12-19 23:29–23:45）：`-Action update -Yes` 由旧版（无版本记录）更新到 0.4.0（camo+srun，`srun.yaml` md5 不变、`config` 保留、camo 仍运行，`version` 输出 `OpenWrt Lite 0.4.0`、`ver=0.4.0`）；同版本 `update -Yes` 提示已是最新、加 `-Force` 重装成功；`check-config` 在模板/假账号/恢复后分别给出 3 项不足 / 账号通过+2 项不足 / 3 项不足；卸载 srun/camo 后电脑端与路由器端守卫均按预期提示并返回正确退出码；重装、清配置重装恢复模板、`camo on` 恢复 UA2F/4 表/NTP=1。未验证：交互菜单 `c`/`u` 未人工点击；update 的“全新安装全部”“仅基础组件”分支未真机走到；真实低空间拒绝分支仅调阈值前触发过一次；未构造旧安装包实测降级保护；真实学校门户登录与 router 模式切换仍未验证。

## OpenWrt Lite v0.3.1 · 2026-12-19

### 组件管理器 · 精确检测目标系统是否为 OpenWrt

- `openwrt-lite/tools/manage.ps1` 的 `Find-Router` 改为读取 `/etc/openwrt_release` 并要求 `DISTRIB_ID='OpenWrt'`（不再只是 `grep -q OpenWrt`），顺带取回 `DISTRIB_RELEASE` / `DISTRIB_REVISION` / `DISTRIB_ARCH`。
- 中文横幅新增一行：`系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）    （检测通过：/etc/openwrt_release 中 DISTRIB_ID=OpenWrt）`；探测失败提示新增第 4 条：目标有响应但系统不是 OpenWrt（精确检测不通过，已拒绝操作）。
- 系统检测逻辑修正：Windows PowerShell 5.1 向原生 ssh 传参时内层双引号会被丢弃，探测命令改用 `printf 'GR_OS=%s,%s,%s\n'` + 逗号分隔，避免远端 shell 把 `|` 当管道。
- `VERSION`=0.3.1（`bootstrap.sh` 版本、安装/卸载脚本头注释同步）；文档 `openwrt-lite/README.md`、`AI_DEPLOY.md`、根 `README.md`、`docs/HANDOFF.md` 同步。
- 实测（R4AC，AP 模式，2026-12-19 23:03）：`manage.ps1` 语法检查 0 错误；`-Action status` 横幅正确显示 `系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）`；探测命令输出 `GR_PROBE_OK` + `GR_OS=25.12.6,r33311-981c978eff,mipsel_24kc`；在路由器 shell 上用临时伪造 release 文件（`DISTRIB_ID='NotOpenWrt'`）验证拒绝分支输出 `GR_NOT_OPENWRT`（临时文件已删）。路由器端文件未改动，无需重新部署；未接真实非 OpenWrt 设备做 SSH 端到端验证。

## OpenWrt Lite v0.3.0 · 2026-12-19

### 后端 · 组件化安装/卸载 + 中文组件管理器

- 组件化：程序拆为 `base`（基础：总控/开机规则服务/配置）、`camo`（伪装：UA2F + TTL/IPID/NTP 规则）、`srun`（深澜认证：bitsrun 压缩程序 + 值守服务 + srun.yaml 模板）；`camo`/`srun` 依赖 `base`，安装时自动带上。
- `install.sh` 新增 `--component all|camo|srun|base`（默认 `all`，兼容旧用法）；只有 `camo` 才检查 `mipsel_24kc` 与 libnetfilter 依赖，`--install-deps` / `--force-arch` 保留；备份与保留已有配置逻辑按组件生效。
- `uninstall.sh` 新增 `--component all|camo|srun|base`、`--purge-config`、`--yes`、`--force-all`：指定组件转交路由器 `component remove`（0.3.0+）；卸载 `srun` 默认保留 `srun.yaml`（`--purge-config` 才删）；`all` 默认保留 `srun.yaml` 并恢复 NTP 开关；总控缺失/过旧时的兜底与中文提示。
- 总控 `grayrouter-owrt` 新增 `component status|install camo|srun|all|remove camo|srun|base|all [--purge-config]`：`component status` 首行机读 `COMPONENTS ...` + 中文状态（伪装运行中/未开启/未安装、深澜账号已填/未填/未安装、运营商可选列表）；`install` 自动查找本地包（`/tmp/openwrt-lite` 等）并调用 `install.sh --component`；`remove` 在路由器本地完成（停服务、删文件/规则/临时文件、恢复 NTP）。
- 修正总控里的 3 处残留旧命令名（`srun watch` 进程检测与 AP 提示的 `router on`），保证 `watch进程` 检测与实际进程名一致。
- `camo on` / `camo status` / `srun status` / `status` 对“组件未安装”状态给出中文提示（不报错退出）。
- `bootstrap.sh` 支持 `--component` 与 0.3.0 版本号；`deploy.sh` 保持整体部署；`VERSION`=0.3.0。
- 新增电脑侧全中文**组件管理器** `openwrt-lite/tools/manage.ps1` + 桌面 `组件管理器.cmd`：自动探测路由器，顶部中文摘要；菜单 1–4 伪装组件（安装/修复、开启、关闭、卸载），5–9 深澜认证组件（安装/修复、填账号、测试登录、开关自动认证、卸载），s/l/d 查看状态/日志/诊断；填账号前打印“深澜认证怎么用”步骤并给出运营商选项（1 中国移动 cmcc / 2 中国联通 cucc / 3 中国电信 ctcc / 4 其他）；密码经 SSH stdin 写入、不回显；安装时用 Windows 自带 `tar.exe` 打包上传到 `/tmp/gr-pkg` 执行 `install.sh --component ... --install-deps` 后删除，卸载直接调总控；支持 `-Action ...` 非交互入口。
- 文档：`openwrt-lite/README.md` 新增“组件化安装与卸载”“中文组件管理器”章节并更新命令/卸载/验证/性能；`AI_DEPLOY.md` 更新定位/验收/安全边界/限制/命令；根 README、本文件、`docs/HANDOFF.md` 同步 0.3.0。
- 实测（R4AC，AP 模式，2026-12-19 22:00–22:10）：`deploy.sh` 部署 0.3.0（overlay 余 4.3 MB，camo on）；`component status` 正常；`component remove srun` 删除 bitsrun/服务/日志并保留 `srun.yaml`（md5 不变）、伪装不受影响；`--purge-config` 连同 `.bak` 删除；重装后模板 md5 与基线一致；`component remove camo` 删 UA2F 文件/服务/配置/4 张 nft 表并把 `system.ntp.enable_server` 从 1 恢复为 0，`camo on` 返回 1 提示未安装，重装后恢复；`manage.ps1 -Action components / install-srun / install-camo / camo-on / remove-srun(-PurgeConfig) / srun-fill` 通过（假账号密码含 `"` `\` `#` `@`，状态显示运营商 中国电信 ctcc）；测试后恢复模板（md5 一致）、auto=off、camo on 并清理 `/tmp` 包。未验证：组件管理器交互菜单逐项人工点击（函数已同路径非交互实测）；真实学校 srun 门户登录仍待现场。

## OpenWrt Lite v0.2.1 · 2026-12-19

### 后端 · 深澜账号填写助手（srun set / srun check / PC 脚本）

- 路由器端新增 `grayrouter-owrt srun set --domain D --username U [--user-type T] --password-stdin`：只改写 `/etc/grayrouter-owrt/srun.yaml` 的 `form:` 四个字段，其余配置原样保留；密码从标准输入读取、不进命令行；值为双引号 YAML 转义（支持 `"` `\` `#` `@` 等）；写入前旧文件备份为 `srun.yaml.bak`（600），新文件原子替换并保持 600。
- 路由器端新增 `grayrouter-owrt srun check`：只读体检，首行输出机读 `CHECK mode=... iface=... has_ipv4=... online=... config=... auto=... watch=...`（已填时附 `domain/username/usertype`，不含密码），随后输出中文体检（模式、接口 IPv4、HTTP 204 联网探测结果、配置状态、auto/watch、最近一次、下一步建议）。
- `form_val` 改为支持双引号 YAML 值的转义解析（`\"` / `\\`），旧格式（无引号 / 单层引号）仍兼容。
- 新增电脑侧助手 `openwrt-lite/tools/srun-setup.ps1`（Windows PowerShell 5.1+ + OpenSSH）：自动探测路由器（`192.168.60.2` / `192.168.168.1`，按本机网段优先）→ 显示体检 → 交互填写 domain/学号/运营商（菜单 cmcc/cucc/ctcc/其他）/密码（不回显、两次确认）→ 调 `srun set` 写入 → router 模式可测试登录（失败可用 `--auto` 再试）→ 成功后询问开启 `srun auto on`；AP 模式提示并询问是否先开启自动认证；支持 `-Yes -Domain -Username -UserType -Password` 非交互与 `-NoTest`。不写本地临时文件、不打印密码。
- 文档：`openwrt-lite/README.md` 新增“傻瓜式填写（推荐）”与命令说明；`AI_DEPLOY.md` 补验收/安全边界/限制；根 README 同步 0.2.1。
- 实测（R4AC，AP 模式，2026-12-19 21:22–21:28）：`deploy.sh` 升级 0.2.1 成功（overlay 余 4.1 MB）；`srun check` 机读行与中文体检正常；`srun set` 写入含 `"` `\` `#` `@` 的假密码为 `"p@ss\"w\\rd#1"` 且 bitsrun 可正常解析（假门户 rc=1），`.bak` 生成、权限 600；`srun-setup.ps1` 非交互在 AP 模式实测自动发现路由器、写入、开启 auto；桌面 `srun-fill.cmd` 启动器调用链通过；测试后恢复 `srun.yaml` 模板（md5 一致）、auto=off 并清理 `.bak`/日志。已知：Windows OpenSSH 需将私钥 ACL 收紧到仅当前用户（已 `icacls /inheritance:r /grant:r <user>:F`，Git Bash ssh 仍正常）；真实学校门户与 router 模式测试登录分支仍未验证。

## OpenWrt Lite v0.2.0 · 2026-12-19

### 后端 · 深澜(srun)认证接入

- `openwrt-lite/` 新增深澜校园网认证：内置上游 bitsrun（BitSrunLoginGo v1.6.8，`linux_mipsle_softfloat` 静态二进制，原样 gzip 压缩 3.1 MB，解压 9.4 MB）；上游默认 `linux_mipsle` 在无 FPU 的 R4AC 上报 `Illegal instruction`，必须用 softfloat 变体。
- 新增 `/etc/init.d/grayrouter-srun` 值守服务与 `grayrouter-owrt srun status|login|auto on|off`；配置 `/etc/grayrouter-owrt/srun.yaml`（权限 600，可直接用原 Ubuntu 已验证的 `~/Config.yaml` 覆盖）。
- 登录方式：一次性执行 bitsrun（不常驻 guardian），每次调用时从 `/usr/lib/grayrouter-owrt/bitsrun.gz` 解压到 `/tmp/.grayrouter-bitsrun`，执行完立即删除；带互斥锁，避免并发认证；记录 `/tmp/grayrouter-srun.log`、`/tmp/grayrouter-srun.last`、`/tmp/grayrouter-srun-watch.log`。
- 自动认证：`srun auto on` 后纯 shell 守护循环每 60 秒（`GR_SRUN_INTERVAL`）检查，仅 **router 模式 + WAN 有 IPv4** 时执行；先用 `nc` 探测 `connect.rom.miui.com/generate_204`，非 204 才登录。`router off` 会停止守护，`router on` 会重启已开启的守护。
- 配置模板默认 `guardian.enable=false`、`backoff.enable=false`，保证 one-shot 失败会退出（返回非 0）；`srun login` 在 AP 模式不带 `--iface` 时拒绝执行。
- 许可：新增 `licenses/BitSrunLoginGo-AGPL-3.0.txt` 并在 `THIRD_PARTY.md` 写入 AGPL-3.0 来源与源码链接；根 README、`openwrt-lite/README.md`、`AI_DEPLOY.md` 同步。
- R4AC（AP `192.168.60.2/24`）实测：`deploy.sh` 升级安装成功（overlay 余 4.1 MB）；softfloat 二进制可执行/生成配置/one-shot 失败返回 rc=1（约 6 秒）；`srun status` 显示配置未完成；AP 模式拒绝无 `--iface` 登录；假门户测试提取→执行→清理无残留；`srun auto on/off` 正确启停服务与 rc.d，watch 进程检测修复后验证通过；测试后已恢复模板（`username` 未填）与 auto=off。
- 未验证：真实学校 srun 门户登录成功、router 模式下自动登录/重连、真实重启恢复、注销（未实现）、PPPoE/802.1X（未实现）。bitsrun 运行 RSS 约 8 MB，登录瞬间叠加 9.4 MB `/tmp`，64 MB 设备仅建议一次性登录 + 低频检查。

## OpenWrt Lite v0.1.0 · 2026-12-19

### 后端 · 小米 R4AC / OpenWrt 25.12 轻量适配层

- 新增 `openwrt-lite/`：不依赖 systemd / NetworkManager / apt / netplan 的 OpenWrt 轻量后端，原 `Ubuntuflie/` 与 Windows 面板未改。定位为独立组件/轻量后端（CLI + procd 服务 + nftables 规则 + UA2F + 离线依赖），不是 LuCI 插件。
- 新增 `/usr/sbin/grayrouter-owrt`、`/etc/init.d/ua2f`、`/etc/init.d/grayrouter-owrt`、UA2F 4.10.2 `mipsel_24kc` 二进制及 `install.sh` / `uninstall.sh`。
- 一键部署：`openwrt-lite/deploy.sh`（电脑通过 SSH 打包上传、安装、开启伪装，已实测，兼容 Dropbear 无 scp；Git Bash 路径已处理）；`openwrt-lite/bootstrap.sh`（路由器从 Release/镜像下载，校验 `.sha256`，已用局域网 HTTP 实测）；`AI_DEPLOY.md` 给 AI 的固定部署/验收步骤。
- 能力：UA2F 明文 HTTP 透明代理 REDIRECT:10110；nftables TTL=128；nftables 随机 IPID（未分片 IPv4，替代 rkp-IPid）；OpenWrt sysntpd NTP 服务器 + 123/udp DNAT 劫持；HTTP Date 校时（无 RTC/NTP 不通时）；AP 配置备份与 router 模式切换（含 180 秒自动回滚保护）。
- 依赖离线包放入 `openwrt-lite/deps/`（libnetfilter-queue1、libnetfilter-conntrack3、libnfnetlink0、kmod-nf-conntrack-netlink 6.12.112）；`libatomic.so.1` 在 R4AC 上已存在，未随包分发。`install.sh` 重复部署时只保留最近 1 份安装备份，避免小 overlay 被占满。
- 第三方许可：新增 `THIRD_PARTY.md` 与 `licenses/UA2F-GPL-3.0.txt`（UA2F 为 GPL-3.0；deps 为 OpenWrt 官方 APK）。
- 性能实测（R4AC AP、`camo on`）：UA2F 空闲 RSS 约 1.1–2.1 MB、空闲 CPU 接近 0；内存可用约 16.7–17.4 MB；16 MB 明文 HTTP 经 UA2F 额外占用约 0.28–1.0 s CPU、耗时 3–4 s（绕过 3 s）；AP 模式不对下游流量生效，router 模式下 HTTPS 直接放行、大流量明文 HTTP 有可见开销。详见 `openwrt-lite/README.md`。
- R4AC（OpenWrt 25.12.6，AP `192.168.60.2/24`）实测通过：安装/备份、`camo on`、UA2F 进程与 nft 规则、明文 HTTP UA 改写（等长截断行为确认）、公网 HTTP/HTTPS、TTL/IPID 计数递增、HTTP 校时（校正 1188 秒）、`camo off/on` 清理与恢复、模拟开机 init 恢复三张 nft 表、卸载脚本、`deploy.sh`、`bootstrap.sh`。
- 未验证：真机 `router on/off/confirm` 与 180 秒回滚；真实重启恢复；router 模式下下游客户端端到端与吞吐；上游 NTP 可达性（当前 UDP 123 出站不可达，sysntpd 回复 Stratum 16 未同步）；反 Flash Cookie（未实现）。
- 防 UA 仍受 UA2F 包长不变限制；HTTPS 不解密。AP 模式下规则只对本机流量生效，对下游生效需 router 模式。
- 已发布 GitHub Release `openwrt-lite-v0.1.0`（资产 `grayrouter-openwrt-lite-0.1.0.tar.gz` + `.sha256`）；文档改前备份在 `tmp/backup-openwrt-lite-20261219-192900/`。
## Ubuntu Soft Router 客户端 1.55.3 · 2026-12-23

### 连接探测 P2：mDNS 浏览 +「扫描局域网」+ autoConnect 失败自动轻量发现

- `lib/core/net_probe.dart`：`CandidateSource` 加 `mdns` / `scan`（标签「mDNS 服务」「局域网扫描」）；`subnetHosts`（掩码收敛 /24、跳网络/广播/自身）、`pickScanAddress`、`readPrefixLength`、`scanSubnet`（并发 24、单主机 500ms、只回成功、可取消）、`mdnsServiceTypes`（`_grayrouter._tcp` / `_ssh._tcp` / `_workstation._tcp`）、`mdnsSeeds`（PTR→SRV→A，三类型并发 + 1.8s 总预算；Windows 用 interfacesFactory 排除 loopback 规避 joinMulticast 10042）。
- `app_state.dart`：`scanLan()` / `cancelScan()`（只由用户点按钮触发；合并候选，已有失败探测由扫描结果补全并保留更高优先级来源）；`runLightDiscovery()` 并入 `mdnsSeeds()`。`main.dart`：autoConnect 失败（非 hostKeyPrompt / 非 deviceGate）且未跑过发现 → 自动跑一次轻量发现。
- `connect_page.dart`：候选面板「扫描局域网」按钮 + 扫描进度行（`正在扫描局域网 x/y…` + 取消扫描）+ 结果提示行。
- 依赖 `multicast_dns 0.3.3+1`（BSD-3，许可文本 `assets/licenses/multicast_dns-BSD-3-Clause.txt`，THIRD_PARTY 同步）。
- 版本 1.55.3（pubspec `1.55.3+1`）；`test/net_probe_test.dart` 9 条 → 44 单测；analyze 0；test 44/44；真机实测扫描 253 地址约 5.5s 命中 192.168.60.1/.2；autoConnect 失败回退实测通过；截图 `screenshots/40-p2-*.png`（4 张）。

## Ubuntu Soft Router 客户端 1.55.2 · 2026-12-23

### 设备类型识别 +「只连 Ubuntu」门禁

- `lib/core/device_type.dart`（新）：`classifyBanner` / `bannerBlocksConnect` / `bannerBadge`、`parseDeviceProbe`（`##K/##ID/##GR`：`uname -s` + `/etc/os-release` 的 ID/PRETTY_NAME + `/var/lib/grayrouter/VERSION`）、`classifyDevice`（grayRouter / ubuntu / otherLinux / unknown）、`DeviceGate.fromBanner` / `fromReport`、`deviceProbeCommand`（只读）。
- `app_state.dart`：`connect()` 加 L1 banner 预检（dropbear / 未标 Ubuntu 的 OpenSSH → `deviceGate` 卡片，**不发起 SSH、不发凭据**；banner 读不到 → 不拦；配置不完整 → 跳过预检）+ L2 认证后 os-release 判定（非 Ubuntu → `ssh.close()` + gate）；`approveDeviceGateAndConnect()` / `dismissDeviceGate()`；放行按 `host:port` 只对当前目标有效，`disconnect()` 复位。
- `connect_page.dart`：`_DeviceGateCard`（[仍然连接（不推荐）] / [取消|知道了]）、`_CandidateRow` 类型徽标（`非 Ubuntu 设备 · Dropbear` 红字）、`_IdentityBar` 按类型变色（绿 Ubuntu 软路由 / 橙 Ubuntu 无脚本包 / 红 非 Ubuntu 已放行）。
- 版本 1.55.2（pubspec `1.55.2+1`）；`test/device_type_test.dart` 9 条 → 40 单测；analyze 0；test 40/40；截图 `screenshots/38-*.png`。

## Ubuntu Soft Router 客户端 1.55.1 · 2026-12-23（补记）

- 连接探测（自动发现·轻量）P1：`lib/core/net_probe.dart`（本机 IPv4 / 默认网关 PowerShell Get-NetRoute / ARP 邻居 / TCP 22 + SSH banner；`classifyProbeError`、`mergeCandidateSeeds`、`parseArpIps`）；连接页打开自动 `runLightDiscovery()` → 候选（上次地址 / known_hosts / 网关 / ARP）；候选卡点一下填 host；连接失败后 22 端口诊断一句；已连接身份条（GrayRouter 版本）。
- `known_hosts.dart` 加 `keys()`；`USR_NO_AUTOCONNECT=1` 联调钩子；`test/net_probe_test.dart` 5 条 → 31 单测。

## Ubuntu Soft Router 客户端 1.54.2 · 2026-12-22（补记）

- 最小化 / 隐藏暂停采样：`samplingGate(pageMounted, windowHidden, connected)` 纯函数 + `_samplingWanted/_windowHidden`；`WindowListener.onWindowMinimize/onWindowRestore` + `AppLifecycleListener` → `setWindowHidden()`；停→启 `speed.rebase()` 一次；`USR_TEST_MIN=1` 探针（Windows 实测最小化 true→false→true；锁屏不暂停）。
- `test/sampling_gate_test.dart` 3 条 → 26 单测。

## Ubuntu Soft Router 客户端 1.54.1 · 2026-12-22（补记）

- 前端布局精进 U1–U10：删重复刷新圆钮；系统页 4 个分组；无线说明默认折叠；总览服务 4 格可点跳组件页；「系统信息」→「版本与环境」；快照/备份文案区分；Tooltip 补齐；切页滚动位置保持（`PageStorageKey`）；`_MiniIconButton` 三页重复 → `GrMiniIconButton`；设备页段控（设备｜DHCP 租约｜静态租约）+ 搜索。
- 版本 1.54.1；单测 23。

## Ubuntu Soft Router 客户端 1.54.0 · 2026-12-22（补记）

- 总览「流量趋势」右侧面板：`traffic-report <days>`（近 7 / 30 天）→ 合计卡 + 堆叠柱状图 + 峰值日；打开面板才拉；`models.dart` 的 `TrafficDay` / `TrafficReport.parse`；`USR_OPEN_TREND=1`；`test/traffic_report_test.dart` 2 条。

## GrayRouter 脚本包 1.55.0 · 2026-12-22

### 组件全量自定义管理（全部可 开/关/重装/卸载）+ 自检组件 selftest

- `grayrouter-components.sh`：`comp_can` 内置组件统一 `en,dis,re,rm`（原来 core 空、usbnet 只 re、其余 base 无 rm）。
- `usbnet`（模板单元）：开关改用标志文件 `/etc/grayrouter/usbnet.off`（`grayrouter-usbnet-up.sh` 见到就退出）；`eval_state` template 分支：未关闭时按「运行中/可用」计；`comp_files` 加 `/etc/udev/rules.d/70-grayrouter-usbnet.rules`。
- `core`（ctl 通道）：`enable`→`enable --now grayrouter-ctl.path`；`disable`→`disable`+`stop` 只动 `.path`（**绝不 `--now ctl.service`——那是正在跑本脚本的 oneshot，会自杀**）；`remove`→删两个 unit + daemon-reload；只能 SSH `sudo bash /opt/grayrouter/bin/grayrouter-components.sh enable|reinstall core` 恢复。
- 新增内置 **自检组件 `selftest`**（`bin/grayrouter-selftest.sh` + `grayrouter-selftest.service`，oneshot+RemainAfterExit，no-op 不联网）：用来验证 开/关/重装/卸载；unit 由 components 脚本现场生成（script-update 不部署 /etc/systemd/system）。
- 客户端 1.55.0：组件页 core 二次确认 + 成功后弹窗给 SSH 恢复命令；impact 文案补 core/selftest/usbnet；`componentAction` 对 core 的 disable/remove 不再刷新（否则白等 30–60s 超时）。
- 版本 1.55.0；契约测试常量 1.55.0；`package-files.txt` 加 `bin/grayrouter-selftest.sh`。

## GrayRouter 脚本包 1.54.0 · 2026-12-22

### 更新包签名（Ed25519 分离签名）+ 防降级

- `lib/scriptpack.py`：新增纯标准库 Ed25519 验签（RFC 8032，不依赖 cryptography）；`validate_package()` 里 **preview 与 apply 都验签**：zip 根 `SHA256SUMS.sig`（`GRSIG1 <key-id> <base64>`）签的是 `SHA256SUMS` 原样字节；缺签名 / 未知 key / 验签失败 → 退出码 16，不改文件、不建快照。内置 `TRUSTED_RELEASE_KEYS`（k1）。
- 防降级：`update()` 拒绝比当前 `VERSION` 低的包（退出码 17），回退走 `script-rollback` 快照。
- 签名文件放 **zip 根**（与 `GrayRouter-<ver>/` 同级）→ 旧 scriptpack（≤1.53.3）只扫版本目录，升级不会被「多出来的文件」卡住（bootstrap 兼容）。
- 新工具 `tools/sign_release.py`：`keygen` / `sign`（就地重写 zip，重复签名替换旧 sig 不重复条目）/ `verify` / `show-keys`；`tools/prepare_router_candidate.py --validate` 允许并校验根级 sig。
- 新文档 `Ubuntuflie/docs/发布签名.md`：格式、验证点、密钥保管与轮换。
- 版本：`VERSION` 1.53.3 → 1.54.0；签名后 zip sha256 `ff3b7fc39913a977830e7114797ada82d01d6b61b48d37bbbb6906e1cd5d69bb`；`Windowsfile/src/assets/GrayRouter.zip` 同步；`test_release_contract.py` 升 1.54.0 + 新增 4 项（RFC 8032 向量 / 签名候选包与篡改 / scriptpack 拒未签名 / 拒降级）→ 11 项全过。

## GrayRouter 脚本包 1.53.3 · 2026-12-22

### 能力发现 caps + 时间源可配置

- 新增 `bin/grayrouter-caps.sh`：输出 `CAPS_VERSION=1` / `VERSION=<脚本包>` / `CAP=<ctl 命令名>`（从 grayrouter-ctl.sh 的 case 分支自动抓，新增命令不必再改客户端探针）。
- `grayrouter-ctl.sh`：新增只读 `caps`。
- `grayrouter-time.sh`：支持 `/etc/grayrouter/time.conf`（`GR_TIME_SOURCES="https://... https://..."` 覆盖默认 baidu/qq/aliyun 三源）。
- 客户端 1.53.3：能力探测改走 `ctl caps`（旧包回退 SSH grep 探针）；`AppConfig.autoConnect`（config.json 的 `autoConnect` + 连接页「启动时自动连接」开关）。
- `package-files.txt` 加 `bin/grayrouter-caps.sh`；`VERSION` 1.53.2 → 1.53.3；重打 zip（sha256 `cb00905d97ab4e10101c406eb19d2bbc5db2a4287c6236932e120200bca4acb5`）；`test_release_contract.py` 1.53.3；`test-ctl-validate.sh` 加 caps 3 条 → 133/133。

## GrayRouter 脚本包 1.53.2 · 2026-12-22

### 新增：只读体检 / 日志查看（grayrouter-diagnose.sh + ctl diag / log-sources / log-tail）

- 新增 `bin/grayrouter-diagnose.sh`（**只读、不做网络请求**）：`report`（一键体检：版本/主机/内核/负载、连接与默认路由/DNS、grayrouter·ua3f 单元 is-active/is-enabled 与 failed 数、监听端口、nft 表与 UA3F tproxy 规则数、comp-list、时间同步、watch/ctl/audit 日志摘要）、`sources`（`file:<grayrouter-*.log>` 与 `unit:<单元>` 列表，`id|title|size|mtime`）、`tail <id>`（最后 200 行；file 用 tail，unit 用 journalctl，id 白名单 `^(file|unit):[A-Za-z0-9@._-]{1,64}$`）。
- `grayrouter-ctl.sh`：新增只读 `diag` / `log-sources` / `log-tail <id>` 白名单校验与分发（DEVCAP=1）。
- 客户端（1.53.2）：系统页底部新增「日志与诊断」卡——「一键体检」弹报告、「查看日志」右侧 SideSheet 选源看 tail；`readOnlyCommands` 加 `diag`/`log-sources`/`log-tail`；旧脚本包显示「需升级脚本包」。
- `package-files.txt` 加 `bin/grayrouter-diagnose.sh`；`VERSION` 1.53.1 → 1.53.2；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `5f7553a58014f66ce7cb5b752f9e1e8353f593939e4be91d0e766d171d6d4fe3`）；`tools/test_release_contract.py` 常量同步 1.53.2；`tools/test-ctl-validate.sh` 加 diag/log-* 11 条 → 130/130。
- 真机（2026-12-22）：`script-update` 1.53.2；`diag` / `log-sources` / `log-tail file:grayrouter-watch.log` / `log-tail unit:grayrouter-watch.service` 正常；只读体检不影响上网。

## GrayRouter 脚本包 1.53.1 · 2026-12-22

### 对时（HTTPS Date，UDP 123 被封）+ 快照保留分目录

- 校园网实测 UDP 123 全超时（chrony 8 个源 reach=0）→ 新增 `bin/grayrouter-time.sh`：`status`（只读：SYNC/OFFSET/SOURCE/NOW/LAST）、`sync`（取 `https://www.baidu.com` / `www.qq.com` / `www.aliyun.com` 的 HTTPS `Date:` 头 → 偏差 ≥1s 才 `date -s` → `hwclock -w`）、`setup`（写 `grayrouter-time.service` + `.timer`：OnBootSec=2min、OnUnitActiveSec=1h，enable --now）。只发 HTTPS GET，**不碰 netplan / NetworkManager / nft / 路由 / DNS**。
- `grayrouter-ctl.sh`：新增 `time-status`（只读）/ `time-sync` / `time-setup`（写）白名单 + 分发（DEVCAP=1）。
- `grayrouter-snapshot.sh`：`do_save` 的 KEEP=10 轮转**排除 `scripts-*`**（脚本快照归 scriptpack 管），并清掉对应 tar 已不在的孤儿 `scripts-*.tar.gz.version`。
- `lib/scriptpack.py`：`create_snapshot` 成功后 `_prune_script_snapshots(keep=4)`（脚本快照留最近 4 份 + 清孤儿 .version）。
- `package-files.txt` 加 `bin/grayrouter-time.sh`；`VERSION` 1.53.0 → 1.53.1；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `b1426895139aea88649463c259309028d43d2076f31e02e0323c049a8bf57219`）；`tools/test_release_contract.py` 常量同步 1.53.1；`tools/test-ctl-validate.sh` 加 time-* 6 条 → 119/119。
- 真机（2026-12-22）：`script-update` 1.53.1；`time-status` OFFSET=162 → `time-sync` 调整 162s → OFFSET=-1（与 PC 一致）；`time-setup` → timer active；`snapshot-save` 后孤儿 .version 清掉、`scripts-*` 仍保留；上网体检全过（三连接 activated、默认路由 eno1、ping 47ms、DNS、curl 200、failed 0）。

## GrayRouter 脚本包 1.53.0 · 2026-12-22

### 新增：组件分区后端 —— 组件列表 / 开启 / 关闭 / 重装 / 卸载 + 自定义组件清单

- 新增 `bin/grayrouter-components.sh`：
  - 只读：`list`（每组件一行 `GROUP=..|ID=..|NAME=..|STATE=..|INSTALLED=..|ENABLED=..|VER=..|CAN=..|CUSTOM=..|DESC=..`；有未完成事务时首行 `TXN=<id>|<op>|<phase>|<ts>|<backup>`）、`detail <id>`（UNIT / FILE / LAST）。
  - 写（root）：`enable|disable|reinstall|remove <id>`；固定兜底流程 `flock(comp.lock)` → `comp.txn` → `grayrouter-snapshot.sh save comp-<id>-<op>` → 组件备份（unit+文件 → `/var/lib/grayrouter/comp-backup/<id>-<ts>.tar.gz(.meta)`，每组件留 6 份）→ 执行 → 校验 → 失败自动回滚 → 清 txn；日志 `/var/log/grayrouter-components.log`。
  - 4 组 16 项：`base`（core、watch、wanfail、beacon、audit、traffic、sqm、opt、band、boot、limit、devices、lan2、usbnet）/ `auth`（深澜认证）/ `camo`（ua3f）/ `custom`（`/etc/grayrouter/components.d/<id>.json` + `/opt/grayrouter/components/<id>/`）。
  - CAN 策略：base 不可卸载、core 不可关闭（CAN 空）、usbnet 模板单元只可重装；auth / camo 可开关卸重装。
  - camo 关闭：`systemctl disable --now ua3f.service` + `ua3f-rules.sh clear`；开启：`enable --now` + `ua3f-rules.sh apply`。auth 关闭：写 `/etc/grayrouter/auth.off`（`grayrouter-auth.sh` 见到就拒绝：`认证组件已关闭`）。auth 卸载/重装按备份恢复 `~/bitsrun`、`~/Config.yaml`、`grayrouter-auth.sh` 与 `/usr/local/bin` 软链（原属主）。
  - 自定义清单校验：id `^[a-z][a-z0-9-]{1,31}$`；`*_cmd` 必须在 `/opt/grayrouter/components/<id>/` 下、普通文件、root 所有、非软链；`status_cmd` 输出 K=V（INSTALLED/ENABLED/RUNNING）；坏 JSON 显示 broken 不可操作。
- `grayrouter-ctl.sh`：新增 `comp-list` / `comp-detail <id>`（只读）与 `comp-enable|comp-disable|comp-reinstall|comp-remove <id>`（`validate_request` 白名单 `^[a-z][a-z0-9-]{1,31}$`）；`comp-remove|comp-reinstall` 入「残留高危不自动重放」。
- `grayrouter-auth.sh`：开头检查 `/etc/grayrouter/auth.off`，存在则拒绝认证。
- `Ubuntuflie/docs/组件清单规范.md`：自定义组件清单字段 + status_cmd 约定 + 模板脚本。
- `package-files.txt` 加 `bin/grayrouter-components.sh`；`VERSION` 1.52.3 → 1.53.0；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `3cbb9acc7f66601202ea4a3315d3e1c8f8a50006f6c315481f5d25395e4b1038`）；`tools/test_release_contract.py` 常量同步 1.53.0。
- `tools/test-ctl-validate.sh` 加 comp-* 白名单 14 条 → 113/113 通过；`test_release_contract.py` 7/7 通过。
- 真机验证（2026-12-22）：`script-update` 1.52.3 → 1.53.0；`comp-list`（14 base + auth + camo 状态与 systemctl 一致）/ `comp-detail`；watch 关→stopped→开→running；camo 关（ua3f 停、ip rule 0x1c9 与 1080 监听消失）→开恢复；auth 关→auth.sh 拒绝→开；camo 卸载→文件/unit 消失→重装恢复（16.5MB 二进制、active、规则回来）；auth 卸载→重装（bitsrun 8.4MB、Config.yaml 600、auth.sh、软链按原属主恢复）。
- 客户端（Flutter）：导航新增「组件」页（总览/设备/无线/**组件**/系统/连接）——4 组卡片、状态点、细项展开（unit/文件/最近操作）、开启/关闭/重装/卸载（确认框带影响说明）；新一轮截图 `screenshots/08–15`。

## GrayRouter 脚本包 1.52.3 · 2026-12-21

### 修复：安全重启 NetworkManager（清孤儿 dnsmasq）+ 统一 4 处 NM 重启调用

- A3 实测 `sys-power net-restart` 后发现：`systemctl restart NetworkManager` 停 NM 时偶尔不回收 shared 连接的 dnsmasq（systemd 报 remains running after unit stopped），残留占 192.168.60.1:53 → 新 NM 的 dnsmasq 绑定失败 → LAN-USB activating/failed 死循环（需重启清掉）。
- 新增 `bin/grayrouter-nm-restart.sh`：stop NM → 清 `--conf-file=/dev/null` 的 dnsmasq 残留 → start NM。
- 统一 4 处 `systemctl restart NetworkManager` 调用改调它：`grayrouter-sys.sh`(net-restart)、`grayrouter-snapshot.sh`(硬恢复)、`grayrouter-watch.sh`(自愈升级)、`grayrouter-panic.sh`(L3)。
- `package-files.txt` 加新脚本；`VERSION` 1.52.2 → 1.52.3；重打 zip（sha256 `a3bdcae01b87d5956014b004a11cd038308f6832169726b8d6f9a09fe64f2a9c`）；`tools/test_release_contract.py` 常量同步。

## GrayRouter 脚本包 1.52.2 · 2026-12-21

### 修复：静态租约备注非 ASCII 导致 dnsmasq 解析失败、shared 连接起不来

- A3 真机实测 `lease-set … 192.168.60.230 验收测试` 后 `lease-apply`：dnsmasq 报 `bad DHCP host name` / `Configuration problem (1)` → `LAN-USB`（shared）从 activated → failed 循环 → 管理口断约 2 分钟；`lease-del` 后恢复。
- `bin/grayrouter-lease.sh`：`do_set` 备注先按主机名字符清洗（`LC_ALL=C tr -c 'A-Za-z0-9._-' '-'`，去首尾，≤32）；清洗后为空就写 `dhcp-host=MAC,IP` 不带名字。`do_set` 写盘前、`do_apply` 重启前各跑 `dnsmasq --test -C <conf>`，不过就不动连接（三段式提示）。
- `do_apply`：只重启租约 IP 所在网段对应的 shared 连接；`activating` 时不再叠加 `up`；等待 7s → 20s；失败三段式。
- `Ubuntuflie/VERSION` 1.52.1 → 1.52.2；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `c011647bd6f88a5eab075c3b268068e0523b6e5fa9d9a2597a453b943045d05c`）；`tools/test_release_contract.py` 常量同步 1.52.2。

## 1.52.1 · 2026-12-21

首个正式发布版 = 12-16 三批整合 + 12-17 测试修复 + 12-21 Item 47 发布契约（下面各节）。发布资产：`NetPanel-1.52.1.zip`、独立 `NetPanel.exe`、`SHA256SUMS`、`CHANGELOG.md`；嵌入脚本包 `GrayRouter-1.52.0`（sha256 `ca094740…`，kind `router-safety-candidate`）。

### 文档 · HANDOFF 历史归档（2026-12-08）

- 把 `docs/HANDOFF.md` 第 2 节的「各线状态」大表（12-01～12-07 历史，单行最长 10189 字符）与 12-02 网卡页记录搬到 `plan/reviews/handoff-历史-2026-12.md`；HANDOFF 第 2 节只留 2.1 当前状态表 + 归档引用。逐行比对零丢失（原 112 非空行，3 行刻意改写，其余 109 行原样）。

### 后端 · 主树三批整合（2026-12-16）

主工作树 HEAD `82c3fe7`，三批整合未提交。

- **批次一（路由 · 备份）**：新增 `Windowsfile/src/Services/RouteTransaction.cs`、`Windowsfile/src/Services/WindowsRouteAdapter.cs`、`Windowsfile/tests/NetPanel.Tests/RouteTransactionTests.cs`；改 `Models/RouteDivState.cs`、`Views/Shell/MainWindow.Routing.cs`、`Ubuntuflie/bin/grayrouter-backup.sh`、`grayrouter-backup-paths.sh`、`grayrouter-restore.sh`、`grayrouter-configbackup.sh`、`grayrouter-restore-scripts.sh`；另改 `Windowsfile/src/assets/GrayRouter.zip`（内嵌候选包），新增 `tools/test-backup-transaction.sh`。`grayrouter-configbackup.sh` 的 do_verify 校验变严：空清单（`{"files":[]}`）与空备份一律拒绝，与 do_save 端 guard 一致。离线验证：路由 8/8、备份恢复 8/8、R1-b/R8 兼容 10/10（共 26 项）。
- **批次二（设备页接线）**：新增 `Services/DeviceBlockList.cs`、`Services/DeviceCsvService.cs`、`tests/NetPanel.Tests/DeviceFeatureTests.cs`；改 `Models/DeviceScanResult.cs`、`Services/DeviceAddressRules.cs`、`Services/DeviceService.cs`、`Services/LanScan.cs`、`ViewModels/DeviceViewModel.cs`、`Views/DeviceView.xaml`、`Views/DeviceView.xaml.cs` 等。验证：`dotnet test` 119/119，Debug 0 错误。
- **批次三（系统更新 · 恢复）**：新增 `Services/SystemRecovery.cs`、`tests/NetPanel.Tests/SystemRecoveryTests.cs`；改 `Services/ISystemUpdateService.cs`、`Services/SystemUpdateService.cs`、`ViewModels/SystemViewModel.cs`、`Views/SystemView.xaml.cs`。验证：`dotnet test` 150/150，Debug / Release 0 错误。
- 三批报告：`tmp/main-batch1/报告.md`、`tmp/main-batch2-device/报告.md`、`tmp/main-batch3-system-update/报告.md`。
- 遗留：`test-ctl-validate.sh` 1 项失败（已修，见下）；无 GUI 目视；无真机验证；batch1 报告称候选包禁止对外发布（缺 `grayrouter-update.sh`、`grayrouter-rollback.sh`）。

### 测试 · 修复 test-ctl-validate 导出用例（2026-12-17）

- `tools/test-ctl-validate.sh` 第 521-523 行的假备份是空清单 `{"files":[]}`，batch1 之后 `grayrouter-configbackup.sh` 的 do_verify 拒绝空清单 → `A detected account export destination` 失败（81/82）。
- 修法：假备份改为带一条白名单内的真实文件（`/etc/grayrouter/sample.conf`，sha256 + mode 644，python3 计算），tar 显式列出成员避免目录条目；不动校验逻辑。
- 验证：`bash tools/test-ctl-validate.sh` 82/82 通过。备份 `tools/test-ctl-validate.sh.bak_修导出用例_1217_2230`。

### 门禁 · 提交、变基后复跑（2026-12-20）

- 12-16/17 的 34 个文件已本地提交：先 `5dd6fbd`，随后变基到 `origin/main`（`a387b16`）之上得 `f282dec`（父 `a387b16`）；未推送、未打 tag。
- 变基唯一冲突 `CHANGELOG.md`：OpenWrt Lite 12-20 段与本节「未发布 · 2026-12-16」段两段都保留（日期倒序）；`docs/HANDOFF.md` 自动合并，保留第 0 节 OpenWrt Lite 适配。
- 门禁复跑（`f282dec`）：`dotnet build` Debug / Release 均 0 错误、各 24 个警告；`dotnet test Windowsfile/tests/NetPanel.Tests` 150/150；`bash tools/test-ctl-validate.sh` 82/82；`bash tools/precheck.sh` 通过。日志 `tmp/gate-20261220_2315/`。
- 未做：未推送、未打 tag、未重打包（`Claudx net` 仍是 12-06 的 1.52.0-rc.2）；无 GUI 目视；无真机验证（软路由不在线）。

### 发布 · Item 47「发布与面板自更新资产契约」整合（2026-12-21）

- 合入 `update-release-contract` 工作树（Item 47）：22 个文件 —— 4 个三向合并（`grayrouter-restore.sh` 补 `BACKUP_BIN` 兜底 6 行、`SystemUpdateService.cs` 的 `LaunchUpdater` 传 `release.Sha256`、`NetPanel.Tests.csproj` 加 `Updater.cs` 链接、`tools/test-ctl-validate.sh` 加 15 条用例）；11 个整份替换（`grayrouter-ctl.sh`、`grayrouter-rollback.sh`、`grayrouter-update.sh`、`Ubuntuflie/docs/说明.txt`、`install.sh`、`NetPanel.csproj`、`Updater.cs`、`AboutViewModel.cs`、`OverviewServiceTestStubs.cs`、`export_layout.py`、`make_release.py`）；6 个新增（`Ubuntuflie/lib/scriptpack.py`、`Ubuntuflie/package-files.txt`、`UpdaterContractTests.cs`、`plan/reviews/2026-12-16-发布更新资产契约.md`、`tools/prepare_router_candidate.py`、`tools/test_release_contract.py`）。
- `make_release.py` 改为校验受跟踪的 `Windowsfile/src/assets/GrayRouter.zip`（不再比对 `.gitignore` 里的 `Ubuntuflie/GrayRouter-1.51.4.zip`）；`versions.json` 增加 `embeddedScriptPackSha256`、`embeddedScriptPackKind`；`Ubuntuflie/SHA256SUMS` 保留原文（冻结 1.51.4 的 `B146…` 行不变）。
- `python3 tools/prepare_router_candidate.py --source-root . --output …` 重新生成候选包 `GrayRouter-1.52.0/`（113 条目，sha256 `ca09474087d10b62dbc915bcb58c3fac27cd01a235b1c9cc0d42f9bf5f21b548`），放入 `Windowsfile/src/assets/GrayRouter.zip`。
- 门禁（2026-12-21）：`dotnet build` Debug / Release 0 错误、各 24 警告；`dotnet test` 163/163；`bash tools/test-ctl-validate.sh` 97/97；`bash tools/precheck.sh` 通过；`python3 -B tools/test_release_contract.py -v` 7/7（修了测试自身 `stage_script_package` 二次调用未删旧 zip 的 bug）；`python3 -B tools/make_release.py --final` 产出 `release-test/NetPanel-1.52.0`（`versions.json`：panel 1.52.0 / embeddedScriptPack 1.52.0 / sha256 `ca094740…` / kind `router-safety-candidate`，`sha256sum -c` 8/8）。
- 未做：未推送、未打 tag、未刷新 `Claudx net`；无 GUI 目视；无真机验证。

### 脚本包 · GrayRouter 1.52.1 热修（2026-12-21）

- 真机升级 1.52.0 后实测 `ctl wifi-5g 40` 失败：脚本把 NetworkManager 连接名写死成旧 `Gray-Router`（install.sh 建的新连接叫 `GrayRouter-LAN`），`nmcli` 报「未知的连接」→ panic 自动回滚。同类写死还在 band/opt/audit/beacon-watch；`ctl` 的 wifi-5g/2g 与 6 条 dev-* 仍指 `$HOMEDIR` 旧脚本（未用 `/opt/grayrouter/bin` 新脚本）。
- 修：`bin/grayrouter-ctl.sh` 的 wifi-5g/2g → `/usr/local/bin/set-band.sh`、dev-* → `/usr/local/bin/grayrouter-devices.sh`；`grayrouter-band.sh`、`grayrouter-opt.sh`、`grayrouter-audit.sh`、`grayrouter-beacon-watch.sh` 改读 `/etc/grayrouter/config.env` 的 `LAN_CON` / `LAN_IF`（缺省仍回退 `Gray-Router` / `wlp2s0`）。
- `Ubuntuflie/VERSION` 1.52.0 → 1.52.1；`python tools/prepare_router_candidate.py` 重生成 `Windowsfile/src/assets/GrayRouter.zip`（113 条目，sha256 `f21dce34…`）；`tools/test_release_contract.py` 期望值同步 1.52.1。
- 真机验证（2026-12-21）：`script-update preview/apply` 安装 1.52.1（快照 `scripts-20261221_134227_pre-update-…`）；`wifi-2g 6` → `wifi-5g 40` → `wifi-2g 6` 均成功、`band.env`/nmcli/iw 一致；`dev-list`、`opt-status` 正常。

## 1.52.0 · 2026-12-08

### 后端 · AdapterKindRules 与扫描网段门禁（2026-12-07）

- AdapterKindRules 先按 HardwareInterface=true 判物理，保留 Tunnelvision 的原期望，新增 HardwareInterface=false、Ethernet、Tunnel 名称判隧道的反例。
- 按总指挥追加的 PLAN 20.6 要求，显式排除 198.18.0.0/15 和 169.254.0.0/16，扫描仅接受 /16 到 /30，并记录多网卡默认路由跃点读取失败。补充 172.16/172.31、链路本地单网卡、前缀边界和非法掩码测试。
- 改前原分类测试 7/8，新增用例后的定向测试 24/28。改后定向 28/28，最终 dotnet test Windowsfile/tests/NetPanel.Tests 为 99/99，Debug 和 Release 构建均为 0 错误，分别为 4、17 个警告，三条最终命令退出码均为 0。验证日志在 tmp/adapter-kind-rules/。
- 代码审核 17:47 独立门禁为 dotnet test 99/99、Debug/Release 各 0 错误及 32 个警告、precheck 退出码 0、test-ctl-validate 82/82。记录见 plan/reviews/2026-12-07-门禁.md。保留既有 SSH.NET NU1903 等警告，实际网卡与网段行为待真机验证。
- 源码与测试改前备份在对应文件同目录，后缀为 .bak_physical-priority_20261207_171443 或 .bak_physical-priority_20261207_172512。本次文档改前备份后缀为 .bak_adapter-kind-gate_20261207_175611。

### 后端 · 交付目录个人标识清理（2026-12-07）
- 两份说明文档中的本机用户目录改为通用占位。shellcheck-baseline.sh 使用脚本相对默认目录及 TMPDIR/TEMP，export_layout.py 改用通用路径变量并排除 plan/reviews。
- 临时源布局自检覆盖两个源代码副本，6 个文本命中为零，8 个复核记录路径未进入副本。bash tools/precheck.sh 退出码 0，4 份本地复核原件保留。
- 正式交付目录未重建。导出器读取 HEAD，本轮遵守不提交规则。未修改数据文件，未提交或推送。

### 前端 · 视觉终审 V1–V14 与冻结期收尾（2026-12-06）
- 四道并行完成视觉终审：道1 Themes/App.xaml/app.manifest（按钮三档、字号区块、深色玻璃/标题栏 tokens 1.4.1、Per-Monitor DPI）；道2 总览/流量/网卡（V3/V4/V5/V9/V12/V13）；道3 设备/诊断/校园网/系统（V8/V10/V11、诊断列宽）；道4 MainWindow 外壳（V1 版本单一来源、V6 测速胶囊、V7 顶栏、V8 间距、旧设备 UI 清理）。
- 合并去重收尾：Overview/Traffic/Diagnose/LocalAdapters 去掉局部 Tokens.Light；DeviceView DataGrid 补令牌背景/前景；WindowBackdrop 用 DWMWA_USE_IMMERSIVE_DARK_MODE(20) 随系统深浅切换标题栏；诊断站点表列宽 160/90/210/60/60。
- 验证：Debug/Release dotnet build 0 错误、bash tools/precheck.sh EXIT 0；未目视、未截图。V2 后端探测在独立分支 v2-scan-subnet（测试 60/60）待集成；FlClash v3 一期等设计规格，版式级放 rc 后。
- 未提交、未推送、未连软路由、未清理 .bak。

面板版本 1.52.0（候选 1.52.0-rc.N）；发布包嵌入软路由脚本包冻结 1.51.4，新脚本包 1.52.x 在复核通过后另做（PLAN item 29）。

### 后端 · 阶段性收工（2026-12-07）
- 主工作树 HEAD 为 `962fb8b`。Debug 构建 `dotnet build Windowsfile/src/NetPanel.csproj --configuration Debug --no-restore -v:minimal` 退出码 0、0 错误、2 条 SSH.NET NU1903 警告。
- 发布目录 SHA256SUMS 任务仍在进行中，`tools/make_release.py` 本轮未修改，暂停发生在该任务备份和源码写入之前。下次先核对主树与 V2 分支，再按任务要求备份发布脚本和届时最新的 HANDOFF，只修改这两份文件，生成并打印清单，保留内嵌包哈希强校验顺序与失败行为；完成静态复核后通知 V2 负责人接续。
- V2 独立工作树未合入主树。定向 4/4、全量 60/60、WPF build 0 错误为协作者报告，本轮未复跑。
- 本轮未运行 `dotnet test`、`bash tools/precheck.sh` 或发布脚本，未提交、未推送、未连接软路由。
- 本次文档改前备份：`docs/HANDOFF.md.bak_wrapup_20261207_155033`、`CHANGELOG.md.bak_wrapup_20261207_155033`、`plan/reviews/2026-12-04-GPT代码-暂停点.md.bak_wrapup_20261207_155033`。


### 后端脚本复核 · 暂停收尾（2026-12-07）
- B6 安装默认：通过（`bash -n` 3 脚本 rc=0 + 假环境三情形：冲突网段选候选 / 全冲突拒绝 / 无固定接口回退并按 MAC 派生热点名；`install.sh --dry-run` 本机如实报依赖缺失，真装未跑）。
- B7 流量脚本：通过（`python3 -m py_compile` rc=0；假 CSV 缺日补零、跨月累计、IP 桶归并、`days7` 七项升序、`today` 字节与当日一致）。
- B2 校园网：204/重定向/超时/默认路由四条路径源码静态核对通过；C# 单元随 `dotnet test` 56/56 覆盖。
- 辅助验证：S7 `rollback_snapshots` 只认 `scripts-<版本>` 与 `scripts-<时间>_pre-{install,update-N}` 两类文件名；`bash tools/precheck.sh` EXIT 0；Debug build（增量）0 错误 / 4 警告（既有 NU1903 SSH.NET）。
- 记录落盘：`plan/reviews/2026-12-04-后端脚本复核.md` 与 `plan/reviews/2026-12-06-后端脚本复核.md`。
- 未由本线改源码：M6 SystemUpdateService.cs 两项问题（ApplyScriptPackAsync 干跑写版本标记；FindChangedScriptFilesAsync 13 个非 grayrouter- 前缀脚本误报）仅记文件:行与改法，未修改。
- 边界：未连软路由、未真跑救援工具、未提交、未推送、未清理 `.bak`。

### 后端 · M5、B6、SU-1、T4 与 field-test 编号收尾（2026-12-06）
- M5：修复静态租约标记文件的 Path/字符串拼接；保留解析器错误输出；仅在有跳过项时输出报告标题。
- B6：部署窗口的热点名与 LAN 网关保持空白并提示留空含义；SshDeploy 读取远端 config.env，远端无值时交由 install.sh 生成 GrayRouter-设备 MAC 后四位热点名并自动选 LAN 网关。
- SU-1：脚本包更新改用程序集内嵌 deploy.zip，提取到应用 data/tmp，预演和版本读取完成后清理。
- T4：在冻结基线 d10c67b 运行 python3 tools/make_release.py 1，成功生成 release-test/NetPanel-1.52.0-rc.1。versions.json 为面板 1.52.0-rc.1、嵌入包 1.51.4；程序集文件版本为 1.52.0.0。救援文件位于 rescue/ 共 5 个，data/ 仅有 README，未打入 Ubuntuflie、bin 或 obj。包已移入主工作树。Ubuntuflie/SHA256SUMS 已有 1.51.4 条目，哈希与内嵌包一致。
- 冻结基线缺少 Ubuntuflie/GrayRouter-1.51.4.zip，本次临时从相同哈希的 Windowsfile/src/assets/GrayRouter.zip 补齐给打包脚本使用，构建后移除。构建退出码为 0，输出含 SSH.NET NU1903、nullable 与 WFO0003 警告。
- field-test 编号对照 PLAN 第 15 节与 HANDOFF 第 4 节后：1/2/3/7/8/9 属软路由脚本；4/5/6/10 属 Windows 脚本；5 的二级、三级恢复共用 ID；install.sh --verify 离线自检归 ID 9。field-test.ps1 原编号已符合映射且 UTF-8 BOM 保留。未运行 field-test、测试套件或解析器。
- 已知限制：1.51.4 嵌入包缺 grayrouter-rollback.sh 与 grayrouter-restore-scripts.sh，RC.1 的脚本版本化回退不可用。

### 后端 · export_layout.py 白名单 dry-run（2026-12-06）
- 新增 tools/export_layout.py，定义 1-源代码、2-GitHub（source + release）和 3-本机使用三种布局；源码从已提交 HEAD 导出，1/2 检查 data 目录与白名单文件。
- --import-data 只允许 campus.json、remote.json、settings.ini、devnames.json、devlast.json、window.json，旧目录按固定白名单检查/复制；不遍历、打开或打印其他旧 data 内容。
- GitHub release ZIP 不含 data/ 标记目录或白名单配置；本机使用版保留 RC 的 data/README.md，并将白名单配置放入 3-本机使用/data。
- 唯一自检：python3 tools/export_layout.py --dry-run --import-data。stdout 仅为 campus.json、remote.json、settings.ini、devnames.json、devlast.json、window.json。目标根目录原已存在，三个布局目录前后均不存在；未实际生成任何目标文件夹。
- tools/export_layout.py 原先不存在，没有既有源文件可备份；实现调整备份为 tools/export_layout.py.bak_github-data-guard_20261206_222708 与 tools/export_layout.py.bak_cleanup_20261206_222855。



### 前端 — 前端-19 修复（2026-12-06）
- 修 `Windowsfile/src/Views/DiagnoseView.xaml.cs:125` 诊断子页签指示条动画：ControlTemplate 内联的 `TranslateTransform` 会被 WPF 冻结，原先直接 `BeginAnimation` 会在运行期抛「对象已冻结」异常；改为先读取当前 X，再用新的 `TranslateTransform` 实例承接动画（改前备份 `DiagnoseView.xaml.cs.bak_frontend19_20261206_210619`）。
- 全仓自查同类：仅此一处对 XAML/模板内联变换做 `BeginAnimation`；`Controls/Spinner.cs` 与 `Views/UiMotion.cs` 的变换均在代码中新建实例，`Views/NetworkGateIslandView.xaml.cs` 动画目标是 `FrameworkElement.WidthProperty`，均不受冻结影响。
- 外观收尾核对（沿用 00:40 保存点已落盘、本轮未再改）：`Themes/Tokens.Light.xaml` 9 个旧值与 tokens.json 1.3 一致；`App.xaml` 已无 `TextT1/TextT2/TextT3/LineHair/SurfaceSoft/SurfaceChip/AccentBrush/Status*` 旧键与重复色值定义；Views 字号全部改用 `Font*` 令牌（caption 12 / label·body 13 / subtitle 22 / title 28）。
- 验证：`dotnet build Windowsfile/src/NetPanel.csproj -c Debug` 0 错误 / 36 警告；`bash tools/precheck.sh` 通过（含 `test-ctl-validate`、Debug build）。按要求未跑 GUI/未跑 dotnet test、未连软路由、未提交。
- 删除总览页 `Views/OverviewView.xaml:236` 用户可见的「运行模式、最近事件待接线（见交付差异）」开发占位文字（备份 `OverviewView.xaml.bak_placeholder_20261206_211237`）；复跑 `dotnet build -c Debug` 0 错误/36 警告、`bash tools/precheck.sh` 通过。
- 清理用户可见开发残留文案：OverviewView（「待接守护/本机内存」、接线后可跳转 tooltip）、DeviceView（B4 接口就绪 tooltip）、SystemView（TODO 那句）、TrafficView（Service/迁入说明与 tooltip）、WirelessView（Service 说明）、MainWindow.xaml.cs（网卡线路禁用按钮提示）改为用户表述；全仓 Views 再扫无可疑开发文案。备份 `*.bak_devcopy_20261206_211857`、`MainWindow.xaml.cs.bak_devcopy_20261206_212116`。
- 旧窗口令牌化：UI设计 已按 `ui-design/旧窗口令牌化键值表-N4-2026-12-06.md` 把 `DeployWindow.xaml` / `DiagnoseWindow.xaml` 并入令牌（零硬编码色、零字面字号，主色 #2F6FED 统一到 `AccentFill`，新增 `DeployLogBg/DeployLogText`）；复跑 Debug build 0 错误、`bash tools/precheck.sh` 通过，已复核：CornerRadius 字面 8/6 改为 RadiusMd/RadiusSm 令牌；Tokens.Dark 补齐 DeployLogBg(#111827)/DeployLogText(#94A3B8)，两窗口所用动态令牌在 Light/Dark 均存在；Debug build 0 错误、precheck 通过。

### 后端 · 暂停收尾（2026-12-06）
- 已停止本轮源码改动。dotnet build Windowsfile/src/NetPanel.csproj --no-restore -v:minimal 退出码 0，0 错误、17 警告。
- 未运行测试；恢复后先处理 B8 NetworkHealthService.ReadAsync 单项异常隔离和定向测试，再运行 tools/precheck.sh。未提交、未推送。

### 前端复核 · 阶段性收工（2026-12-07）
- 本会话无在写文件。复核 `dotnet build Windowsfile/src/NetPanel.csproj -c Debug`：退出码 0、0 错误 / 4 警告（NU1903×2，增量构建）。
- 前端-19 已闭环：前端修复后 12 页 T1 重跑可开、诊断页不再弹「出错了」（`plan/reviews/2026-12-06-前端复核.md`）。
- 视觉终审 道1～道4 由前端设计师落盘（Themes/App/MainWindow/Overview/Traffic/LocalAdapters），未做统一 build；待前端复核按 `视觉终审-待办.md` 第 2 步重拍浅/深/1000×640 三套截图复核。
- 未提交、未推送、未连软路由、未清理 .bak。

### 前端复核 · 暂停收尾（2026-12-06）
- 四态（截至暂停，静态复核 + build）：文件已出＝`plan/reviews/2026-12-04-前端复核.md`（前端-0～19）与 `plan/reviews/T1-桌面自检.md`；已接线＝A 队列 Traffic、Campus、Diagnose、Wireless、LocalAdapters、FirstRun、System、SpeedTest、About、Connection 共 10 页＋DataMigration 服务级；已 build＝2026-12-06 暂停时 `dotnet build Windowsfile/src/NetPanel.csproj -c Debug` 退出码 0、0 错误 / 4 警告（NU1903×2，增量构建）；已被复核测过＝上述页面静态复核通过。
- T1 逐页（2026-12-05 23:13 修复后重跑）：12 个导航页全部能打开并渲染，截图 `plan/reviews/T1-shots/03`～`14`，前端-13 关闭；视觉项「未目视」（模型不能读图），交所有者翻截图把关。
- 未关闭「必须改」：前端-19 诊断页 `Views/DiagnoseView.xaml.cs:125` 对模板内已冻结的 `TranslateTransform` 做 `BeginAnimation`，打开诊断页抛未处理异常、被 OnUnhandled 兜住弹「出错了」错误框（页面仍显示）；2026-12-06 停写核对该处仍原样未修。
- 未完成：网卡远端线路收口（`plan/reviews/待测清单.md` A 队列第 14 项）复核未开始。
- 恢复点：1) 前端按前端-19 改法修 `DiagnoseView` 后，我重跑 T1 诊断页确认不再报错；2) 按待测清单 A 队列第 14 项与 `plan/wiring/nic.md` 复核网卡远端线路收口。只读不改源码，无写到一半的文件，未提交、未推送、未连软路由、未跑救援工具、未清理 .bak。

### 前端 · 外观修正与暂停收尾（2026-12-05/06）
- 已完成并记录在 `plan/reviews/2026-12-05-外观修正.md`：P0 启动崩溃（`NetworkGateIslandView.xaml` 两处 `Run.Text` 与 `ConnectionView.xaml` 只读 `PackagePath` 改 `Mode=OneWay`，异常记录前移到 `MainWindow.Show()` 前）+ 外观 1–5 批（成功图标改 `SuccessFill`、减少动效读 `ClientAreaAnimation`、高对比/关闭透明时玻璃回退 `BgSurface`、字阶 12/13/22/28、分段与同行按钮统一 32）。
- 圆角令牌（4/6/8/12/16）已在 `Styles.xaml` 定义、侧栏随系统外观（`AppsUseLightTheme` + `UserPreferenceChanged`）已写入 `MainWindow.xaml.cs`，尚无单独批次记录与目视。
- 验证：暂停前 `dotnet build Windowsfile/src/NetPanel.csproj -c Debug -p:NoAdmin=true -o <仓库外临时目录>` 退出码 0、0 错误、18 警告（既有）；无写到一半的文件。
- 未目视：全部外观项（本会话模型不能读图）；T1 逐页截图见 `plan/reviews/T1-shots/`，交所有者目视。
- 遗留/中断点：T1 修复后重跑发现诊断页运行期未处理异常——`Views/DiagnoseView.xaml.cs:126` 对模板内已冻结的 `TranslateTransform` 调 `BeginAnimation`，打开诊断页弹「出错了」但内容仍显示（前端-19）。按暂停要求未开新任务修，留待恢复。
- 未提交、未推送、未连软路由、未清理 .bak。
### 后端脚本复核 · 第二轮暂停收尾
- 无写到一半的文件、无在跑测试；本轮是停写后的收尾，不新开复核项。
- 已有结论：B6 安装默认通过（`bash -n` + 假环境三情形，真装未跑）；B7 流量脚本通过（`py_compile` + 假 CSV，缺日补零/跨月/IP 桶/`days7` 升序/`today` 一致）；B2 校园网四条路径静态通过、单元随 `dotnet test` 56/56 覆盖。`bash tools/precheck.sh` EXIT 0；暂停收尾复跑 Debug build（增量）0 错误 / 4 警告（全为既有 NU1903 SSH.NET）。
- 记录落盘到 `plan/reviews/2026-12-04-后端脚本复核.md`（此前待测清单引用过该名但文件未建，本轮按留存日志补记，未新增未做过的测试）。待测清单里 B6/B7 两条 nit 保留：DeployWindow 旧默认值、`days7` 与 PLAN 旧 `daily` 字段命名不一致（规格风险，等定口径）。
- 未完成：B4 三处兼容修订的假环境复测；数据迁移失败回滚的安全面二次核对。恢复第一步：复跑 `dotnet test`（应 56/56）并据实更新待测清单。
- 未连软路由、未 SSH、未运行救援工具、未改源码、未提交未推送、未清理 `.bak`。
### 界面设计 · 实施后偏差静态比对与暂停收尾（2026-12-05/06）
- 新增 `ui-design/实施后偏差-2026-12-05.md`：对照 `偏差前10-2026-12-04.md` 与 `tokens.json` 1.3.0，静态比对 `Windowsfile/src/Themes/*.xaml`、`App.xaml`、`Views/*.xaml`。前 10 条偏差：未修 6、未做 1（设备抽屉）、待 B4 1、已按空态实现 1（设备流量行数据源未接）、待定 1（页标题字号）。
- 令牌取值偏差：`Tokens.Light.xaml` 有 9 个键与 tokens.json 1.3 不一致（BgCanvas/BgSubtle/BgChip/BorderHair/BorderStrong/TextPrimary/TextSecondary/TextTertiary/ChartGrid），文件注释仍写「v1.0」；`App.xaml:23-37` 旧键仍在并覆盖合并字典，Views 仍大量引用（TextT1 27 处、TextT2 24、TextT3 24、LineHair 19 等）。
- 字号与几何：10/11/11.5 低于 minSize 12；页标题 20 与 22 混用；圆角 10/15/11/3 不在令牌内；`effect.glassBlur` 未被引用（窗口用 Mica）。
- 视觉项未目视：T1 截图已补（`plan/reviews/T1-shots/`，12 个导航页能打开，诊断页弹错误框属前端-19），但本会话模型不能读图，底色/对比度/可读性待有读图能力的会话补。
- 暂停收尾：复跑 `dotnet build Windowsfile/src/NetPanel.csproj -c Debug`，0 错误 / 36 警告（工作树含前端外观修正）；本轮未改任何 `Windowsfile/` 源码，未提交、未推送、未连软路由、未清理 .bak。
- 恢复点：先重跑该静态比对（外观修正落地后旧键与令牌表会变），再按报告第六节统一旧键 → 字号归并 → 补偏差第 1/2/9 条与设备抽屉 → 补截图目视。

### 后端 · T4 生成 1.52.0-rc.1（2026-12-05）
- 执行 `tools/make_release.py 1`，生成 `release-test/NetPanel-1.52.0-rc.1`。包内含单文件 `NetPanel.exe`、`rescue/` 下五个救援文件、`data/README.md` 与 `versions.json`，记录面板 `1.52.0-rc.1` 和嵌入软路由包 `1.51.4`。
- 静态核对包内没有 `bin/obj`。`Ubuntuflie/SHA256SUMS` 已有 `GrayRouter-1.51.4.zip` 项，其 SHA256 与归档一致。本轮只执行清理与 Release 发布，不运行测试。
- 发现系统页显示路径仍为 `Windowsfile/rescue/`，按钮回调打开 exe 目录下的 `rescue/`。显示文案需由前端线收口。

### 后端 · M5 导入脚本静态收尾（2026-12-05）
- 静态核对 `grayrouter-import.sh` 读取 R1-b 导出包中的 `intent.json` 与 `dnsmasq-shared.d/10-static-leases.conf`，不会解包白名单以外文件；意图字段、设备表与静态租约逐项校验。
- 应用前保存 root-only 配置和运行态快照，失败分支尝试恢复配置、nft 状态、UA3F 服务和静态租约。当前导出器不包含 `limits.conf`，导入器明确报告并跳过限速项。
- 标准安装器会匹配 `grayrouter-*` 脚本并建立 `/usr/local/bin` 兼容链接。未运行导入、测试或软路由命令，动态验证待后续复核。

### 后端 · S7 救援链静态修正（2026-12-05）
- `grayrouter-panic.sh` 与 `set-band.sh` 从 `/etc/grayrouter/config.env` 读取 LAN/AP 连接名和接口，移除写死的无线连接名与接口名，并共享通用 profile 快照名。缺少有效配置时停止并提示本机排查。panic 的最终兜底说明要求现场接键盘和显示器。
- `grayrouter-update.sh` 继续覆盖安装路径中的脚本与 Python 文件，并扩展快照到配置、UA3F 文件、systemd unit 和 drop-in、sysctl 与 tmpfiles 配置。修正活动源码和说明中的 `grayrrouter` 拼写。
- 静态核对确认脚本回退已识别 `_pre-rollback` 快照，`救命(SSH)` 已明确 SSH 离线限制及键盘显示器替代路径，命令路径使用安装兼容软链。发布包在 exe 目录下包含 `rescue/` 子目录。未运行测试、救援工具、SSH 或软路由命令。

### 后端 · T2 PowerShell 5.1 分支语法调整（2026-12-05）
- `tools/field-test.ps1` 仅调整复核报错附近的 `Invoke-ApplyResult` catch 与第 4–6 项 if/elseif/else 分支闭合位置，以明确 Windows PowerShell 5.1 的语句边界。
- 按要求未运行 PowerShell 解析、验收脚本、测试或构建，解析结果待后续复核。

### 后端 · B5 变更守卫回滚失败保护（2026-12-05）
- `grayrouter-guard.sh` 的 `fire()` 在回滚失败时保留守卫状态和快照，写入 `rollback_failed` 状态与可手动重试的恢复命令，并以非零状态退出。回滚成功时才清理状态和快照。
- 本轮仅静态查看改动，未运行测试、语法检查或救援工具。


### 安全复核 · 暂停收尾（2026-12-06）
- 暂停前执行 `dotnet build Windowsfile/src/NetPanel.csproj --configuration Debug --artifacts-path tmp/pause-debug-build-2026-12-06/artifacts`，退出码 0，0 错误 / 36 警告（含 SSH.NET NU1903 ×2）；构建输出与包缓存位于项目 `tmp/`。
- B5 失败注入已通过；T2 最近复核仍在 Windows PowerShell 5.1 解析失败；S3 主流程、M6/M7 行为测试与 S5 真实恢复归档假根复测未完成。恢复第一步是只解析 T2 脚本，再按顺序完成 S3 假环境主流程。详情见 `plan/reviews/2026-12-06-安全复核.md`。
- 本轮未改源码、未连软路由或 SSH、未运行救援工具、未提交推送、未清理 .bak。

### 前端复核 · 暂停收尾（2026-12-04 23:50）
- 四态（静态复核 + build）：文件已出＝复核记录 `plan/reviews/2026-12-04-前端复核.md`（前端-0～16）；已接线＝Traffic、Campus、Diagnose、Wireless、LocalAdapters、FirstRun、System、SpeedTest、About、Connection 共 10 页＋DataMigration 服务级（总览/灵动岛此前里程碑已复核）；已 build＝Debug/Release 均 0 错误（32 警告，NU1903×2），最后三项复验 precheck EXIT 0；已被复核测过＝上述页面静态复核通过。前端-13「批量逐页显示」未测。
- 未测/未完成：T1 桌面逐页显示（本会话模型不能读图，且 app.manifest 为 requireAdministrator 使 UIA 被提权阻断）；网卡远端线路收口复核（前端尚未接线）。无写到一半的文件。
- 恢复点：1) T1 换到能读图或管理员权限的会话重跑，先关掉 18:12 启动的 PID 38020；记录在 `E:\Ai laptop work\Orca workplace\ruanluyou\plan\reviews\T1-桌面自检.md`、截图 `T1-shots/01-wizard.png`，本仓未放 T1。2) 前端接完网卡远端线路收口后按 `plan/reviews/待测清单.md` A 队列第 14 项与 `plan/wiring/nic.md` 复核。3) 功能冻结前补批量逐页显示并关闭前端-13。
- 本轮只读不改源码，未提交、未推送、未连软路由、未跑救援工具、未清理 .bak。

### 前端 · 冻结前最后接线暂停收尾（2026-12-04）
- 四态：文件已出 13 页 View/VM + 首次设置向导 + FirstRunSettingsStore + M2 迁移类；已接线 总览/校园网/设备/日志/流量/诊断/无线/测速/关于/连接/灵动岛/系统，向导与 DataMigration 接 App.OnStartup；逐页 Debug build 0 错误、precheck 通过（测速/关于/连接最后三项 0 错误/36 警告）；日志页已复核通过（2 条低优先级待修），其余已发前端复核但对方会话异常未回。
- 恢复点：网卡远端线路收口被暂停中断，见 plan/wiring/nic.md；重跑 Debug build + tools/precheck.sh 确认网卡页，接完 C1/C2/C3 与线路禁用置灰，再通知总指挥功能冻结。偏差前10、苹果审查、空态稿排冻结后。
- 未提交、未推送、未连软路由、未清理 .bak。

### 前端复核 · 暂停收尾（2026-12-04）
- 四态（截至 18:07，静态复核 + build）：已复核 15 页 View/VM 配对、`#if DEBUG` 设计时入口、接线；首次设置向导与 DataMigration 启动接入通过；已接线 总览/校园网/设备/日志/流量/诊断/无线/灵动岛；已 build Debug/Release 均 0 错误、32 警告。18:07 时未接线：连接/测速/关于/系统。
- T1 桌面目视自检（18:15）未完成：本会话模型不能读图，且 NetPanel 的 app.manifest 为 requireAdministrator 使 Orca computer-use 的 UIA 被提权阻断，无法逐页目视；仅确认向导窗口出现、迁移写 schema.version=1、app.log 无未处理异常。截图 `plan/reviews/T1-shots/01-wizard.png`。
- 恢复点：前端接完 连接/测速/关于/系统 后按 18:07 清单复测这四页；T1 换到能读图或管理员权限的会话重跑。
- 未提交、未推送、未连软路由、未清理 .bak；只读不改源码，只写复核记录。

### 前端 · 接线冲刺暂停收尾（2026-12-04）
- 四态：文件已出 13 页 View/VM + 向导 + FirstRunSettingsStore + M2 迁移类；已接线 总览/校园网/设备/日志/流量/诊断/无线/灵动岛，App.OnStartup 已接向导与 DataMigration（Debug 0、precheck 通过）；SystemHost 接线已落盘但 build 因运行中的 NetPanel.exe 锁输出未验证（进程现已关闭，需重跑）；测速/关于/网卡远端收口未接；系统页未 build/复核；日志页已复核通过（2 条低优先级待修），其余未复核。
- 恢复：重跑 Debug build + precheck 验证 SystemHost → 接测速/关于/网卡（每页 build、加「待复核」并通知前端复核）→ 系统页复核 → 13 页接完通知总指挥功能冻结。
- 未提交、未推送、未连软路由、未清理 .bak。

### 前端 · 并行分线与暂停收尾（2026-12-02/03）
- 四态口径（文件已出 / 已接线 / 已 build / 已被代码审核测过）：
  - 总览、设备：文件已出、已接线、此前 build 通过、未代码审核测过（设备动作等 B4）。
  - 日志页：文件已出、已接线（LogHost/LogView）、此前 Debug/Release build 0 错误、test 24/24；代码审核复核未完成（上游中断）。
  - F7 灵动岛：文件已出、已接线（NetworkIslandHost）、此前 build 通过、未被代码审核测过、视觉未目视。
  - 网卡与分流：文件已出、接线进行中；当前 Debug build 未通过（ConnectionView.xaml.cs 有 2 个 RemoteConfig 命名空间错误），未跑新一轮 test；线路单接口禁用/启用置灰「接口未接入」，不绑 wanfail-set。
  - 流量、校园网、诊断、无线、连接、测速、关于：文件已出（Views/ViewModels + plan/wiring），未接线、未确认 build、未代码审核测过。
  - 系统页（S6/M6）、首次设置向导（M1）、M2 迁移：未开始，契约已冻结（ISystemUpdateService；救援工具在 Windowsfile/rescue/）。
- 恢复点：先修 ConnectionView.xaml.cs 的 RemoteConfig 引用 → Debug build 0 → 按 plan/wiring/<page>.md 批量接线进 MainWindow（TabItem 换 ContentControl + ctor 一行）→ 一次 Debug/Release build + test → 交代码审核；随后开系统页/向导/M2 子代理（只加 View/VM，启动钩子由主代理接）。
- 本轮未提交、未推送、未连软路由、未清理 .bak；备份与改动保留在工作区。

### 后端 · R1-b/R8 导出根与入口夹具收尾（2026-12-03）

- 测试根模式下，导出前规范化 getent 返回的用户家目录并验证其仍在临时根之内，拒绝指向根外的目录。
- R8 隔离夹具改为从真实导出输出解析 bundle 路径，检查路径留在临时根，并通过 fake `/usr/local/bin` 符号链接运行 save/export/restore。
- 复核后固定 `MSYS=winsymlinks:lnk` 并断言两个 fake `/usr/local/bin` 入口均为符号链接；根外拒绝用例使用假根外实际存在的兄弟目录，并验证具体错误文本。
- 审核代理的首轮实测显示默认环境全量脚本被 MSYS 符号链接降级阻断；显式符号链接模式下 R1-b/R8 用例通过，仍有不属于本任务的 `limit-set valid IP` 失败。本轮未运行测试或构建，修订后等待审核代理复验与明确结论；真机往返仍待 T2。不得连接软路由、提交或推送。

### 项目暂停与续作指南（2026-12-02）

- 新增 `docs/RESUME-GUIDE.md`，集中记录前端、后端、代码审核的暂停状态，分阶段恢复顺序，未提交工作区保护，以及本次成熟方案查证结果。
- F6 日志页已完成，Debug/Release build 0 错误、test 24/24。网卡页仍未迁移，本轮只读盘点，Debug build 0 错误、test 24/24，Release 未重跑。
- R1-b/R8 最近一次 80/80 临时树测试早于最后加入的脚本路径解析与安装目录登记改动，当前最终状态仍待重新验证。代码审核代理上游流中断，未产出复核结论。
- 本次暂停收尾未修改计划或源码，未连接软路由，未提交或推送。桌面旧版目录保持只读。

### 前端 · F6 网卡页只读盘点与暂停恢复点（2026-12-02）

- 网卡与分流页尚未迁移，仍由 `MainWindow.xaml` / `MainWindow.xaml.cs` 承载。本轮只核对 v2 稿、旧 UI/调用点和现有 Service 能力，未新增或修改源码、测试。
- 已确认 C1 `CanReachInternetVia` 在 `OnApplySplitRoute` 的 UI 线程执行同步探测，C2 `OnResetRoutes` 仍有同步 `netsh`/基础重置与状态文件读写，C3 两个 `async void` 外层缺异常兜底；本机禁用网卡实际入口是 `ToggleAdapterAsync`，现用双按钮确认，未走三段确认或全局锁。
- 复用候选为 `StatusGather.GetPhysicalAdaptersAsync(CancellationToken)`、`Proc.CmdAsync`、`AdapterOps`、`DangerConfirm.RunAAsync` 与 `NetworkGate.RunAsync`。对应源码、测试和交接文件已创建 `.bak_f6nic_20261202_220408_383` 备份。
- 暂停前复核：Debug build 0 错误、4 个既有 NU1903 警告；Debug tests 24/24。Release 本轮未重跑，真机/软路由未连接，网卡页运行视觉未目视。恢复步骤与精确入口见 `docs/HANDOFF.md` §2「F6 网卡与分流页恢复点」。

### 前端 · F6 日志页清理与回归（2026-12-02）

- 移除 `LogHost` 下仍在绘制的旧日志标题、工具栏和列表，只保留 `LogView`，避免新旧日志界面重叠；删除对应的 `MainWindow` 旧读写和按钮事件处理。
- 日志归档、删除确认和导出由 `LogViewModel` 命令处理。导出回归覆盖按钮可执行、归档/删除确认与拒绝，以及导出失败三段式提示。
- 视觉对照 `ui-design/v2/日志-v2.md`、`v2-日志.png`、`03` §17/§18 与 `06` §15：**未目视**，没有运行截图，视觉差异待 GUI 环境确认。
- Debug/Release `dotnet build` 均 0 错误；Debug/Release `dotnet test` 均 24/24。仍有既有 NU1903 和 C#/WFO 警告；未连接软路由/真机，未提交。

### 后端 · R1-b/R8 收尾暂停（2026-12-02）

- R1-b/R8 已在主工作区写入部分改动。隔离测试已复现 `configbackup` 导出路径与 restore 白名单不一致，以及恢复入口要求真实 root 的问题。
- 旧测试 71 项通过；新增路径与恢复用例在暂停前仍未通过，后续从修复 `grayrouter-backup-paths.sh`、导出/恢复共享清单和意图用例处继续。
- 本轮未提交、未推送、未连接软路由。暂停时的实际状态已同步到 `docs/HANDOFF.md`。

### 后端 · R1-b/R8 暂停恢复点（2026-12-02）

- `grayrouter-backup-paths.sh` 提供导出根目录、源目录映射和 restore 成员白名单；`install.sh` 的现有 `bin/*.sh` 循环部署共享清单，并把可信 UA3F 模板部署到 `${GR_OPT}/etc/ua3f.yaml`。
- `configbackup` 生成带版本的 `intent.json`，导出时按共享清单整理为 restore 接受的目录结构、剔除 root source 配置和原始生成文件，并生成导出包清单。恢复按版本与字段白名单逐项应用：未知版本只跳过意图区域；旧包跳过四个生成区域并输出「旧备份，加固和 UA3F 需手动重设」；harden/UA3F 从现有脚本与可信模板重新生成，devices 按 JSON 结构和 MAC 格式恢复。
- `tools/test-ctl-validate.sh` 使用本机临时树、sentinel 和 PATH stub 实测新旧包、无效字段、未知版本及实际导出→恢复往返，没有连接软路由或调用真实特权/远端命令。
- 最近完整通过版的验证：5 个修改 shell 脚本 `bash -n` 退出码 0；`bash tools/test-ctl-validate.sh` 退出码 0，80/80；`dotnet build Windowsfile/src/NetPanel.csproj` 退出码 0、0 错误、4 条既有 NU1903 警告；`dotnet test Windowsfile/tests/NetPanel.Tests` 退出码 0、24/24。上述结果早于最后增加的 readlink -f 脚本真实路径解析和 install.sh 新建目录 track_dir 登记，暂停时这两处尚未重新验证。
- 恢复步骤：先分别 bash -n 检查 configbackup、restore、backup-paths、install.sh、test-ctl-validate.sh；再运行 bash tools/test-ctl-validate.sh、dotnet build Windowsfile/src/NetPanel.csproj、dotnet test Windowsfile/tests/NetPanel.Tests，并更新最新计数。R8 测试目前未走临时 /usr/local/bin 符号链接入口，后续补此入口后复验。软路由真机导出→恢复待 T2，独立只读代码审核未启动；未提交、未推送。

### 前端 · F7/F6 收尾状态（2026-12-02，暂停点）

- 已完成 F7 灵动岛：`NetworkGateState` 状态订阅、执行耗时、取消、结果两秒收起、窗口关闭解除订阅；`NetworkGateCore` 当前操作取消源与锁释放一致性已接入。F7 视觉按 v2 总览稿、03 §17、06 §14 实现，当前环境**未目视**。
- F6 已完成总览与设备页接线，设备扫描/列表/静态租约接入 `Views/DeviceView`，B4 动作保持 `ActionsReady=false`；日志页已新增 `LogService`、`LogViewModel`、`Views/LogView` 并通过 `LogHost` 接线，但旧日志事件区和旧处理函数仍保留，尚未完成清理、完整替换和视觉复核。
- F9 只新增不含 B5 签名的 `NetworkGuardViewModel` 占位，未做界面和守卫逻辑。F6 网卡、流量、校园网、诊断、系统、无线、连接、测速、关于尚未迁移，后续从网卡页恢复。
- 最后验证证据：Debug/Release `dotnet build` 均退出码 0、0 错误；Debug/Release `dotnet test` 均 19/19 通过。构建仍有既有 NU1903 和 C# 警告；未提交、未推送、未连接软路由或真机。
- 恢复点：继续前先处理 `LogHost` 与旧日志区的重叠清理，补日志页确认/导出行为回归，再从网卡页继续 F6；F9 等 GPT代码 B5 契约，设备动作等 B4。
### 前端 · F7 灵动岛与 F6 设备页首批迁移（2026-12-02）

- F7：新增 `NetworkGateIslandViewModel`、`NetworkGateState` 独立文件和 `Views/NetworkGateIslandView`，订阅全局网络操作状态，展示连接状态、执行名称、经过时间、取消、完成/失败结果；窗口关闭解除订阅，结果 2 秒后收起。
- F7：`NetworkGateCore` 增加当前操作取消源，取消与 finally 释放均保证锁状态一致；新增 ViewModel/取消路径测试。v1.3 玻璃令牌接入顶栏、侧栏和灵动岛，未改令牌键名。
- F6 设备：新增 `Views/DeviceView`，接入既有 `DeviceViewModel`/`IDeviceService` 的扫描、列表、在线计数、固定租约与三段式错误；扫描/租约读取移出 UI 线程并接入页面生命周期取消。B4 动作接口未就绪，动作按钮保持 `ActionsReady=false`。
- F9：新增无 B5 签名的 `NetworkGuardViewModel` 占位，不实现界面。
- 对照 `ui-design/v2` 总览、设备稿及 `03` §17/§18、`06` §14：当前环境无 GUI，视觉对照均记为「未目视」。验证：Debug/Release build 0 错误，Debug/Release tests 19/19；未连接软路由或真机。
### 协调与文档

- 保存点提交 `e33f533`：后端 B1 总览/设备 Service、ctl 加固、通用化第 1-3 批、前端总览接线、`ui-design/` 设计稿与三份交接文档。未推送。
- 更新 `docs/HANDOFF.md`（各线状态、R8/R9、所有者新决定、`tmp/` 实况）与 `docs/ARCHITECTURE.md`（取消令牌与 systemd 同源标为目标未全达成）。
- 通用化范围定为 A+B 类；设备 7 天流量改为改脚本做柱状；视觉对齐与 `Themes/` 转交决定见 HANDOFF 第 5 节。

### 前端 · 总览收尾（2026-12-01）

- 新增可复用三段确认对话框 `Views/ConfirmDangerDialog.xaml(.cs)`（影响 → 勾选确认 → 执行；第 1 步默认「取消」、Esc 退出；第 3 步可关窗、后台继续；失败三段式 + [重试][去诊断]）。「恢复上网」改用它（默认取消，对应审核 C6）。
- 总览新增「运行模式」卡（模式文案 + 切软路由 / 回滚热点 / 加固伪装）；旧页头这三个按钮移除，操作经事件转 `MainWindow`。
- M2 前端：`OverviewViewModel` 接收窗口生命周期 `CancellationToken` 并在采集时传入；窗口关闭即取消。
- `dotnet build` Debug/Release 均 0 错误。视觉对齐未目视（无 GUI/真机）。

### 前端 · F2/F3/F4 基础设施与设备页骨架（2026-12-01）

- `NetworkGate`：新增统一入口 `RunAsync`（全局网络锁：被占即拒绝不排队、`finally` 必释放、记录操作名/开始时间、无自动超时）；拆出纯逻辑 `NetworkGateCore` 与 `NetworkGateState`（供 F7 灵动岛绑定，不用静态事件）。恢复上网、校园网登录/注销、快照回滚、模式切换 5 个调用点已改走该入口。
- `ConfirmDangerDialog` + `DangerConfirm`(AskA/AskB)：校园网注销改 A、登录 B；清空日志/改日志目录/恢复默认日志目录走 AskB；删除死代码 `OnClearLogFile`；快照回滚 A（不断网用「改动网络配置」文案）；SnapshotDiff 回滚执行中禁用按钮。
- F8 建议改：恢复上网去掉旧双确认；进度回调判 `IsLoaded`；运行模式卡 `_modeBusy` 防重入 + 外层 try/catch；「去诊断」先关模态对话框。
- F4：`WindowBackdrop` DWM Mica（Win10/不支持降级实色，日志如实）、`UiMotion` 减少动效仅淡入淡出。
- 设备页 `DeviceViewModel`：扫描 + 列表 + 静态租约骨架（动作命令等 B4 接口）。
- 验证：`dotnet build` Debug/Release 0 错误；`dotnet test` 7/7；真机/目视未做。

### 前端 · F1/F3 收尾、剩余 A 类三段确认、S6 锁测试（2026-12-02）
- F1 复核项收口：`OnRescue` 只留一道 `DangerConfirm.AskA` 三段确认，`_rescuing` 从执行开始一直置位到 `NetworkGate.RunAsync` 返回才在 `finally` 复位；成功后刷新总览并在窗口状态行提示「恢复完成」，失败弹窗提示并标「恢复未完成」，不再出现「关窗后仍在跑却已复位忙碌标记」。
- F3：运行模式卡 `_modeBusy` 防重入 + `RunModeAsync` 整段 try/catch；切软路由/回滚热点改走 `AskA`（三段确认），加固伪装保持 B 类 `AskB`。
- 新增 `DangerConfirm.RunAAsync`：三段确认 + `NetworkGate.RunAsync` 一体化，减少每个 handler 手写「确认 + 拿锁 + finally」。
- 剩余 A 类 handler 升级三段确认并进全局网络锁：重启 AP、服务重启、重启网络/设备/关机、出口切换、WAN 优先级、自动切换开关、恢复系统路由、WAN 角色保存/自动、USB 激活、无线频段切换、断开 WiFi、一键分流、恢复自动（含快照/兜底分支）、配置还原、一键部署（非演练）。
- S6 锁测试：`NetworkGateCore` 拆到独立纯逻辑文件 `ViewModels/NetworkGateCore.cs`，测试项目链接编译并新增 `NetworkGateCoreTests`（并发只进一个、被占拒绝、退出可再进、空标签、重复进出），`dotnet test` 12/12。
- 设备页骨架：`DeviceViewModel` 增 `DeviceActionRequest`/`DeviceActionKind` 与 `ExecuteActionAsync` 占位，`ActionsReady=false`、`ActionsHint` 注明等 B4；不猜后端签名、不写死接口假设。
- 验证：Debug `dotnet build` 0 错误；`dotnet test` 12/12；未提交 git、未连软路由、视觉对齐未目视。脚本回滚（restore-scripts）入口仍未定位。

### 前端 · F10 导航页键「状态→总览」与 TrayIcon 归位（2026-12-02）
- 导航页键一次性改名：`MainWindow.xaml` 的 `AutomationProperties.Name` 和导航文案「状态」→「总览」，`MainWindow.xaml.cs` 的 `CurrentPage` 判断、`OnNavChanged`/`CurrentPage == "状态"` 三处、`RunAsync` 定时器判断、`--page=status` 映射（`"status" => "总览"`）全部同步；`OnNavChanged`/`SelectPage`/定时器/`TrayIcon` 对应关系一次改完，不再出现「点总览但定时器按状态页跑」。
- `TrayIcon.cs` 从 `Services/` 移到 `Views/`，命名空间改为 `NetPanel.Views`，`MainWindow` 加 `using NetPanel.Views;`；托盘行为不变（双击/左键显示主窗口，默认落在总览）。
- 验证：Debug/Release `dotnet build` 0 错误。

### 前端 · V1 复核修复：一键部署进全局锁、S6 补异常/取消释放测试（2026-12-02）
- M1：`DeployWindow.OnStart` 的部署执行从裸 `Task.Run` 改为 `NetworkGate.RunAsync("一键部署", ...)`，用 `_cts` 与传入 ct 建 linked token 传给 `SshDeploy.RunAsync`，部署期间主窗口不能再并发改网；锁被占时只提示、不执行，`_running`/`_deployBusy` 在 finally 与窗口 Closed 正常复位。
- M2：把「拿锁 → 执行 → finally 释放」收进 `NetworkGateCore.RunAsync`（无 WPF 依赖，`onEntered`/`onException` 用回调，`NetworkGate` 只负责状态与日志）；新增 3 条测试：动作抛异常后 `IsBusy==false`、取消后 `IsBusy==false`、持锁时第二次被拒且第一次结束仍释放。复审后把 `onEntered?.Invoke` 移进 try 第一行（F7 订阅 State.PropertyChanged 抛异常也走 finally Exit），再加第 4 条 `onEntered` 抛异常后 `IsBusy==false` 测试。`dotnet test` 16/16。
- 顺手：`OnRoleSave` 的 `BtnRoleSave.IsEnabled=false` 挪到 `await` 前并用 try/finally 恢复；`迁移清单.md §14` 删除「一键分流/恢复自动进全局锁」的矛盾表述（明确它们只用本地 `_netBusy`），HANDOFF 前端行同口径。
- 文案：本批把 `MainWindow.xaml.cs` 两处用户可见「状态页」改成「总览页」（部署窗口关闭提示、校园网登录成功提示）；`Services/Diagnose.cs:104/253/306` 三处用户可见「状态」属后端文件，未动，已记录在 HANDOFF 交 GPT代码 一并改。
- 其余 `OnStaticSave`/`OnWanThresholdChanged`/`opt-apply`/设备动作/SQM/`OnToggleNic` 属 F2/F6、随网卡页处理，本轮只记录；`RunAAsync` 的 ct 留给 F7/F9 统一。验证 Debug/Release `dotnet build` 0 错误、`dotnet test` 16/16；未提交。

### 后端 · B1 N1 运行时 IPC 安装（2026-12-02）

- `install-extras.sh` 从 `ctl.conf` 读取 `GR_USER`，缺失时使用 `SUDO_USER`，以账号主组渲染 `60-grayrouter.conf`，立即运行 `systemd-tmpfiles --create`；账号无法确定或创建失败时输出三段式错误并返回非零。`install.sh` 传播附加安装器失败。
- `grayrouter-watch.sh` 检测到状态目录或 `mode.request` 缺失时按 root:面板主组创建目录 0750 和请求文件 0660；不要求该脚本不消费的 `restart.request`。无法读取账号组时记录三段式错误并退出。
- `RouterCtl.Install` 对 tmpfiles 创建失败显式返回非零；`install-devmgr.sh` 对模板缺失报明确错误；ctl 队列注释说明目录由 tmpfiles 预建。
- `tools/test-ctl-validate.sh` 加入假安装环境、权限参数、账号缺失、tmpfiles 失败和看门狗自建测试；R1 改为解包假 tar 后断言 root source 文件确实被剔除。总计 69/69；相关 `bash -n` 通过；`dotnet build` 0 错误（2 条 SSH.NET NU1903）；`dotnet test` 7/7。未做真机安装。

### 后端 · B1/R2 主工作区集成与 Diagnose 文案收尾（2026-12-02）

- 将审核通过的安装器 `-x` → `-f` 修复和非执行位回归测试应用到主工作区；保留看门狗按 660 自建 `mode.request` 的既有逻辑。
- `Windowsfile/src/Services/Diagnose.cs` 仅把三处用户可见的「状态」页改为「总览」页，未改逻辑。
- 主工作区验证：相关 `bash -n` 通过；`bash tools/test-ctl-validate.sh` 71/71；`dotnet build Windowsfile/src/NetPanel.csproj` 0 错误、34 个警告（SSH.NET `NU1903`、既有 C# 与 WFO0003）；`dotnet test Windowsfile/tests/NetPanel.Tests` 16/16。未连接软路由，未做真机安装。

### 后端 · S2/S3 Windows 救援工具移入与通用化（2026-12-03）

- 新增 `Windowsfile/rescue/` 离线救援入口、配置/网关/ARP 候选读取与本机网络恢复脚本。离线入口读取 `remote.json` 的地址、账号和端口，再列出本机网关、ARP 邻居及同段 `.1` 候选；操作员选定并确认一个目标后才执行单条白名单命令，不会对其他候选自动连接或认证。
- 本机恢复只处理到已配置软路由的活动网卡和网关指向它的持久路由。每步成功才输出成功标记，失败单独报告；原生命令检查退出码，修改前备份 `netsh dump` 并打印回滚命令，最后保留 TCP 与 HTTP 204 连通检查。
- 未执行救援脚本、PowerShell 解析、测试或构建。未做真机探测、未连接软路由；代码审核待安排。
### 后端 · B2 校园网检测通用化（2026-12-03）

- `CampusLogin` 复用 `CampusNetworkRules` 校验可选校园网段；空规则表示不限制。默认路由接口取自软路由 IPv4 默认路由，保存的接口仅在默认路由接口列表中时优先使用，不再回退到固定网口。
- 新增可选 `campus.json` 字段 `ProbeUrl`，旧配置或空值使用现有公共 204 地址；HTTP 204 表示已直连，HTTP 200 和 3xx 门户响应区分报告并给出门户地址，超时/异常给三段式提示。状态预检只读，不自动认证；原有登录动作保留显式调用。
- Debug 构建命令 `dotnet build Windowsfile/src/NetPanel.csproj --configuration Debug --no-restore` 已执行并退出码 0，0 错误、32 警告。未新增或运行测试，未解析或执行救援脚本，未做真机网络探测或 SSH 连接；以上项目等待代码审核及所有者验收。
### 审核 · 2026-12-03/04 独立基线复核与阻断上报
- 复核口径：只读 + 假环境，未连软路由、未真跑救援工具、未提交未推送。工作区 `E:/Ai laptop work/Orca workplace/ruanluyou/connectinternetplan`，大量改动未提交。
- 构建：`dotnet build Windowsfile/src/NetPanel.csproj -c Debug` 退出码 0、0 错误 / 4 警告，4 条均为既有 NU1903（SSH.NET 2025.1.0）。注：此前「34 警告」含 WPF 临时工程 wpftmp 重复计入，口径不同。
- 单测：`dotnet test Windowsfile/tests/NetPanel.Tests` 退出码 0、51/51 通过、0 失败（含 B2 CampusNetworkRulesTests、S6 锁内核）。该工程为 net10.0 子集，不含 WPF 视图，不能替代主编译结论。
- 脚本：`Ubuntuflie` + `tools` 下全部 `*.sh` 共 64 个 `bash -n` 0 语法错；`bash tools/test-ctl-validate.sh` 80/80 全过（EXIT=0）。换行统计 CRLF=0，全部纯 LF，此前「断言因 CRLF 失败」的假设证伪。
- 后端逐项：B2 单元测试通过（含在 51/51）；B5 grayrroutter-guard.sh `bash -n` rc=0；B7 grayrroutter-traffic.py `py_compile` rc=0（Python 3.12.10）；B6 install.sh/router-up.sh/router-down.sh `bash -n` rc=0。
- R9：**白名单未实现**。`grayrouter-restore.sh:314-318` 仍整体 `cp -a "$TMP/dnsmasq-shared.d/."`，无逐行指令白名单，`dhcp-script`/`conf-file`/`log-facility` 注入仍成立，必须改。
- 阻断：当前 Debug 与 Release 均编译失败，`Windowsfile/src/Views/ConnectionView.xaml.cs:30`、`:37` 使用 `RemoteConfig`，文件头只有 `using NetPanel.ViewModels;`，缺 `using NetPanel.Services;`。修法：文件头补一行。修好前不能出包。
- 前端新页只查文件与假数据入口：Traffic/Campus/Diagnose/Wireless/Connection/SpeedTest/About/LocalAdapters 的 View 与 ViewModel 全部存在；这 8 页无 `#if DEBUG` 设计时数据，无参构造直接 new 真实 Service。视觉全部「未目视」。
- 恢复点：① 补 ConnectionView 的 using 让 Debug/Release 回到 0 错误；② 复核警告计数（34 vs 32 口径）；③ R9 白名单是后端唯一未实现项，优先做；④ R1-b/R8 最终状态需重跑并补 fake `/usr/local/bin` 符号链接入口用例；⑤ F6 日志页独立复核未产出。未提交、未推送、未清理 .bak。

#### 四态（文件已出 / 已接线 / 已 build / 已被代码审核测过）
- 后端 shell（R1-b 白名单除外）：已出 / 已接线 / build（bash -n 64/64）通过 / 已测（test-ctl-validate 80/80）——已测项。
- R9 dnsmasq 白名单：已出（尚未有白名单实现）/ 未接线（restore 仍整体 cp -a）/ 未测——未完成，必须改。
- 前端 8 页（Traffic/Campus/Diagnose/Wireless/Connection/SpeedTest/About/LocalAdapters）：已出 / 未接线确认 / 未 build（ConnectionView 编译失败阻断）/ 未测 / 视觉未目视——未完成。
- F6 日志页：已出 / 已接线 / build 已过 / test 24-24 有记录但独立复核未产出——待独立复核。
### 后端 · 2026-12-04 收尾状态（暂停点）

- B4 文件已写入：Windowsfile/src/Services/IDeviceService.cs、Windowsfile/src/Services/DeviceService.cs、Windowsfile/src/Services/RouterCtl.cs、Ubuntuflie/bin/grayrouter-ctl.sh、Ubuntuflie/bin/grayrouter-limit.sh。五个文件均有 .bak_B4_20261203_234410 同目录备份。
- B4 已实现设备动作、租约、WoL 接口和 IFB 上行 + LAN egress 下行限速，但尚未 build、接线或运行测试。代码审核只读发现三项必须处理：grayrouter-ctl.sh 对旧 lease-set MAC IP name 调用不兼容；grayrouter-limit.sh 不接受既有 set IP kbit 调用格式；DeviceService 写静态租约后未自动 apply。审核未通过，恢复时先修这三项并再次复核。
- R1-b/R8 已保存 Ubuntuflie/bin/grayrouter-configbackup.sh、tools/test-ctl-validate.sh、docs/HANDOFF.md、CHANGELOG.md 修订及其备份。当前没有最终测试证据，第二轮独立审核未返回结论；恢复时从真实导出路径夹具和 MSYS 符号链接入口复验，另记录已有非本范围 limit-set valid IP 用例失败。
- 四态记录：B4/R1-b/R8 文件已出；B4/R1-b/R8 尚未接线；B4/R1-b/R8 未 build；B4 仅有未通过的只读审核，R1-b/R8 独立审核未完成。
- 依赖状态：B8 等 B4 修复并审核通过；M5 等 R1-b/R8 和 B4 审核通过；M6/M7 尚未开始。
- 本批未运行测试、脚本验证或 build，未连接软路由/SSH，未提交或推送。所有 .bak 保留。

### 后端 · 2026-12-04 待审核测试队列与四态

- B4（五个设备服务/ctl/限速文件）：文件已出；后端内链已接、DeviceViewModel 未接；未 build；只读审核发现 3 项必须修复，未运行测试。
- R1-b/R8（configbackup、restore 夹具）：文件已出；导出/恢复脚本内链已接；未 build；最新修订尚无复审结论、未运行验证。
- B5（grayrouter-guard.sh、grayrouter-ctl.sh）：文件已出；ctl 到 guard 已接、前端 F9 未接；未 build/测试/独立复核。
- B6（install.sh、router-up/down、watch、SshDeploy）：文件已出；安装/配置读取路径已接，DeployWindow 尚有旧默认值；未 build/测试/独立复核。
- B7（traffic.py、ITrafficService、TrafficService）：文件已出；脚本与 Service 已接，前端页面接线状态未核实；未 build/测试/独立复核。
- 已通过审核的 S2/S3、B2、R9 不列入待测队列。按总指挥新规，待测项超过 5 条时停止开新线，先由代码审核处理队列。
- 备份：docs/HANDOFF.md 与 CHANGELOG.md 已各自保存 .bak_reviewqueue_20261204_164505；未删除任何 .bak。


### 后端 · B8 健康检查复核与收尾暂停（2026-12-04）

- 核对 NetworkHealthService 的单项映射异常由整组 catch 转成整体 Failure。新增定向回归用例与测试 stub，并把服务源文件加入测试项目。旧实现下两项定向用例均失败，当前修复未写入。
- 已保存 NetworkHealthService.cs、OverviewServiceTestStubs.cs、OverviewServiceTests.cs、NetPanel.Tests.csproj 的 B8health 备份。恢复位置和验证结果记录在 plan/reviews/2026-12-04-GPT代码-暂停点.md。
- M6、M7、S5 已由各 worker 报告文件落盘与后端命令接线。build、全量测试和独立复核仍待执行，前端系统页接线仍待完成。M5 继续等待 R1-b/R8 复核通过。
- T4 的 RC 脚本扩展尚未开始。已有 make_release.py 仍输出稳定版目录，尚无 RC 参数、versions.json、空 data 说明或 exe 同级救援文件。本轮未构建发布包。
- 按关机要求暂停源码与发布工作。未连接路由或 SSH，未提交或推送，未清理备份。

## 1.51.18 · 2026-11-28

### 通用化第 3 批：WAN fail 静态回退

- WAN fail 的静态回退地址默认留空。配置未提供时按所选接口现有 IPv4 地址和网关推导，推导失败输出三段式错误并跳过静态回退。
- 删除固定地址比较，改为比较当前接口真实地址；`staticip` 与 `staticgw` 支持清空以恢复自动推导。
- 同步修复 WAN fail 自身接口列表的 glob 展开问题。测试静态回退默认、网关推导入口、失败提示和清空配置，脚本测试 59/59 通过，`bash -n`、`dotnet build` 0 错误，`dotnet test` 7/7。既有 NU1903 与编译警告仍存在。

## 1.51.17 · 2026-11-28

### 通用化第 2 批：看门狗活动连接

- Ubuntu 看门狗按 AP/角色接口查询 NetworkManager 活动连接，依次使用设备连接、默认路由接口和活动连接列表，最后读取现有配置中的 `LAN_CON`。
- 面板内嵌看门狗脚本同步采用相同检测和配置回退逻辑，找不到连接时停止并输出现象、可能原因、解决方法三段式提示。
- 测试加入固定连接名扫描和无连接运行用例。静态脚本测试 51/51，通过 `bash -n`；`dotnet build` 0 错误，`dotnet test` 7/7。既有 NU1903 与编译警告仍存在，SSH.NET 未升级。

## 1.51.16 · 2026-11-28

### 通用化第 1 批：备份导出账号

- `grayrouter-configbackup.sh` 从 `ctl.conf` 解析 `GR_USER`，无效或缺失时按当前登录账号查询 `getent passwd`，仍找不到就报错退出。
- 备份白名单的用户配置路径由解析出的家目录生成，导出默认目标同样使用该账号，不再回退到固定用户名。
- `grayrouter-ctl.sh backup-export` 不再拼接固定账号参数。测试覆盖检测成功、账号缺失拒绝和静态无固定用户名检查，ctl 测试总计 44/44 通过。

## 1.51.15 · 2026-11-28

### M2：状态采集取消传播

- `Proc.RunAsync`、`Proc.CmdAsync` 接受并传递 `CancellationToken`，主动取消会终止子进程并继续抛出取消异常，超时仍返回原有超时结果。
- `StatusGather` 将令牌传入本机命令、校园网 HTTP、远端 SSH、网关 Ping 和网卡查询，取消异常不再被普通降级 catch 吞掉。
- 前端 `OverviewViewModel` 与 `MainWindow.xaml.cs` 的令牌调用点仍由前端接线，后端没有修改已交接的 `MainWindow.xaml.cs`。

## 1.51.14 · 2026-11-28

### 复核修复：ctl 通道 R1-R3、R5

- restore 恢复包继续排除会被 root 读取的配置文件，运行时权限统一由 `60-grayrouter.conf` 的 tmpfiles 模板创建，目录为 `0750`，面板账号主组可写文件为 `0660`。
- 看门狗、设备管理器安装脚本和面板遥控安装器不再通过 `chmod 666/777` 补建 `/run/grayrouter`，统一使用同一份 tmpfiles 模板。面板嵌入资源改为引用仓库的 `60-grayrouter.conf`，删除重复模板。
- ctl 的 `valid_iface_list` 改为数组读取并逐项校验，避免未引用展开造成 glob 绕过。
- `tools/test-ctl-validate.sh` 增加全仓危险权限扫描并覆盖上述路径。静态校验 39/39 通过，脚本 `bash -n` 通过，`dotnet build` 0 错误，`dotnet test` 7/7 通过。构建仍报告既有 NU1903 与编译警告，SSH.NET 未升级。

## 1.51.13 · 2026-11-28

### 安全加固：ctl 请求通道 A1-A6

- 请求文件改为 root:面板账号主组、`0660`，`/run/grayrouter` 与结果目录改为 `0750`，安装脚本同步设置权限。
- 请求 `rid` 限制为 `^[A-Za-z0-9_-]{1,40}$`，结果使用受保护目录、临时文件和原子替换，避免路径穿越与符号链接写入。
- `restore-file` 拒绝 `..`/重复斜杠路径，恢复包拒绝链接成员并排除 `etc-grayrouter/ctl.conf`，ctl 配置改为只解析并校验 `GR_USER` 一行。
- `wanfail-set` 在 ctl 和脚本两层校验网口、IPv4、数字参数，配置写入使用 shell 安全转义。
- 面板安装改为嵌入并上传仓库唯一的 `Ubuntuflie/bin/grayrouter-ctl.sh`，移除 C# 内嵌旧副本，避免加固回退。
- ctl 队列每轮重置 `ARGS`、`DEVCAP`、`SCRIPT`，并补齐 `limit-set`、`roles-set`、`drift-check` 参数校验。
- 新增 `tools/test-ctl-validate.sh`，覆盖 A1-A6 及拒绝/放行假输入。

## 1.51.12 · 2026-11-23

### 修复：点「一键分流」界面冻结 8-15 秒

根因：`OnApplySplitRoute` 标了 `async void`，但内部 20+ 次外部命令（netsh / PowerShell / route）都是同步的 `Process.Start + WaitForExit`，全跑在 UI 线程上。

改动 8 处：

| # | 改动 | 解决 |
|---|---|---|
| 1 | `UiFeedback.Toast` 加 `Dispatcher.CheckAccess()` 检查，后台线程调时 `BeginInvoke` 切回 UI | 后台线程建控件会抛 `InvalidOperationException` |
| 2 | 分流执行体提取成 `ExecuteSplitSteps()`（154 行），主流程 `await Task.Run(...)` | 界面不再冻结 |
| 3 | `OnResetRoutes` 的 `RestoreFromState(st)` 同样包 `Task.Run` | 恢复也不冻结 |
| 4 | `RefreshRoutesAsync` 的 `ReadNicMetrics()` 包 `Task.Run` | 刷新时不再卡 100-300ms |
| 5 | **防重入**：`Interlocked.CompareExchange` + `try/finally` 包住整个方法体 | 连点两次会并发跑两个 Task.Run 互相踩 |
| 6 | **`RollbackSplit` 包 `Task.Run`** | 验证门失败时的回滚也要 8 秒+，同步调一样冻结 |
| 7 | **`RunTool` / `RunToolOk` 改成并行读 stdout/stderr + 超时 Kill** | 原来先读完 stdout 再读 stderr，stderr 写满 4KB 管道缓冲会让子进程卡死 → `ReadToEnd` 永久阻塞 |
| 8 | 分流和恢复**共用一把 `_netBusy` 锁** | 原来各用一把，先点分流再点恢复会交叉并行 |

第 5-8 项是 AI 审查（qwen3.8-27b）抓出来的——第 6/7/8 项都是「只修了成功路径、漏了失败路径」这类问题。

### 已知结构问题（未改）

- `MainWindow.xaml.cs` 7536 行，UI 与业务逻辑混在一起，没有 MVVM 分层
- 要根治「逻辑跑 UI 线程」这类问题，需要把业务逻辑从 code-behind 抽出去

---

## 1.51.11 · 2026-11-15

### 安全修复

- **面板命令通道的本地提权 / RCE**（`grayrouter-ctl.sh:138`）：`snapshot-restore` 的快照名未做字符校验（同组的 `snapshot-restore-soft` 有校验，这条漏了）。请求文件是 666 权限、任何本地用户可写，名字里带 `/` 会被当成任意路径传给 `grayrouter-snapshot.sh`，那里以 root 跑 `tar -xzf -C /` —— 等于本地用户可在 `/tmp` 放恶意 tar 包触发 root 任意文件写入。修：补同款正则校验（`^[A-Za-z0-9_.+-]+$`），非法名直接拒绝并记日志

### 修复

- **`ip_forward` 被覆盖导致 NAT 失效**（`grayrouter-opt.sh:37` ↔ `install.sh:363`）：两个脚本都用 `>` 写同一个 `/etc/sysctl.d/99-grayrouter.conf`，install 写 `ip_forward=1`、opt 写 `bbr/fq`，后跑的赢。opt 在 install 之后跑，重启加载 sysctl 时 `ip_forward=0`，NAT 直接失效、内网设备上不了网。修：两边都改成**合并写 + 原子替换**（先读现有内容、缺哪条补哪条，写 `.tmp` 再 `mv`）
- **部署失败检测不到**（`SshDeploy.cs`）：SSH 命令尾接 `echo __GRC=$?` 会让 `ExitStatus` 恒为 echo 的 0，`install.sh` 真失败也被当成成功。修：从输出里正则解析 `__GRC=N` 拿真实退出码
- **文件上传无超时，连接僵死会永久卡住**（`SshDeploy.cs`）：`sftp.UploadFile` 没有整体超时，`ct` 只在进度回调里检查，卡住时回调不触发 → 部署界面永远转圈。修：超时路径 `CancelAsync` 后 `await` 后台任务收尾（顺带消除 Dispose 竞态）
- **重连时 SshClient 泄漏**（`SshDeploy.cs`）：`Connect()` 里连接抛异常时实例没释放，重连每 4 秒重试、最长 180 秒会累积几十个泄漏实例。修：try/catch 内先 Dispose 再抛
- **RemoteDir 未转义拼 shell**（`SshDeploy.cs`）：`rm -rf` / `find` 直接拼 `o.RemoteDir`，路径含特殊字符会破坏命令（SSID/密码已走 `Q()` 转义，这个漏了）。修：同样过 `Q()`
- **状态采集的静态字段写竞争**（`StatusGather.cs`）：`LastWatchMode` / `LastMode` 是公开静态可变字段，面板有 15s / 30s 多个 `DispatcherTimer` 可能并发调 `CollectAsync`。修：改成属性 + 锁

### 改进

- **4 个脚本补上 `set -uo pipefail`**：`grayrouter-traffic.sh`、`grayrouter-usage.sh`、`netpanel-info.sh`、`switch-5g.sh`（原来只有 shebang，命令失败会静默继续）。现在 48/48 个脚本都有错误保护

### 已知遗留（未在本版修复）

- `grayrouter-restore-scripts.sh:112` 的 `tar -P` 直接解到 `/`，没有成员白名单校验（`grayrouter-configbackup.sh` 有）
- `grayrouter-configbackup.sh:316` 的 restore 无锁，两次并发会撞同一秒级的 `pre-restore-$TS` 名字
- `install.sh:337` 的 `config.env` 里 SSID 未加引号，热点名含空格时会被截断
- SSH.NET 依赖 2025.1.0 有 2 个已知 CVE（`CVE-2026-48798` / `CVE-2026-85756`，修复版 2026.0.0）。我们只用 `SshClient` + `SftpClient.UploadFile`，不触发 `ScpClient` 那个漏洞点，暂不升级

---

## 1.51.10 · 2026-11-15

### 修复（多网卡分流 · 第二轮 AI 审查 + 自查）

- **连续分流会把「半分流态」当成新基线**（基线污染）：上一轮恢复没成功时 json 还在，再点分流会把当前（半分流）状态采集为新基线并覆盖 json，原始基线永久丢失，且错误会逐轮累积。修法：分流前检查 json 是否已存在，存在则弹窗警告并要求先恢复（用户可强制忽略，会记日志）
- **验证门⑥ 只测一次，容易误判回滚**：分流刚做完时路由收敛和 DNS 缓存刷新都需要时间，单次测量会把「还没缓过来」判成失败，白白触发回滚。修法：改成重试 3 次（间隔 800ms，最多多花 2.4 秒），先测 TCP 再验 DNS

### 修复（多网卡分流 · 实测抓出来的）

- **跃点数无法恢复「默认」**（用户报的）：点「恢复自动」后 `InterfaceMetric` 数值回来了，但 `AutomaticMetric` 一直停在 `Disabled`。根因是两处：
  1. `OnResetRoutes` 里是一份**独立的内联实现**，只执行 `netsh ... metric=原值`，从不碰 `AutomaticMetric`；真正修好的逻辑在 `RestoreFromState()` 里，而只有「验证门失败自动回滚」才调它
  2. 采集 `AutomaticMetric` 用 `Equals("Enabled")`，PowerShell 输出经 GBK 解码可能带 BOM/乱码前缀 → 恒 false → 存成「手动」→ 恢复走 `netsh` 分支

  修法：恢复路径统一到 `RestoreFromState()`（一份实现）；采集改**黑名单判断**（只认 `Disabled`，其余当自动）+ 打日志记录原始值；恢复后两种状态都回读验证
  
  实测：恢复后 `WLAN metric=50 / AutomaticMetric=Enabled` ✅

- **选反了不报错**：分流只校验「外网卡有没有网关」，但内网卡（连软路由）也有网关，选反了照样执行、验证门还全过。新增 `CanReachInternetVia()`：加临时主机路由强制走目标网卡 → 测公网 → 删路由（`Socket.Bind` 只约束源地址、不约束出接口，双默认路由下不可靠）；选反直接拒绝并提示该选哪块

- **L2 快照回放失败不降级**：`netsh -f` 失败后直接 return，错的 metric 留在系统里。改为失败时自动执行 `SoftResetNetwork()` 并**如实报告**（不再无条件宣布成功）

- **`SoftResetNetwork` 删路由会连带删掉 On-link 直连**：原来 `route delete x.x.x.0 mask 255.255.255.0` 不带网关，会把 Windows 的直连路由一起删掉 → 内网失联（这个坑踩过一次）。改成只删「带网关那条」，删完调 `EnsureOnLinkRoute` 补回

- **兜底逻辑在缓存为空时空转**：`_routeNicsCache` 只在点「刷新」后才有值，启动面板直接点恢复时所有兜底循环都不执行。新增 `GetAllNics()` 实时枚举 + `NicsForFallback()`

- **恢复失败也删状态文件**：失败后失去精确重试依据。改为 `fails.Count == 0` 才删，失败保留并记日志

- **恢复与守卫任务有竞争窗口**：先恢复再删守卫任务，守卫可能在恢复中途把 DNS 改回去。改为先删守卫再恢复

- **无原值时宽清理**：状态文件丢了的情况下，原来会遍历所有网卡去「启用 IPv6 / NetBIOS=0 / DNS 交回 DHCP」，会连无关网卡一起改。改为只做安全的最小重置（metric/DNS/路由），IPv6/NetBIOS 交给独立的「一键恢复网络.bat」

### 新增

- **六道验证门**：①默认路由收敛 ②网段路由挂对接口（`Get-NetRoute` 精确匹配）③内网可达（TCP22→80→ARP）④DNS 指向外网 ⑤IPv6/NetBIOS 已关 ⑥**外网仍能上（DNS 解析 + 直连）**——前五道全在保内网，第六道补上「内网全对但外网挂了」
- **三级恢复**：`routediv.json` 精确还原 → `netsh -f` 快照回放 → `SoftResetNetwork` 基础重置
- **独立救援工具** `一键恢复网络.bat` + `恢复网络默认.ps1`：不依赖面板和状态文件，全量重置 + 重启网卡
- **DNS 防泄漏守卫任务** `NetPanel-DnsLeakGuard`：登录时修正内网 DNS、巡检内网默认路由；状态文件不存在时自删，不留孤儿

### 变更

- 验证门说明合并：原「五道验证门」+「第六道」两条记录合并为完整六道门描述

### 已知问题（未在本版修复）

- 点「一键分流」时 UI 冻结 8-15 秒（20+ 次外部命令同步跑在 UI 线程）
- `mask` 硬编码 `255.255.255.0`，内网非 /24 时会算错网段
- 选反检测在「软路由已认证校园网」时无法区分内外网（两块都能出公网，属环境特性）
- `IgnoreDefaultRoutes` 实测不适用（不删已有默认路由 + 设了之后外网不通），继续用现有方案
- 长期方向：网络操作从 `Process.Start` 调 netsh/PowerShell 迁移到 CIM 直调（`MSFT_NetIPInterface` 等），根治编码/退出码/引号转义问题


---

## 1.51.9 · 2026-11-08

### 修复
- **ctl 命令静默丢失（根因）**：面板把命令写进单文件 `/run/grayrouter/request`，后写覆盖前写；且 ctl.service 忙碌时 systemd `.path` 不再触发——两条叠加导致命令彻底丢失（「导出配置备份」一直转圈就是这么来的）。改为队列化：`mv` 原子抢占、处理完循环检查新请求、`flock` 防双实例、`mv` 后立即重建空 request(666) 保证写者可用；崩溃残留的高危命令（还原/重启/切模式/改角色）不自动重放
- **配置审计静默失败 7 天**：审计仓库属主是普通用户、timer 却以 root 运行，被 git 的 dubious ownership 拒绝；脚本 `set -uo pipefail` 无 `-e`，失败被吞后仍写「成功」日志。修复：仓库属主统一 root:root(700)、每步显式检查、提交前后计数断言、心跳文件 + `verify` 子命令、systemd `OnFailure` 告警
- **面板「导出配置备份」失效**：原调用 `~/grayrouter-backup.sh`（该脚本已不存在），改走 ctl 通道调新备份脚本
- **面板 SQM 统计挤占命令通道**：每 2 秒一次 `sqm-stats` 把通道占满，改为 ssh 直读（`sqm stats` 不需要 root）

### 新增
- **配置备份/还原**（`grayrouter-configbackup.sh`）：白名单全量快照（tar + manifest + 标准 sha256 清单），`save/list/verify/restore/export` 五个命令；还原前自动存 pre-restore 还原点、两阶段提交（先写 `.tmp` 再原子 mv）、路径穿越校验、保留最近 10 份
- **日志轮转**：`/etc/logrotate.d/grayrouter`（1MB 或每周，留 4 份压缩，copytruncate）
- **审计无变化日志**：每小时都留一行 `run: 无变化`，日志不再看起来像停摆

### 改进
- **面板多网卡分流：六道验证门 + 自动回滚**：①默认路由收敛 ②网段路由挂对接口（Get-NetRoute 精确匹配）③内网可达（TCP22→80→ARP）④DNS 指向外网 ⑤IPv6/NetBIOS 已关 ⑥**外网仍能上（DNS 解析 + 直连，避免「内网全对但外网挂了」）**；任一失败立即按状态文件回滚；状态文件用网卡 GUID 而非会漂移的接口索引
- **多网卡分流：回滚与恢复收编**：抽出 RestoreFromState()，RollbackSplit 直接调它，不再有两份还原实现
- **多网卡分流：守卫任务巡默认路由**：DHCP 续租会把内网默认路由带回，登录任务每次清理
- **多网卡分流：计划任务自愈**：状态文件不存在时任务自删
- **多网卡分流：三级恢复**：routediv.json 精确还原 → netsh dump 快照回放 → 面板基础重置；另附独立工具 `一键恢复网络.bat`（不依赖面板）
- **面板多网卡路由增加 DNS 防泄漏**：外网走热点、内网走网线时，把内网网卡的 DNS 指到外网网卡，域名解析不再经校园网；配套计划任务 `NetPanel-DnsLeakGuard` 登录时自动修正；「恢复自动」会还原原 DNS
- 面板状态页刷新 60 秒 → 15 秒
- ctl 命令失败自动换新 id 重试（最多 3 次），配合队列化双保险
- `.gitignore` 排除编译产物 `Windowsfile/publish*/`

### 部署注意
- 本版 ctl 需要 root 安装：`install -m 755 bin/grayrouter-ctl.sh /usr/local/bin/`
- 备份脚本需同时安装 `grayrouter-configbackup.sh`，否则 ctl 的 backup-* 命令会提示找不到脚本

## 1.51.8 · 2026-11-02

### 新增
- **WiFi 名称自定义**（「无线」页）：SSID 从只读改为可编辑。输入框实时显示 UTF-8 字节数（802.11 标准上限 32 字节，一个汉字算 3 字节），保存后远端改 NetworkManager 配置、重启 AP、读回验证；面板走有线，不受 WiFi 重启影响
- **日志页级别徽章**：纯文本改为 INFO / WARN / ERROR 彩色徽章列表。日志文件本身不带级别字段，展示层按关键字推断，**不改写入格式**
- **导航栏品牌区 + 底部状态卡**（照设计图）：Logo + NetPanel + 副标题，底部「NetPanel 运行中 / 版本号」
- **关于页双列布局**：`WrapPanel` + `ItemWidth`，窗口变窄自动退回单列
- **流量页实时速率胶囊 KPI**

### 改进
- **组件库**：`App.xaml` 新增 8 个通用样式（`CardBorder` / `CardTitle` / `CardTitleText` / `TableHeadText` / `TableRowLine` / `StatValue` / `StatLabel` / `PageHeaderIcon` / `CardAccent`），改一次样式全站生效
- **37 处卡片统一**为白底 + 圆角 16 + 细边框 #E6EDF7。`CardBorder` 不设 Margin/Padding，各卡片保留原间距，**布局零位移**
- **11 处卡片标题加蓝色竖线**（系统页 7 处、网卡页 4 处），网卡页补「线路状态」标题
- 卡片圆角 10 → 16，内边距 18,14，标题图标 34px，统计数值 18px

### 修复
- **日志页打开即无响应（严重）**：列表一次实例化 3800+ 行。根因是页面内容被包在导航模板的 `ScrollViewer` 里，ListBox 拿不到有限高度，**WPF 虚拟化失效**。实测内存 345 MB、UI 卡死。改为只渲染最近 300 行（做法同 Windows 事件查看器限制条数），内存降到 227 MB、响应正常，信息栏提示省略行数
- **改 WiFi 名会连带断有线**：远端脚本原用 `nmcli con down`，会让 NetworkManager 重排整卡网络，有线一起失联；连续操作还会因时序问题失败。改为只 `modify` + `con up` + 轮询 20 秒验证；**失败不再自动回滚**（回滚要多断一次，伤害更大），只报告并给出改回命令
- **底部状态卡显示误导**：硬编码「系统运行正常」在远端离线时照样显示绿点，改为中性的「NetPanel 运行中」

### 校验
见发布资产 digest。

## 1.51.7 · 2026-11-02

### 新增
- **状态页顶部总览仪表盘**（参考 pfSense Dashboard widget / iKuai 系统概况）：一屏看全 9 个关键指标——外网认证、软路由连接、CPU 负载、远端内存、在线客户端、并发连接、磁盘、已运行时长、网关延迟
- **网关延迟**：每次刷新对远端网关做一次 ICMP 探测，显示 RTT（不通时标红）
- **加载动画**：`Controls/Spinner` 接入智能队列状态读取，加载时转圈、结束后收起（异常也会收起）

### 说明
- 总览数据全部复用现有远端采集（`StatusGather` 的 `kvInfo`），**不增加额外 SSH 请求**（网关延迟是唯一新增的一次本机 ping）
- 卡片用 `WrapPanel` 排列，窗口变窄自动换行

### 校验
见发布资产 digest。

## 1.51.6 · 2026-11-01

### 修复
- **6 个页面无法滚动**：校园网 / 设备 / 流量 / 测速 / 连接 / 日志 的内容超出窗口后被裁掉，下半部分按钮**永远点不到**。在导航内容区统一包一层滚动容器，一次修复全部页面（以后新增页面也自动带滚动）
- **窗口变窄时按钮被裁**：11 处横向按钮行改为**自动换行**（WrapPanel），放不下就换行，不会消失
- **表格在窄窗口溢出**：多网卡路由表格列宽由固定像素（170/150/150/70）改为**弹性星号 + 最小宽度**

### 改进
- **左侧导航完整可见**：导航项高度 46px → **30px**，最小窗口 1120×640 也能容纳全部 15 项，不再依赖滚动
- **导航分组重名**：分组「系统」改为 **「维护」**，避免与页面「系统」混淆
- **按钮尺寸统一**：高度五种混用（24/26/28/30/32）→ **全部 30px**；图标与文字间距六种 → **统一 6px**

### 参考
响应式布局按微软官方「响应式设计技术」的**「重新排列」**方案实现（小窗换行、大窗横排）。

### 校验
见发布资产 digest。

## 1.51.5 · 2026-11-01

### 新增
- **面板「多网卡路由」卡片**（网卡页）：列出网卡 / IP / 默认网关 / 跃点数 / 状态，一键实现「外网走热点、内网走网线」分流
- 分流前的原跃点数写入 `data\routediv.json`，「恢复自动」按记录**精确还原**（不是简单设回 automatic）
- 新增「备份与恢复」卡片（系统页）：导出配置备份 / 恢复配置 / 检查配置漂移 / 快照对比

### 改进（界面信息架构：按「作用对象」分区）
- 「其他」页更名 **「关于」**，只保留面板自身信息（版本 / 路径 / 运行环境 / 项目地址）
- **内存优化** → 状态页**左栏（本机区）**；**版本更新** → 关于页；**自动备份** → 系统页
- 左侧导航新增 **「系统」分组**（日志 / 系统），不再散在末尾
- 系统页副标题标为「远端软路由 · …」，关于页标为「面板自身 · …」——明确每页改的是谁

### 修复
- **窗口变矮时左侧导航底部项被裁掉、点不到**：`NavTabControl` 模板里给 `TabPanel` 加 `ScrollViewer`，导航现在可滚动
- **`--page=sys` 启动参数无效**：补上系统页英文别名（原来只能传中文）

### 校验
见发布资产 digest。

## 1.51.4 · 2026-11-01

### 修复
- **审计仓库属主错误**：`/var/lib/grayrouter/etcsnap` 由 root 拥有，普通用户 `git log` 报 dubious ownership。`audit init` 后把属主交还 `$SUDO_USER` 并写入 `safe.directory`
- **多余的跨段 nft 表**：`forward` 策略为 `accept` 时本来就能互通，`lan-usb.sh rules` 不再建 `gray_lan2`，并清掉旧表
- **`opt-backup` 无限增长**：每次开机 `apply` 新增一份，现在只保留最近 2 份

### 校验
包内 `SHA256SUMS` 为逐文件哈希；`Ubuntuflie/SHA256SUMS` 为 zip + exe 哈希。

## 1.51.3 · 2026-10-31

### 修复（安装器，仅影响新装机器）
- **`grayrouter-limit.service` 路径写死**：ExecStart 硬编码 `/usr/local/bin/grayrouter-limit.sh`，而安装器把脚本装到 `/opt/grayrouter/bin`，新机器限速单元起不来。现在跟随 `$GR_OPT` 并带兜底
- **安装器只装 4 个单元**：新增 `install-extras.sh` + `etc/units/` 15 个模板，补齐 sqm / opt / audit / devices / lan2 / watch / traffic / beacon / wanfail / usbnet@
- **122 处硬编码 `/usr/local/bin`**：`install.sh` 安装后建符号链接指向 `/opt/grayrouter/bin`，两种布局通用；`uninstall.sh` 同步清理链接
- **包内 `SHA256SUMS` 是旧的**（指向上一版 zip，用户校验必然失败）：改为列出包内每个文件的哈希

### 校验
包内 `SHA256SUMS` 为逐文件哈希；仓库里的 `Ubuntuflie/SHA256SUMS` 为 zip + exe 哈希。

## 1.51.2 · 2026-10-31

### 修复
- **AP 频段重启后回落到 2.4G**：Ubuntu 26.04 的 AP 连接由 netplan 在 `/run` 下重建，`nmcli con modify` 的改动不持久。现在 `set-band.sh` 成功后写 `/etc/grayrouter/band.env`，并由 `grayrouter-band.service` 在开机后补一次；起不来自动回退 2.4G 并改写 env（对齐 OpenWrt auto-fallback）
- **仓库缺 `grayrouter-audit.sh`**：此前只在实机上，新装用户执行安装会失败，已补入
- **审计不记录频段**：新增 `ap-band.txt`（只含 SSID/band/channel，不含密码），频段被改可追溯
- **`install.sh` 少装 `grayrouter-band.service`**：已补，新装机器自带

### 校验
见 `SHA256SUMS`。

# 更新日志

版本号规则照 Minecraft 那套：**主.次**，新功能就把次版本 +1（1.35 → 1.36 → 1.37），同一个版本只修 bug 才加补丁位（1.36.1、1.36.2）。不跳号、不写多余的 `.0`。

安装包跟着面板号走：`GrayRouter-1.35.zip` 配面板 1.35，一眼对得上。

---

## 1.51.1 · 2026-10-31

新功能
- **实时负载卡**（系统页）：CPU / 内存双线曲线，3 秒一采样、只看最近 3 分钟，离开页面立刻停（单条 SSH 长连接，不额外占带宽）
- **快照软回滚**：快照对比窗口新增「回滚到 A」，先自动存 `pre-restore`，恢复时不重启 NetworkManager（不断网）
- **系统调优卡**（系统页）：只读显示 BBR / fq / 日志限额与占用 / DNS 缓存 / AP 频段 / 开机自愈状态；支持「重新应用」「撤销」（免 sudo，走遥控通道）
- **「系统」页（第 12 栏）**：服务表（grayrouter-* / ssh / NetworkManager / docker，单个重启，二次确认）、电源（重启网络 / 重启设备 / 关机）、系统更新（只检查不安装，标注是否含内核）、进程 Top5
- **变更守卫（commit-confirm）**：切模式前自动布防，120 秒内不点「保留」→ 远端自动回滚；面板弹出倒计时确认窗
- **配置审计**：`/etc/grayrouter`、`sysctl.d`、`journald.conf.d`、`dnsmasq-shared.d`、`cron.d` 每小时快照进本地 git（`/var/lib/grayrouter/etcsnap`），可查「谁在什么时候删了什么」

稳定性
- BBR / fq / 日志限额 / DNS 缓存 / 5G 频段 全部改为 `grayrouter-opt.service`（oneshot，开机幂等），重启不再丢
- DNS 生效改用 `nmcli general reload dns-rc`，不再重启 NetworkManager（不断链接）
- 诊断改为并发 + 网关 6 包 + 可取消 + 非模态，修掉「程序卡死 / 丢包 33%」误判

修复
- ToolTip 深底深字看不见（全局 TextBlock 样式覆盖了气泡内文字颜色）
- 重启后优化配置消失、无线回落到 2.4G
- 流量页空状态把 TextBlock 插进 DataGrid 导致 `ItemsSource` 异常
- 设备名统一走 `DisplayName()`，无信息量名字退回 IP

---

## 1.51.0 · 2026-10-30

界面全面重做（本次主线）
- 控件全部自绘：按钮 / 输入框 / 下拉框 / 复选框 / 表格表头 / 滚动条 / 提示框，去掉系统默认 Win10 外观
- 按钮统一三级：Primary / Secondary / Danger；尺寸收敛为 32 / 26 两档；禁用态改灰底灰字（原来半透明看不清）
- 图标改用 **Lucide（ISC 许可，可商用）**：62 个图标 × 4 色 × 24/32px = 496 张，导航、按钮、代码生成控件共用一套
- 卡片统一 10px 圆角 + 中性描边；键盘焦点环可见
- 新增**实时流量曲线**（近 2 分钟，下行/上行双线，纵轴自动取整），只在本页采样，离页即停
- 新增 **Toast 提示**（右下角，3 秒消失）与按钮**忙碌转圈**
- 设备列表为空时显示引导空状态

功能
- 静态 IP 租约：同网段校验、异段提示、一键清空
- 配置备份导出、恢复（白名单校验 + 恢复前自动备份 + 属主校正）
- 配置漂移检测、快照对比（逐文件 md5，输出新增/改动/删除）
- 设备上下线事件（写 `events.csv`，不弹窗）、流量日/月统计
- 诊断增强：traceroute（ICMP 被吞时自动走 TCP 443）、路径 MTU（按 TLS 握手交叉验证）
- 智能队列（cake）状态查询与实时读数

修复
- 图标放子目录不被打包 → 改扁平命名 `ui_*.png`
- `grayrouter-ctl.path` 2 秒轮询触发 systemd 启动频率上限 → `StartLimitIntervalSec=0`
- `sqm stats` 在 `set -u` 下 `WAN` 未绑定变量
- 快照 diff 的 `trap` 引用函数内 `local` 变量 → 改全局
- 备份脚本 `$HOME` 为空、备份目录不存在 → 兜底查找 + 自动建目录
- 恢复后 `/etc/grayrouter` 属主被改成普通用户 → 强制 `root:root` + `644`
- 设备页空状态一直不显示 → 三条绑定路径统一更新
- 按钮样式名存实亡（103 处硬编码颜色）→ 全部走样式类

---

## 1.50.1 · 2026-10-30

- **修复 rtw88 假在线**（手机搜不到 `Gray-Router`，系统里接口仍是 up）：内核日志刷 `error beacon valid` / `failed to download drv rsvd page` 后信标不再广播。新增 `/etc/modprobe.d/rtw88-stable.conf`（`rtw88_pci disable_aspm=1`、`rtw88_core disable_lps_deep=1`），NetworkManager 无线省电 `3 → 2`
- 新增 **信标自愈** `grayrouter-beacon.timer`：5 分钟一检；双判据（10 分钟内 ≥20 次 beacon 错误 / ≥1 次 rsvd page 失败，**且** 15 分钟无客户端、24 小时内有连接记录）才动手；两级动作（`nmcli down/up` → 重载 `rtw88_8821ce`）；1 小时最多自愈 1 次
- 新增 **开机自动恢复软路由** `grayrouter-boot.service`：读 `/etc/grayrouter/boot-mode`，只有 `router` 才拉 WAN/NAT/TTL；`router-up.sh` 写 `router`、`router-down.sh` 写 `hotspot`，热点模式下开机什么都不做，不会偷认证
- 状态页重构为三段式（总览 / 线路 / 折叠网卡明细）：只读 `netsh wlan show interfaces` 的当前连接，不再把保存过的配置当 SSID；`State` 中文化；APIPA 显示「未获取到 IP（169.254.x.x）」；删除【判定】组和公网出口/WAN IP/LAN IP 等 4 处重复
- 流量页同一设备重复：ARP 查不到 MAC 时存成 `ip:192.168.50.100` 导致 7 行 4 台 → 面板先按 IP 补 MAC 再按 MAC 合并（流量相加、在线取或、时间取最新）；远端 `grayrouter-traffic.py` 同步合并
- 校园网页在非校园网 WAN（CPE / 手机热点）下：新增 1 秒只读预检（出口是否属 `10.149/16`、`10.150/16`），不满足时登录直接提示、**不跑 bitsrun、不写 Config.yaml**；注销不发签名请求；查状态显示「当前出口不是校园网，认证不适用」

## 1.50 · 2026-10-27

- 设备页新增 **实时 ↑/↓**：每 3 秒取一次 nft 计数差值折成速率；只在设备页可见且窗口在前台时跑，失焦/最小化立即停，进页面预热两次采样 1.2 秒内出数
- 刷新策略统一：状态页 60 秒改为「仅本页可见时刷新」；所有远端轮询加**失败退避**（连续失败翻倍，上限 5 分钟，成功立刻回落）
- 设备枚举跨网段：`ip neigh` + DHCP 租约 + `iw station dump` 三源合并、按 MAC 去重，LAN 口从 NetworkManager shared 连接自动推导（加网口不用改代码）
- 每设备流量改用 **nft 动态集合计数**（`table inet gray_acct`），有线无线一起算；网段不变不重建，累计不会被安装清零
- 遥控结果按请求 ID 分文件（`/run/grayrouter/res/<id>.json`），轮询与手动命令不再互相覆盖
- 设备表列宽自适应：名称列星号，可用宽度 <1000px 自动隐藏「延迟」列；窗口最小宽 1120
- 全站配色统一（`#2D8CFF` / `#00B894` / `#FF4D4F` / `#8A99B8`），圆角 10
- 网卡断开时 IP/网关显示「上次 …」，不再误以为还连着
- 修复状态页「无线」行显示成 USB 有线 LAN 地址（`iw dev` 输出带制表符导致识别失败）；「客户端」改显示台数
- RTL8153 USB 网卡加 udev 规则禁用自动挂起，安装脚本自动安装

## 1.48.1 · 2026-10-27

- 网卡页布局修复：行高 `*` 从「网口角色」挪到「网卡列表」，消除中间约 250px 空白，无线/以太网卡片不再被挤到页面底部
- 三个下拉宽度 130/130/150 → 200，长网卡名不再截断
- 去掉同页重名按钮：网口角色的「恢复自动」→「自动识别」，多 WAN 的「恢复自动」→「恢复系统路由」，静态兜底的「保存」→「保存网段」
- 网卡页 6 个按钮补 ToolTip，点之前就知道会做什么

## 1.48 · 2026-10-27

- 「切到所选」切到**校园网那条**（地址属于 `10.149.x`）时自动跑一次认证；切手机 USB / 其他 WAN 不认证
- 多 WAN 候选列表带地址段（`wanfail get` 第 4 字段），面板据此判断线路类型
- 新增 `grayrouter-auth.sh` + 白名单 `auth-now`
- 安装包内不再包含任何个人路径（`grayrouter-ctl.sh` 全用 `$HOMEDIR`）

## 1.47.1 · 2026-10-27

- `wanfail get` 补输出 `STATIC_IP` / `STATIC_GW`（面板回填）
- 面板「静态兜底」输入框无值时用默认 `192.168.42.100 / .129` 占位

## 1.47 · 2026-10-27

- 网卡页「多 WAN」卡片新增第三行：**立即激活 USB 网卡**、**静态兜底 IP / 网关可改**、保存
- 静态兜底参数不再写死（`wanfail-set staticip / staticgw`），面板可直接改
- 新增 `grayrouter-usbnet-now.sh` + 白名单 `usbnet-now`：不依赖 udev，点一下就立刻激活

## 1.46 · 2026-10-27

**兜底恢复（一键救网）**
- 新增 `grayrouter-rescue.sh`：关自动切换 → 清临时默认路由 → 主 WAN 没路由就重连 → 主 WAN 没 IP 就拉起并等地址 → 校园网重新认证 → 自检
- 面板状态页右上角新增红色「恢复上网」按钮（二次确认）
- 遥控白名单新增 `rescue`

**手机 USB 共享自动上线**
- 定时器每 15 秒检查 `enx*` / `usb*` / `rndis*` / `wwan*`：没 IP 就自动建连接要地址
- 连接固定 `ipv4.never-default=yes` + `route-metric 700` —— **永不抢默认路由**（之前手动 `nmcli device connect` 会把全网搞断就出在这）
- DHCP 连续 3 次拿不到 → 自动试静态 `192.168.42.100/24` 网关 `.129`（安卓共享常见网段），实测可用
- udev 规则 + 模板服务一并提供（插上即触发）

**手动切换加硬校验**
- `wanfail switch <网口>` 先做一次只读探测，探不通**直接拒绝**并说明原因

**修**
- `restore_system` 之前漏清主线上残留的 `metric 50` 默认路由
- 遥控请求 ID 改毫秒 + 面板侧串行队列（1.45.1 的续）

## 1.45.1 · 2026-10-26

- 修：遥控请求 ID 原来是「秒」，同秒多个请求互相顶掉（网口角色卡片空白）→ 改毫秒 ID + 面板侧串行队列
- 改：卡片标题「双 WAN」→「多 WAN」

## 1.45 · 2026-10-26

**多 WAN 故障转移（不再写死主/备两条）**
- 自动发现所有能当出口的网口：默认路由口 → 插线有线口 → USB 网卡 / 手机共享（`usb*`/`enx*`/`rndis*`）→ 无线 STA（排除 AP 口）
- 最多同时探测 4 条；顺序即优先级
- 当前出口连续 3 次失败 → 换下一条通的；更高优先级连续 2 次恢复 → 切回去
- 面板卡片：候选列表与延迟、当前出口、最近切换、开/关、优先网口下拉、「切到所选」「恢复自动」
- 探测只读（ICMP + HTTP 204 兜底），不触发切换不动路由；日志 `/var/log/grayrouter-wanfail.log`

## 1.44 · 2026-10-26

## 1.43 · 2026-10-26

**网口角色（自动 + 手动）**
- 新增 `grayrouter-roles.sh`：`WAN_IF` = 默认路由所在网口，`LAN_IF` = AP 模式网口（没有就取 192.168.x 那个）
- 网卡页新增「网口角色」卡片：下拉可手动指定出口 / 热点网口，一键「恢复自动」
- 模式切换、热点、设备流量、看门狗、校园网默认网卡全部跟着角色走（`router-up.sh` / `router-down.sh` 的 WAN、WAN 连接名也动态取）
- 遥控白名单新增 `roles-get` / `roles-set`

**双 WAN 故障转移**
- 新增 `grayrouter-wanfail.sh` + systemd timer（15 秒一次）：主 WAN 连续 3 次探测失败 → 切备用；连续 2 次恢复 → 切回
- 探测只读：ICMP + HTTP 204 兜底（校园网网关不答 ICMP，已适配），不改路由除非真触发切换
- 支持两种备线：手机 USB 共享（`usb0` / `enx*`）、USB 无线网卡当 STA
- 网卡页新增「双 WAN 故障转移」卡片：主/备在线状态与延迟、当前出口、最近切换、开/关、手动切备用 / 切回主用
- **默认关闭**，需在面板里手动开启；日志 `/var/log/grayrouter-wanfail.log`

**遥控白名单** 新增 `wanfail-get` / `wanfail-set` / `wanfail-switch`

## 1.42 · 2026-10-26

**设备名自动补全（不用再手动扫设备页）**

- 远端新增 `dev-names`：从 NetworkManager 的 dnsmasq 租约里读「MAC → 主机名」（root 侧读，走遥控通道）
- 面板打开流量页时自动拉一次，名字缓存在 `data\devnames.json`，**离线设备也记得住**
- 租约里没有的再退回 PTR 反查（这个网络里 PTR 基本只回 `bogon`，所以只当兜底）
- 实测：电脑主机名、手机型号都能自动读到

## 1.41 · 2026-10-26

**流量图 Y 轴标出最新一小时的数值**

- 左轴除「总量 / 0」外，新增**绿色（下行）**和**蓝色（上行）**两个数值，贴在最新那组柱子的高度上，带同色小刻线
- 两个标签和顶部总量刻度撞位时，自动不画总量刻度，避免文字糊在一起
- 新增隐藏参数 `--multi`（等价 `NETPANEL_MULTI=1`，提权启动时环境变量会丢，所以留个命令行口子，方便开第二个实例自检）

## 1.40 · 2026-10-26

**流量页收口：一个刷新、占比回来、数据可导出可清空**

- **只留一个「刷新」**（右上）：本机采样 + 让远端立刻采样 + 重画图和表。表格里那个「刷新（立刻采样）」删掉
- **加回「占比」列**：该设备今日（上+下）占所有设备的百分比
- 「设备」列 170 → 210，表格占满剩余空间，设备多了直接滚
- 删掉「打开数据目录」（容易误解成本机目录），换成：
  - **「导出」**：把当前设备流量表导出成 CSV，位置自己选（默认文件名带时间）
  - **「清空历史」**：清空远端 32 天设备流量记录，二次确认默认「否」，只删流量不动黑名单
- 远端白名单新增 `traffic-reset`

## 1.39.1 · 2026-10-26

**修流量页布局空洞**

- 原来设备表卡片高度写死 200，下面留一大片空白；现在图表固定 300，设备表占满剩余空间
- 顺手清掉切行时残留的一个空 RowDefinition（它才是空白真正的来源）

## 1.39 · 2026-10-26

**流量页布局重排：一张总图 + 一张设备表**

之前页面里同时有「本机网卡每小时图」「本机网卡表」「设备流量表」，等于两套口径分开算。现在：

- 上方条形图 = **所有设备合计的每小时用量**（本机也是其中一台），数据来自软路由侧 CSV
- 下方表格 = **每台设备各自**：设备 / IP / 状态 / 今日 ↑↓ / 近 30 天 ↑↓ / 最后在线
- 撤掉「本机网卡」那张表；只有**软路由没连上**时才回退显示本机网卡数据（图下方有文字说明）
- 顶部一行汇总：今天 ↓↑、近 30 天 ↓↑、每小时采样、保留 32 天
- 远端 `traffic-summary` 新增 `hours` 字段（今天 24 个小时桶）
- 自检参数新增 `--page=traffic`（另加 `conn` / `campus` 别名）

## 1.38 · 2026-10-26

**每设备流量统计（软路由侧，保留一个月）**

- 远端 systemd timer **每小时** 读一次 `iw station dump` 的每客户端累计字节，与上次做差，写进 `/var/lib/grayrouter/traffic/YYYYMMDD.csv`
- **只读内核计数器，不发包、不经过数据面**，对网速零影响
- 保留 32 天，超期自动删；10 台设备一个月约几 MB
- 设备离线后历史保留，表格标「离线」+ 最后在线时间
- 设备重连 / AP 重启导致计数器归零时，该轮记 0，不会写负数
- 面板「流量」页新增「设备流量」表：设备 / IP / 状态 / 今日 ↑↓ / 近 30 天 ↑↓ / 最后在线
- 按钮「刷新（立刻采样）」= 让远端马上采一次再取汇总；进页自动读一次汇总，页内每 60 秒刷新汇总（不重复采样）
- 遥控白名单新增 `traffic-now` / `traffic-summary` 两条

> 采样粒度 1 小时：常连设备的累计**精确**；只连几分钟就走的设备，其最后不足一小时的那段流量会丢。

## 1.37 · 2026-10-26

**各页面自动刷新频率按需求定死**

| 页面 | 自动 | 手动 |
|---|---|---|
| 状态 | 1 分钟 | 「刷新」 |
| 校园网 | 无（登录/注销都是你点） | — |
| 网址检测 | 无 | 「开始检测」 |
| 网卡 | **无**（去掉原来 8 秒轮询） | 进页查一次 +「刷新」 |
| 设备 | 3 分钟（轻量快速扫描 + 黑名单/流量） | 「扫描」、「深度扫描」 |
| WiFi | 无 | 「扫描」 |
| 游戏延迟 | 无 | 「开始」 |
| 测速 | 无 | 「开始测速」 |
| 流量 | 1 分钟（原 15 秒） | — |
| 连接 | 3 分钟 | 「刷新」 |
| 代理检测 | 进页才测，离开即停（10 秒/60 秒） | 「检测」 |
| 日志 | 10 分钟 | 「刷新」 |
| 无线频段 | 进页 3 秒热检测，离开即停 | 「应用」 |
| 其他 / 更新 | 无 | 「检查更新」「立即更新」 |

实现方式：一个 30 秒节拍器 + 每页时间戳，**只对当前页生效**，切走就不刷，不会在后台空转。

## 1.36 · 2026-10-26

**网口全部改成自动探测（不再写死 `eno1` / `wlp2s0`）**

| 位置 | 之前 | 现在 |
|---|---|---|
| 远端采集 `netpanel-info.sh` | 整份脚本写死 `eno1` / `wlp2s0` | `WAN_IF` = 默认路由出口；`LAN_IF` = AP 模式网口 → 192.168.x 口 → 兜底；新增输出 `WAN_IF=` / `LAN_IF=` |
| 校园网网卡下拉 | 只有 `eno1`、`wlp2s0` 两个死项 | 远端实际网口 + 本机物理网卡，自动选中 WAN 口，5 分钟缓存 |
| 无线频段 / AP 页 | 取第一个 `iw` 网口 | 明确挑 `type AP` 的网口 |
| 设备流量统计 | 写死 `wlp2s0` | 自动挑 AP 口 |
| 看门狗 | `IFACE=${IFACE:-wlp2s0}` | 自动挑 AP 口（装一次 `install-devmgr.sh` 生效） |

换机器、换网卡名（`enp3s0`、`eth0`…）以后不用改代码。

## 1.35.1 · 2026-10-26

**只补文档，代码逻辑没动**

- 安装包内 `docs/说明.txt`：抬头版本号从 `1.0` 改成 `1.35`，新增「设备管理（拉黑 / 流量）」整节
- `README.md` 的功能清单里，「设备」那条补上拉黑 / 解除 / 全部解除 / 每设备流量
- 安装包重新打包（`GrayRouter-1.35.zip`，VERSION 1.35），面板内置包同步

## 1.35 · 2026-10-26

**设备管理（第一档）**

- 设备页新增「流量 ↑/↓」和「操作」两列，顶部新增「全部解除」
- 按 MAC 拉黑：nft 表 `inet gray_dev`，`forward` 与 `input` 双链丢包 —— 设备连着 WiFi 但完全没网；换 IP、重连 DHCP 都逃不掉
- 每设备流量读内核 `iw dev <AP接口> station dump` 的 `rx/tx bytes`（和 OpenWrt 同一套数据源）
- 黑名单存 `/etc/grayrouter/devices.json`，`grayrouter-devices.service` 开机恢复
- 遥控助手新增 5 条白名单命令（`dev-block` / `dev-unblock` / `dev-unblock-all` / `dev-apply` / `dev-list`），参数只认 MAC
- **没做**：限速（上传/下载）

**版本号统一**

- 版本只在 `NetPanel.csproj` 写一次，界面从程序集读，删掉 XAML 里硬编码的 `v1.29.2`
- 安装包从 `1.1.2` 改为跟随面板号：`GrayRouter-1.35.zip`

**修掉的坑**

| 现象 | 根因 |
|---|---|
| nft 表建不起来且静默失败 | `set type ether_addr` 不能带 `flags interval` |
| `chain fwd {` 语法错 | `fwd`、`in` 是 nft 保留字，不能当链名 |
| 下行流量恒 0 | `forward` 钩子上 `ether daddr` 还是路由器自己，`ip daddr` 受 NAT 时序影响 |
| 设备列表空 | `ip neigh show dev <接口>` 的输出里没有 `dev` 字段 |

---

## 1.34 · 2026-10-26（旧编号 1.34.0 ~ 1.34.9）

- 一键部署：SSH.NET 直连、内置安装包、7 步进度、9 项自检、断线自愈、演练模式
- 自更新：查 Release → 下载 → 校验大小 → 自替换 → 失败写 `update.log` 并拉起旧版
- 日志轮转：4 MB × 5 份，导出 / 剪切迁移 / 软删 / 硬删
- XAML 格式化 + 抽公共样式；`MainWindow.xaml` 从一行 79 KB 拆成可读结构
- 无线频段页、频段切换（4 层回滚 + `systemd-run` 死手保险）
- 看门狗两阶段上线、7 类诊断建议、虚拟网卡折叠、流量图时间轴

## 1.33 及更早（旧编号 1.0 ~ 1.33）

- 软路由脚本体系（拓扑 A/B/C 自动探测）、UA3F 伪装层（TTL / UA / IPID，MitM 关）
- 面板 14 个栏目：状态、校园网、网址检测、网卡、设备、WiFi、游戏延迟、测速、流量、连接、代理检测、日志、无线频段、其他
- 校园网登录/注销（srun，运营商可选，密码走 Windows DPAPI）

> 旧编号的 Release 和 tag 保持原样，不改写历史。

## R1-b/R8 安全复核 · 2026-12-04

结论为必须改。bash -n 检查 configbackup、restore、backup-paths 和 test-ctl-validate 均退出码 0。
bash tools/test-ctl-validate.sh 退出码 0，82/82 checks passed。真实导出→恢复路径、fake /usr/local/bin 符号链接入口和旧包行为均通过。
在假根额外测试含 etc-grayrouter/untrusted.pipe FIFO 的包，grayrouter-restore.sh 返回 0，FIFO 实际出现在假根中。
问题位于 Ubuntuflie/bin/grayrouter-restore.sh:251-255。成员类型检查只匹配 l/h，FIFO 等特殊成员未被拒绝。建议在解包前只允许普通文件和目录，拒绝 FIFO、设备节点及其他特殊成员。
tools/precheck.sh 未运行，该脚本固定写 /tmp/precheck.out。未连接软路由，未运行救援工具，未提交或推送，未清理 .bak。源码文件哈希在测试前后相同。
恢复点为等待源码修复成员类型校验后，重跑上述语法检查和 fake-root 回归。其余安全队列项目尚未开始。### 审核 · 2026-12-04 复核收尾（暂停）
- 复核范围：R9 dnsmasq 白名单、B4 双向限速、B5/B6/B7 脚本、B2 校园网、前端各页文件与接线、dotnet build/test。
- R9：通过（假包 5/5）。dhcp-script=、conf-file=、log-facility= 各一例被整包拒绝（rc=3，带「不合格项 文件:行」+三段式）；合法包与旧包放行（rc=0），旧包仍提示「旧备份，加固和 UA3F 需手动重设」。证据在 plan/reviews/2026-12-04-恢复复核.md。
- B4：静态通过。DeviceService.cs:141-166 校验 MAC 与值域（0 或 64–999999），发 limit-set <ip> <down> <up>；ctl.sh:301 映射到 grayrroutter-limit.sh set <ip> <down> <up>，顺序一致。注意 DeviceViewModel.cs:121 ExecuteActionAsync 仍占位，UI 未接线。
- B5/B6/B7：bash -n grayrroutter-guard.sh / install.sh / router-up.sh / router-down.sh 均 rc=0；python3 -m py_compile grayrroutter-traffic.py rc=0（Python 3.12.10）。
- 阻断：dotnet test 编译失败（EXIT=1）。NetPanel.Tests.csproj:26 引入 CampusViewModel.cs，但未链接 Services/CampusService.cs（CS0246，CampusViewModel.cs:54），测试侧假 NetworkGate（LogViewModelTests.cs:9-15）缺 RunAsync（CS0117，CampusViewModel.cs:69）。修好前 51/51 基线不成立。
- 前端：FirstRun 向导 View/VM 已出但 MainWindow 无 Host，未接线；DataMigration 仅 Service（含失败回滚 RestoreDirectoryAsync），无 MigrationView；SystemView/SystemViewModel 未交付；MainWindow.xaml 仍只有 OverviewHost/CampusHost/LogHost 三个 ContentControl。
- 口径：本机 Debug 主工程 0 错误 / 32 警告，与前端所述 17 条（2 NU1903 + 15 CS/WFO）不一致，待其固定命令后核对。
- 恢复点：① 修测试工程编译（假 NetworkGate 补 RunAsync + 链接 CampusService 或排除 CampusViewModel 默认构造）；② 等前端落盘 System/Migration 与 6 页接线后逐页补测；③ 数据迁移落盘后专测失败回滚；④ B4 等 VM 接线后测真实调用路径。
- 未提交、未推送、未连软路由、未清理 .bak。
### 审核 · 2026-12-04 收尾（暂停）
- 预检脚本复测：全量 `bash tools/precheck.sh` EXIT 0；失败路径（PATH 去掉 dotnet）EXIT 1 且如实打印真错误。旧版共用 /tmp/precheck.out 的并行互踩，已改为按 PID 的临时文件。
- rc 打包脚本只读预审：通过（未执行）。一条命令出 release-test/NetPanel-1.52.0-rc.N/；救援工具与 exe 同级；versions.json 面板 rc.N、嵌入脚本包 1.51.4；不含 bin/obj；不碰桌面旧版。
- 放行核对表：已建 plan/reviews/放行核对.md，7 条全部「未核」。
- 后端/安全：bash -n 68/68、test-ctl-validate 82/82、Debug 0 错误 17 警告；R9 假包 5/5；B4 静态通过（并记录 shell valid_kbit 无上限与 C# 999999 不一致）；B5/B6/B7 通过；救援工具无硬编码个人地址；数据迁移路径与备份回滚静态合规。
- 阻断：dotnet test 编译失败（NetPanel.Tests.csproj:26 引 CampusViewModel，缺 CampusService 与 NetworkGate.RunAsync），B2 单测无法补跑。
- 恢复点：先修测试工程编译，再补跑 B2 单测；B4 等 DeviceViewModel 接线后测真实调用；数据迁移等 MigrationView 落盘后测失败回滚；救援链 S7 待整体复核。未提交、未推送、未连软路由、未清理 .bak。

## 安全复核 · 2026-12-04 暂停点

- R1-b/R8 FIFO 特殊归档拒绝复测通过；假环境导出恢复与旧包兼容用例通过。
- B4 双向限速脚本与 ctl 参数的假环境检查通过；C# 专项行为测试未运行，完整 Debug build 被 MainWindow.xaml.cs 的 5 个错误阻断。
- B5 失败回滚处理必须改，失败仍返回 0 且删除恢复快照；T2 的 field-test.ps1 在 Windows PowerShell 5.1 解析失败，均已记录文件和行号。
- S3 候选函数三类假数据已测，主流程未测。原离线救援入口在当前工作树中删除，SSH 入口为新增替代文件。
- 恢复点和未完成项见 plan/reviews/2026-12-04-安全复核.md。未连接软路由或 SSH，未运行救援工具，未提交推送，未清理 .bak。

### 审核 · 2026-12-05 复核 / 2026-12-06 暂停收尾
- 新增 `plan/reviews/S7-救援链复核.md`：五种情形（面板崩了 / 状态文件丢了 / 软路由连不上 / 更新装坏了 / 分流改坏了）逐条给出路与文件:行；未连软路由、未在本机运行救援工具、未改源码。
- 填 `plan/reviews/放行核对.md` 7 条：按现有证据先填，全部「未核」，冻结后在 rc 构建复测改判。
- 预演证据（停写前，仅参考）：Debug 0 错误 / 19 警告、Release 0 错误 / 36 警告、`tools/test-ctl-validate.sh` 82/82、`dotnet test` 56/56（CampusViewModel 编译阻断已解除）、`bash tools/precheck.sh` EXIT 0。
- 必改 S7-必改-1：`tools/make_release.py:100-101` 把救援工具复制到发布根，而 `Windowsfile/src/Views/SystemView.xaml.cs:51-57` 找同级 `rescue/`，发布包「打开救援工具文件夹」必失败；建议复制到 `rescue/` 子目录并补一次打包冒烟。
- 如实报告 S7-如实报告-1：1.51.4 嵌入包不含 `grayrouter-rollback.sh` / `grayrouter-restore-scripts.sh`，rc.1 版本化脚本回退不成立，随 1.52.x 脚本包交付；DEPLOY §5.3/§6 与发布说明须写明。
- 中断点 / 恢复第一步：冻结后在 rc 发布构建上重跑 Debug/Release build + test-ctl + dotnet test + precheck，复核 S7-必改-1 修复并补打包冒烟，再逐条改判放行核对。本线无写到一半的文件；未提交、未推送、未连软路由、未清理 .bak。
### 审核 · 2026-12-06 预览成品交付与收工
- 预览成品交付到 D:/Users/adminzyfy/Desktop/Claudx net：1-源代码（HEAD 已提交源码 1306 文件，无 data/白名单文件/release-test）、2-GitHub（source + release，含 zip、SHA256SUMS、CHANGELOG）、3-本机使用（NetPanel.exe、versions.json、rescue/、data/ 六文件 + README、使用说明.txt）。
- rc 产物：connectinternetplan-baseline/release-test/NetPanel-1.52.0-rc.2，基于 main 提交 962fb8b；NetPanel.exe 187,612,867 字节，SHA256 E99A7DF3…99434F；versions.json panel=1.52.0-rc.2、embeddedScriptPack=1.51.4；exe ProductVersion=1.52.0-rc.2+962fb8b；rescue 5 文件；data 仅 README；无 Ubuntuflie/bin/obj。
- 冻结包 GrayRouter-1.51.4.zip 从主工作树复制，SHA256 与基线内嵌资源一致（B146D0D9…11327）。
- rc 预检与打包都在基线工作树执行，主工作树未构建；预检通过（EXIT 0）。
- Debug build（基线 962fb8b）：0 错误，全量 34 警告（含 wpftmp 重复 NU1903，增量口径 17）。
- 偏差：tools/export_layout.py 在 HEAD 962fb8b 不存在（主工作树未提交文件），为生成目录从主工作树复制到基线工作树运行，未进入交付源码（源码走 git archive HEAD）。
- 未双击运行 exe（需管理员）、未提交、未推送、未连软路由、未清理 .bak。
- 下次第一步：按 plan/reviews/放行核对.md 逐条核（冻结后）；继续待测清单 B 队列（dotnet test 编译阻断待修、B2 补跑、B4 接线后测真实调用）。

### 安全复核 · 暂停收尾（2026-12-07）

- 本轮仅收尾并运行 Debug 增量构建。dotnet build Windowsfile/src/NetPanel.csproj -c Debug --no-restore -v q 退出码 0，0 错误、2 条既有 SSH.NET NU1903 警告。未新增安全用例。
- 未完成：B4 专项 C# 行为测试、T2 的 Windows PowerShell 5.1 解析和阻断复测、S3 主流程假环境测试、M6/M7 行为测试及 S5 归档假根复测。下次先只解析 tools/field-test.ps1，再按队列继续。无进行中的源码改动。
