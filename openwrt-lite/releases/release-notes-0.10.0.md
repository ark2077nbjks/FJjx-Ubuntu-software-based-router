# GrayRouter OpenWrt Lite v0.10.0（全量版本 · 通用化）

全量版本：**GrayRouter Desk 桌面端 / 安卓端 0.10.0 + 路由器端组件包 0.8.6**。本版把「R4AC 专用」改为「标准 OpenWrt 通用」：
不再写死 mipsel 单份安装包，改为按设备架构与系统版本选切片；R4AC 仍是当前人工实测基线。

## 变更

### 路由器端（0.8.6）

- **能力拆分**：新增独立 `l3 on|off|status`（TTL 统一 / IPID 随机化 / NTP 服务器与 123 劫持，不依赖 UA 后端，无后端也能开）；`ua on|off|status` 为 UA 改写后端插槽（按 `/usr/lib/grayrouter-owrt/camo.env` 的 `CAMO_*` 变量，首版实现 ua2f，后续可接 ua3f）；`camo on|off|status` 保留为兼容入口（= l3 + ua）。
- **网络结构适配（mode_switch）**：`switch_style` 识别 `swconfig` / `dsa` / `none`；`router on|off --json` 输出 `ok/switched/reason/switch/new_lan_ip`，DSA / none 设备一期只识别不自动切换（返回 `switched:false` 并提示，不再报错退出）。
- **capabilities 扩充**：`--json` 新增 `lan_iface`、`camo_provider`、`components`（base/camo/srun 是否可用）、`components_reason`、`mode_switch`、`providers`、`modules`（`camo modules --json` 条目新增 `state: on|off`）。
- **srun / devices 通用化**：`srun` 不再强制 router 模式（有可用 IPv4 的接口即可登录）；`devices` 不再硬依赖 `iw`，按 `lan_iface` 取 ARP。
- **安装（install.sh）**：同时支持「切片（二进制平铺）」与「Release 整包（含 `bin/manifest.json`，按本机架构与系统版本选文件）」两种布局；`--install-deps` 先试离线 `deps/*.apk`（仅 apk 系统且内核匹配）再按缺失库在线安装（`apk add` / `opkg install`，包名 `libnetfilter-queue1` / `libnetfilter-conntrack3` / `libnfnetlink0` / `kmod-nf-conntrack-netlink`），失败时列出缺失库、原因与处理提示并以非 0 退出。

### 桌面端 / 安卓端（0.10.0）

- **自动发现**：默认连接地址改为留空 = 自动发现（已保存地址 → 本机各 IPv4 所在 /24 的 `.1`–`.10`，并发 4、单地址 400ms 超时、先做 TCP 端口预筛 → 末尾兼容候选 `192.168.60.2`、`192.168.168.1`）；也保留设置页手动填写。失败提示「未发现 GrayRouter 设备：请确认电脑与路由器在同一网段，或在设置里手动填写地址。」
- **按架构选切片**：内置组件包改为 `assets/pkg/index.json` + `<arch>-<bucket>.tar.gz`（9 架构 × 2305/2410 两桶，共 20 个切片键）+ `base-only.tar.gz` 兜底；客户端按路由器 `capabilities` 上报的 `os.arch` / `os.release` 自动选片并上传安装；未知架构或切片缺失退回 base-only（只装基础组件 + L3 伪装，UA 改写显示「未安装（无后端）」）。
- **模式切换与文案**：`router on/off` 改按 `--json` 解析，切换确认框与提示改用 `capabilities.lan_ip` / 切换返回的 `new_lan_ip` 与 `mode_switch`（DSA/none 提示「未自动切换」）；旧组件（0.8.5 及以前）兼容解析；界面文案去 R4AC / ua2f 硬写（温度未上报显示「未提供」）。
- **桌面端与安卓端共用 `desktop/lib`**，安卓端同享本版改动；导航、页面数量、依赖均无新增。

### 分发与构建

- 新增 `bin/manifest.json` 与 `desktop/tool/fetch_binaries.py`（UA2F v5.2.0 18 个 ipk + BitSrunLoginGo v1.6.8 6 个 ABI 的重压 gz；`--check` 24 项校验）；内置二进制从 `files/` 移入 `bin/`。
- `desktop/tool/build_pkg_asset.py` 改写为产出 `camo.env` + 切片 + `base-only.tar.gz` + `index.json`；`desktop/tool/qemu_smoke.py`（QEMU 冒烟，CI `workflow_dispatch` 的 `qemu-smoke` job）新增。

## 已知事项

- **R4AC 真机回归（R1–R7）与 QEMU 冒烟（Q1–Q4）** 是发版硬门禁：QEMU 用例需在 GitHub 手动触发 `workflow_dispatch`；本机（Windows）无 QEMU，未实跑。
- DSA 设备一期仅识别、不自动切 LAN/WAN（WAN 配好即可认证；自动切换留待二期真机验证）；`swconfig` 设备行为与 0.8.5 一致。
- 其它架构（arm / aarch64 / mips / riscv64 等）已带对应 UA2F 与 bitsrun 二进制，但尚未逐台真机验证；R4AC（mipsel_24kc / 25.12）与 QEMU x86_64 为已验证路径。
- 桌面端在线更新逻辑不变：Windows 安装版可一键静默更新，便携版打开发布页；安卓端 0.9.1.4+ 可一键更新。

## 资产

- `grayrouter-desk-0.10.0-windows-x64-setup.exe`：Windows 安装版（推荐；覆盖安装旧版，保留配置与外观偏好）。
- `grayrouter-desk-0.10.0-windows-x64.zip`：Windows 便携版（解压即用；内置切片 `assets/pkg/`，组件包 0.8.6）。
- `grayrouter-desk-0.10.0-android.apk`：安卓安装包（CI 固定发布签名构建；0.9.1.4+ 可一键更新）。
- `grayrouter-openwrt-lite-0.8.6.tar.gz`：路由器端整包（命令行 / bootstrap 用；含 `bin/manifest.json` + 各架构二进制，路由器上 `install.sh` 自己按架构选文件）。

每个资产均附同名 `.sha256`（`<64位hex>  <文件名>`），客户端下载更新时自动校验。
