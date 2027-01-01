# GrayRouter OpenWrt Lite 变更日志

> 本文件只记录 `openwrt-lite/`（路由器端组件包 + GrayRouter Desk 桌面端）。
> 0.8.3.1 起 openwrt-lite 的变更独立记录在这里；更早的 0.1.0–0.8.3 条目仍在仓库根 `CHANGELOG.md` 的 OpenWrt Lite 段落。
> 发布说明按版本存放在 `openwrt-lite/releases/`，GitHub Release tag 为 `openwrt-lite-v<版本>`。

## 0.10.0（全量版本 · 通用化）· 2027-01-01

### 路由器端 0.8.6 + 桌面端 0.10.0：从「R4AC 专用」改为「标准 OpenWrt 通用」

- **分发模型（切片 + index）**：内置组件包不再是写死 mipsel 的单份 `openwrt-lite.tar.gz`，改为 `assets/pkg/index.json` + 按「架构 × 系统桶」切片的 `<arch>-<bucket>.tar.gz`（9 架构 × 2305/2410 两桶 = 20 个切片键，产物约 64 MB）+ `base-only.tar.gz` 兜底。新增 `desktop/tool/fetch_binaries.py` 与 `bin/manifest.json`（单一事实源：UA2F v5.2.0 的 18 个 ipk 提取 `./usr/bin/ua2f`、BitSrunLoginGo v1.6.8 的 6 个 ABI tar.gz 提取重压成 `bitsrun.gz`；`--update` / `--check` / `--only`，24 项校验全过）；删除仓库内旧的 `files/usr/bin/ua2f`、`files/usr/lib/grayrouter-owrt/bitsrun.gz`（改由切片/整包在安装时注入原运行路径）；`desktop/tool/build_pkg_asset.py` 改写为按 `bin/manifest.json` 产出 `camo.env`（`CAMO_*` 变量）+ 全部切片 + `base-only.tar.gz` + `index.json`；`pubspec.yaml` 资产改声明整个 `assets/pkg/` 目录。
- **路由器端 0.8.6（`grayrouter-owrt` / `install.sh`）**：
  - 能力拆分：新增独立 `l3 on|off|status`（TTL 统一 / IPID 随机化 / NTP 服务器与 123 劫持，不依赖任何 UA 后端、无后端也能开）；新增 `ua on|off|status`（UA 改写后端插槽，按 `/usr/lib/grayrouter-owrt/camo.env` 的 `CAMO_*` 变量走，首版实现 ua2f，后续可加 ua3f）；`camo on|off|status` 保留为兼容入口（= l3 + ua）。
  - `mode_switch` 插槽：`switch_style` 识别 `swconfig` / `dsa` / `none`；`router on|off --json` 输出 JSON（`ok/switched/reason/switch/new_lan_ip`），非 swconfig（DSA/none）一期只识别不自动切换，返回 `switched:false` 并提示，不再 `die`。
  - `capabilities --json` 新增 `lan_iface`、`camo_provider`、`components`（base/camo/srun 是否可用）、`components_reason`、`mode_switch`、`providers`、`modules`（`camo modules --json` 条目新增 `state: on|off`）。
  - `srun` 去掉 router 模式硬门槛（登录只要求有可用 IPv4 的接口）；`devices` 不再硬依赖 `iw`、按 `lan_iface` 取 ARP；`component_supported` 改按「已安装 或 当前切片/整包内置本机架构文件」判断。
  - `install.sh`：同时支持「切片（二进制平铺）」与「Release 整包（含 `bin/manifest.json`，按本机架构+系统桶选文件）」两种布局；`--install-deps` 先试离线 `deps/*.apk`（仅 apk 系统且内核匹配）再按缺失库在线安装（`apk add` / `opkg install`，包名 `libnetfilter-queue1` / `libnetfilter-conntrack3` / `libnfnetlink0` / `kmod-nf-conntrack-netlink`），失败时列出缺失库、原因与处理提示（不再静默成功）。
- **桌面端 0.10.0（GrayRouter Desk，Windows/安卓共用 `desktop/lib`）**：
  - 默认连接地址改为留空 = 自动发现：已保存地址 → 本机各 IPv4 所在 /24 的 `.1`–`.10`（并发 4、单地址 400ms 超时、TCP 80/443/22 预筛）→ 兼容候选 `192.168.60.2`、`192.168.168.1`；失败提示「未发现 GrayRouter 设备…」。设置页可留空或手填。
  - `package_ops.dart` 改为 index 驱动选片：按路由器上报的 `os.arch` + `os.release` 选 `<arch>-<bucket>`（`bucketFor`：≥24.10→2410、≤23.05→2305、解析失败→2410），缺失退回 `base-only`；选中切片再按原流程上传 `/tmp/gr-pkg` 解包并调 `component update/install`。
  - `router on/off` 改调 `--json` 版本并按 `RouterSwitchResult` 解析；`guide_actions.dart` 的确认框与横幅改用 `capabilities.lan_ip`、切换返回的 `new_lan_ip` 与 `mode_switch`，非 swconfig 给出「未自动切换」提示。
  - 旧组件兼容：`capabilities` 新字段全部可选解析（0.10.0 桌面连 0.8.5 旧路由器端仍可正常显示，旧组件按 `switch == swconfig` 推断 `modeSwitch`、`camoProvider` 默认 ua2f、`components` 默认可用）；`camo modules` 新 `state` 字段与旧文本输出双兼容；界面文案去 R4AC / ua2f 硬写（温度未上报显示「未提供」）。
- **QEMU 冒烟 + CI**：新增 `desktop/tool/qemu_smoke.py`（pexpect 串口驱动 QEMU 官方 x86_64 镜像；宿主机 HTTP 下发切片；用例 `full-apk`（25.12.5 apk）、`full-opkg`（24.10.8 opkg）、`base-only`（含 §4.12.4 l3/ua 三条冒烟）、`offline-deps`（`-nic user,restrict=on` 断网）；镜像 sha256 校验、串口日志与 result JSON 落盘）；`.github/workflows/openwrt-lite.yml` 新增仅 `workflow_dispatch` 的 `qemu-smoke` job（4 用例 matrix、上传串口日志 artifact；`release` 不依赖它，不阻塞发版）。
- **发版与部署脚本**：`pack_release.py` 新增 `--full`（0.10.0 起桌面端 0.10.x 与组件包 0.8.x 版本号不同但同批发行，不能再只靠「版本相等」推断全量；CI 仅在 `openwrt-lite-v*` tag 时传 `--full`，同时产出 `grayrouter-openwrt-lite-0.8.6.tar.gz`；分支构建仍按旧规则自动判定）；`deploy.sh` 适配 `bin/` 布局（只打包本机架构的 ua2f 与对应 ABI 的 bitsrun.gz，R4AC 上传约 4 MB；UA 后端未运行只提示不失败）；`bootstrap.sh` 版本与 tag 分离（`PKG_VERSION=0.8.6`、`TAG=openwrt-lite-v0.10.0`），放宽 UA 后端进程检查（无后端时 L3 仍生效，只提示）。
- **已验证**：`flutter analyze` 0 issues；`flutter test` 127 项全部通过（新增切片选择 / 能力兼容解析 / `RouterSwitchResult` / `CamoModule.state` 等用例）；`python -m py_compile` 通过（`fetch_binaries.py`、`build_pkg_asset.py`、`pack_release.py`、`qemu_smoke.py`）；`sh -n` / `bash -n` 通过（`install.sh`、`grayrouter-owrt`、`bootstrap.sh`、`deploy.sh`）；`fetch_binaries.py --check` 24/24 一致；`build_pkg_asset.py` 产出 20 切片 + `base-only.tar.gz` + `index.json`（version 0.8.6，x86_64 切片含 `ua2f` 与 `bitsrun.gz`）；`check_versions.py --line openwrt --tag openwrt-lite-v0.10.0` 通过；workflow YAML 结构校验通过。
- **尚未验证（需真机 / CI）**：R4AC 真机 R1–R7 回归（发版硬门禁：0.10.0 桌面自动发现→更新 0.8.6、capabilities 断言、组件增删、l3/ua 开关、srun 登录等）；QEMU Q1–Q4 需在 GitHub 手动触发 `workflow_dispatch` 的 `qemu-smoke` 实跑（本机 Windows 无 QEMU）；其它架构真机（DSA 自动切换、arm 类 bitsrun 等）。
- **版本**：`openwrt-lite/VERSION` 0.8.6（路由器端组件包）；`kAppVersion=0.10.0`（pubspec `0.10.0+15`）。本版为**全量版本**：桌面端安装版 / 便携版 / 安卓 APK + `grayrouter-openwrt-lite-0.8.6.tar.gz` 一起发布。

## 0.9.2（纯前端版本）· 2026-12-27

### 桌面端：连接设备显示名（PTR 反查）（桌面端）

- **背景**：AP 模式下路由器端 `devices()` 的 hostname 只取自 `/tmp/dhcp.leases`（关闭 DHCP 的 R4AC 上通常为 `-`），连接设备只能显示 IP。本版在桌面端新增纯 Dart UDP PTR 反查：后台向同网段 `.1` 网关与路由器自身查询，拿到可用名字就替换 IP 展示；失败 / 超时静默回退 IP / MAC，全程不阻塞界面、不发额外 SSH 命令、不新增依赖、不落盘。
- 新增 `desktop/lib/core/device_names.dart`：`buildPtrQuery` / `parsePtrResponse`（校验 ID / QR / TC / RCODE，支持压缩指针，防指针环 / 越界 / 超长 / 保留位型，按 RDLENGTH 跳过非 PTR 记录）；`sanitizePtrName`（去控制符 / 零宽 / 双向符 / 尾点 / `.lan`，过滤 `bogon`、`localhost` 等黑名单与等于自身 IP 的结果，按 rune 截断 32 + `…`）；`dnsCandidates`（同网段 `.1` + 路由器自身，非 IPv4 不发包）；`DeviceNameBook`（后台 4 并发、单 IP 800ms 硬上限、每个候选独立 socket 且 `send` 返回 0 时补发一次以避开 Windows ICMP 端口不可达复位、正缓存 30 分钟 / 负缓存 5 分钟、512 条 LRU、缓存键绑定 `(ip, mac)` 防 IP 复用串名、合并通知 ≤120ms、`clear()` / `dispose()` 作废在途结果）；`deviceDisplayLabel`（手动别名预留 > 租约 hostname > PTR > IP > MAC）。名字只用于展示，不进业务逻辑。
- `desktop/lib/core/app_state.dart`：新增 `deviceNames`（随 `AppState` 构造体监听页面的 `notifyListeners`、`dispose()` 时移除监听并释放）；`_refreshInner` 拿到设备表后 `unawaited(deviceNames.sync(...))`；`_clearData()` 与设备表清空分支调用 `clear()`，断连 / 切换路由器 / 退出时在途查询作废。
- `desktop/lib/ui/pages/overview_page.dart`：仪表盘设备卡与「连接设备 · 详情」的标题改走 `deviceDisplayLabel`；详情 note 仅在名字来自反查时追加「· 名字来自反查」（租约主机名已有「主机 …」不重复），没有名字不加解释；顺序保持路由器返回顺序不重排。
- 新增 `desktop/test/device_names_test.dart` 26 项：方案 §4.3 真实报文 golden（70 字节成功 / 64 字节 bogon）、解析边界（ID / QR / TC / RCODE / AN / 截断 / 压缩指针成环越界 / 保留位型 / CNAME+TXT 跳过按 RDLENGTH 推进 / RDATA 内压缩指针）、清洗、展示优先级、正负 TTL（注入时钟）、同 IP 换 MAC 失效、设备消失 prune、`clear()` 在途作废、LRU 上限、多设备通知合并、`dispose()` 后晚到回包不抛不通知、`.lan`、不可用 IP / 非 IPv4 路由器地址不发包、静默超时、端口关闭、双候选一死一活；全部本机 loopback 假 DNS，离线可跑。
- **验证**：`flutter analyze` 0 issues、`flutter test` 123 项全部通过（含 0.9.1.4 安卓/桌面既有 97 项 + 新增 26 项）；真机只读探针（走真实 `DeviceNameBook` + 当前 R4AC 设备表）：`192.168.60.52 → LAPTOP-HS7JNVG9`，其余 bogon / 不可达设备回退 IP 或 MAC，6 台设备一轮只触发 1 次合并通知；未弹窗口。
- **版本**：`kAppVersion=0.9.2`（pubspec `0.9.2+14`，versionCode 14），纯前端版本，路由器端组件包保持 0.8.5 不变；桌面端与安卓端共用 `desktop/lib`，安卓端同享本功能（CI 同出 APK 资产，0.9.1.4+ 可一键更新）。

## 0.9.1.4（纯前端版本）· 2026-12-26

### 安卓端：一键更新（App 内下载 APK + 系统安装器）（安卓/桌面端）

- **安卓一键更新**：更新页查到带 `grayrouter-desk-<版本>-android.apk` 资产的新正式版时显示「安卓版 · 可一键更新」；点「下载并更新」→ 先确认「安装未知应用」权限（未授权时跳系统设置页并提示返回后重试）→ App 内下载 APK（带进度）→ sha256 校验（有 `.sha256` 资产时强制校验）→ 通过 `MethodChannel`（`com.grayrouter.grayrouter_desk/install`）调系统安装器弹安装界面，点「安装」即可覆盖更新。没带 APK 的版本仍回退「打开发布页下载」手动安装。
- **原生侧**（`android/`）：`MainActivity.kt` 新增安装通道（canRequestInstall / openInstallSettings / installApk，FileProvider `content://` 交给 `ACTION_VIEW`）；`AndroidManifest.xml` 加 `REQUEST_INSTALL_PACKAGES` 与 FileProvider；`res/xml/file_paths.xml`（cache-path）；`app/build.gradle.kts` 加 `androidx.core` 依赖。
- **固定发布签名**：Android release 改用仓库内公用 keystore `android/keystore/grayrouter-release.jks`（本地与 CI 共用，密码见 `android/keystore/README.md`；`android/.gitignore` 放行 keystore）。安卓覆盖安装/一键更新要求新旧包同一签名——此前 debug 签名的旧 APK 首次需卸载重装。
- **发版资产**：`tool/pack_release.py --android` 产出 `grayrouter-desk-<ver>-android.apk` + `.sha256`（校验 APK 内嵌组件包版本）；`.github/workflows/openwrt-lite.yml` 新增 `android` job（analyze / test / build apk / 打包上传），`release` job 汇总安卓 APK 资产。
- **测试**：`desktop/test/core_test.dart` 补 APK 资产命名与带 APK 的版本挑选用例；`flutter test` 97 项通过。
- **验证**：`flutter analyze` 0 issues；`flutter test` 97/97；`flutter build apk --release` 成功（56.2MB，versionCode 13，apksigner 验签 `CN=GrayRouter Desk`）；`pack_release.py --android` 本地跑通。
- **版本**：`kAppVersion=0.9.1.4`（pubspec `0.9.1+13`），纯前端版本，路由器端组件包保持 0.8.5 不变。

## 0.9.1.3（纯前端版本）· 2026-12-26

### 桌面端：防重复开启（单实例）（桌面端）

- 新增 `desktop/lib/core/single_instance.dart`：Windows 会话级命名互斥体 `Local\GrayRouterDesk.SingleInstance.v1`；第二次启动用 `EnumWindows` 按窗口标题 `GrayRouter Desk`（排除本进程 PID）找到已运行窗口，最小化则 `SW_RESTORE`、否则 `SW_SHOW` + `SetForegroundWindow`，然后新进程退出；FFI 失败按放行启动（fail-open）。
- `desktop/lib/main.dart`：启动第一步先 `SingleInstance().tryAcquire()`，已有实例则 `exit(0)`；`main_preview.dart` 不变（预览可与正式版同时开）。
- 新增 `desktop/test/single_instance_test.dart` 3 项（互斥体二次获取失败 / 释放后可再获取、不同互斥体名互不影响、默认互斥体名与窗口标题）。
- **验证**：`flutter analyze` 0 issues、`flutter test` 96 项通过、Windows release 构建通过。
- **版本**：`kAppVersion=0.9.1.3`（pubspec `0.9.1+12`），纯前端版本，路由器端组件包保持 0.8.5 不变。

## 0.9.1.2（纯前端版本）· 2026-12-26

### 桌面端：界面文案去冗（简洁化）（桌面端）

- **总体**：删掉解释原理、列文件路径、讲实现细节、重复描述状态的字；每个控件只留标题 / 状态 / 动作，必要提示压到一行以内。功能与入口不变，折叠层（`GrDetailRow` 详情面板、展开后的原生功能长文）与确认对话框只压缩不删除。10 个界面源文件净减约 330 行说明性文案。
- **仪表盘**（`desktop/lib/ui/pages/overview_page.dart`）：伪装卡删除状态副文（「各伪装模块已生效 / 已关闭，点上方大圆开关开启」）；设备卡、服务卡删除底部脚注；内存 / 存储 / 运行 / 速率 / 服务 / 设备详情面板的说明改为短语；未连接 / 未安装空态引导压成一句。
- **组件页**（`desktop/lib/ui/pages/components_page.dart`）：删除页首说明 InfoBanner；空态、不支持横幅、卸载伪装 / 卸载深澜 / 导入确认框、基础组件四项说明与「校验与维护」文案压短；「展开详细配置与说明」改为「展开详细配置」。
- **伪装配置**（`desktop/lib/ui/pages/camo_config.dart`）：删除总开关卡三态状态副文；「四层原理」改为「模块说明」，四项各留一句用途。
- **深澜配置**（`desktop/lib/ui/pages/srun_config.dart`）：删除自动认证卡三态长句（保留「已开启 / 未开启」胶囊与守护胶囊）；删除密码 / 自定义类型 / 门户域名等字段的常驻帮助与「自动检测门户」旁 generate_204 说明，密码只留一行「已保存的密码不会回显」；删除底部测试登录脚注；`operatorCn('')` 改为「校园网（默认）」；保存校验提示压短。
- **体检**（`desktop/lib/ui/pages/check_page.dart`、`desktop/lib/core/guide.dart`）：`CheckSummary` 删除 `sub` 字段，汇总卡只留结论 + 数量胶囊 + 「重新体检」；删除页底脚注；空态引导压成一句。
- **设置 → 外观**（`desktop/lib/ui/pages/settings_page.dart`）：删除主题 / 明暗 / 液态玻璃 / 页面切换动画四段的档位解释长句与卡片副标题（「（默认）」仍标在对应档位）；删除偏好文件路径脚注，「恢复默认外观」只留按钮；深色标签改「深色（默认）」、动画平滑改「平滑（默认）」、OLED 行只留标题 + 开关。
- **设置 → 连接与信任**（`desktop/lib/ui/pages/settings_page.dart`）：删除连接卡副标题、`_field` 的 helper 参数及各字段常驻帮助、自动探测旁长说明，删除配置文件路径脚注；私钥 / 密码 label / hint 压短；「安全与信任」正文压成一句；「OpenWrt 原生功能」折叠摘要压成一行（「展开全部」后仍完整显示原文）；「关于」压成一行版本信息并去掉 4 个技术胶囊。
- **设置 → 日志**（`desktop/lib/ui/pages/settings_page.dart`）：删除日志 / 诊断 / 深澜体检三页签底部的来源与命令脚注；空态为「暂无内容。」。
- **设置 → 软件更新**（`desktop/lib/ui/pages/update_page.dart`）：删除「更新流程（全部由路由器端执行）」SectionTitle 与 `_FlowCard`（6 条步骤）；删除桌面端更新副标题与 3 个技术胶囊，仅保留「安装版 · 可一键更新 / 便携版 · 打开发布页」状态；状态描述为空时不再占行；确认框保留关键后果与「期间请不要断电或关闭程序」。
- **切换模式与导航**（`desktop/lib/ui/guide_actions.dart`、`desktop/lib/ui/shell.dart`）：切 Router / 切回 AP 确认框与横幅压短（保留断开连接、180 秒重连并确认、否则自动回滚等关键后果）；侧栏导航副标题压短。
- **预览入口**（`desktop/lib/main_preview.dart`）：新增仅预览用的 `GR_PREVIEW_EXPAND`（base / camo / srun，自动展开对应组件详细配置），不影响正式入口。
- **测试**（`desktop/test/appearance_test.dart`、`guide_test.dart`、`guide_ui_test.dart`）：同步更新硬编码旧文案断言（`CheckSummary.sub` 删除后移除对应 6 条断言）。
- **验证**：`flutter analyze` 0 issues、`flutter test` 93 项全部通过；Windows 真实窗口截图走查（深 / 浅外观、连接与信任、仪表盘、体检、组件含伪装 / 深澜展开配置、软件更新、认证日志）无溢出 / 截断；路由器端脚本 / 配置零改动。
- **版本**：`kAppVersion=0.9.1.2`（pubspec `0.9.1+11`），纯前端版本，路由器端组件包保持 0.8.5 不变。

## 0.9.1.1（纯前端版本）· 2026-12-26

### 桌面端：多主题预设 + 明暗三档 + 纯黑背景（桌面端）

- **主题预设**（`desktop/lib/core/theme_presets.dart`、`desktop/lib/ui/theme.dart`）：新增 8 套内置主题（`strait_blue` 海峡蓝 / `aurora_cyan` 极光青 / `dusk_purple` 暮紫 / `sakura_pink` 樱粉 / `sunset_orange` 落日橙 / `amber` 琥珀 / `moss_green` 苔绿 / `graphite` 石墨），每套只存「种子色 + prism_ui `ColorStyle`」，角色色仍由 `seededColorScheme` 现场生成；`buildGrTheme` 改为 `buildGrTheme(brightness, {preset, pureBlack})` 并按 (种子, 风格, 亮度, 纯黑) 缓存 `ThemeData` 实例（同参数复用同一实例，避免每帧重建与 PrismApp 内置 `ThemeCrossFade` 在档位变化时误触发）；默认「海峡蓝」种子 `#007AFF` + vivid 与 0.9.0.1 完全一致。来源署名（Nord / Catppuccin Mocha / Dracula / Gruvbox，均 MIT）写入 `openwrt-lite/THIRD_PARTY.md` 新增段落。
- **明暗与纯黑**（`desktop/lib/main.dart`、`desktop/lib/core/ui_prefs.dart`）：`UiPrefs` 新增 `ThemeBrightnessMode { dark, light, system }`、`themeId`、`pureBlack`（偏好文件 version 3：`{themeId, brightness, pureBlack, glass, motion}`），v1 / v2 旧文件自动迁移保留玻璃 / 动效档位，未知 id 与非法枚举回退默认（海峡蓝 · 深色 · 非纯黑）；`GrayRouterApp` 把 `themeMode` / `theme` / `darkTheme` 接到偏好（`pureBlack` 只作用于深色，走 prism_ui `ColorSchemeExtension.toPureBlack`）；`prismThemeMode` 映射到 prism_ui `ThemeMode`，跟随系统由 prism_ui 按 `platformBrightness` 实时切换。`UiPrefs.isDefault` 覆盖 5 项，`resetDefaults` 全量复位。
- **动效「无」档注入位置**（`desktop/lib/main.dart`）：`MediaQuery(disableAnimations: true)` 从 `PrismApp.builder` 移到 PrismApp 外层（恒包一层 MediaQuery，结构不随档位变），使 prism_ui `ThemeCrossFade` 自身上下文的 `disableAnimations` 生效——切档位 / 切主题不再播主题交叉淡化，且切档不丢当前页签。
- **硬编码色收起**（`desktop/lib/ui/pages/overview_page.dart`、`desktop/lib/ui/shell.dart`）：仪表盘两处强调色改为 `cs.warning` / `cs.tertiary`；侧栏背景光晕两处 `#BF5AF2` / `#5E5CE6` 改为 `cs.tertiary` / `cs.secondary` 低透明；标题栏窗口按钮（最小化 / 最大化 / 关闭，`_WindowControls`）字形改为跟随 `Theme.of(context).brightness`（原先写死 `Brightness.dark`，浅色下白图标几乎看不见，走查浅色仪表盘时发现并修复，`test/appearance_test.dart` 补断言）。其余透明 / 阴影 / 黑保留。
- **设置 → 外观**（`desktop/lib/ui/pages/settings_page.dart`）：新增「主题」段（8 个 `_ThemeSwatch` 预览卡，`ValueKey('gr-theme-<id>')`，显示「当前：<名> · <来源>」）、「明暗」段（`SegmentedControl<ThemeBrightnessMode>` 深色 / 浅色 / 跟随系统 + 分档说明）、深色 / 跟随系统下显示「纯黑背景（OLED）」`GrSwitch`（`ValueKey('gr-oled-switch')`，浅色档隐藏）；副标题与「恢复默认外观」文案改为覆盖 5 项；玻璃 / 动画两段原样保留。
- **验证**：`flutter analyze` 0 issues、`flutter test` 93 项通过（新增 `test/theme_test.dart` 5 项：预设表完整性 / 默认主题与 0.9.0.1 颜色逐位一致 / 8 套暗亮主色互异 + 缓存复用 / 纯黑仅深色生效 / 8 套 × 深浅 × 纯黑 WCAG 对比度断言（正文与容器 ≥ 4.5、主色按钮 ≥ 3.0）；扩展 `test/core_test.dart` UiPrefs 用例与 `test/appearance_test.dart` 2 项界面装配测试，覆盖主题点选、明暗切换、OLED、跟随系统随平台亮度实时生效、动效「无」档注入到 PrismApp 外层）；另在 Windows 真实窗口截图走查（`main_preview.dart` 新增 `GR_PREVIEW_THEME` / `GR_PREVIEW_BRIGHTNESS` / `GR_PREVIEW_PUREBLACK` / `GR_PREVIEW_INDEX` 环境变量，只覆盖内存偏好不写盘）：仪表盘 / 组件 / 体检 / 设置各页 × 深 / 浅 / 纯黑 × 海峡蓝 / 暮紫 / 樱粉 / 极光青 / 落日橙，浅色与纯黑均通过，期间发现并修复标题栏窗口按钮写死深色字形的问题（见上）；路由器端脚本 / 配置零改动。
- **版本**：`kAppVersion=0.9.1.1`（pubspec `0.9.1+10`），纯前端版本，路由器端组件包保持 0.8.5 不变。

## 0.9.0.1（纯前端版本）· 2026-12-25

### 桌面端：仪表盘「下一步」引导 + 体检结果映射 + 若干去噪（桌面端）

- **仪表盘 Hero 卡**（`desktop/lib/core/guide.dart`、`desktop/lib/ui/guide_actions.dart`、`desktop/lib/ui/pages/overview_page.dart`）：原「伪装 / 模式 / 校验」三颗重复胶囊改为一行结论 + 唯一「下一步」按钮，按优先级（未连接 → 基础组件未装 → AP 桥接 → 未装深澜组件 → 未填深澜账号 → 未认证 → 伪装未装 / 未开 → 正常上网）只显示当前卡住的一步；按钮只调用既有 `AppState` 方法或跳页，完成后按最新状态自动呈现下一步（不新增页面、不记忆步骤）。
- **配置体检页**（`desktop/lib/ui/pages/check_page.dart`）：不再直出路由器端 hint；按体检项 id + 状态映射为一句人话（`guideForCheckItem`），能直接处理的项给唯一动作按钮（切换 Router 仍走既有确认弹窗与 180 秒自动回滚）；汇总改结论式（`summarizeCheck`：「N 项全部通过 · 正常」/「有 N 项需要处理」/「没有必须处理的项目」），逐项排序不足 → 警告 → 提示 → 通过（`sortCheckItems`，同级稳定）；空态 / 页脚去命令行字眼；路由器端 `check-config --json` 未改。
- **一次性深链与折叠**：`AppState.pendingComponentExpand` / `pendingSettingsTab` 一次性跳页（深澜卡未填账号、体检「去填账号」→ 组件页自动展开深澜配置；体检「去更新」→ 设置「软件更新」页签）；设置 → 连接与信任底部原生功能长文默认折叠为 2–3 行摘要、可展开看原文；选私钥改用项目已有 `file_selector`（不再调外部文件框命令）。
- **仪表盘后台静默刷新**（`AppState.silentRefresh`）：仅仪表盘可见、已连接、非忙碌、非连接中时每 20 秒只读刷新一次（与手动刷新同一套 `_refreshInner`），不置 busy、不显示进度条，失败静默（连接 / 认证 / 指纹类错误只更新连接状态）。
- **设备详情**：无线设备显示「已连接 X 分钟 / 小时 / 天」（`connectedDurationCn` 解析路由器端 `devices` 已返回的 connected 秒数）。
- **验证**：`flutter analyze` 0 issues、`flutter test` 86 项通过（新增 `test/guide_test.dart` 34 项判定真值表 + `test/guide_ui_test.dart` 7 项界面装配测试）；路由器端脚本 / 配置零改动。
- **版本**：`kAppVersion=0.9.0.1`（pubspec `0.9.0+9`），纯前端版本，路由器端组件包保持 0.8.5 不变。

## 0.8.5.1（纯前端版本）· 2026-12-25

### 设置页刷新入口去重（桌面端）

- **刷新入口只保留顶栏一个**（`desktop/lib/ui/shell.dart`、`desktop/lib/ui/pages/settings_page.dart`）：设置 → 认证日志 / 诊断信息 / 深澜体检原先同时出现顶栏「刷新状态」、侧栏底部「刷新状态」与页面头部「刷新」三个按钮；现在侧栏底部刷新按钮移除，设置页头部只保留「复制到剪贴板」（与 Ubuntu Soft Router 客户端 U1 去重同一约定）。
- **顶栏刷新联动当前日志页签**：`SettingsPage` 监听 `AppState.lastSync` 变化，全局刷新完成后若停在认证日志 / 诊断信息页签则自动重新读取对应文本；深澜体检结果（`srunCheck`）随 `_refreshInner` 的全局刷新一起更新；空态提示改为「点击右上角「刷新」重新读取」。
- **验证**：`flutter analyze` 0 issues、`flutter test` 45 项通过（新增 `test/settings_refresh_test.dart`：认证日志 / 诊断信息 / 深澜体检三页签仅 1 个刷新入口、设置页内无刷新按钮且保留复制、侧栏旧「刷新状态」按钮已移除）。
- **版本**：`kAppVersion=0.8.5.1`（pubspec `0.8.5+8`），纯前端版本，路由器端组件包保持 0.8.5 不变。

## 0.8.5（全量版本）· 2026-12-24

### 仪表盘 UI 去重 + 连接设备数据修复（桌面端 + 路由器端脚本）

- **仪表盘窄窗去重**（`desktop/lib/ui/pages/overview_page.dart`）：flow 布局（窗宽 <860）下 `_ModeBarCard` 与 `_IpCard` 旧版「网络模式」块同屏，出现两条一样的「AP 桥接 | Router 路由」；删掉 `_IpCard` 内重复块，模式切换只留控制行 `_ModeBarCard` 一条。
- **网络信息卡可读性**：宽屏 4 列 `_IpSummaryCard` 由三列横排改纵排（标签 + 完整值），网关 / DNS / WAN IPv4 不再被挤成「192.168....」。
- **路由器端 `devices()` 修复**（`files/usr/sbin/grayrouter-owrt`）：① 频段改从 `iw dev <if> info` 的 `channel 149 (5745 MHz)` 取 MHz 判 2.4G/5G（旧版把信道号 149/6 当 MHz 匹配，band 永远 "?"）；② 站点记录改为 Station 边界/END 输出——`connected time` 行在 `signal` 之后，旧版在 signal 行就打印导致 connected 永远 "-"。
- **验证**：`sh -n` 通过；新脚本上传 R4AC `/tmp` 实测 `devices --json` 输出 `band:"5G"`、`connected:"27782"`（旧版 `?` / `-`）；`flutter analyze` 0 issues、`flutter test` 44 通过。
- **版本**：`kAppVersion=0.8.5`（pubspec `0.8.5+8`）＝ `openwrt-lite/VERSION=0.8.5`，全量版本（桌面端 + 路由器端组件包）。

## 0.8.4.1（纯前端版本）· 2026-12-23

### 设置 → 外观：页面切换动画改为 FlClash 同款「无 / 平滑 / 淡出」三档，方向随导航布局

- **三档改造**（`desktop/lib/core/ui_prefs.dart` `MotionMode`）：`none` 无（0ms，向 prism_ui 注入 `MediaQuery(disableAnimations: true)`，外壳/详情面板/侧栏/进度条动效归零）/ `smooth` 平滑（默认，300ms + `Curves.easeOut` 整页滑动，对齐 FlClash `TabAnimation.slide` 与 `kTabScrollDuration`）/ `fade` 淡出（220ms + `Curves.easeInOut` 交叉淡化，对齐 FlClash「淡入」/ prism_ui `fadeTabDuration`·`fadeTabCurve`）；液态玻璃档位（关闭/标准/极致）沿用 0.8.4。`ui_prefs.json` 升 `version: 2`，0.8.4 写入的旧档位读入自动迁移：`off→none`、`subtle→fade`、`standard→smooth`、`soft→smooth`，未知值回落默认（极致 + 平滑）。
- **新动效实现**（`desktop/lib/ui/page_motion.dart` `GrPageMotion`）：`shell.dart` 的 `AnimatedSwitcher` 过渡改为按档位输出整页位移或交叉淡化（`direction` 随侧栏页签顺序：去往更靠后页签新页从右/下进、旧页向左/上出）；轴随导航布局——窄窗（<600，底部 `NavigationDock`）`Axis.horizontal` 左右滑，桌面侧栏布局 `Axis.vertical` 上下滑；控件结构恒定，切档不重建页面子树（设置页仍停在「外观」）。
- **界面**：设置 → 外观 动画分段改为「无 / 平滑 / 淡出」，默认 = 极致液态玻璃 + 平滑；说明文案写明平滑的横/纵方向规则；「恢复默认外观」回 极致 + 平滑。
- **验证**：`flutter analyze` 0 issues、`flutter test` 44 项通过（`core_test` 39 + 重写 `appearance_test` 5：三档映射与仅 none 注入 disableAnimations / 设置→外观 切换不丢页签与恢复默认 / Shell 时长与方向 / `GrPageMotion` 三档位移与透明度 / 窄窗底部导航左右滑与桌面侧栏上下滑）；真机 Release 预览逐档切换、重启持久化、恢复默认并截图核对。
- **版本**：`kAppVersion=0.8.4.1`（pubspec `0.8.4+7`），纯前端版本，路由器端组件包保持 0.8.3。

## 0.8.4（纯前端版本）· 2026-12-23

### 设置 → 外观：液态玻璃与页面切换动画可选档位（FlClash 同款自定义强度）

- **液态玻璃档位**（`desktop/lib/core/ui_prefs.dart` `GlassMode`）：关闭 / 标准 / 极致（默认）。映射 `PrismApp(liquidGlass:)` → `null` / `LiquidGlassQuality.standard` / `LiquidGlassQuality.ultra`；关闭时 `GrCard(glass: true)` 退回实色卡片，`LiquidGlassHost` 停用，不运行 `liquid_glass.frag` 着色器。
- **页面切换动画档位**（`MotionMode`）：关闭 / 精简 100ms / 标准 200ms（默认）/ 柔和 320ms 淡入 + 轻微上移。关闭时向 prism_ui 注入 `MediaQuery(disableAnimations: true)`，外壳页签切换、详情面板（基准 250ms 按档位缩放）、侧栏展开与进度条动画时长归零。
- **持久化**：`%APPDATA%\GrayRouterDesk\ui_prefs.json`（设备本地偏好，不随 `config.json` 导出/导入，不含连接信息；文件损坏或未知值回落默认）。默认值 = 0.8.3.1 观感，老用户升级后观感不变。
- **界面**：设置页顶部由 5 段扩为 6 段（新增「外观」），含两个档位 `SegmentedControl`、当前档位说明、「默认 / 已自定义」状态胶囊与「恢复默认外观」按钮；`kAppVersion=0.8.4`（pubspec `0.8.4+6`），纯前端版本，路由器端组件包保持 0.8.3。
- **验证**：`flutter analyze` 0 issues、`flutter test` 42 项通过（UiPrefs 4 项：默认值 / JSON 往返与非法值回落 / 档位映射 / 写盘与恢复默认；发布后补充 `test/appearance_test.dart` 3 项界面装配测试：GrayRouterApp 档位映射与 disableAnimations 注入 / 设置→外观 点击切换与恢复默认 / Shell 切换时长，`UiPrefs.debugFilePath` 测试隔离）。

## 0.8.3.1（纯前端版本）· 2026-12-22

### 仪表盘上传/下载实时流量曲线（FlClash 同款）+ 纯前端版本机制

- **流量曲线**：仪表盘上传/下载卡复用 `prism_ui` 0.1.3 自带 `LineChart`（FlClash 同源：2px 描边 + 14% 填充 + 高斯平滑），参数对齐 FlClash `trafficSampleLength=30` / `_minSpeedScale=8 KiB/s`；独立 `TrafficMeter`（`desktop/lib/core/traffic_meter.dart`）经现有 SSH 执行 `cat /proc/net/dev` 做 1Hz 差分，只在仪表盘可见时采样，断开/忙碌清空，路由器端零改动。
- **界面**：卡片标题行加「峰值 X/s」、大号实时速率、「累计 · 接口」，`GrCard(clip: true)` 圆角裁切；详情面板实时速率改走同一计量并加「窗口峰值」行；1Hz 只局部重建卡片/已展开面板，不整页刷新。
- **纯前端版本**：`kAppVersion=0.8.3.1` 与 `openwrt-lite/VERSION=0.8.3` 解耦（pubspec `0.8.3+5`）；`pack_release.py --desktop-only` 只打桌面端 setup/zip + sha256、跳过 tar.gz；`desktopVersionFromTag` 放宽到 3~4 段（`openwrt-lite-v0.8.3.1`）。0.8.3 及更早客户端看不到四段 tag，需手动覆盖安装一次，0.8.3.1 起可在线升级。
- **工程**：新增独立 CI 工作流 `.github/workflows/openwrt-lite.yml`（sh -n / analyze / test / build / pack；`openwrt-lite-v*` tag 自动发布 Release）；仓库根 `LICENSE` 统一为 GPL-3.0；真机截图入 `openwrt-lite/docs/screenshots/`。
- **验证**：`flutter analyze` 0 issues、`flutter test` 35 项通过、Release 构建真机连 R4AC 截图确认上传/下载曲线与峰值显示正常。

## 0.8.3 · 2026-12-21

- 维护版本：桌面端在线更新新增排查日志 `%TEMP%\GrayRouterDeskUpdate\update-trace.log`；路由器端无功能改动，版本号同步 0.8.3。详见仓库根 `CHANGELOG.md`。

## 0.8.2 · 2026-12-21

- 维护版本：在线更新启动安装器时追加 `/LOG=<%TEMP%\GrayRouterDeskUpdate\install.log>`；路由器端无功能改动，版本号同步 0.8.2。

## 0.8.1 · 2026-12-21

- 维护版本：仅版本号同步（在线更新链路实测目标）。详见仓库根 `CHANGELOG.md`。

## 0.8.0 · 2026-12-21

- 桌面端在线更新（设置 → 软件更新 → 桌面端在线更新：检查 GitHub 正式版 → 下载 setup → sha256 校验 → 静默接替安装并重启）、Inno Setup 安装版、`pack_release.py`。

> 0.1.0–0.8.0 完整逐版记录见仓库根 [`CHANGELOG.md`](../CHANGELOG.md)。
