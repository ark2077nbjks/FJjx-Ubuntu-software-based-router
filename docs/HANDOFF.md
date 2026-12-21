# 交接记录（当前状态）

更新：2026-12-07 18:30（第五次全线暂停；R2-1 网段探测与网卡类型已落盘并通过复核；今日各线暂停点见 `docs/RESUME-GUIDE.md` 顶部）。每个里程碑后由完成者更新对应行。**各线行的日期和内容新鲜度不一，读到「截至 12-0x」要先核对，以 `docs/RESUME-GUIDE.md` 顶部的 18:25 暂停点为准。** 【2026-12-17 追加】第 9 节记录 12-16 三批整合与 12-17 测试修复；第 2 节仍为 12-07 18:30 状态。
读法：先读 `AGENTS.md`、`docs/PLAN.md` 和 `docs/RESUME-GUIDE.md`，再读 `docs/ARCHITECTURE.md` 与本文件。标「自报」的是代理自己的说法，未经独立核实。

## 0. OpenWrt Lite 适配（2026-12-20，最新 Release `openwrt-lite-v0.7.0`）

- 0.7.0 体验版（2026-12-20）：①shell 响应式导航（ViewScope.isMobileOf <600 → 底部 NavigationBar，最小窗口 520×640）；②网络信息卡接入 AP/Router 模式切换（confirmDialog，router on 180 秒回滚提示，AppState.routerOn/Off/Confirm）；③服务状态/运行状态卡可展开（AnimatedSize 250ms），基础组件 4 项逐条说明；④CPU/负载进度条化（miniBar 阈值变色）；⑤后端 `camo modules [--json]` 注册表 + 桌面端 camoModules 动态渲染分项；⑥精简重复提示与按钮。真机部署 0.7.0（camo modules 验证通过、伪装运行），宽/窄双布局截图核对。发布 `openwrt-lite-v0.7.0`。P1 规划：路由器代理模块管理、白名单式接管 OpenWrt 低风险功能。
- 窗口边缘缩放修复（0.6.12，2026-12-20）：main.dart 用 window_manager 官方 `DragToResizeArea(resizeEdgeSize: 6)` 包裹窗口内容（FlClash 同款），无边框窗口边缘可拖拽缩放、上下边双击垂直最大化。发布 `openwrt-lite-v0.6.12`（路由器端无改动）。
- 仪表盘移除快捷按钮栏（0.6.11，2026-12-20）：删去中部「组件/体检/日志/更新」玻璃快捷条，导航走侧栏。发布 `openwrt-lite-v0.6.11`。
- CLI 并入桌面端（0.6.10，2026-12-20）：核对 manage.ps1 全部 19 个 Action 均有 GUI 对应页面后，删除 `openwrt-lite/tools/`（manage.ps1、srun-setup.ps1）与电脑侧 `组件管理器.cmd`、`srun-fill.cmd`，安装包不再含 tools/；路由器端文案统一为"桌面软件 GrayRouter Desk 对应页面"（脚本无逻辑改动）。发布 `openwrt-lite-v0.6.10`。
- 仪表盘 v2（0.6.9，2026-12-20）：启动本机 FlClash v0.9.3 截图对照真实布局重排——全宽玻璃 Hero（大 IP + 84px 大圆伪装开关）、上传/下载双卡（capabilities 新增 net_iface/net_rx_bytes/net_tx_bytes，桌面端差分算速度）、伪装/深澜自动认证开关卡、内网 IP 大字卡（可复制）、存储/内存/服务/运行卡。真机部署 0.6.9 并截图核对。发布 `openwrt-lite-v0.6.9`。
- 仪表盘重排（0.6.8，2026-12-20）：概览改名「仪表盘」，overview_page 重写为 FlClash 响应式网格（4/2/1 列、7 卡：服务状态/伪装玻璃开关卡（camo status 分项解析）/网络信息/内存/存储/运行状态（CPU 差分+负载+连接数+在线设备+进程数+无温度标注）/玻璃快捷条）；capabilities 增加 gateway/dns/load/uptime/procs/conntrack/leases/stat jiffies。真机部署 0.6.8 并截图核对。发布 `openwrt-lite-v0.6.8`。
- 深澜校园网与门户检测（0.6.7，2026-12-20）：依据原项目 `CampusLogin.cs`（unicom/cmcc/telecom/空=校园网）——`srun set` 允许空 user_type，深澜页运营商加「校园网」胶囊；新增 `srun detect [--json]`（nc 探测 generate_204，3xx Location → portal_host），深澜页「自动检测门户」按钮自动填 domain。发布 `openwrt-lite-v0.6.7`；路由器端需更新。
- 桌面端自动探测路由器（0.6.6，2026-12-20）：设置页「自动探测路由器」按钮 + 显式连接失败自动探测一次；候选与 manage.ps1 一致（配置/AP/router/本机网段 .1/.2），SSH 8s 超时 + probeOs 验证，成功写回 config 并连接。analyze 0 issues、test 22 通过、release 构建成功。发布 `openwrt-lite-v0.6.6`；路由器端无改动。
- 存储/内存进度条（0.6.5，2026-12-20）：后端 capabilities 增加 overlay_used/total、mem_total 字段；前端 `GrBar`（FlClash _MemoryBar 同款）+ `_ResBarBlock` 重做概览页「存储与内存」卡（两条分段条 + 图例百分比 + 明细 + 阈值胶囊）。发布 `openwrt-lite-v0.6.5`。路由器端需更新到 0.6.5 才显示已用/总量。
- 无边框窗口（0.6.4，2026-12-20）：`window_manager 0.4.0`（固定版本，0.5+ 依赖已移除的 nativeapi 不回引）隐藏原生标题栏；顶栏标题区拖拽 + 双击最大化，右上角 `WindowCaptionButton`（最小化/最大化·还原/关闭，监听 onWindowMaximize/onWindowUnmaximize 切图标）。真机截图确认与 FlClash 同款；analyze 0 issues、test 22 通过、release 构建成功。发布 `openwrt-lite-v0.6.4`：`grayrouter-openwrt-lite-0.6.4.tar.gz` + `grayrouter-desk-0.6.4-windows-x64.zip`（+ `.sha256`）。另：路由器端已由用户于 16:14 通过 GUI 更新到 0.6.3（更新页一键，保留配置，产生 backup-install-20261220-161407）。
- 上传进度可视化（0.6.3，2026-12-20）：`uploadBytes(onProgress:)` → `PackageOps` 透传 → `AppState.busyProgress`（0..1）→ 顶栏 3px `LinearProgressIndicator(value:)` + 百分比文本；上传类操作（更新/组件安装/首次安装）为确定性进度，其余短操作保持不定进度。版本统一 `0.6.3`，内置包重建；analyze 0 issues、test 22 通过、release 构建成功。发布 `openwrt-lite-v0.6.3`：`grayrouter-openwrt-lite-0.6.3.tar.gz` + `grayrouter-desk-0.6.3-windows-x64.zip`（+ `.sha256`）。工作区清理：`xiaomi\backups` 杂项（保留 stock_2.18.67 原厂全分区备份）、`port\backups`、`skill\dist`、`_release` 0.6.2 以外全部旧包与旧说明（33 个文件）已删除。
- 页面动画与许可证合规（0.6.2，2026-12-20）：`shell.dart` 页面切换改为 `AnimatedSwitcher` + 200ms `FadeTransition`（进入 `Easing.standardDecelerate` / 退出 `Easing.standardAccelerate`），与 prism_ui `FadePageRoute` 同款；侧栏 250ms 展开/收起与组件内建动画不变。修复发布包缺少许可证的问题：`pubspec.yaml` 新增 `assets/licenses/README.md`（组件/许可/源码地址表）、两份 GPL-3.0 全文、`assets/fonts/OFL.txt` 到 `flutter.assets`，打包进二进制。版本统一 `0.6.2`（`VERSION`/脚本头/`pubspec 0.6.2+1`/`kAppVersion`），内置包重建；analyze 0 issues、test 22 通过、release 构建成功。发布 `openwrt-lite-v0.6.2`：`grayrouter-openwrt-lite-0.6.2.tar.gz` + `grayrouter-desk-0.6.2-windows-x64.zip`（+ `.sha256`）。
- 控件对齐 FlClash（0.6.1，2026-12-20）：桌面端交互控件按 FlClash 惯例统一——次要操作改用 `TonalButton`（中性 raised 胶囊，替换 `OutlinedButton`），主操作 `FilledButton.icon`（操作行包 `TonalButtonTheme(size: section)` 统一 36 高），破坏性卸载为红色 `TextButton.icon`，深澜卸载弹窗 `AlertDialog(destructive: true)` 红色按钮置末；顶栏与日志页按钮改用 `TonalButtonTheme(glass: true)` + `TonalButtonGroup` 单块玻璃胶囊图标按钮，区块刷新用 `GrGlassIconButton`（compact）；新增 `GrSwitch`（FlClash `DashboardSwitch` 52×32 包装），伪装总开关与深澜自动认证整卡可点且图标盒开启态为主色；记住密码改为标题左/`Checkbox` 右表单行；日志三标签与登录方式保持 `SegmentedControl`，运营商四选一保持 `prism_ui Chip`。版本 `0.6.1`（`VERSION`/脚本头/`pubspec 0.6.1+1`/`kAppVersion`）并重建内置包。实测：analyze 0 issues、test 22 通过、build release 成功，实际窗口核对概览/组件/深澜/设置/日志/更新页新控件。发布 `openwrt-lite-v0.6.1`：`grayrouter-openwrt-lite-0.6.1.tar.gz` + `grayrouter-desk-0.6.1-windows-x64.zip`（+ `.sha256`）。
- 桌面端液态玻璃界面（0.6.0，2026-12-20）：`openwrt-lite/desktop/` 前端整体改用 FlClash 同款 **prism_ui** 设计系统（`prism_ui ^0.1.3`，GPL-3.0，含 `liquid_glass.frag` 着色器），移除 `material_ui`/`cupertino_icons`。`main.dart` 改 `PrismApp(liquidGlass: LiquidGlassQuality.ultra)` + 种子色 `0xFF007AFF` vivid 深色 + `ViewScope`；`l10n.dart` 新增 `GrUiLocalizations`（20 条中英文案）；`glyphs.dart` 复制 FlClash v0.9.3 `AppGlyphs` 自绘图标库；`theme.dart` 改 `ColorScheme.fromSeed` + 字体回退；`widgets.dart` 重写为 `GrCard`（`SurfaceLevel.card` 或 `LiquidGlass(regular)`）/`StatusPill`(TonalChip)/`SectionTitle`/`GrIconBox`/`EmptyHint`/`InfoBanner`/`MonoBox`(SurfaceLevel.inset + JetBrainsMono)/`confirmDialog`(showFloatingDialog+AlertDialog)/`showGrBanner`(BannerHost)；`shell.dart` 改 `NavigationSidebar`（48/220 可收起）+ 三团环境光 + 玻璃顶栏 `TonalButtonTheme(glass:true)` + 侧栏底部 `LiquidGlass` 状态卡；8 页（概览/组件/伪装/深澜/体检/更新/日志/设置）全部重写为 FlClash 仪表盘风格。新增 `assets/fonts/JetBrainsMono-Regular.ttf`（OFL-1.1）与 `assets/licenses/{prism_ui,FlClash}-GPL-3.0.txt`，`THIRD_PARTY.md` 增补桌面端组件表（桌面端二进制按 GPL-3.0 分发）。版本：`VERSION`/`install.sh`/`uninstall.sh` 头注释、`pubspec.yaml`（`0.6.0+1`）、`kAppVersion` 统一 `0.6.0`，内置安装包重建为 0.6.0；路由器端脚本无功能改动。实测（2026-12-20，R4AC `192.168.60.2` AP 模式）：`flutter analyze` 0 issues、`flutter test` 22 项通过、`flutter build windows --release` 成功；实际窗口逐页核对 8 页（液态玻璃/侧栏/卡片/胶囊/等宽输出/实时数据均正常）。已清理 `tmp/` 与 `tmp-api/` 草稿（仅保留 `tmp-api/push_api.py`）。发布：GitHub Release `openwrt-lite-v0.6.0`，资产 `grayrouter-openwrt-lite-0.6.0.tar.gz`（+ `.sha256`）与 `grayrouter-desk-0.6.0-windows-x64.zip`（+ `.sha256`）。
- 机读接口 + 通用化 + 桌面端（0.5.0，2026-12-20）：路由器端 `grayrouter-owrt` 新增 `capabilities [--json]`（后端/模式/系统/架构/内核/型号/包管理/WAN 接口与 IPv4/LAN IP/overlay/内存/工具）、`component status --json`、`component list --json`（支持矩阵：`installed/running/supported/reason/need_kb/desc`）、`component verify --json`、`check-config [--json] [--expect-version V]`（12 项固定 id + 汇总，fail 时 rc=1）、`component update --from DIR --expect-version V [--force] --json`（same-version 返回 rc=0 `updated:false`；expect-mismatch/downgrade/space/pkg-missing/pkg-invalid/install-failed 返回 rc=1 中文 reason；成功含 `verify/components/restored/log`），`install.sh` 增加架构守卫（`--component all` 非 `mipsel` 自动跳过 camo/srun，显式指定则拒绝，`--force-arch` 覆盖）与 `apk`/`opkg` 分支，AP 模式下体检「运行模式/认证接口」改为 info。`tools/manage.ps1` 全部动作新增 `-Json` 机读输出并冻结为 CLI/兜底。新增 `openwrt-lite/desktop/`（**GrayRouter Desk**，Flutter 3.50 + dartssh2 直连 SSH，Material 3 深色 FlClash 风格 8 页：概览/组件/伪装/深澜/体检/更新/日志/设置；密码入 Windows 凭据管理器、SSH 指纹 TOFU、输出脱敏、`shellQuote` 转义；内置 `openwrt-lite.tar.gz` 随 Flutter asset 打包，更新时上传 `/tmp/gr-pkg` 调 `component update --json`；窗口标题/1240×800/居中/最小 1020×680 由 `windows/runner` 纯 Win32 设置，不引入 `window_manager`）。实测（R4AC，AP，`192.168.60.2`，OpenWrt 25.12.6）：路由器端 0.5.0 已部署并逐条验证 `capabilities/status/list/verify/check-config/update`（同版本 rc=0、force 重装成功、各错误分支 rc=1）；桌面端核心层真机联调（TOFU `SHA256:7LlwXMDb…ZQdY`、JSON 解析、上传/解包/清理）通过；`flutter analyze` 0 issues、`flutter test` 22 项通过；`flutter build windows --release` 产出 `grayrouter_desk.exe`（约 32 MB 目录，内置包在 `data/flutter_assets/assets/pkg/`）；GUI 8 页已在实际窗口逐页核对显示真机数据；`PackageOps.update(force:true)` 实测 `ok=true updated=true from=0.5.0 to=0.5.0 verify=ok components=[camo,srun]`，更新后 camo 仍运行、体检结果不变。未验证：桌面端 GUI 上逐个点击破坏性操作（卸载/重置指纹等弹窗确认）未人工走查（其调用的 API 已实测）；Linux/macOS 桌面构建未做；camo/srun 二进制仍仅 `mipsel_24kc`（多架构交叉编译留待后续）；rpcd/ubus 未做（计划 0.6）；真实学校深澜登录与 router 模式切换仍需现场。发布：GitHub Release `openwrt-lite-v0.5.0`，资产 `grayrouter-openwrt-lite-0.5.0.tar.gz`（+ `.sha256`）与 `grayrouter-desk-0.5.0-windows-x64.zip`（+ `.sha256`）。
- 新增目录 `openwrt-lite/`（仅新增，未改原 Ubuntu 后端与 Windows 面板）：面向小米 R4AC（`mipsel_24kc`，OpenWrt 25.12.6）的独立轻量后端/适配层，使用 `uci` / `nftables` / `procd` / `sysntpd` / UA2F / bitsrun，不依赖 systemd/NetworkManager/apt；不是 LuCI 插件。
- 深澜认证（0.2.0）：内置上游 bitsrun（BitSrunLoginGo v1.6.8 `linux_mipsle_softfloat`，gzip 3.1 MB，解压 9.4 MB 临时存 `/tmp`）；`/etc/init.d/grayrouter-srun` 值守 + `grayrouter-owrt srun status|check|set|login|auto on|off`；配置 `/etc/grayrouter-owrt/srun.yaml`（600，可复制原 Ubuntu `~/Config.yaml`）。自动模式仅在 router 模式 + WAN 有 IPv4 时每 60 秒检查 204 后按需登录；one-shot，不常驻 guardian。许可 AGPL-3.0（`licenses/BitSrunLoginGo-AGPL-3.0.txt`）。
- 填写助手（0.2.1）：路由器 `srun check`（首行机读 `CHECK ...` + 中文体检/建议，只读）；`srun set --domain D --username U --user-type T --password-stdin`（仅改 `form:` 字段，双引号 YAML 转义，旧文件备份 `srun.yaml.bak`，权限 600）；电脑侧 `openwrt-lite/tools/srun-setup.ps1`（PowerShell 5.1 + Windows OpenSSH：自动探测 `192.168.60.2`/`192.168.168.1`、显示体检、菜单选运营商、密码不回显、写入、router 模式测试登录/`--auto` 重试、询问开启 auto；非交互 `-Yes`）；`form_val` 支持双引号转义解析。
- 组件化与组件管理器（0.3.0）：程序拆为 `base` / `camo` / `srun` 三个组件；`install.sh --component all|camo|srun|base`、`uninstall.sh --component ... [--purge-config] [--force-all]`；总控新增 `component status|install|remove`（中文状态 + 机读 `COMPONENTS ...`；`remove srun` 默认保留 `srun.yaml`）；`camo`/`srun` 组件缺失时 `camo on`/状态命令给出中文提示；修正 3 处残留旧命令名。电脑侧新增 `tools/manage.ps1`（全中文菜单：伪装/深澜组件安装、卸载、填账号[运营商 1 移动/2 联通/3 电信/4 其他]、测试登录、自动认证开关、日志/诊断；`-Action` 非交互入口）+ 桌面 `组件管理器.cmd`；安装时打包上传到 `/tmp/gr-pkg` 调 `install.sh --component`，卸载直接调总控。
- 组件预检 / 更新 / 配置体检（0.4.0）：路由器端记录版本（`/etc/grayrouter-owrt/version`、`grayrouter-owrt version`、`component status` 机读行 `ver=`），`srun check` 增加 `srun_ok=`；组件缺失守卫（`srun set/login/auto on` 报错退出 1，`camo off`/`srun auto off`/未安装时卸载给出“无需关闭/本来就未安装”并返回 0，`component install` 支持 `base`）；`install.sh` 写版本文件并做 overlay 空间警告。电脑端 `tools/manage.ps1`：操作前组件存在性预检 + overlay 空间预检（安装按组件估算、更新按已安装 200KB/个；不足拒绝返回 1）、菜单 `c` 配置体检（12 项检查：系统/组件/账号/router 模式/IPv4/在线/auto/overlay/内存/版本，结论“足够/还差 N 项”，`-Action check-config` 退出码 0/1）、菜单 `u` 更新（只更新已安装组件、保留 yaml/config、版本一致需 `-Force`、包更旧拒绝、更新后恢复 camo/重启守护、`-Action update -Yes [-Force]`）；横幅显示路由器端/电脑包版本。实测：`update -Yes` 旧版→0.4.0 成功（yaml md5 不变、camo 运行中），同版本无 `-Force` 提示已最新、`-Force` 重装成功；`check-config` 模板 3 项不足/假账号仅缺模式与 IPv4 退出 1；卸载 srun/camo 后电脑端与路由器端守卫均按预期；`remove-srun -PurgeConfig` 后重装恢复模板；测试后恢复 `camo on`、模板、`auto=off`，overlay 余约 4.4 MB。未验证：交互菜单 `c`/`u` 未人工按键；update 的全新安装全部/仅基础组件分支未走到；真实低空间拒绝仅调阈值前触发一次；未实测降级保护。
- 组件管理器系统检测修订（0.3.1）：`tools/manage.ps1` 的 `Find-Router` 改为读取 `/etc/openwrt_release` 并要求 `DISTRIB_ID='OpenWrt'`（不再只 `grep OpenWrt`），横幅新增 `系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）` 一行，目标有响应但非 OpenWrt 时拒绝操作并在错误提示第 4 条说明；探测命令用 `printf` 逗号分隔输出 `GR_OS=...`（规避 PowerShell 5.1 对 ssh 丢双引号）。实测：语法 0 错误，`-Action status` 横幅显示正确，伪造 `DISTRIB_ID='NotOpenWrt'` 验证拒绝分支；路由器端文件无改动；未接真实非 OpenWrt 设备做端到端验证。
- 已实现并实测（当前 AP `192.168.60.2/24`、未切 router）：UA2F 明文 HTTP REDIRECT 代理；nft TTL=128；nft 未分片 IPv4 随机 IPID；sysntpd NTP 服务器与 123/udp DNAT；HTTP Date 校时；`camo on/off/status/rules`；开机 init 恢复 nft 表（模拟验证）；`deploy.sh` 电脑侧一键部署；`bootstrap.sh` 路由器侧从 Release/局域网 HTTP 校验 sha256 后安装；srun 的二进制兼容、配置解析、失败路径（假门户 rc=1/6s）、临时文件清理、auto 服务启停与 watch 检测；0.2.1 的 `srun check`、`srun set`（含特殊字符假密码写入 + bitsrun 解析）、`srun-setup.ps1` 非交互 AP 模式全流程（测试后恢复模板、auto=off）；0.3.0 的 `component status`、`remove srun`（保留 yaml / `--purge-config` 删除）、`remove camo`（删 UA2F/表/恢复 NTP、`camo on` 拒绝）、通过 `manage.ps1 -Action install-srun/install-camo/camo-on/remove-srun/srun-fill` 重装与写假账号（显示运营商 中国电信 ctcc），测试后恢复模板（md5 一致）、auto=off、camo on，overlay 余 4.3 MB；0.4.0 的 `manage.ps1` 语法 0 错误、更新（旧版→0.4.0、同版本提示、`-Force` 重装）、配置体检（3 项不足/账号通过）、组件守卫（srun/camo 缺失时的电脑端与路由器端行为）、清配置重装恢复模板均实测通过，测试后恢复 `camo on`、`srun.yaml` 模板、`auto=off`，overlay 余约 4.4 MB。
- 未实现：反 Flash Cookie（需 AC 抓包定向）；srun 注销、PPPoE、802.1X。
- 未真机验证：真实学校 srun 门户登录成功与自动重连；`router on/off/confirm`（改 LAN 为 192.168.168.1、180 秒自动回滚）、真实重启、router 模式下下游客户端端到端、上游 NTP 同步（当前 UDP 123 出站不可达，NTP 回复 `LI=3/Stratum=16` 未同步）；`srun-setup.ps1` 的 router 模式测试登录分支。
- 已知限制：UA2F 保持包长导致短 UA 截断；AP 桥接模式不经过本机 L3 规则，仅本机发起流量生效；下游需 router 模式；bitsrun 运行 RSS 约 8 MB + `/tmp` 9.4 MB，64 MB 设备只适合低频 one-shot；Windows 自带 ssh 要求私钥 ACL 仅当前用户（`icacls <key> /inheritance:r /grant:r <user>:F`）；`manage.ps1` 交互菜单未做人工逐项点击（安装/卸载/填账号/体检/更新/守卫函数已 `-Action` 同路径实测；0.4.0 的 `update` 全新安装全部、仅基础组件分支与真实低空间拒绝、`-Force` 降级保护未在真机走到）；`component install` 需要路由器本地已有安装包（电脑组件管理器会自动上传到 `/tmp/gr-pkg` 并在安装后删除）。
- 依赖：`libnetfilter-queue1` / `libnetfilter-conntrack3` / `libnfnetlink0` / `kmod-nf-conntrack-netlink` 已离线装入 R4AC；`openwrt-lite/deps/` 保留对应离线 APK（内核/R4AC 绑定）；`install.sh` 只保留最近 1 份安装备份。
- 发布：GitHub Release `openwrt-lite-v0.4.0`，资产 `grayrouter-openwrt-lite-0.4.0.tar.gz` + `.sha256`；旧版 `openwrt-lite-v0.3.1`、`v0.3.0`、`v0.2.1`、`v0.2.0`、`v0.1.0` 保留；改前文档备份在 `tmp/backup-openwrt-lite-20261219-192900/`。

## 1. 基线

- 仓库基线（2026-12-07 18:30 核对）：分支 `main`，HEAD `9945f5d`「docs: PLAN 20.6 虚拟网卡处理策略」，冻结基线标签 `rc-baseline-20261206`（提交 d10c67b），**未推送**。工作树有约 63 个未提交文件（今日各线改动），**尚未做 1.52.0 保存点提交**：`.gitignore` 还没忽略 `tmp/`、测试项目 `bin/obj`、`*.pre-*`，修好前严禁 `git add -A`。不要回退任何提交。旧的 11-28 保存点 `e33f533` 与基线 `66f98da` 是历史记录。
- 软路由**不在线**，所有者要求不要连接。下面所有内容都没有在真机上验证过。
- `Windowsfile/src/MainWindow.xaml.cs`：约 7276 行（后端交接时的数字；LF 换行，用 PowerShell `Get-Content` 数会得到不同数字，别被口径差误导）。已交接给前端，后端不再改。

## 2. 各线状态（当前）

> 12-01～12-07 的历史明细（原「各线状态」大表和 12-02 网卡页记录）已归档到
> `plan/reviews/handoff-历史-2026-12.md`，需要追溯时去那里查。
> 下面只放截至 2026-12-07 18:30 的当前状态。

### 2.1 各线 12-07 18:30 最新状态

| 线 | 12-07 最新事实 | 来源 | 未完成/待核 |
|---|---|---|---|
| UI设计 | 出了 1.53.0 FlClash 风格规格 `ui-design/v3-1.53.0-FlClash规格-2026-12-07.md`（17:43，只出文档，未实现，总指挥未逐条核对）；此前有 `v3-一期令牌与卡片规格.md`。令牌仍是 1.4.1 | `ui-design/` | 1.52.0 之后才实现 |
| 前端设计师 | **文件已出**：R3-1..R3-10 逐项结果见本轮记录。**已接线**：校园网登录先 AskB，注销保留 AskA。**已 build**：Debug/Release 0 错误，各 30 个警告，`bash tools/precheck.sh` 通过。**已被复核测过**：XAML XML 解析、路由排序源码、`git diff --check` 均通过。 | `plan/reviews/2026-12-07-视觉-R3第三轮.md`、`plan/reviews/视觉终审-待办.md` 第三轮 | 未目视相关页面与 1000×640 窗口，遵守未启动面板、不操作窗口、不截图要求 |
| GPT代码 | 文件已出：`.gitignore`、`Windowsfile/src/Services/DataMigration.cs`、`Windowsfile/tests/CampusDataSecurity.Tests/`、`tmp/test-rescue.ps1`；已接线：保留 `DataMigration.MigrateAsync` 既有入口，测试项目链接主源码，既有密文同时校验解密值与旧密码，救援测试入口未改；已 build：Debug/Release 主项目均 0 错误，保留既有 SSH.NET NU1903 等警告；已被复核测过：`NetPanel.Tests` 99/99、`CampusDataSecurity.Tests` 12/12、PowerShell 解析 0 错误，`.gitignore` 目标路径与功能脚本跟踪状态已核对，五项 DataMigration 已完成只读自查。改前备份均在主树 `tmp/backup-*`，未读真实 campus.json。 | 主工作树源码、合成测试与脚本检查输出；备份路径见 `tmp/backup-*` | 安全复核会话未返回结论，本线已在主工作树完成五项只读自查并回报总指挥；本线不提交、不推送。恢复点：独立安全复核可用后确认结论，再由总指挥继续 R4/R4b。
| 代码审核 | 门禁记录 `plan/reviews/2026-12-07-门禁.md`：16:45 86/86 全绿（已作废）→ 17:13 88/89（AdapterKindRules 失败）→ 17:40 98/98 全绿 → **17:47 全绿：Debug/Release 0 错误、precheck 0、test-ctl 82/82、dotnet test 99/99**；之后代码有改动，已过期 | 同上 | 恢复后重跑 |
| 后端脚本复核 | 复核 SHA256SUMS（发现 CRLF，已修）、网段探测六点（通过）、G6 七服务（有调用点通过）；指出主工作树当时缺迁移 | `2026-12-06-后端脚本复核.md` 第 11 节、`2026-12-07-G6复核.md` | 迁移合并后复核 |
| 安全复核 | `2026-12-07-交付目录安全核查.md`：14 个个人标识文件已清理并复扫；campus.json 为 DPAPI 密文，原「明文」判定已撤回；DataMigration 5 个必须修（在 seasnake 工作树报告） | 同上 | 5 项修复后在主工作树重核 |
| 前端复核 | **该 bot 已被所有者停用（12-07 18:26），记忆已删，bot 本身待所有者在 Orca 删除**。当天做了 R2/R3 重拍（图在 `plan/reviews/R2重拍shots-20261207/`、`R3重拍shots-20261207/`）；10 页点扫第一轮造成桌面空「新建文件夹」、校园网「登录」无确认被点 | `2026-12-07-前端复核.md` | 点扫与重拍改由新建 bot 做，见 `plan/reviews/待决.md` Q1 |
| 协调 | 见上表协调行 | — | — |


### R1-b/R8 当前状态（2026-12-03，待独立审核）

- 工作区仍为 E:/Ai laptop work/Orca workplace/ruanluyou/connectinternetplan，HEAD 25c5ae2；保留工作区内并行未提交改动。
- 本批已有文件备份（同目录）：Ubuntuflie/bin/grayrouter-configbackup.sh.bak_R1bR8_resume_20261202_211257、Ubuntuflie/bin/grayrouter-restore.sh.bak_R1bR8_resume_20261202_211257、Ubuntuflie/install.sh.bak_R1bR8_resume_20261202_211257、tools/test-ctl-validate.sh.bak_R1bR8_resume_20261202_211257、docs/HANDOFF.md.bak_R1bR8_resume_20261202_211257、CHANGELOG.md.bak_R1bR8_resume_20261202_211257。
- 已验证基线（发生在最后一轮改动前）：bash tools/test-ctl-validate.sh 退出码 0，80/80；dotnet build Windowsfile/src/NetPanel.csproj 退出码 0、0 错误、4 条既有 SSH.NET NU1903 警告；dotnet test Windowsfile/tests/NetPanel.Tests 退出码 0、24/24。脚本语法检查在最后新增 readlink -f 和安装目录 track_dir 后未复跑，以上测试数不能作为最后工作树的最终通过声明。
- 未完成验证：恢复 Ubuntuflie/bin/grayrouter-configbackup.sh 与 grayrouter-restore.sh 最近改动后，逐个运行五个 shell 文件的 bash -n，再运行 bash tools/test-ctl-validate.sh、dotnet build/test 并记录最新结果。ctl 集成用例目前走脚本源码路径，尚未验证实际 /usr/local/bin 兼容符号链接入口。
- 已修复测试根模式下把 getent 家目录直接拼到假根目录的路径逃逸。独立复核发现原拒绝用例指向的根外目录实际不存在，本轮改为假根的已存在兄弟目录，并要求输出匹配「超出临时根目录」。
- R8 集成夹具从 configbackup 实际输出中解析 bundle 路径，确认其规范化路径位于临时根内；save/export/restore 经 fake `/usr/local/bin` 符号链接入口执行，脚本与共用路径清单位于 fake `/opt/grayrouter/bin`。独立复核发现默认 MSYS 会将 `ln -s` 降级为普通文件，本轮固定 `MSYS=winsymlinks:lnk` 并断言入口为符号链接。
- 审核代理本轮实测：默认环境全量脚本首个 R1-b 保存用例失败；设置 MSYS 符号链接模式后 R1-b/R8 用例全部通过，但全量脚本仍有一个 `limit-set valid IP` 失败，属于 ctl 参数格式与另一条线测试不一致，不在本任务范围内。本轮遵守当前 no-testing 约束，没有运行测试或构建；已请审核代理对修订后的夹具复验并给出明确结论。明确通过前不算完成。真机导出→恢复由 T2 验收；未开始 R9。不得连接软路由、提交或推送。

## 3. 未关闭的审核意见

全文在协调者工作区 `plan/reviews/`（不在本仓库，见 `AGENTS.md`）。摘要：

| 编号 | 内容 | 归属 | 状态 |
|---|---|---|---|
| R1 | `restore.sh` 仍复制包内整个 `etc-grayrouter/`，`wanfail.env`、`config.env` 被 root 读取执行 | 后端 | 临时树隔离测试 80/80 曾通过（待复验与独立审核）：归档里的 `ctl.conf`、`*.env`、`cron.conf`、`limits.conf` 不恢复，现有值保留；生成区域按意图白名单处理，旧包逐项跳过。其后修改脚本真实路径解析及安装目录卸载登记，尚无新验证证据。未做软路由真机验证 |
| R2 | `install.sh` 曾以 `-x` 跳过 Git 模式 100644 的 `install-extras.sh`；其余 tmpfiles / 看门狗权限修复见 N1 | 后端 | 代码审核通过并已合入主工作区（2026-12-02）：安装器改用 `-f`；非执行位回归测试 71/71，相关 `bash -n` 通过；`dotnet build` 0 错误，首次完整构建 34 个警告（含 NU1903、CS8625/CS8321/CS8601/CS8602/CS8604/CS0414、WFO0003）；`dotnet test` 16/16。未连接软路由，未做真机安装 |
| R3 | 面板内嵌的 systemd 单元是旧版，缺 `StartLimitIntervalSec=0` | 后端 | 复核通过（2026-12-01）：`.service`/`.path`/tmpfiles 均改为嵌入资源，DLL 中可见 `StartLimitIntervalSec=0` |
| R5 | `valid_iface_list` 未加引号，glob 展开后放行 | 后端 | 复核通过（2026-12-01）：改为 `read -r -a` + 引号循环，`wans ????`/`wans *`/`prio ????` 实测被拒 |
| R6 | `AsyncCommand` 静态订阅 `CommandManager.RequerySuggested` 未退订 | 前端 | 已复核关闭（2026-12-01）：`AsyncCommand.cs` 已移除静态订阅 |
| M2 剩余 | `OverviewViewModel`、`MainWindow` 仍传 `CancellationToken.None`；`StatusGather` 的 catch 吞取消异常 | 后端/前端 | 已复核关闭（2026-12-01）：`Proc`/`StatusGather` 透传 ct、取消时 Kill 并重抛；`OverviewViewModel` 用生命周期令牌建 linked token，`MainWindow` `Closed` 取消 |
| C1、C2、C3、C6 | UI 线程跑 `CanReachInternetVia`、`OnResetRoutes` 直接 `netsh`；`async void` 无兜底；危险操作默认「是」 | 前端 | 2026-12-02 更新：C6 已复核关闭；RV-F1（恢复上网单道三段确认 + `_rescuing` 到执行结束才复位 + 完成/失败提示）、RV-F2（对话框关窗不写控件）、RV-F3（模式卡 `_modeBusy` 防重入 + 整段 try/catch）、RV-F4（去诊断先关窗）均已落地；剩余 A 类 handler 已升级三段确认并走 `NetworkGate.RunAsync`（清单 §14 除 restore-scripts 入口未定位外已完成）。C1/C2（`CanReachInternetVia`、`OnResetRoutes` 的 UI 线程 netsh）随网卡页迁移处理，C3 同类待随页迁移；`_netBusy` 仍为本地防重入，未并入全局锁；2026-12-02 V1 复核：M1 一键部署已包进 `NetworkGate.RunAsync`，M2 把拿锁/执行/finally 释放收进 `NetworkGateCore.RunAsync` 并补异常/取消必释放测试（`dotnet test` 16/16）；复审后再把 `onEntered` 回调移进 try 第一行（回调异常也释放）并加 1 条测试；`Services/Diagnose.cs:104/253/306` 三处用户可见「状态」文案属后端文件，未动，交 GPT代码 一并改「总览」 |
| R8 | `configbackup` 导出包（`etc/grayrouter`、`manifest.json`）与 `restore.sh` 白名单（`./etc-grayrouter`）格式不匹配，导出后恢复很可能被拒 | 后端 | 独立复核确认导出路径实现逻辑通过，指出测试夹具在 MSYS 下可能把 `ln -s` 降级成普通文件，且根外拒绝用例的目标目录不存在。本轮已固定 MSYS 符号链接类型并加 `[ -L ]` 断言；根外目录改为假根的已存在兄弟目录，且必须匹配「超出临时根目录」错误。已请审核代理复验，明确通过前不算完成；真机验收列入 T2 |
| R9 | restore 的 `dnsmasq-shared.d` 里 `dhcp-script` 注入风险 | 后端 | 待改 |
| 文档 | `ARCHITECTURE.md` 写「取消令牌一路传到 Proc 和 SSH」「总览 View/ViewModel 通过审核」，代码审核认为是目标未达成；`RouterCtl.cs` 的 `.service/.path` 同源也要核对 | 协调 | 待核对后改 |
| 其他 | `RouterCtl.cs:191-192` echo 单引号拼接可逃逸；`SplitCidrs` 不切 `\n`；restore 链接检查放行 FIFO/设备文件 | 后端 | 待改 |

## 4. 需要真机验证的项（软路由上线前全部未验证）

1. ctl 请求文件改 660 后，面板登录账号能否写入、命令是否仍可用。
2. ctl 加固后各命令正常放行、攻击输入被拒（本机假输入已测，真机未测）。
3. 第六道验证门（外网连通加 DNS 解析）。
4. `一键恢复网络.bat`。
5. 二级恢复（json 丢了用 netsh 快照回放）、三级恢复（软重置）。
6. 计划任务自愈。
7. 验证门失败分支（自动回滚是否真生效）。
8. `rescue`、`panic`、`restore-scripts` 各跑一次。
9. 离线时 `install.sh` 里 curl 自检失败的表现。
10. 新总览页在真实数据下的显示。

## 5. 所有者已做的决定

- 深色主题本期不做，只做浅色，深色下阶段；令牌的深色那套保留。
- 看门狗安装和内存优化挪到系统页；重启 AP 和模式切换留在总览；「恢复上网」放总览健康条旁，确认对话框默认「取消」。
- 设备近 7 天按天流量：所有者最终决定改 `grayrouter-traffic.py` 做 7 天柱状（覆盖此前降级为 30 天合计的决定）。
- SSH.NET 暂不升级，软路由上线再说。
- 测试项目允许 xUnit 三个包，仅限测试项目。
- 通用化：不写死个人信息，靠自动检测，检测不到给三段式提示。范围定为 A 类（备份账号、看门狗连接名、WAN fail 回退、校园网识别）加 B 类（安装默认值），C 类注释示例和 D 类公共探测地址不做。
- 发布自包含版，不动桌面上的旧版，放单独文件夹；时机是总览和设备页迁完并过审核之后。

### 5.0 2026-11-28 其他决定

- 视觉对齐：截图先标「未目视」，后补；`MainWindow.xaml`、`DeployWindow.xaml` 等窗口 `.xaml` 随 `Themes/`、`Views/` 在 v2 后一起转 UI 设计；`Themes/` 整体在 v2 后转交，转交前前端先把通用模板做在 `Themes/Styles.xaml`。
- tokens v1.1 做不到「键名不变只改值」：新增键照清单加，删改键名（如 motion 的 fast/base/slow 换成 hover/state/enter）须在清单标注并先通知实现方。规则文字尚未改进 `AGENTS.md`，待所有者同意。
- 收进 tokens 1.2 之前，前端不要照 v2 稿里的 `#FFE7C2`、`#F9D7D3`、`#98A2B3`、`#F4B4AE` 实现。
- 参考成熟项目只借鉴思路，不拷代码（LuCI 等为 GPL）。

### 5.1 视觉重做与视觉对齐（2026-11-28 新增）

- 所有者看过现有设计稿，认为整体风格不行，要求：有对比；悬停、点击、点击后都有明确反应；考虑成熟 UI 的防卡死（执行中态、可取消、超时、骨架或占位、刷新保留旧数据、数据过期标记、长表分页或虚拟化、危险操作默认取消、软路由不在线时整页降级）。
- UI 设计正在做 v2：先出总览、设备、流量三页，放 `ui-design/v2/`，旧稿保留。**等所有者确认方向后**才铺其余 9 页。
- 所有者同意：v2 方向确认后，`Themes/` 和 `Views/*.xaml` 的归属从前端转给 UI 设计，ViewModel、接线、Service 对接仍归前端。转交要同时更新 `AGENTS.md` 文件归属表（已写好，标「待启用」）。
- 视觉对齐规则见 `AGENTS.md`「视觉对齐」：令牌单一来源、每页做设计稿对照加截图、设计方复核后才算完成。

## 6. 已知问题

- 版本现状：`Ubuntuflie/VERSION` = 1.52.0，发布面板嵌入脚本包 1.51.4；`Ubuntuflie/` 旧 zip 1.51.2~1.51.7 保留，留待 PLAN 20 的 G4 清理（经所有者同意才删）。
- 重建后的 RC.1 仍嵌入 `GrayRouter-1.51.4.zip`，不含 `grayrouter-rollback.sh` 和 `grayrouter-restore-scripts.sh`，因此版本化脚本回退不可用；新版救援脚本将在复核通过后按既定安排另做 1.52.x 脚本包，不阻塞 rc.1。
- 本机没有 shellcheck，`tools/shellcheck-baseline.sh` 无法当作已通过。
- `tmp/` 已于 2026-12-02 清理，两份代理报告移到 `plan/reports/`。
- 保存点 `e33f533` 只在本地，未推送。推送：所有者的 `推送代码到GitHub.bat` 指向桌面仓库，不是本工作区仓库。推送前先决定推哪一份。
- 对外：GitHub 远端 `ark2077nbjks/FJjx-Ubuntu-software-based-router`。

## 7. 接手检查清单（新代理第一次进来）

1. 读 `AGENTS.md`、`docs/ARCHITECTURE.md`、本文件。
2. 跑 `dotnet build Windowsfile/src/NetPanel.csproj` 和 `dotnet test Windowsfile/tests/NetPanel.Tests`，确认基线是绿的，记下警告数。
3. 看 `git status`，认出哪些是别人的未提交改动，不要碰。
4. 在第 2 节找到自己的线，只改自己的文件范围。
5. 动手前给出一页方案，等所有者同意。
6. 做完更新第 2、3 节，并在 `CHANGELOG.md` 追加。
7. 改界面的，完成后做 `AGENTS.md`「视觉对齐」的对照，别只看编译通过。
## 8. 2026-12-07 网段探测与发布校验

- V2：已接入物理 IPv4 网段筛选，优先默认路由物理网卡并排除 FlClash、TUN 和虚拟网卡；既有三段式失败提示保留。新增 4 条选择器测试，未运行。
- 发布：	ools/make_release.py 为包内全部普通文件生成包内相对路径的 SHA256SUMS，排除清单自身并打印清单；嵌入包哈希校验顺序保留。
- 备份：	mp/backup-v2-scan-subnet-20261207-155426/；4 个既有目标文件已通过 SHA256 核对，两个新增文件在主树原先不存在。
- 静态复核：核对差异和文件范围；按要求未运行 build、test、precheck 或发布脚本，未提交或推送。

## 9. 2026-12-16 主树三批整合（未提交）

- 基线 HEAD `82c3fe7`。工作区 33 个未提交改动来自 12-16 三批整合；报告在 `tmp/main-batch1/报告.md`、`tmp/main-batch2-device/报告.md`、`tmp/main-batch3-system-update/报告.md`。
- batch1 路由/备份：新增 `Services/RouteTransaction.cs`、`WindowsRouteAdapter.cs`；改 `Models/RouteDivState.cs`、`Views/Shell/MainWindow.Routing.cs` 和 5 个 `Ubuntuflie/bin/grayrouter-*.sh`。`grayrouter-configbackup.sh` 的 do_verify 现在拒绝空清单。另改 `Windowsfile/src/assets/GrayRouter.zip`（内嵌候选包），新增 `tools/test-backup-transaction.sh`。离线 26/26（路由 8/8、备份恢复 8/8、兼容 10/10）。
- batch2 设备页：新增 `Services/DeviceBlockList.cs`、`DeviceCsvService.cs`、`DeviceFeatureTests.cs`；改 DeviceView / DeviceViewModel / DeviceService / LanScan 等。`dotnet test` 119/119。
- batch3 系统更新/恢复：新增 `Services/SystemRecovery.cs`、`SystemRecoveryTests.cs`；改 SystemUpdateService / SystemViewModel / SystemView。`dotnet test` 150/150，Debug / Release 0 错误。
- 修复：`tools/test-ctl-validate.sh` 521-523 行假备份空清单（batch1 后 do_verify 拒空清单）→ 改为带 `/etc/grayrouter/sample.conf` 的清单；`bash tools/test-ctl-validate.sh` 82/82。备份 `tools/test-ctl-validate.sh.bak_修导出用例_1217_2230`。
- 未做：未提交、未推送、未打 tag、未重打包；无 GUI 目视、无真机验证；`docs/RESUME-GUIDE.md` 仍停在 12-07 18:25（协调者维护，本文件不改）。
- 【2026-12-17 补记】锚点：基线 HEAD `82c3fe7`；工作区 34 个未提交改动（porcelain 34 行 = 三批代码/资产/测试 30 + 12-08 归档 md 1 未跟踪 + 文档 2（CHANGELOG.md、docs/HANDOFF.md）+ 12-17 测试修复 1；上文「33」为笔误，此处为准）。
- 【2026-12-17 补记】自证：`git rev-parse --short HEAD` 应为 `82c3fe7`；`git status --porcelain | wc -l` 应为 `34`；任一不符即状态已变，先看 diff 再动。有效期：到下次 commit 或上述两项变化为止，之后以新记录为准。
- 【2026-12-17 补记】读法：`docs/RESUME-GUIDE.md`（12-07 18:25）与第 2 节均为 12-07 状态、不含本节；12-16 以后以本节为准；冲突时按 源码/实测 > 本节 > RESUME-GUIDE > 第 2 节 判。
- 【2026-12-17 补记】状态分档：batch1/batch2/batch3 代码=完；离线验证=26 项（路由 8/8、备份恢复 8/8、兼容 10/10）/ `dotnet test` 119/119 / `dotnet test` 150/150；构建=0 错；GUI 目视=未做；真机=未做；发布资格=无（候选包禁发，缺 `grayrouter-update.sh`、`grayrouter-rollback.sh`）。
- 【2026-12-17 补记】提交提醒：`plan/reviews/handoff-历史-2026-12.md` 未跟踪，是 HANDOFF 第 2 节归档引用的目标，提交 HANDOFF 改动时必须一并 `git add`。

## 10. 2026-12-20 提交、变基与门禁复跑（f282dec）

- 12-16/17 的 34 个文件已本地提交：`5dd6fbd` → 变基到 `origin/main`（`a387b16`）之上得 `f282dec`（2026-12-20 23:13:08 +0800，父 `a387b16`）。本地 `main...origin/main [ahead 1]`，未推送、未打 tag，工作区干净。
- 变基：远端 `origin/main` 12-19～20 由 openwrt-lite 线推进 36 个提交（最新 `a387b16`），全是 `openwrt-lite/` 与三份文档追加；唯一冲突 `CHANGELOG.md`（OpenWrt Lite 12-20 段在上、`未发布 · 2026-12-16` 段在下，两段都保留，与原段 22 行逐行一致）；`docs/HANDOFF.md` 自动合并，保留第 0 节 OpenWrt Lite 适配。
- 门禁复跑（`f282dec`）：Debug build 0 错误 / 24 警告；Release build 0 错误 / 24 警告；`dotnet test Windowsfile/tests/NetPanel.Tests` 150/150；`bash tools/test-ctl-validate.sh` 82/82；`bash tools/precheck.sh` 通过（「预检通过：可以交复核」）。日志 `tmp/gate-20261220_2315/`；改前备份 `tmp/backup-netpanel-commit-20261220_1220_2308/`、`tmp/backup-netpanel-gate-20261220_1220_2326/`。
- 未做：未推送、未打 tag、未重打包（`Claudx net` 仍是 2026-12-06 的 1.52.0-rc.2，嵌入脚本包 1.51.4）；无 GUI 目视；无真机验证（软路由不在线）；`docs/RESUME-GUIDE.md` 仍停 12-07 18:25，12-16 以后以第 9、10 节为准。
- 下一步：重建 1.52.0 最终包 → 刷新 `Claudx net` 三文件夹 → 所有者推送 + GitHub Release → 1.53.0 前端优化（FlClash 风格，只改前端）。

## 11. 2026-12-21 Item 47 发布与面板自更新资产契约整合

- 合入 `update-release-contract` 工作树（Item 47）22 个文件：4 三向合并 + 11 整份替换 + 6 新增 + 新候选 `Windowsfile/src/assets/GrayRouter.zip`。改前备份 `tmp/backup-item47-integration-20261221_1221_0000/`，门禁日志 `tmp/gate-item47-20261221_0002/`。
- 关键变化：`tools/make_release.py` 校验受跟踪的 `Windowsfile/src/assets/GrayRouter.zip`（不再比对被 `.gitignore` 的 `Ubuntuflie/GrayRouter-1.51.4.zip`），`versions.json` 记 `embeddedScriptPackSha256`、`embeddedScriptPackKind`；`Ubuntuflie/SHA256SUMS` 原文保留（冻结 1.51.4 `B146…` 不变）；新增 `tools/prepare_router_candidate.py` + `Ubuntuflie/package-files.txt` + `Ubuntuflie/lib/scriptpack.py`（`grayrouter-update.sh`/`grayrouter-rollback.sh` 走 scriptpack）。
- 重生成候选包：`GrayRouter-1.52.0/`（113 条目，sha256 `ca09474087d10b62dbc915bcb58c3fac27cd01a235b1c9cc0d42f9bf5f21b548`）→ `Windowsfile/src/assets/GrayRouter.zip`。
- 验证（2026-12-21，全过）：Debug / Release build 0 错误 24 警告；`dotnet test` 163/163；`test-ctl-validate.sh` 97/97；`precheck.sh` 通过；`test_release_contract.py` 7/7（先补 NuGet 10.0.12 缓存；修了测试自身 `stage_script_package` 二次调用未删旧 zip 的 bug）；`make_release.py --final` → `release-test/NetPanel-1.52.0`（versions.json：panel 1.52.0 / embeddedScriptPack 1.52.0 / sha ca094740… / kind router-safety-candidate，`sha256sum -c` 8/8）。
- 未做：未推送、未打 tag、未刷新 `Claudx net`、未刷新 ai-profile 快照；无 GUI 目视；无真机验证（软路由未连接）。
- 下一步：`export_layout.py` 刷新 `Claudx net` 三文件夹 → 所有者推送 + GitHub Release → 1.53.0 前端优化。

## 12. 2026-12-21 1.52.1 正式发布

- 版本号 1.52.0 → 1.52.1（`Windowsfile/src/NetPanel.csproj`）；CHANGELOG 的「未发布 · 2026-12-16」改为「1.52.1 · 2026-12-21」。
- `python3 -B tools/make_release.py --final` → `release-test/NetPanel-1.52.1`；`export_layout.py --final --import-data` 刷新 `Claudx net`（旧 1.52.0 三文件夹移入 `旧版备份-20261221-1.52.0\`）。
- `git tag v1.52.1` + push；GitHub Release `v1.52.1`（资产 NetPanel-1.52.1.zip / NetPanel.exe / SHA256SUMS / CHANGELOG.md）；30 个 openwrt-lite Release 标 pre-release，`/releases/latest` 回到面板线。
- 1.52.0 的 Release（12-07，资产 rc.2）保持原样不动（已发布不改）。
