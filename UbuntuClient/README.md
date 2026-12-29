# Ubuntu Soft Router · 管理客户端

Flutter + **prism_ui**（FlClash 同款液态玻璃）桌面客户端：用来管理跑 Ubuntu 的软路由。
后端沿用路由器上已有的 grayrouter 脚本（**SSH + ctl 文件通道**），本客户端不改后端。

## 当前版本与下载（Ubuntu 线，2026-12-29）

| 东西 | 版本 | Release 资产 | 说明 |
|---|---|---|---|
| Windows 客户端 **Ubuntu Soft Router** | 1.55.10 | `UbuntuSoftRouter-1.55.10-windows-x64.zip` | 解压后双击 `ubuntu_soft_router.exe`；源码 `UbuntuClient/`（Flutter，8 页：总览 / 设备 / 无线 / 组件 / 系统 / 测速 / Docker / 连接；1.55.10 起为 8 页） |
| Ubuntu 脚本包 **GrayRouter** | 1.59.2 | `GrayRouter-1.59.2.zip` | 已签名（`SHA256SUMS.sig`，Ed25519）；解压后双击 `GrayRouter-安装.desktop` 或 `sudo bash install.sh`；源码 [`Ubuntuflie/`](../Ubuntuflie/) |

- Release 页：[`v1.55.10`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/v1.55.10) · 发布说明 [`docs/release-v1.55.10.md`](../docs/release-v1.55.10.md) · 校验 `SHA256SUMS`。
- 客户端首次连上要核对 SSH 主机指纹（TOFU）；脚本包更新会验签并拒绝降级。
- **移除客户端 QQBot 管理页（2026-12-29，1.55.10，纯客户端、0 后端改动）**：客户端 9→8 页，删除 QQBot 页及专属代码/测试/`qr_flutter` 依赖；后端 QQBot 能力、容器、登录状态与名单全部保留，改由 AI（SSH + ctl 队列）或 AstrBot 6185 / NapCat 6099 网页管理，详见 [`../docs/qqbot-manual.md`](../docs/qqbot-manual.md)。验收：analyze 0、93/93 测试、Windows release 构建成功、16 张 8 页深浅截图+OCR、真机只读核验。
- **全站多主题 UI（2026-12-28，1.55.10，纯客户端）**：6 套内置主题（深海蓝 / 松石青 / 苔原绿 / 琥珀 / 绯霞 / 暮山紫）× 深色 / 浅色 / 跟随系统，标题栏调色盘打开「外观」面板实时预览并持久化；页面统一页头、卡片、按钮、表格、图表与弹层令牌（2026-12-29 移除 QQBot 页后为 8 页）；内容区实色、玻璃仅外壳；`config.json` 新增 `themePreset`（缺省/非法回落 `deep_sea`），旧配置与 Docker/QQBot 后端行为保持不变。验收记录见 AI Profile 68 快照（最终观感待主人目视抽查）。
- **客户端 1.55.4 + 脚本包 1.56.0（2026-12-24）新增**：「测速」页 —— 网速（清华 TUNA/腾讯云/华为云/阿里云/Cloudflare + 自定义）、网站连通性（bilibili/baidu/GitHub/ChatGPT + 自定义）、游戏延迟（CS2 完美世界/CS2 Steam/完美平台 + 自定义）；全部在路由器上执行（ctl `comp-call` → `speedtest` 随包组件），客户端只发调用并展示；新脚本包 1.56.0 随包带该组件（先更新脚本包再用）。详见 `../docs/release-v1.55.4.md`。
- **1.55.3**：连接探测 P2 —— mDNS 服务浏览 + 连接页「扫描局域网」（/24 TCP 22，可取消）+ autoConnect 失败自动轻量发现（非指纹/门禁时）。详见 `../docs/release-v1.55.3.md`。
- **1.55.2**：设备类型识别 +「只连 Ubuntu」门禁（连接前 banner 预检 → 认证后 `/etc/os-release` 判定；非 Ubuntu 默认拦下，可「仍然连接（不推荐）」）。详见 `../docs/release-v1.55.2.md`。
- **历史（1.52.x 及以前）**：Windows 面板是 `Windowsfile/` 的 NetPanel（.NET 10）；下面「快速开始（Ubuntu）」「从 Windows 面板部署」「Windows 面板」等段落是那一时期的说明，保留供参考（当时的压缩包版本号停在 1.51.x）。

> **Ubuntu 线（2026-12-29）**：Windows 客户端是新版 **Ubuntu Soft Router**（`UbuntuClient/`，Flutter）——**当前 Release [`v1.55.10`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/v1.55.10)**（`UbuntuSoftRouter-1.55.10-windows-x64.zip` + `GrayRouter-1.59.2.zip` + `SHA256SUMS`）：客户端升级全站多主题 UI（6 套主题 × 深/浅/跟随系统），9→8 页移除 QQBot 页并清理专属依赖，QQBot 改由 AI/网页管理（见 [`../docs/qqbot-manual.md`](../docs/qqbot-manual.md)）；脚本包沿用已签名 1.59.2（与 v1.55.9 相同，无需重装）。上一版 `v1.55.9` 修 QQBot 登录探测限流、切号自动登录不匹配与 AstrBot 面板密码托管。旧的 `Windowsfile/` NetPanel（.NET，1.52.x 及以前）是历史客户端，**保留不删**；**根 README 下方 1.52 时代的 NetPanel 说明为历史**，新客户端用法看本文、发布说明看 [`../docs/release-v1.55.10.md`](../docs/release-v1.55.10.md)。


界面观感与 **FlClash v0.9.3** 同源（prism_ui 0.1.3 设计系统、自绘描边图标、环境光背景；2026-12-28 起 6 套内置主题、内容区实色卡片、玻璃仅外壳）。

## 功能（8 页，2026-12-29 起移除客户端 QQBot 页）

| 页 | 内容 |
|---|---|
| **连接** | 主机地址 / 端口 / 用户名 / 私钥路径（可选）/ 密码（可选，仅内存不落盘）；「连接并测试」；「启动时自动连接」开关（config.json `autoConnect`）；**SSH 主机指纹 TOFU**：首次连接显示 `SHA256:…` 指纹要求「信任并继续」（存 exe 同目录 `known_hosts.json`），之后自动比对；指纹变了报警并拒绝（防中间人）；**设备类型识别 +「只连 Ubuntu」门禁（1.55.2+）**：连接前 SSH banner 预检（dropbear / 未标 Ubuntu 的 OpenSSH → 直接拦下、不发凭据）→ 认证后 `/etc/os-release` 判定（非 Ubuntu 自动断开；可「仍然连接（不推荐）」，只对当前 host:port 一次）；**连接探测 P2（1.55.3+）**：打开连接页自动 mDNS 浏览（`_grayrouter._tcp` / `_ssh._tcp` / `_workstation._tcp`）+「扫描局域网」按钮（本机私网 /24、TCP 22 并发 24 / 500ms / 可取消）+ 自动连接失败后自动跑一次轻量发现 |
| **总览** | FlClash 仪表盘同款布局（4 / 2 / 1 列 + standard / compact 密度）：运行状态主卡（中性卡片：主机名、在线、外网 ping、WAN、运行时长、负载·温度）、上传/下载速率（每 2 秒采样 `/proc/net/dev` + LineChart 曲线）、无线频段条（5 GHz / 2.4 GHz，`›` 进无线页）、自动刷新/实时速率开关、内网地址（可复制）、存储与内存进度条（同 FlClash MemoryInfo 样式，点详情从**右侧滑出面板**）、服务状态 7/7、物理网卡表 + 系统信息（窗口够高时）、在线设备/网卡/服务摘要（矮窗口）。**网卡只显示物理网卡**；「在线设备」可点跳设备页，「服务状态」「物理网卡」（摘要卡与表格）可点开右侧详情面板 |
| **设备** | 顶部段控「设备｜DHCP 租约｜静态租约」+ 搜索框（名称/MAC/IP）；设备表（`dev-list`：名称/MAC/IP/接入/流量/在线/拉黑）、DHCP 租约、静态租约；拉黑 / 解黑 / 解黑全部、静态租约添加/删除、立即生效（全部先确认，危险动作红色在右） |
| **无线** | 热点概况（SSID、频段、信道、带宽、功率、国家码、客户端数）、频段+信道切换（5G：36/40/44/48/149/153/157/161/165；2.4G：1–13）、Wi-Fi 客户端（`iw station dump`）、切换说明与变更守卫状态（默认折叠，点箭头展开） |
| **组件** | 组件分区（脚本包 1.53.0+）：**基础**（14 项：core / watch / wanfail / beacon / audit / traffic / sqm / opt / band / boot / limit / devices / lan2 / usbnet）/ **认证**（深澜）/ **伪装**（UA3F）/ **自定义**（`/etc/grayrouter/components.d/<id>.json`；脚本包 1.56.0 起随包带「网络测速」）4 组卡片；状态点（运行中 / 已停止 / 未安装 / 异常）+ 版本 + 说明；「细项」展开（unit 状态 / 文件 / 最近操作）；**开启 / 关闭 / 重装 / 卸载**（确认框写影响说明，卸载红色 danger）。旧脚本包（无 comp-list）提示升级 |
| **系统** | 分 4 节：**系统**（信息卡·含「客户端 v1.55.6」+ 系统操作：重启网络 / 重启设备 / 关机 / 一键救援 / 重启服务）→ **配置与恢复**（配置快照：保存 / 软恢复 / 恢复；配置备份：查看 / 保存）→ **软件与时间**（脚本更新回滚、**时间校准**：HTTP Date 对时 + 「校准时间」「启用每小时对时」）→ **诊断**（**日志与诊断**：只读一键体检 + 日志右侧侧栏——45 个日志源 / tail 200 行 / journalctl） |
| **测速** | （1.55.4+，需脚本包 1.56.0+）三板块：**网速（下载 / 上传）** 预设清华 TUNA / 腾讯云 / 华为云 / 阿里云 / Cloudflare；**网站连通性** 预设 bilibili / baidu / GitHub / ChatGPT；**游戏延迟** 预设 CS2 完美世界 / CS2 Steam / 完美平台；每类可「自定义…」（目标存本机 `speedtest_custom.json`，每类最多 5 条）；运行中显示阶段 +「取消」，结果卡展示 Mbps / HTTP 首字节 / 平均延迟·抖动·丢包；不做历史（仅本页会话内最近一次）。组件缺失 / 关闭 / 异常 / 旧脚本包都有状态卡与去处（去组件页 / 去系统页 / 重新检查） |
> **QQBot：** 2026-12-29 起客户端不再内置 QQBot 管理页（原 1.55.9 页面提供一键安装并启动 / 页面内二维码 / 接入与切号 / 名单 / 面板密码托管 / 备份恢复 / 卸载）；后端 QQBot 与脚本包 1.59.2 能力保留，改由 AI 走 ctl 队列或主人用 AstrBot 6185 / NapCat 6099 网页管理，完整步骤与故障速查见 [`../docs/qqbot-manual.md`](../docs/qqbot-manual.md)。
| **Docker** | （批次 2，随 1.55.6 发布，需脚本包 1.58.0+）四块：**存储占用**（docker system df 只读统计，不自动清理）、**容器**（列表 + 详情侧栏 + 日志侧栏 100/200/500 行、启动 / 停止 / 重启、删除已停止容器、新建容器）、**镜像**（列表、拉取镜像、删除指定镜像）。停止 / 重启 / 删除容器 / 删镜像都要确认；运行中容器删除按钮禁用；停容器红色 danger 确认。新建容器表单支持名称 / 本地镜像 / 重启策略 no·unless-stopped·always / 网络 bridge·host / 端口映射 / 环境变量 / 目录挂载 / 立即启动，原始配置 JSON 上限 4096 字节，不自动拉镜像、不支持 command 覆盖。拉镜像走 SSH 直连 `docker pull` 600s 超时、单并发不重试；不重启 dockerd、不自动 prune、不删数据卷。旧脚本包提示升级并可「重新检查」ctl 能力 |

## 构建（Windows）

环境：Flutter 3.50.3 / Dart 3.14.3（Flutter SDK 路径不要含中文括号，建议 ASCII 目录联接）。

```bash
flutter pub get
flutter analyze          # 0 issues
flutter test             # 93 个单测
flutter build windows --release
# 产物：build\windows\x64\runner\Release\ubuntu_soft_router.exe
```

### 配置

exe 同目录的 `config.json`（不含密码）：

```json
{ "host": "192.168.60.1", "port": 22, "user": "<LINUX_USER>", "keyPath": "", "themeMode": "dark", "themePreset": "deep_sea" }
```

- `keyPath` 留空时自动尝试 `~/.ssh/id_ed25519`、`id_rsa`、`id_ecdsa`；也可以在「连接」页填私钥路径或密码（密码仅内存，不落盘）。
- `themeMode` 为外观模式：`dark`（默认）/ `light` / `system`（跟随 Windows）；`themePreset` 为主题预设：`deep_sea`（默认）/ `turquoise`（松石青）/ `tundra`（苔原绿）/ `amber`（琥珀）/ `crimson`（绯霞）/ `violet`（暮山紫）。缺省或非法值回落默认；也可在标题栏调色盘菜单打开「外观」面板实时切换，选择后写回本文件。

### 开发 / 联调钩子（环境变量，默认不生效）

| 变量 | 作用 |
|---|---|
| `USR_AUTOCONNECT=1` | 启动即静默连接（config.json 有用户名时） |
| `USR_START_PAGE=0..7` | 启动直接进入某页（0 总览 1 设备 2 无线 3 组件 4 系统 5 测速 6 Docker 7 连接） |
| `USR_OPEN_TREND=1` | 总览加载后自动打开「流量趋势」面板（截图/验收用） |
| `USR_OPEN_APPEARANCE=1` | 启动后自动打开「外观」面板（多主题截图/验收用） |
| `USR_TEST_MIN=1` | 联调：6s 后最小化窗口、2s 后还原，并把 connected/sampling/hidden 写到进程目录 `min_probe.txt`（验证最小化暂停采样） |
| `USR_NO_AUTOCONNECT=1` | 联调：本次启动不自动连接（看连接页 / 自动发现候选；正常使用不设） |

## 窗口与响应式

- **无边框窗口**（`window_manager` 0.4.0）：自绘 40px 标题栏——左=图标 + `Ubuntu Soft Router`，空白处按住拖动、双击最大化/还原；右=最小化 / 最大化↔还原 / 关闭；窗口四周 6px 拖拽缩放（`DragToResizeArea`）。
- 初始窗口 1280×720 居中；最小 1000×640（`WindowOptions.minimumSize` + `win32_window.cpp` WM_GETMINMAXINFO 双保险）。
- **窗口几何记忆**：exe 同目录 `window.json` `{x,y,w,h,maximized}`。`x/y/w/h` 始终记「正常状态」几何，最大化只记标志（取消最大化回到最大化前的尺寸）；最小化不写盘；启动时校验不合法（坏 JSON / 尺寸 < 最小 / 与所有显示器可视区交集 < 100×50）→ 回默认居中 1280×720。
- 兜底：window_manager 初始化/调用异常 → catch → 退回系统标题栏（功能不受影响）。
- **单实例（批次 1，随 1.55.6 发布）**：再次启动不再开第二个窗口；经 Win32 命名互斥体检测后恢复并置前已有窗口（最小化则还原），第二进程直接退出；FFI 异常/非 Windows 放行启动。
- **外观（2026-12-28，1.55.10）**：标题栏调色盘打开「外观」面板，6 套内置主题 × 深色 / 浅色 / 跟随系统实时切换并写入 `config.json`（`themePreset` + `themeMode`）；6×2 关键配色均过 WCAG AA 4.5:1 回归；窗口标题栏亮度随解析后的主题同步；内容区实色卡片，玻璃仅外壳。
- 版式：页面、总览网格与顶栏水平内边距统一 24px，卡片边缘与顶栏操作区对齐。
- 侧栏：窗口宽 <1080 自动收起（48px 图标栏），拉宽自动展开；也可手动折叠/展开。
- 总览：FlClash 断点（内容宽 <640 单列、<860 两列、≥860 四列；四列且宽 <1040 或高 <824 为 compact；列宽上限 440 居中）。
- 无线 / 系统：内容宽 ≥900 两栏，否则单列；设备：卡片内容宽 ≥740 表格，否则两行卡片。
- 断点常量集中在 `lib/ui/breakpoints.dart`（`GrBreakpoints`），各页引用，不散落魔数。

## 设计说明

- **轮询范围**：2s 速率采样（`/proc/net/dev`）与 15s 自动刷新只在总览页挂载时运行；Docker 15s 轮询只在页面挂载时运行（隐藏门控留 P1）。没有全局轮询。原 QQBot 页状态轮询与门控 `lib/core/poll_gate.dart` 已随 QQBot 页于 2026-12-29 一并移除。
- **前端 P0（2026-12-27，随 1.55.10 上线；QQBot 页随后于 2026-12-29 移除）**：公共件 `GrPageHeader`/`GrStatusHero`/`GrSectionCard` + QQBot 页重做（主流程去 NapCat 化、状态驱动唯一主动作、日志/诊断走右侧侧栏、高级详情默认折叠）；导航 QQBot 使用 `AppGlyphs.qrCode`。其中仅 QQBot 页使用的 `GrStatusHero`/`GrSectionCard` 已随页面移除，`GrPageHeader`/`GrCard`/`GrInset` 等通用件保留。
- **全站多主题 UI（2026-12-28，1.55.10）**：`lib/core/appearance.dart`（6 套预设解析/回落与模式枚举）、`lib/ui/theme_presets.dart`（显式 6×2 调色板 + 图表色板）、`lib/ui/theme_tokens.dart`（`GrTokens` + 根作用域 `GrTokensScope`；页面统一从令牌取色）、`lib/ui/theme.dart`（prism_ui `ColorScheme`/`ThemeData` 构造）；外观面板实时切换并持久化；状态色固定跨主题、图表用低饱和固定色板；`window_manager.setBrightness` 同步标题栏；8 页统一 `GrPageHeader`/`GrCard`/`GrInset`（原 `GrSectionCard` 仅 QQBot 用，已随页移除），不再直取 `SurfaceLevel`/`cs.success/warning`/裸色；测试门禁 `test/ui_token_gate_test.dart` 扫描 8 页禁止裸色与固定状态色直取；`test/theme_tokens_test.dart` 覆盖 6×2 对比度与 ColorScheme 对齐，`test/theme_menu_test.dart` 覆盖外观面板切换。
- **最小化 / 隐藏暂停采样（1.54.2+）**：采样闸门 = 总览挂载 && 窗口未隐藏 && 已连接。`WindowListener.onWindowMinimize/onWindowRestore` + `AppLifecycleListener`（只认 hidden/paused，`inactive` 失焦不算）→ `AppState.setWindowHidden()`；停→启时 `speed.rebase()` 一次。事件不来时退化成原行为。**Windows 实测：最小化/还原生效（USR_TEST_MIN 探针：sampling true→false→true）；锁屏时系统不让 Flutter 报 hidden/paused → 锁屏不暂停**，只保最小化这一半。
- **连接探测（自动发现，1.55.1+ / P2 1.55.3+）**：连接页打开（未连接）自动跑 `net_probe`：本机 IPv4/默认网关（Windows PowerShell `Get-NetRoute`）→ 候选（上次地址 / known_hosts / 网关 / ARP 邻居 / mDNS，`mergeCandidateSeeds` 去重）→ TCP 22 + SSH banner（2s）；候选卡点一下填入 host；连接失败后再测一次 22 端口给诊断一句；已连接时连接页顶部显示「已连接 · Ubuntu 软路由 · GrayRouter x.y.z · hostname」。**1.55.3 P2**：mDNS 浏览（`multicast_dns`，`_grayrouter._tcp` / `_ssh._tcp` / `_workstation._tcp` 白名单，1.8s 超时静默失败）；「扫描局域网」按钮（按本机地址 + 掩码，前缀 < 24 收敛到本机 /24；并发 24、单主机 500ms、可取消、只 TCP 22 + banner）；autoConnect 失败（非指纹/非门禁）自动跑一次轻量发现。只读：不登录、不试密码。
- **设备类型识别 +「只连 Ubuntu」门禁（1.55.2+）**：连接前先 TCP 22 读 SSH banner（`classifyBanner`）：含 Ubuntu → 放行；Dropbear / 未标 Ubuntu 的 OpenSSH → **不发起 SSH、不发任何凭据**，弹「目标看起来不是 Ubuntu」卡片（[取消] / [仍然连接（不推荐）]）；banner 读不到 → 不拦。认证后跑只读 `deviceProbeCommand`（`uname -s` + `/etc/os-release` 的 ID/PRETTY_NAME + `/var/lib/grayrouter/VERSION`）：`ID=ubuntu` + 有版本 → 绿条「Ubuntu 软路由 · GrayRouter x.y.z」；`ID=ubuntu` 无脚本包 → 橙条「Ubuntu · 未检测到 GrayRouter 脚本包」；其它 Linux / 未知 → **自动断开** + 门禁卡片（可仍然连接）。放行只对当前 `host:port` 生效，`disconnect()` / 取消即复位。候选行加类型徽标（`非 Ubuntu 设备 · Dropbear` 红字）。
- **busy 延后刷新**：上一操作还在 busy / connecting 时，切页的静默刷新不丢弃——记入 `AppState._deferredRefresh`，当前操作结束自动重放一次（同一页只排一次）。
- **ctl 客户端**：`CtlClient.invoke` 默认超时 30s；`invoke` 互斥串行（一次只有一个 ctl 在等）；**只读**命令超时自动换新 rid 重试 1 次，写命令不重试（防重复执行）。
- **组件动作**：客户端只做确认 + 结果提示；服务端每个写动作自带兜底（flock → comp.txn → 配置快照 → 组件备份 → 执行 → 校验 → 失败自动回滚），动作超时按 150s 等。
- **测速页（1.55.4+）**：进入先 `comp-list` 找 `speedtest`（missing / disabled / broken / ready）→ `comp-call speedtest targets` 取预设 → `run <kind> <p:id|j:base64url(JSON)>` → 每 650ms `poll <job>` 到终态；「取消」发 `cancel <job>`（状态由下一轮 poll 读回 canceled）；90 秒无终态客户端兜底取消并报 `E_TIMEOUT`；`comp-call` 不进 `readOnlyCommands`（避免 run 超时重试重复起任务），轮询自带 3 次重试；自定义目标校验（http/https、端口 0–65535、proto auto/icmp/tcp/a2s 且 tcp/a2s 必须带端口）在客户端先拦一遍。
- **Docker 页（批次 2，随 1.55.6 发布，需脚本包 1.58.0+）**：只读 `docker-overview` 15s 轮询仅页面挂载时运行（操作/拉取期间暂停）；日志侧栏 `docker-logs <name> <lines>`（100/200/500 行，脚本去 ANSI/NUL、尾部 ≤32KiB 截断）；启停/重启/删除/删镜像都先确认（停止与删除 danger），运行中容器禁止删除；拉镜像 SSH 直连 `/opt/grayrouter/bin/grayrouter-docker.sh pull <image>`（600s 超时，超时断开连接并提示重连确认，单并发不重试）；新建容器 v1 payload（base64url(JSON) 去掉 padding，经 ctl 白名单）。服务端不重启 dockerd、不自动 prune、不删数据卷，只有新建容器带 `grayrouter.managed=1` 标签。客户端只把 `docker-overview`、`docker-logs` 加入只读重试表，其余 Docker ctl 命令按写命令一次执行不自动重试。
- **详情面板（FlClash 同款右侧滑出）**：内存/存储详情、服务状态列表、物理网卡明细用 prism_ui `showSheet`（桌面端 = 右侧 `SideSheet`，宽 40% clamp 360–560）；`showSheet` 异常自动退回居中对话框。确认框 / 表单 / 命令输出仍用居中对话框。

## 与后端的约定

- **SSH 只读探针**：`hostProbeCommand`（主机/内存/磁盘/温度/频段/systemd 单元/ping/邻居数）、`wirelessProbeCommand`（iw info / station dump / reg / guard status / band.env）、`systemProbeCommand`（VERSION + ctl 命令能力探测）。
- **ctl 文件通道**：写 `/run/grayrouter/request`（`<rid> <cmd> [arg]`）→ 轮询 `/run/grayrouter/res/<rid>.json`（`state=running` 继续等，直到 `done` / `error`）。客户端侧 `invoke` 互斥串行、默认 30s 超时。
- **只读 ctl**（`CtlClient.readOnlyCommands`，超时自动重试 1 次）：`roles-get`、`wanfail-get`、`dev-list`、`dhcp-leases`、`lease-list`、`dev-names`、`snapshot-list`、`backup-list`、`opt-status`、`sqm-get`、`sqm-stats`、`limit-list`、`traffic-now`、`traffic-summary`、`traffic-report`、`cron-get`、`comp-list`、`comp-detail`、`time-status`、`diag`、`log-sources`、`log-tail`、`docker-overview`、`docker-logs`。
- **日志/诊断 ctl（1.53.2+）**：只读 `diag`（一键体检报告）、`log-sources`、`log-tail <id>`（`file:<grayrouter-*.log>` / `unit:<unit>`，最后 200 行）。
- **时间源可配置（1.53.3+）**：`/etc/grayrouter/time.conf` 里 `GR_TIME_SOURCES="https://... https://..."`（默认 baidu/qq/aliyun）。
- **能力发现 ctl（1.53.3+）**：只读 `caps`（CAPS_VERSION / VERSION / `CAP=<命令名>` × N；客户端系统页能力探测首选它，旧包回退 SSH 探针）。
- **时间 ctl（1.53.1+）**：只读 `time-status`；写 `time-sync`（HTTPS Date 对时，UDP 123 被封时用）、`time-setup`（装并启用 `grayrouter-time.timer`）。
- **流量趋势 ctl（只读）**：`traffic-report <天数>`（1–400，`grayrouter-usage.py` 的日汇总 JSON `days[{date,up,down}]` + 总计）。总览两张速率卡标题行的「流量趋势」按钮 → 右侧面板：近 7 / 30 天切换、下行/上行合计、堆叠柱状图（悬停看当天数值）、峰值日。打开面板才拉一次，不进轮询。
- **更新包签名（1.54.0+）**：`script-update`（preview 与 apply）在 `scriptpack.py` 里验 Ed25519 签名（zip 根 `SHA256SUMS.sig`，公钥内置 `TRUSTED_RELEASE_KEYS`）；缺签名/被改/未知 key 退出码 16，降级 17。客户端不用改，照常调 ctl。
- **组件 ctl（1.53.0+）**：只读 `comp-list`、`comp-detail <id>`；写 `comp-enable` / `comp-disable` / `comp-reinstall` / `comp-remove` `<id>`（id 白名单 `^[a-z][a-z0-9-]{1,31}$`；base 不可卸载、core 不可关闭、usbnet 只可重装）。
- **组件调用 ctl（1.56.0+）**：`comp-call <id> <子命令> [参数…]` → `/opt/grayrouter/components/<id>/cli.sh`（参数只许 `[A-Za-z0-9_.:@+=/-]`，无空格；入口需 root 普通文件非软链，否则 error 66）。`speedtest`：`targets` / `run <speed|web|game> <p:预设id|j:base64url(JSON)>` / `poll <job>` / `cancel <job>`；`run` 输出 `JOB=<id>`，`poll` 输出任务 JSON（`status/phase/metrics/verdict`），失败 `ERR=<码>` + `MSG=`。
- **Docker ctl（1.58.0+）**：随包脚本 `bin/grayrouter-docker.sh`（root 执行，内嵌 python3，全部 subprocess 参数数组、无 shell）。只读 `docker-overview`、`docker-logs <name> [lines]`；写 `docker-action <name> <start|stop|restart>`、`docker-remove <name>`、`docker-create <base64url(JSON)>`、`docker-image-rm <repo:tag|id>`。`docker-create` payload 仅 v1 字段 `v,name,image,restart,network,ports,env,volumes,start`，原始 JSON ≤4096 字节、base64url token 16–6000 字符（客户端提交前同校验，超限本地报 `E_BAD_ARG`，不触发 ctl 静默拒绝）；不自动拉镜像；host 网络 + 端口映射返回 `E_BAD_ARG`；启动失败 `E_START_FAILED` 且保留容器；新建容器带 `grayrouter.managed=1` 标签。响应为单行 JSON `{ok,code,message,data}`（≤60000 字节，日志/列表在脚本侧截断）。`pull <image>` 由客户端 SSH 直连执行（不经 ctl；600s 超时，写操作不自动重试）。
- **写 ctl（全部先弹确认框）**：`dev-block` / `dev-unblock` / `dev-unblock-all`、`lease-set` / `lease-del` / `lease-apply`、`wifi-5g` / `wifi-2g`（120 秒变更守卫：成功自动 `guard-ok`，否则回滚）、`sys-restart` / `sys-power`（`net-restart` / `reboot` / `shutdown`）、`rescue`、`snapshot-save` / `snapshot-restore` / `snapshot-restore-soft`、`backup-save`。
- **旧机脚本差异**：2026-12-21 真机（11-23 部署）的 ctl 脚本缺 `script-update`、`script-rollback`、`scriptpack-version-set`、`panic`、`prefer`、`checkip`、`preview`、`restore-scripts` → 系统页「脚本更新 / 回滚」自动置灰并列出缺失命令；升级脚本后刷新即自动可用。

## 目录

```
app/
├─ lib/
│  ├─ main.dart              PrismApp（LiquidGlassQuality.ultra）+ 开发钩子
│  ├─ core/                  app_state / appearance / config / ctl_client / device_type / docker / host_stats / models / net_probe / ssh_client / speedtest / window_state
│  └─ ui/                    theme / theme_presets / theme_tokens / l10n / glyphs / widgets / shell / breakpoints
│     └─ pages/              connect_page / overview_page / devices_page / wireless_page / components_page / system_page / speedtest_page / docker_page
├─ assets/
│  ├─ fonts/                 JetBrainsMono-Regular.ttf + OFL.txt
│  └─ licenses/              GPL-3.0 全文（prism_ui / FlClash）、dartssh2 MIT、multicast_dns BSD-3-Clause、window_manager MIT、screen_retriever MIT、prism_ui NOTICE、Flutter LICENSE
├─ windows/runner/           窗口入口（标题 Ubuntu Soft Router、自绘图标 app_icon.ico、版本信息）
├─ test/                     93 个单测（含 docker_test.dart、docker_page_test.dart、ui_token_gate_test.dart、theme_tokens_test.dart、theme_menu_test.dart、主题/单实例/外观回归与 6×2 WCAG 4.5:1 对比度回归）
├─ THIRD_PARTY.md            第三方组件与许可
└─ LICENSE                   GPL-3.0
```

## 许可

整体 **GPL-3.0**（根目录 `LICENSE`）。第三方组件与许可见 [THIRD_PARTY.md](THIRD_PARTY.md)，许可全文在 `assets/licenses/`。

## 已知项（2026-12-22）

- 真机 `VERSION=1.52.3`；A3 写操作已真机验收（`shutdown` / `rescue` 按方案不做；旧脚本缺命令时对应入口自动置灰）。
- ctl 偶发超时：客户端已缓解（30s + 只读重试 1 次 + 互斥串行）；设备时钟比 PC 快 ~165s 未开 NTP（建议开 NTP）。
- 无边框窗口依赖 `window_manager` 插件（`window_manager_plugin.dll`、`screen_retriever_plugin.dll` 随 exe 一起发布）；`window.json` 是运行时状态文件，首次启动不存在时走默认 1280×720 居中。
- 未做（有意）：全局轮询（仅总览页）；断点再细分（FlClash 同款 640 / 860 / 1040）。
- 组件页需要脚本包 1.53.0+（`comp-list`）；旧包会在页面提示「先到系统页做脚本更新」。
- 测速页需要脚本包 1.56.0+（随包 `speedtest` 组件 + `comp-call`）。**从 ≤1.55.0 升级需跑两遍脚本更新**：旧 scriptpack 不认识随包组件，首遍只换脚本本体，第二遍才铺装 `speedtest`（1.56.0 → 1.57+ 不需要）。
- QQBot 后端（2026-12-29 客户端移除 QQBot 页后仍保留）需要脚本包 1.59.1+（`qqbot-*` 14 条 ctl + `lib/qqbot` + 驱动）。**从 ≤1.58.0 升级到 1.59.0 需跑两遍脚本更新**：旧 scriptpack 不识别 `lib/qqbot/manifests/*.json` 且会把新目录建成 0700，首遍只换 scriptpack 自身，第二遍才铺清单并修正权限（1.59.0 起一次即可）。1.59.1 在 1.59.0 上直接升级即可。管理方式见 [`../docs/qqbot-manual.md`](../docs/qqbot-manual.md)。
- 测速后端真机已验（2026-12-25，192.168.60.1，脚本包 1.56.0）：组件 `INSTALLED=1 ENABLED=1 VER=1.56.0`；`web-baidu` HTTP 200（首字节 30ms / TLS 78ms）；`game-cs2-pw` ICMP 10.5ms / 抖动 0.8ms / 0% 丢包；`speed-tuna` 下载 77.5Mbps。客户端测速页面目视、取消、组件关闭/重装与旧脚本包状态卡仍待主人真机点验。
- 批次 1（单实例 + 多主题 + 版式对齐，2026-12-26）已过 `flutter analyze`、70 个单测与 Windows release 构建；浅色主题的全页目视、真实点击主题菜单与第二次启动唤醒窗口仍待主人真机点验。
- **全站多主题 UI（2026-12-28，1.55.10）**：`flutter analyze` 0 issues、`flutter test` 107/107 通过（含 6×2 对比度、页面令牌门禁与外观面板用例）、Windows release 构建成功（移除 QQBot 页后为 93/93）；156 张多主题截图与 OCR/颜色审计见 AI Profile 68 快照与 `plans/screenshots/ui-v3/`；最终观感、实机切换外观面板与标题栏亮度仍待主人目视抽查。
- Docker 页（批次 2，2026-12-26）需脚本包 1.58.0+（`VERSION` + `release-ubuntu.yml` 已标 1.58.0，签名包 `GrayRouter-1.58.0.zip` 与 release tag 待主人授权发布；当前路由器的 `/opt/grayrouter/bin/*` 为 root 所有，脚本包更新前 Docker ctl 命令显示升级提示）。脚本本体已在 192.168.60.1 以 `zy-star` 直接运行验证：overview / logs / pull busybox / create / start / stop / restart / remove / image-rm 与错误分支均通过，测试容器与 busybox 已清理（恢复 3 容器 / 3 镜像）。客户端已过 `flutter analyze`、86 个单测与 Windows release 构建；真机 ctl 安装后的页面目视、点击启停/删除/新建/拉取与旧脚本包提示仍待主人点验。

- QQBot 页（1.55.8，2026-12-27，脚本包 1.59.1）：已真机升级脚本包 1.59.1 并跑通 `onebot-connect`（自动建 `grayrouter-onebot` 适配器、迁移受管条目到 `onebot11_3033363202.json`、保留 `nb2`、备份、NapCat 重启、预检通过、AstrBot WebUI 200）与 `onebot-disconnect` → 再次 `onebot-connect`（断连暂停、重新接入、快速路径不重启 AstrBot）；当前 NapCat 为 `waiting_qrcode`，待主人扫码登录验证自动接入/切换与真实收发，并在名单里填管理员 QQ。上述后端接入结果继续有效；**客户端 QQBot 页已于 2026-12-29 移除**，后续按 [`../docs/qqbot-manual.md`](../docs/qqbot-manual.md) 用 AI 或网页管理。需要脚本包 1.59.1+。
