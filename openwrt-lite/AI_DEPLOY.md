# AI 一键部署说明（OpenWrt Lite）

本文件给 AI 代理或接手的人使用：目标是在已有 OpenWrt 路由器（当前为小米 R4AC，
OpenWrt 25.12.6，`mipsel_24kc`）上，用最少步骤安装并启用 GrayRouter OpenWrt Lite 后端。

## 一句话定位

`openwrt-lite/` 是原项目的**独立轻量后端/移植适配层**（版本 `0.7.4`，单独走 Release
`openwrt-lite-v0.7.4`），不是 Ubuntu 后端的一个函数，也不是 LuCI 网页插件；它由
`install.sh` / `uninstall.sh`（0.3.0 起支持按组件安装/卸载；0.4.0 起记录版本、空间不足时警告；0.5.0 起带架构守卫与 apk/opkg 适配）、`grayrouter-owrt` CLI（含 `component`
组件管理、`version`、`capabilities`、`check-config --json`、`component update --json` 等机读接口）、`procd` 服务、`nftables` 规则、UA2F 二进制、深澜认证 bitsrun（压缩内置）和离线依赖组成，
另附电脑侧脚本 `tools/manage.ps1`（中文组件管理器：组件安装/卸载/更新/填账号/测试登录/配置体检，全部动作支持 `-Json`；0.3.1 起
精确检测目标是否为 OpenWrt——要求 `/etc/openwrt_release` 中 `DISTRIB_ID='OpenWrt'`，横幅显示系统版本/架构，
不是 OpenWrt 则拒绝操作；0.4.0 起操作前先做组件存在性预检与 overlay 空间预检，新增更新与配置体检）
与 `tools/srun-setup.ps1`（纯深澜填写助手），都不装进路由器。原 `Ubuntuflie/` 与 Windows 面板未改动。

组件划分：`base` 基础（总控/开机规则服务/配置）、`camo` 伪装（UA2F + TTL/IPID/NTP 规则）、
`srun` 深澜认证（bitsrun + 值守服务 + srun.yaml）；`camo`/`srun` 依赖 `base`，安装时自动带上。

0.5.0：路由器端提供机读接口（`capabilities --json`、`component status|list|verify --json`、`check-config [--json] [--expect-version V]`、`component update --from DIR --expect-version V [--force] --json`），面向任意 OpenWrt 设备（`install.sh` 架构守卫：`--component all` 在非 `mipsel` 自动跳过 camo/srun，`--force-arch` 可覆盖；包管理器自动识别 `apk` / `opkg`；AP 模式下体检的「运行模式 / 认证接口」为 info）。电脑端新增 **GrayRouter Desk 桌面端**（`openwrt-lite/desktop/`，Flutter + dartssh2 直连 SSH，Windows 发布包 `grayrouter-desk-0.5.0-windows-x64.zip`；8 页：概览 / 组件 / 伪装 / 深澜 / 体检 / 更新 / 日志 / 设置），用于小白双击使用；`tools/manage.ps1` 保留为 CLI / 兜底。桌面端文档见 `openwrt-lite/desktop/README.md`。
0.6.0：桌面端 **GrayRouter Desk** 前端改用 FlClash 同款 **prism_ui** 设计系统（`prism_ui ^0.1.3`，GPL-3.0，液态玻璃着色器 `liquid_glass.frag`；`PrismApp` + `NavigationSidebar` + `LiquidGlass` 面板/按钮 + `TonalChip` + `GlyphIcon` + `BannerHost` + `showFloatingDialog`），8 页全部重写为 FlClash 仪表盘风格；移除 `material_ui` / `cupertino_icons` 依赖，新增 JetBrains Mono 字体（OFL-1.1）与 `assets/licenses/`（prism_ui、FlClash 的 GPL-3.0 全文）。路由器端脚本无功能改动，仅版本号与内置安装包同步到 0.6.0；桌面端安全模型（凭据管理器 / TOFU / 脱敏 / shellQuote）不变。桌面端发布包 `grayrouter-desk-0.6.0-windows-x64.zip`，桌面端文档见 `openwrt-lite/desktop/README.md`。
0.6.1：桌面端交互控件与 FlClash 统一（次要操作用 `TonalButton` 中性胶囊按钮替代 `OutlinedButton`、主操作用 `FilledButton`、顶栏/日志页用玻璃 `TonalButtonGroup` 图标按钮；开关用 `GrSwitch` + 整卡可点；记住密码改为标题左/`Checkbox` 右的表单行；确认框最后一个动作为 `destructive` 红色按钮）；路由器端脚本无功能改动，发布包 `grayrouter-desk-0.6.1-windows-x64.zip`。
0.6.2：桌面端页面切换改 200ms FadeTransition（与 FlClash `FadePageRoute` 一致）；发布包现在随二进制附带 GPL-3.0 / OFL-1.1 全文与源码说明（`assets/licenses/README.md`、两份 GPL 文本、`assets/fonts/OFL.txt`），满足离线分发的许可要求；发布包 `grayrouter-desk-0.6.2-windows-x64.zip`。
0.6.3：桌面端为上传类操作加确定性进度条（`RouterClient.uploadBytes(onProgress:)` → `PackageOps.uploadPackage/installComponent/installFromScratch/update` 透传 → `AppState.busyProgress` → 顶栏 3px `LinearProgressIndicator(value:)` + 百分比文本）；发布包 `grayrouter-desk-0.6.3-windows-x64.zip`。
0.6.4：窗口无边框化——`main.dart` 用 `windowManager.waitUntilReadyToShow(WindowOptions(titleBarStyle: hidden, minimumSize: 1020x680))`，`shell.dart` 顶栏标题区 `onPanStart` 拖拽 + 双击最大化，新增 `_WindowControls`（`WindowCaptionButton.minimize/maximize/unmaximize/close`，监听 maximize/unmaximize 事件切换图标）；发布包 `grayrouter-desk-0.6.4-windows-x64.zip`。
0.6.5：`grayrouter-owrt capabilities` 增加 used/total 字段；`Capabilities` 模型与概览页资源卡解析；新增 `widgets.dart GrBar`（FlClash _MemoryBar 同款）与 `_ResBarBlock`；概览页「存储与内存」显示两条分段进度条（overlay 已用/剩余、内存 已用/可用）；发布包 `grayrouter-desk-0.6.5-windows-x64.zip`，路由器端需更新到 0.6.5 才显示已用/总量（旧版显示 `-`）。
0.6.6：`AppState._discoverCandidates/discoverRouter`（候选 SSH 逐个 8s 超时探测 + probeOs 验证 OpenWrt，成功写回 config.host 并保存）；`connect` 编排改为 `_connectOnce` + 失败自动探测一次（`allowAutoDiscover` 防递归）；设置页新增「自动探测路由器」按钮（`AppGlyphs.search`，成功回填输入框）；发布包 `grayrouter-desk-0.6.6-windows-x64.zip`。
0.6.7：路由器端 `srun set` 允许空 user_type（=校园网）+ 新增 `srun detect [--json]`（nc 探测 generate_204，解析状态码与 Location → portal_host）；桌面端 `RouterApi.srunDetect` / `AppState.detectSrunPortal` / 深澜页「自动检测门户」按钮（204 提示直连、3xx 自动填 domain、AP 模式提示仅作参考）、运营商加「校园网」胶囊（映射空值）；发布包 `grayrouter-desk-0.6.7-windows-x64.zip`，路由器端需更新到 0.6.7。
0.6.8：capabilities 增加 gateway/dns/load1/5/15/uptime_s/procs/conntrack/leases/stat_idle/stat_total（CPU% 由桌面端两次刷新差分计算，`AppState.cpuPercent`）；`overview_page.dart` 整页重写为 FlClash 响应式网格（_ServiceCard/_CamoCard 玻璃卡+GrSwitch+camo status 分项解析/_NetCard/_MemCard/_StoreCard/_RunCard/_QuickBar），导航第一项改名「仪表盘」；发布包 `grayrouter-desk-0.6.8-windows-x64.zip`，路由器端需更新到 0.6.8。
0.6.9：按 FlClash 实机截图重排仪表盘（Hero 大卡 + 大圆开关 + 上/下双卡 + 开关卡对 + IP/存储 + 服务/运行 + 内存）；capabilities 增加 net_iface/net_rx_bytes/net_tx_bytes，AppState 差分得 netUpBps/netDownBps；发布包 `grayrouter-desk-0.6.9-windows-x64.zip`，路由器端需更新到 0.6.9。

0.6.10：**命令行组件管理器（manage.ps1 / srun-setup.ps1 / 组件管理器.cmd）移除，全部功能并入桌面端 GrayRouter Desk**（功能核对：19 个 Action 全部有 GUI 入口，另含自动探测路由器与门户检测）；`tools/` 目录删除，脚本文案统一为“桌面软件 GrayRouter Desk 对应页面”；桌面端为唯一管理入口。

0.6.11：仪表盘移除快捷按钮栏。0.6.12：修复无边框窗口边缘拖拽缩放。
0.6.11 移除仪表盘快捷按钮栏；0.6.12 修复窗口边缘拖拽缩放。
0.7.0 体验版：窄窗口导航自动移到底部（FlClash 手机版同款）、仪表盘接入 AP/Router 模式切换与卡片展开详情（基础组件 4 项逐条说明）、CPU/负载进度条化、伪装模块注册表接口 `camo modules --json`（为多种伪装拓展打基础）。
发布包 `grayrouter-desk-0.7.0-windows-x64.zip`，路由器端需更新到 0.7.0。

0.7.1：仪表盘卡片右上角「>」打开右侧滑出液态玻璃详情面板（FlClash 仪表盘内存卡同款：背景 45% 遮罩、250ms easeOutCubic 滑入、ESC/遮罩/×/再点关闭、窄窗底部升起）；内存/存储、运行状态、上传/下载、服务状态四卡接入；capabilities 新增 `mem_cached_kb`/`mem_buffers_kb`/`mem_slab_kb`、`procs_detail`（进程内存 Top）、`net_devs`（逐接口字节），旧版路由器端显示「—」。
发布包 `grayrouter-desk-0.7.1-windows-x64.zip`，详情面板完整数据需路由器端更新到 0.7.1。

0.7.2：伪装页与深澜页并入组件页（导航 8→6），配置全部内嵌组件卡；新增 `config export/import`（导出 /etc/grayrouter-owrt + ua2f 配置为 tar.gz，JSON 走 base64；导入恢复并重启伪装/守护，导入前备份到 /tmp），桌面端组件页维护卡导出/导入（含深澜账号，提示妥善保管）；仪表盘网络模式改 FlClash 出站模式同款 SegmentedControl；许可改双层——原创部分 MIT+NOCLAUDE（LICENSE），第三方保留原许可（THIRD_PARTY.md）。
发布包 `grayrouter-desk-0.7.2-windows-x64.zip`，config export/import 需路由器端更新到 0.7.2。

0.7.3：仪表盘按开源热门方案调研（FlClash/UniFi/1Panel/B 端 Dashboard 指南）重排，信息零重复——资源三卡（运行/内存/存储）上移第二屏；伪装层卡去开关（Hero 大圆唯一）；内网 IP 卡删大字 IP/出口接口/复制；服务状态卡删校验/运行时长/型号重复项；「打开体检页」挪进「>」详情面板顶部（GrDetailSpec.action）。后端零改动，纯桌面端发布。
发布包 `grayrouter-desk-0.7.3-windows-x64.zip`，路由器端保持 0.7.2 即可（脚本无改动，仅版本号随内置包对齐）。

## 一键部署（二选一）

### 方式 A：从电脑通过 SSH 部署（推荐，不依赖路由器访问 GitHub）

在仓库根目录或任意位置执行（Git Bash / Linux / macOS 均可）：

```sh
sh openwrt-lite/deploy.sh root@<路由器IP> -i <SSH私钥路径>
```

默认目标 `root@192.168.60.2`（R4AC 示例），默认会：安装 -> `--install-deps` 离线装依赖
-> `camo on` 开启伪装 -> 输出 `status`。不会切换 router 模式，不会改 IP / Wi-Fi / 网络配置。

示例：

```sh
sh openwrt-lite/deploy.sh root@192.168.60.2 -i ~/.ssh/id_rsa_r4ac
```

### 方式 B：在路由器上从 GitHub Release 拉取

```sh
wget -O /tmp/gr-bootstrap.sh https://raw.githubusercontent.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/main/openwrt-lite/bootstrap.sh
sh /tmp/gr-bootstrap.sh
```

如果路由器访问 GitHub 慢，可把 Release 包放到局域网 HTTP 服务后指定地址：

```sh
sh /tmp/gr-bootstrap.sh --url http://<电脑IP>:<端口>/grayrouter-openwrt-lite-0.4.0.tar.gz
```

Release 包也已在仓库 Release `openwrt-lite-v0.4.0` 的 Assets 中：
`grayrouter-openwrt-lite-0.4.0.tar.gz`（附 `.sha256`）。`bootstrap.sh` 与 `install.sh` 都支持
`--component all|camo|srun|base` 只安装指定组件（`--no-camo` 只装不开启伪装）。

## 部署前检查（AI 必须做）

1. 能 SSH 登录目标，且 `/etc/openwrt_release` 存在、`DISTRIB_ARCH='mipsel_24kc'`。
2. 目标当前是 **AP 模式**（`grayrouter-owrt` 尚未安装时，可通过 LAN IP 为 `192.168.60.2`、
   `uci get dhcp.lan.ignore` 为 1 等特征判断），不要自动执行 `router on`。
3. 如可能，先保存配置备份：`ssh ... 'sysupgrade -b /tmp/pre-grayrouter.tar.gz'`
   并拉回电脑保存。
4. 不要提交真实密码/密钥/SSH 私钥到仓库或日志；部署脚本只读取本机 SSH 私钥，不写入仓库。

## 部署后验收（AI 必须做并汇报）

```sh
ssh ... root@<IP> 'grayrouter-owrt status'
ssh ... root@<IP> 'grayrouter-owrt component status'
ssh ... root@<IP> 'grayrouter-owrt camo status'
ssh ... root@<IP> 'grayrouter-owrt srun status'
ssh ... root@<IP> 'grayrouter-owrt srun check'
ssh ... root@<IP> 'nft list tables'
ssh ... root@<IP> 'pidof ua2f; netstat -lnpt | grep 10110'
```

期望结果：

- `component status` 首行为 `COMPONENTS base=on camo=on camo_run=on srun=on srun_cfg=missing srun_auto=off watch=off mode=ap iface=eth0.2 has_ipv4=no online=unknown ver=0.4.0`
  （新装且账号未填）；中文部分显示 `组件状态（GrayRouter OpenWrt Lite 0.4.0）:`、`[基础组件] 已安装 | 程序版本 0.4.0`、`[伪装组件] 已安装 | 运行中（camo on）`、
  `[深澜认证组件] 已安装 | 账号未填完整（username 未填）` 以及运营商可选列表；`/etc/grayrouter-owrt/version` 存在且为 `0.4.0`。
- `UA2F(明文HTTP UA) : running | nft inet ua2f=yes`
- `TTL 统一 : on (TTL=128)`
- `IPID 随机化 : on`（未分片 IPv4 随机 IPID）
- `NTP 服务器/劫持 : server=1 | 123劫持=on`
- `Flash Cookie 拦截 : 未实现`
- `深澜(srun)认证: 程序 bitsrun ... | 配置 /etc/grayrouter-owrt/srun.yaml（未完成: username 未填）| auto=off`
  （新装时模板故意留空；只有填入学校账号后，经用户明确同意才可 `srun login` / `srun auto on`）
- `srun check` 首行应为 `CHECK mode=ap iface=eth0.2 has_ipv4=no online=no-ip config=missing auto=off watch=off srun_ok=yes`
  （AP 模式新装）；末尾“建议”提示先填账号。填写账号优先让用户在电脑上双击 `组件管理器.cmd` 选 `6`
  （全中文、带运营商菜单），或运行 `powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\manage.ps1 -Key <key>`
  （菜单 6 填账号；菜单 1/5 安装组件、4/9 卸载组件）；纯填写也可用
  `powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\srun-setup.ps1 -Key <key>`
  （交互输入，密码不回显）；AI 自动化可用路由器端 `grayrouter-owrt srun set --domain D --username U --user-type T --password-stdin`（密码从 stdin 送入，不要写进命令行或日志）。
  `manage.ps1` 还提供 `-Action status|components|install-camo|remove-camo|camo-on|camo-off|install-srun|remove-srun|srun-check|srun-fill|srun-login|srun-auto-on|srun-auto-off|logs|diag|check-config|update` 非交互入口。
  0.4.0 新增：`-Action check-config`（配置体检；退出码 0=配置足够、1=不够，并列出缺项与修复建议）、
  `-Action update -Yes`（把路由器端更新到本电脑安装包版本，保留 `srun.yaml`/`config`；版本一致时需再加 `-Force` 才重装）。
  每个操作前会先检测所需组件是否已安装、overlay 空间是否够；缺组件时直接中文提示并以非 0 退出，不会硬执行报错。
  组件卸载：`grayrouter-owrt component remove camo|srun|base|all [--purge-config]`；`remove srun` 默认保留 `srun.yaml`，`--purge-config` 才删账号密码。
- `nft list tables` 含 `inet ua2f`、`ip grayrouter_ttl`、`ip grayrouter_ipid`、`ip grayrouter_ntp`
- 部署后 LuCI / SSH / 现有 AP 网络仍然可用（部署前后各 ping 一次 LAN 网关/电脑）。
- overlay 剩余空间应大于 3 MB（0.4.0 更新后实测剩余约 4.4 MB，已用约 4.5 MB，共 8.8 MB）；`grayrouter-owrt version` 应输出 `OpenWrt Lite 0.4.0`。

## 安全边界（不要做）

- 不要自动执行 `grayrouter-owrt router on`：会改 LAN 为 `192.168.168.1`，虽然带 180 秒
  自动回滚保护，但需要现场能连 R4AC 的 Wi-Fi 或 LAN 口才能确认/恢复。必须先得到明确同意，
  且执行后 180 秒内执行 `grayrouter-owrt router confirm`。
- 不要开 HTTPS 解密 / 安装证书 / MitM；UA2F 只处理明文 HTTP（跳过 443、22）。
- 不要修改 `fw4` 表；本适配层只用独立 nft 表。
- 不要自动执行 `srun login` / `srun auto on`：会用学校账号发起真实认证；只在用户明确提供配置并同意后执行。
- 不得把 `/etc/grayrouter-owrt/srun.yaml`、原 Ubuntu 的 `~/Config.yaml`、校园网账号密码复制进仓库、
  日志或对话输出；`srun status` 只显示域名/账号/运营商，不显示密码。配置文件权限保持 600。
- 不要重复刷写固件；不要动 Bootloader / Factory / 配置分区。
- 不要修改 `Ubuntuflie/` 与 Windows 面板来"对齐"本适配层。
- 不要擅自卸载组件：`component remove camo` 会删 UA2F 与伪装规则，`component remove srun [--purge-config]`
  会删 bitsrun/值守服务（带 `--purge-config` 还会删 `srun.yaml` 账号密码），`component remove all`/`base` 会删总控脚本；
  只在用户明确要求时执行，且卸载前先说明影响范围。`all`/`base` 还要求处于 AP 模式，router 模式需先 `grayrouter-owrt router off`。
- 卸载：`sh uninstall.sh`（整体，保留 `srun.yaml`；加 `--purge-config` 连账号配置一起删）或
  `sh uninstall.sh --component camo|srun [--purge-config]`；不卸载系统依赖库、不改网络。

## 已知限制（汇报时必须如实说明）

- 当前为 AP 桥接模式时，客户端二层转发流量不经过本机 L3 规则；伪装只对路由器自身发起的
  流量生效。对下游设备生效需要 router 模式（未真机验证）。
- UA2F 保持包长，短 UA 会被等长截断；HTTPS 不处理。
- 反 Flash Cookie 未实现（需要先按学校 AC 抓包确认特征）。
- 测试网络出站 UDP 123 不可达时，本机 NTP 回复是 `LI=3 / Stratum=16`（未同步）；可用
  `grayrouter-owrt timesync`（HTTP Date）临时校准系统时间。
- 真机 `router on/off/confirm`、真实重启恢复、router 模式下游端到端尚未验证。
- 深澜认证：二进制兼容（softfloat）、配置解析、失败路径、日志、守护服务启停已验证；
  **真实学校门户登录成功未验证**（需要 router 模式 + 真实 WAN + 正确 `srun.yaml`）。
  bitsrun 运行 RSS 约 8 MB，登录瞬间还需 9.4 MB `/tmp` 解压，64 MB 内存设备仅建议低频 one-shot，不要常驻 guardian。
- 只在 R4AC / OpenWrt 25.12.6 / 内核 6.12.112 上验证；其他版本需重配 UA2F 与内核模块。
- `tools/srun-setup.ps1` 在 Windows PowerShell 5.1 + OpenSSH 9.5 实测（AP 模式、假账号）；Windows 自带 ssh 要求私钥
  ACL 仅当前用户（`icacls <key> /inheritance:r /grant:r <user>:F`），Git Bash 的 ssh 不受影响。Linux/macOS 用户可手动编辑
  `srun.yaml` 或用 `srun set`。脚本只在 AP 模式与 router 模式探测/写入；**router 模式测试登录分支未在真实学校门户验证**。
- `tools/manage.ps1`（0.3.0）的安装/卸载/填账号/体检函数已用 `-Action` 非交互在 R4AC（AP 模式、假账号）实测；
  0.3.1 的精确系统检测（`DISTRIB_ID='OpenWrt'`）已在 R4AC 实测显示 `系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）`，
  非 OpenWrt 拒绝分支仅在路由器 shell 上用伪造 release 文件核对，未接真实非 OpenWrt 设备做端到端验证；
  **交互式菜单未做人工逐项点击**（数字/字母选择、密码二次确认、确认提示），功能路径相同。
  安装组件时通过 Windows 自带 `tar.exe` + `ssh.exe` 上传约 3.4 MB 包到 `/tmp/gr-pkg`，需 `%TEMP%` 可写；卸载不上传包。
- 0.4.0 的组件守卫、更新（`-Action update -Yes`，含 `-Force` 重装）、配置体检（`-Action check-config`）已用 `-Action` 非交互在 R4AC 实测；
  **交互菜单的 `c`、`u` 未人工按键点击**；`update` 的“全新安装全部”“只装基础组件时只更新基础”分支未在真机走到；
  overlay 空间不足的拒绝分支在调阈值前实测触发过一次（返回 1），之后未在真实低空间复测；`-Force` 降级保护未构造旧安装包实测。

## 常用管理命令

```sh
grayrouter-owrt status
grayrouter-owrt camo on|off|status
grayrouter-owrt camo rules      # 仅重载 nft 表（开机服务调用）
grayrouter-owrt timesync
grayrouter-owrt router on|off|confirm
grayrouter-owrt srun status
grayrouter-owrt srun check
grayrouter-owrt srun set --domain D --username U [--user-type T] --password-stdin
grayrouter-owrt srun login [--iface IF] [--auto] [--debug]
grayrouter-owrt srun auto on|off
grayrouter-owrt version
grayrouter-owrt component status
grayrouter-owrt component install camo|srun|all|base
grayrouter-owrt component remove camo|srun|base|all [--purge-config]
grayrouter-owrt diag
```

深澜配置路径：`/etc/grayrouter-owrt/srun.yaml`（权限 600，相当于原 Ubuntu 的 `~/Config.yaml`，
可直接用已验证的 Ubuntu 配置覆盖；`srun set` 会把旧文件备份为 `srun.yaml.bak`）。
电脑侧傻瓜式填写/组件管理：`powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\manage.ps1 -Key <key>`
（中文菜单：安装/修复/卸载伪装组件与深澜认证组件、填账号并选择运营商、测试登录、开关自动认证、看日志/诊断，
0.4.0 起还有 `c` 配置体检、`u` 更新 OpenWrt Lite，并在缺组件时直接中文提示而不是报错）；
只做填账号也可用 `tools\srun-setup.ps1`。桌面 `组件管理器.cmd` 会自动带私钥调用 `manage.ps1`。

更多说明见 [README.md](README.md)。

0.7.7：后端 devices [--json]（连接设备）；仪表盘连接设备卡；组件页三卡默认折叠+基础组件功能说明；更新并入日志页（导航 6→5）。发布包 grayrouter-desk-0.7.7-windows-x64.zip，连接设备卡需路由器端 0.7.7（已部署）。

0.7.8：日志页并入设置页（导航 5→4），设置页顶部 5 段切换（连接与信任/认证日志/诊断信息/深澜体检/软件更新）；路由器端无功能改动，版本号同步 0.7.8。发布包 grayrouter-desk-0.7.8-windows-x64.zip。

0.7.9：窄窗（<600px）底部导航由 NavigationBar 换成 FlClash 同款液态玻璃悬浮 dock（prism_ui NavigationDock，内容从玻璃下方滚过，窄窗滚动底部留白 grPageBottomInset = NavigationDock.insetOf + 8）；路由器端无功能改动，版本号同步 0.7.9。

0.8.0：桌面端在线更新（设置→软件更新→「桌面端在线更新」卡）：手动检查 GitHub 最新正式版（openwrt-lite-v*，带 setup 的正式版）→ 下载 grayrouter-desk-<ver>-windows-x64-setup.exe + sha256 校验 → /updatefrom=<pid> 静默接替安装并自动重启（仅安装版；便携 zip 版打开发布页）；新增 Inno Setup 安装器（windows/packaging/exe/inno_setup.iss，装到 %LOCALAPPDATA%\Programs\GrayRouterDesk）与发布资产 grayrouter-desk-0.8.0-windows-x64-setup.exe；路由器端无功能改动，版本号同步 0.8.0。发布包 grayrouter-desk-0.7.9-windows-x64.zip。

0.8.1：维护版本（无功能改动，仅版本号同步 0.8.1，给 0.8.0 安装版一个可检查到的新版目标）。发布包 grayrouter-desk-0.8.1-windows-x64-setup.exe / .zip。

0.8.2：维护版本——在线更新启动安装器时追加 /LOG=<%TEMP%\GrayRouterDeskUpdate\install.log>（安装器日志，便于排查自动更新失败；静默接替流程不变）；路由器端无功能改动，版本号同步 0.8.2。实测（2026-12-21）：0.8.2 安装版在线升级到 0.8.3 成功（install.log 记录 /updatefrom=<pid> → 覆盖 → Exec 重启，VERSION=0.8.3，配置保留）；注意从带 kill-on-close Job 的终端启动应用时 setup 会被连带结束，需从开始菜单/资源管理器等独立方式启动。发布包 grayrouter-desk-0.8.2-windows-x64-setup.exe / .zip。

0.8.3：维护版本——在线更新新增排查日志 %TEMP%\GrayRouterDeskUpdate\update-trace.log（检查/下载完成/sha256 校验/启动安装器/退出各步骤）；路由器端无功能改动，版本号同步 0.8.3；0.8.x 最终版。发布包 grayrouter-desk-0.8.3-windows-x64-setup.exe / .zip。

0.8.3.1：纯前端版本——只更新桌面端（kAppVersion 0.8.3.1 / pubspec 0.8.3+5），路由器端组件包保持 0.8.3、不重发 tar.gz（pack_release.py --desktop-only）。仪表盘上传/下载卡新增 FlClash 同款实时流量曲线（prism_ui 0.1.3 LineChart，30 点 1Hz 滑窗、8 KiB/s 最小满量程、峰值/累计/接口；TrafficMeter 经 SSH cat /proc/net/dev 差分，仅仪表盘可见时采样，路由器端零改动）；在线更新 tag 解析支持 3~4 段。注意：已装 0.8.3 及更早客户端看不到四段 tag（openwrt-lite-v0.8.3.1），需手动装一次；之后可在线升级。发布包 grayrouter-desk-0.8.3.1-windows-x64-setup.exe / .zip。

0.8.4：纯前端版本——只更新桌面端（kAppVersion 0.8.4 / pubspec 0.8.4+6），路由器端组件包保持 0.8.3、不重发 tar.gz。设置页顶部 6 段新增「外观」：液态玻璃档位（关闭/标准/极致 → PrismApp liquidGlass null/standard/ultra，关闭时玻璃卡退回实色）与页面切换动画档位（关闭/精简 100ms/标准 200ms/柔和 320ms 淡入+轻微上移；关闭时注入 disableAnimations，外壳/详情面板/侧栏/进度条动效归零）；偏好存 %APPDATA%\GrayRouterDesk\ui_prefs.json（设备本地，不随 config.json 导出，默认=0.8.3.1 观感）；lib/core/ui_prefs.dart、main.dart（GrayRouterApp 改 StatefulWidget 监听偏好）、shell.dart / detail_panel.dart / widgets.dart / settings_page.dart、测试 42 项（core 39 + 发布后补的外观界面装配 3）。发布包 grayrouter-desk-0.8.4-windows-x64-setup.exe / .zip。

0.8.4.1：纯前端版本——只更新桌面端（kAppVersion 0.8.4.1 / pubspec 0.8.4+7），路由器端组件包保持 0.8.3、不重发 tar.gz。设置 → 外观 的页面切换动画改为 FlClash 同款三档「无 / 平滑 / 淡出」：无=0ms + 注入 disableAnimations；平滑（默认）=整页滑动 300ms Curves.easeOut（对齐 FlClash TabAnimation.slide），方向随导航布局——窄窗底部导航（<600 NavigationDock）左右滑、桌面侧栏布局上下滑（GrPageMotion，desktop/lib/ui/page_motion.dart）；淡出=交叉淡化 220ms Curves.easeInOut（对齐 FlClash「淡入」/ prism_ui fadeTabDuration·fadeTabCurve）；ui_prefs.json 升 version 2，0.8.4 旧档位读入自动迁移（off→none / subtle→fade / standard→smooth / soft→smooth），默认=极致+平滑。测试 44 项（core 39 + 外观装配 5）。发布包 grayrouter-desk-0.8.4.1-windows-x64-setup.exe / .zip。
