# 校园网软路由一体包

> **本仓库包含两个独立产品，分别面向两台设备；Release 按 tag 前缀区分：**
>
> | 产品 | 设备 | 入口 |
> |---|---|---|
> | **GrayRouter OpenWrt Lite**：组件化伪装 / 校园网认证（路由器端 CLI + GrayRouter Desk 桌面端，FlClash 同款液态玻璃界面） | 小米路由器 4A 百兆版（R4AC，OpenWrt） | [openwrt-lite/README.md](openwrt-lite/README.md) · Release `openwrt-lite-v*` · 当前 0.8.4.1 |
> | **Ubuntu 校园网软路由 · GrayRouter 脚本包 + Ubuntu Soft Router 客户端**：把 Ubuntu 小主机变成能共享校园网的软路由 + Windows 客户端（Flutter，6 页） | Ubuntu 小主机 | [UbuntuClient/README.md](UbuntuClient/README.md) · Release `v1.*` · 当前 **v1.55.3**（客户端 1.55.3 / 脚本包 1.55.0） |

> **Ubuntu 线（2026-12-23）**：Windows 客户端是新版 **Ubuntu Soft Router**（`UbuntuClient/`，Flutter）——**当前 Release [`v1.55.3`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/v1.55.3)**（`UbuntuSoftRouter-1.55.3-windows-x64.zip` + `GrayRouter-1.55.0.zip` + `SHA256SUMS`）：客户端 1.55.3 新增连接探测 P2（mDNS 浏览 +「扫描局域网」+ autoConnect 失败自动轻量发现，2026-12-23）。旧的 `Windowsfile/` NetPanel（.NET，1.52.x 及以前）是历史客户端，**保留不删**；**本文下方 1.52 时代的 NetPanel 说明为历史**，新客户端用法看 [`UbuntuClient/README.md`](UbuntuClient/README.md)、发布说明看 [`docs/release-v1.55.3.md`](docs/release-v1.55.3.md)。

把一台 Ubuntu 小主机变成**能共享校园网的软路由**，并配一个 Windows 桌面面板来查看状态、管理网卡、测速、部署。
整套东西**双击安装、中文界面、不需要命令行经验**。

> 适用场景：宿舍/实验室只有一条需要网页登录（深澜 srun 一类）的校园网，想把网络分给手机、平板、第二台电脑。

---

## 依赖说明

- **Windows 面板**：发布的是**自包含版**，不用另装 .NET，拷过去双击就能开。
- **Ubuntu 安装包**：第一步自动自检 NetworkManager / iproute2 / nftables / iw，缺什么直接给 apt 命令。

## 它能干什么

| 能力 | 说明 |
|---|---|
| 一键变软路由 | 有线接校园网当 WAN，无线开热点 `Gray-Router` 当 LAN，自动 NAT + 转发 |
| 一键回滚 | 恢复到装机前的网络设定，热点的有线口重新自动连接 |
| 开机自启 | 断电重启后自动回到软路由状态（可关） |
| TTL 伪装 | 让下游设备的 TTL 看起来来自本机，绕开「多设备共享」检测 |
| 网络体检 | 只读检查：网卡、AP 能力、出口类型、端口占用、拓扑可行性 |
| Windows 面板 | 总览 / 校园网 / 设备 / 流量 / 无线 / 网卡 / 诊断 / 测速 / 连接 / 日志 / 系统 / 关于，共 **13 页**（12 个导航栏目 + 首次设置向导） |
| 远程部署 | 面板里填个 IP 和用户名，就能把部署包推到那台 Ubuntu 上一键装好 |

| 界面 | 全部控件自绘（按钮 / 输入框 / 下拉框 / 表格 / 滚动条），图标用开源 Lucide，实时流量曲线 + Toast 提示 |
| 运维 | 配置备份 / 恢复 / 漂移检测 / 快照对比、智能队列（cake）、静态 IP 租约 |

**不做的事**：不帮你自动登录校园网（登录/注销请用学校门户或 srun 客户端手动做）；不做 HTTPS 解密（装 CA 太麻烦，也不安全）。

---

## 硬件要求

| 项 | 最低 | 说明 |
|---|---|---|
| 主机 | 任意 x86_64 小主机（J4125 一类够用） | 4 核 + 4G 内存跑得很轻松 |
| 有线网卡 | 1 个 | 接校园网 |
| 无线网卡 | 1 个，且**支持 AP 模式** | 用来发热点；体检脚本会告诉你支不支持 |
| 系统 | Ubuntu 22.04 / 24.04 / 26.04 | 用 NetworkManager 管网络 |

无线网卡不支持 AP？那就只能走「有线全接交换机」的老办法，本包帮不上。

---

## 三种拓扑（安装时自动探测，你只需选）

| 拓扑 | 网卡 | 说明 |
|---|---|---|
| **A** | 有线 = WAN，无线 = 热点 | 最常见，一台机器搞定 |
| **B** | 无线 = WAN（连别人的热点），有线 = LAN | 没有 AP 能力的无线网卡时用 |
| **C** | 有线 = WAN，第二个有线 = LAN | 双网口工控机，接交换机分给多台设备 |

安装程序会自己枚举网卡、判断哪个有线哪个无线、能不能发热点，冲突的地址会自己换掉，不用你手填。

---

## OpenWrt 轻量后端（可选，2026-12-19 新增）

在小米路由器 4A 百兆版（R4AC / MT7628 / `mipsel_24kc`）上新增了不依赖 systemd / NetworkManager / apt 的 OpenWrt 25.12 轻量适配层，位于 [`openwrt-lite/`](openwrt-lite/README.md)。原 Ubuntu 后端与 Windows 面板保持不变。当前版本：Windows 桌面端 `0.8.4.1`（纯前端版本，仅桌面端）+ 路由器端组件包 `0.8.3`；最新发布在 [Release `openwrt-lite-v0.8.4.1`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/openwrt-lite-v0.8.4.1)（`grayrouter-desk-0.8.4.1-windows-x64-setup.exe` / `.zip`），路由器安装包 `grayrouter-openwrt-lite-0.8.3.tar.gz` 见 [Release `openwrt-lite-v0.8.3`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/openwrt-lite-v0.8.3)。

0.3.0 起程序按**组件**管理（基础组件 / 伪装组件 / 深澜认证组件，可随时单独安装、修复、卸载），并附带电脑端全中文**组件管理器**（`openwrt-lite/tools/manage.ps1`，桌面启动器 `组件管理器.cmd`）。0.3.1 起组件管理器会精确检测目标系统是否为 OpenWrt（要求 `/etc/openwrt_release` 中 `DISTRIB_ID='OpenWrt'`，横幅显示系统版本/架构，不是 OpenWrt 则拒绝操作）。0.4.0 起组件管理器会在每个操作前**预检组件是否存在、overlay 空间是否够**（缺组件直接中文提示），并新增**更新 OpenWrt Lite**（菜单 `u`，保留账号与配置）和**配置体检**（菜单 `c`，检测配置够不够并给出结论）。0.5.0 起路由器端提供一整套**机读接口**（`capabilities`、`component status/list/verify`、`check-config`、`component update` 的 `--json`），`install.sh` 带架构守卫并同时适配 `apk`/`opkg`（面向任意 OpenWrt 设备软硬件）；电脑端新增 **GrayRouter Desk 桌面端**（[`openwrt-lite/desktop/`](openwrt-lite/desktop/README.md)，Flutter + dartssh2 直连 SSH，小白双击即用，8 页：概览 / 组件 / 伪装 / 深澜 / 体检 / 更新 / 日志 / 设置），`manage.ps1` 全部动作支持 `-Json` 并保留为命令行/兜底入口。
0.6.0 起桌面端前端改用 FlClash 同款 **prism_ui** 设计系统（液态玻璃面板/按钮、`NavigationSidebar` 侧栏、自绘 `GlyphIcon` 图标、顶部通知横幅），8 页全部重写为 FlClash 仪表盘风格；路由器端脚本无功能变化，内置安装包同步到 0.6.0。
0.6.1 起桌面端按钮、多选一/三选一、开关等交互控件全部与 FlClash 对齐（中性 `TonalButton` 次要操作、主色 `FilledButton` 主操作、玻璃 `TonalButtonGroup` 图标按钮、`SegmentedControl` / `Chip` 选项、`Switch` + 整卡可点、`destructive` 弹窗按钮）。
0.6.2 起页面切换带 200ms 淡入淡出（FlClash `FadePageRoute` 同款），且 Windows 发布包随附 GPL-3.0 / OFL-1.1 许可证全文与源码说明。
0.6.3 起桌面端上传安装包时显示确定性百分比进度条。
0.6.4 起桌面端窗口为 FlClash 同款无边框样式（无原生标题栏，顶栏拖拽/双击最大化，右上角自绘最小化/最大化/关闭按钮）。
0.6.5 起概览页存储与内存以 FlClash 同款分段进度条展示（已用/剩余比例 + 百分比 + 明细）。
0.6.6 起桌面端设置页支持「自动探测路由器」（与命令行 manage.ps1 相同的候选与 OpenWrt 验证逻辑），显式连接失败也会自动探测一次。
0.6.7 起深澜运营商可选「校园网」（user_type 空），深澜页可一键自动检测校园网门户地址。
0.6.8 起桌面端首页为 FlClash 同款「仪表盘」（4 列响应式网格：服务状态、伪装玻璃开关卡、网络信息、内存/存储进度条、CPU 占用率与负载等运行状态）。
0.6.9 起仪表盘按 FlClash 实机截图重排：玻璃 Hero 大卡（大 IP + 大圆形伪装开关）+ 上传/下载速度双卡 + 伪装/自动认证开关卡 + 内网 IP 大字卡。
> **⚠️ 0.6.10 起命令行组件管理器已移除，全部功能并入桌面端 GrayRouter Desk（详见 `openwrt-lite/README.md` 顶部说明）；桌面端另支持自动探测路由器与门户自动检测。**

0.6.11 移除仪表盘快捷按钮栏；0.6.12 修复窗口边缘拖拽缩放。
0.7.0 体验版：窄窗口导航自动移到底部（FlClash 手机版同款）、仪表盘接入 AP/Router 模式切换与卡片展开详情（基础组件 4 项逐条说明）、CPU/负载进度条化、伪装模块注册表接口 `camo modules --json`（为多种伪装拓展打基础）。
0.8.x 起桌面端支持安装版（Inno Setup）与「设置 → 软件更新 → 桌面端在线更新」（手动检查 GitHub 正式版 → 下载 setup + sha256 校验 → 静默接替安装并自动重启）。**0.8.3.1（纯前端版本）**：仪表盘上传/下载卡新增 FlClash 同款实时流量曲线（prism_ui `LineChart`、30 点 1Hz 滑窗、峰值/累计/接口），只更新桌面端、路由器端组件包保持 0.8.3 不动。**0.8.4（纯前端版本）**：设置新增「外观」——液态玻璃（关闭/标准/极致）与页面切换动画（关闭/精简/标准/柔和）可选档位，实时生效并存本机 `ui_prefs.json`。**0.8.4.1（纯前端版本）**：页面切换动画改为 FlClash 同款「无 / 平滑 / 淡出」三档（平滑=整页滑动，窄窗底部导航左右滑、桌面侧栏布局上下滑；淡出=交叉淡化），旧偏好自动迁移。
桌面包（`grayrouter-desk-*-windows-x64.zip`）是**前端 + 后端一体包**：已内置路由器端安装包，GUI 内的安装/更新全程离线可用；单独的 `grayrouter-openwrt-lite-*.tar.gz` 仅供命令行（`组件管理器.cmd` / `manage.ps1`）用户使用。

```sh
# 电脑侧一键部署（推荐；通过 SSH 上传、安装、开启伪装）
sh openwrt-lite/deploy.sh root@192.168.60.2 -i <SSH私钥路径>

# 或在路由器上从 Release 拉取一键部署
wget -O /tmp/gr-bootstrap.sh https://raw.githubusercontent.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/main/openwrt-lite/bootstrap.sh
sh /tmp/gr-bootstrap.sh

grayrouter-owrt status
grayrouter-owrt camo on        # UA2F(明文HTTP) + TTL 128 + 随机 IPID + NTP服务器/123劫持
grayrouter-owrt camo status
grayrouter-owrt timesync       # 无 RTC 且上游 NTP 不通时，用 HTTP Date 校时
grayrouter-owrt router on      # 切路由模式（改 LAN 为 192.168.168.1，180 秒内需 confirm）
grayrouter-owrt srun status    # 深澜认证状态（不显示密码）
grayrouter-owrt srun check     # 体检：模式/WAN IPv4/是否在线/配置/auto/建议
grayrouter-owrt srun set --domain <学校门户域名> --username <学号> --user-type cmcc --password-stdin
                               # 写入 srun.yaml（密码走 stdin；也可用电脑上的组件管理器/填写助手交互填写）
grayrouter-owrt srun login     # router 模式下用 bitsrun 认证校园网（需先填 srun.yaml）
grayrouter-owrt srun auto on   # 开机自动认证 + 定时检查（可选）

# 组件化安装/卸载（0.3.0 新增；路由器解包目录内执行 install.sh / uninstall.sh）
sh openwrt-lite/install.sh --component camo|srun|all      # 只装/修复某个组件（默认 all）
grayrouter-owrt component status                          # 组件状态（中文：安装/运行/账号/auto）
grayrouter-owrt component remove camo|srun|base|all [--purge-config]
                                                          # 随时卸载组件；remove srun 默认保留账号配置
```

- **中文组件管理器（电脑双击 `组件管理器.cmd`）**：`openwrt-lite\tools\manage.ps1`
  自动探测路由器，中文菜单可安装/修复/卸载伪装组件与深澜认证组件、开启/关闭伪装、填写深澜账号（含运营商选择：1 中国移动 cmcc、2 中国联通 cucc、3 中国电信 ctcc、4 其他）、测试登录、开关自动认证、看日志/诊断；密码不回显、经 SSH 标准输入写入。
- 纯深澜填写助手（仍可用）：`powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\srun-setup.ps1 -Key <SSH私钥路径>`。
- 深澜认证：内置上游 bitsrun（BitSrunLoginGo 1.6.8 `mipsle_softfloat`，压缩存放、用时解压到 `/tmp`），配置在
  `/etc/grayrouter-owrt/srun.yaml`（权限 600，可直接用原 Ubuntu 已验证的 `~/Config.yaml` 覆盖）；
  支持 `srun check`、`srun set`（仅改 `form:` 字段，旧文件备份 `srun.yaml.bak`）、`srun login [--auto] [--iface IF]`、`srun auto on/off`；
  卸载深澜组件默认保留 `srun.yaml`，加 `--purge-config` 才删除。
  **真实学校门户登录成功尚未验证**（当前无校园网环境/账号），
  已验证二进制兼容、配置解析、失败路径、日志、服务启停与组件增删；资源紧张，仅建议一次性登录+低频检查，不常驻 guardian。

- 反 UA：UA2F `REDIRECT` 透明代理（仅明文 HTTP；保持包长，短 UA 会被截断，这是 UA2F 的设计限制）。
- 反 IPID：nftables 对未分片 IPv4 包随机化 IPID（轻量替代 `rkp-IPid`/UA3F IPID，不是内核模块）。
- 反 TTL：nftables 统一 postrouting `ip ttl set 128`。
- 反 Flash Cookie：未实现（需按学校 AC 特征定向抓包后再做）。
- 反时间戳：OpenWrt `sysntpd` NTP 服务器 + `br-lan` 123/udp DNAT 劫持；当前测试网络出站 UDP 123 不可达，NTP 回复为未同步（Stratum 16），真正生效需要 router 模式下有可达上游 NTP 源。
- 深澜认证（srun）：router 模式 WAN 拿到 IPv4 后，`srun login` 调用 bitsrun 登录；`srun auto on` 启用守护，每 60 秒检查外网 204，仅在无外网时登录。不支持注销/PPPoE/802.1X。
- **许可**：UA2F 为 GPL-3.0；bitsrun（BitSrunLoginGo）为 AGPL-3.0；许可全文与来源见 [`openwrt-lite/THIRD_PARTY.md`](openwrt-lite/THIRD_PARTY.md)。
- **性能**：R4AC 实测 UA2F 空闲 RSS 约 1–2 MB、CPU 几乎为 0；AP 模式下下游流量不经过本机 L3 规则，对手机/电脑基本无感；router 模式下大流量明文 HTTP 会经过 UA2F 用户态，HTTPS 直接放行。详见 [`openwrt-lite/README.md`](openwrt-lite/README.md) 的「性能开销」。
- **链路层限制**：AP 模式下客户端是二层桥接，不经过本机 L3 伪装；下游设备需切到 `router` 模式。`router on/off/confirm` 尚未真机切换验证，详见 [`openwrt-lite/README.md`](openwrt-lite/README.md) 的验证记录与限制；AI 部署步骤见 [`openwrt-lite/AI_DEPLOY.md`](openwrt-lite/AI_DEPLOY.md)。

---

## 当前版本与下载（Ubuntu 线，2026-12-23）

| 东西 | 版本 | Release 资产 | 说明 |
|---|---|---|---|
| Windows 客户端 **Ubuntu Soft Router** | 1.55.3 | `UbuntuSoftRouter-1.55.3-windows-x64.zip` | 解压后双击 `ubuntu_soft_router.exe`；源码 [`UbuntuClient/`](UbuntuClient/README.md)（Flutter，6 页：连接 / 总览 / 设备 / 无线 / 组件 / 系统） |
| Ubuntu 脚本包 **GrayRouter** | 1.55.0 | `GrayRouter-1.55.0.zip` | 已签名（`SHA256SUMS.sig`，Ed25519）；解压后双击 `GrayRouter-安装.desktop` 或 `sudo bash install.sh`；源码 [`Ubuntuflie/`](Ubuntuflie/) |

- Release 页：[`v1.55.3`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/v1.55.3) · 发布说明 [`docs/release-v1.55.3.md`](docs/release-v1.55.3.md)（上一版 [`docs/release-v1.55.2.md`](docs/release-v1.55.2.md)）· 校验 `SHA256SUMS`。
- 客户端首次连上要核对 SSH 主机指纹（TOFU）；脚本包更新会验签并拒绝降级。
- **客户端 1.55.3（2026-12-23）新增**：连接探测 P2 —— mDNS 服务浏览 + 连接页「扫描局域网」（/24 TCP 22，可取消）+ autoConnect 失败自动轻量发现（非指纹/门禁时）。详见 `docs/release-v1.55.3.md`。
- **1.55.2**：设备类型识别 +「只连 Ubuntu」门禁（连接前 banner 预检 → 认证后 `/etc/os-release` 判定；非 Ubuntu 默认拦下，可「仍然连接（不推荐）」）。详见 `docs/release-v1.55.2.md`。
- **历史（1.52.x 及以前）**：Windows 面板是 `Windowsfile/` 的 NetPanel（.NET 10）；下面「快速开始（Ubuntu）」「从 Windows 面板部署」「Windows 面板」等段落是那一时期的说明，保留供参考（当时的压缩包版本号停在 1.51.x）。

## 快速开始（Ubuntu，历史 · NetPanel 1.52.x 时期）

1. 从 **Releases** 下载 `GrayRouter-<版本>.zip`（当前 1.51.7），拷到 Ubuntu 上右键「解压到此处」。
2. 双击 **`GrayRouter-安装.desktop`**（第一次可能要点「标记为可信」或右键「允许启动」）。
3. 向导里选拓扑、填热点名和密码 → 确认 → 输一次 sudo 密码。
4. 装完手机/电脑连 `Gray-Router` 就能上网。

命令行等价写法：

```bash
bash grayrouter-doctor.sh                 # 先体检（只读，不改任何东西）
sudo bash install.sh                      # 交互安装
sudo bash install.sh --help               # 看所有参数（静默安装用）
```

## 从 Windows 面板部署（一键）

> v1.35 起部署包已经**内置在 exe 里**，点「开始部署」会弹出部署窗口，全程不用碰终端 —— 只在面板里填两次密码（都在这台 Windows 上输）。

### 先决条件（Ubuntu 上做一次）

```bash
sudo apt update && sudo apt install -y openssh-server
sudo systemctl enable --now ssh
```

两台机器要能互相访问（有线直连、同一个路由器、或 Ubuntu 先连上你的热点都行）。

### 三步

1. **连上 Ubuntu** — 面板「连接」页填地址和用户名，点「测试连接」。
   - 地址可填多个，逗号隔开（如 `192.168.1.23,192.168.50.1`），自动挑第一个通的
   - 不知道地址点「自动探测」：上次地址 → 默认网关 → ARP 邻居 → 同网段 .1
2. **点「开始部署」** — 弹出窗口里填 6 项：拓扑（A/C）· 热点名 · 热点密码 · LAN 网关 · SSH 密码 · sudo 密码。
3. **再点窗口里的「开始部署」** — 进度条按 7 步走，日志实时刷，最后给 9 项自检结果（√/×）。

### 演练模式（强烈建议先跑一次）

勾上「演练模式」= 安装脚本加 `--dry-run`：**只探测硬件、打印计划，不写任何文件、不改网络**。用来确认链路通、参数对，再关掉演练做真装。

### 出问题怎么定位

| 现象 | 面板会显示 | 原因 |
|---|---|---|
| 连不上 | `SSH 认证失败：用户名或密码不对` | 密码错 / 没开 sshd |
| sudo 不认 | `sudo 密码不对`（2 秒内） | sudo 密码与 SSH 密码不同 |
| 装到一半断了 | `安装过程中连接断开…等它回来` | 正常现象（NetworkManager 重启），等最多 3 分钟自动续 |
| 自检有 × | 逐项列出「名称 — 说明」 | 按最后一句提示处理 |

部署日志同时写进 `data\app.log`（前缀 `[部署]`），事后能查。

### 密码处理

- 两个密码只在本机内存，**不落盘、不进日志、不进命令行**
- sudo 密码写进远端 `600` 临时文件喂给 `sudo -S`，跑完立即删除
- 安装参数（SSID/密码/LAN 网关）写进远端临时脚本（600），装完随临时目录一起删

### 手动方式（仍然保留）

「上传到远端」→「打开终端」→ 在终端里 `sudo bash install.sh`，老流程一样能用（适合你想逐项确认的情况）。

### 装完之后

6. **连新热点** — 电脑/手机 Wi-Fi 连 `Gray-Router`（密码就是部署窗口里填的那个）。**这一步连接会断一下是正常的**：AP 一起来，Ubuntu 的有线口被 netplan 接管，原来的有线/旧 WiFi 链路就不通了。
7. **认证校园网** — 面板「校园网」页填账号、密码、运营商（联通/移动/电信/校园网），点「登录」。密码用 Windows DPAPI 加密存在本机，认证是在 Ubuntu 上执行的。

### 三个坑

| 现象 | 原因 | 怎么办 |
|---|---|---|
| 部署到一半 SSH 断了 | AP 起来了，旧链路被接管 | 连 `Gray-Router`，面板「连接」页把地址改成 `192.168.50.1` |
| 校园网登录报 `user_type` 错 | 运营商选错（联通/移动/电信） | 「校园网」页换一个运营商再登 |
| 两台机器互相踢断线 | 校园网一号一设备，两台同时在线认证 | 先在其中一台上注销，另一台再登 |

### 面板上还能做什么（和部署无关的）

装完之后这些都不用再碰终端：

- **状态** — 看模式（软路由 AP / 热点客户端）、WAN/LAN、出口 IP、伪装层、看门狗
- **设备** — 扫本网段有哪些设备（IP/MAC/名称/连接），可导出 CSV；每行可**拉黑/解除**（按 MAC，nft 双链丢包），顶部「全部解除」，另有**每设备流量**（上行/下行，读 `iw station dump`）
- **网卡 / WiFi / 测速 / 流量 / 游戏延迟 / 网址检测 / 代理检测 / 日志**
- **看门狗** — 一键装到 Ubuntu：每分钟检查无线是不是「假在线」，默认只记录，可切成自动重启 AP
- **软路由模式** — 切到软路由 / 回滚到热点 / 加固伪装（首次点会提示装一次权限助手）

## 伪装层（默认就装，客户端零配置）

安装时自动装好 **UA3F**，它在软路由上做两件事，**不需要在任何手机/电脑上装证书**：

- **IPID 重写** —— 改 IP 头里的 16 位序号，让同一账号后面的多台设备看起来像一台（对 HTTPS 同样有效）
- **ua3f.service** 常驻，开机自启；引流规则用独立 nft 表 `ip gray_ua3f`（tproxy → 1080）+ 策略路由表 457

不做的事（明确不做的）：**不开 MitM、不解密 HTTPS、不装任何客户端证书**。

相关命令：

```bash
systemctl status ua3f                     # 服务在不在跑
sudo bash /opt/grayrouter/bin/ua3f-rules.sh status   # 规则/策略路由/1080 监听
sudo bash /opt/grayrouter/bin/ua3f-rules.sh clear    # 想临时关掉伪装
```

`router-down.sh` 会把规则一起清掉；`uninstall.sh` 会停服务并删规则表。

卸载：

```bash
sudo bash uninstall.sh -y                 # 全部清理干净
```

---

## Windows 面板（可选，但好用）

面板是单文件程序（从 **Releases** 下载 `NetPanel.exe`，仓库不再存构建产物），双击即用（会请求管理员权限，因为要读网卡和 WiFi 信息）。需要 **.NET 10 桌面运行时**；不想装运行时的，可以自己 `dotnet publish -r win-x64 --self-contained true` 出一个自包含版本。

13 页（12 个导航栏目 + 首次设置向导）：

- **状态** — 本机网卡/出口 IP/联网判定（**虚拟网卡可展开**，默认收起），右侧显示远端软路由的状态（地址/模式/运行时长/WAN/LAN/客户端/出口/**伪装**/**守护**/远端网口清单）；右上角 **一键诊断**，9 项逐条查（本机→网关→DNS→204→出口 IP→强制门户→软路由→远端出口→延迟），哪一层断就停在哪一层并给出结论，**同时给出「可能原因」和「怎么解决」**，结果可复制
- **看门狗** — 状态页可一键装到远端（一次 sudo 密码）：每分钟检查「AP 有 IP + 有设备 + 3 分钟零流量」= 假在线；默认**观察模式**只记录，可切**自动执行**（检测到就重启 AP 连接，连试 3 次无效停手）；另有 **重启 AP** 按钮（点一下 60 秒内生效，不用密码）
- **软路由模式** — 状态页底部卡片：**切到软路由** / **回滚到热点** / **加固伪装**，每个都带前提确认；首次点会提示装远端权限助手（一次 sudo 密码，之后全免密），助手只认这三个命令
- **校园网** — 填账号/密码/运营商（**中国联通 / 中国移动 / 中国电信 / 校园网 / 自定义**）后直接登录、注销、查在线状态；密码用 Windows DPAPI 加密存在本机，认证在 minipc 上执行
- **网址检测** — 29 个常用站点分组测速（DNS/连接/TLS/首字节），可导出 CSV
- **网卡** — 列出物理网卡，可启用/禁用（**三次确认，默认否**）；被系统禁用的设备也能正确识别
- **设备** — 扫本网段有哪些设备：IP / MAC / **名称** / **连接**（无线 2.4G -54dBm · 已连 12 分钟 / 有线 · 1000 Mbps / 网关 · 本机直连）/ 在线 / 延迟，可导出 CSV；**网段按当前网络自动填**，快速模式只读邻居表 + 每台 1 个轻 ping（最多 40 台），另有 **深度扫描**（254 个地址 × 1 个 ICMP，16 并发、间隔 30ms，约 15 秒，用于找出不在邻居表里的静默设备）；名称取软路由 dnsmasq 的反向记录并去掉随机后缀（`android-132378065a` → `android`），查不到时按类型显示
- **WiFi** — 已保存网络的连接/断开
- **游戏延迟** — ping 游戏服务器，给延迟/抖动/丢包评级，可选连测 3 次取平均
- **测速** — 14 个测速源（清华/腾讯/华为/北大/南大/上交/浙大/华科/兰大/东北/北外/阿里/Cloudflare 等）+ 自定义地址，1~8 连接可选；安兔兔式仪表盘 + **下载蓝/上传绿双线图**，测速源失败自动换源，结果手动导出
- **流量** — 每 15 秒采样一次，按小时画 24 根柱（绿=下行/蓝=上行），**底部整点时间轴（00:00~23:00，标签随宽度自动疏密）+ 每小时淡竖线**，今天/昨天/近 7 天合计 + 每网卡占比
- **连接** — 地址可手填（多个用逗号）也可点「自动探测」：按 上次地址 → 默认网关 → ARP 邻居表 → 同网段 .1 的顺序找，最多探 12 个、每个 400ms、并发 4，找到后用密钥跑 `hostname` 验证再自动填好；进页面时还会静默探一次。另有测试 SSH、打开交互终端、上传部署包、一键部署
- **代理检测** — 三层：本机代理环境（10 秒）、出口身份（60 秒）、延迟基准（60 秒）；识别系统代理/WinHTTP/环境变量/TUN 网卡/常见代理进程/本地监听端口
- **日志** — 看程序日志，可刷新、清空、打开目录
- **系统** — 服务表（grayrouter-* / ssh / NetworkManager / docker，可单个重启，二次确认）· 电源（重启网络 / 重启设备 / 关机）· 系统更新（只检查不安装，提示是否含内核）· **系统调优**（BBR / fq / 日志限额 / DNS 缓存 / AP 频段，只读显示 + 重新应用 + 撤销）· **实时负载**（CPU/内存双线，3 秒一采样，离开页面即停）· 进程 Top5；切模式后 120 秒内不确认会自动回滚（变更守卫）
- **关于** — 关于本软件、常用文件（日志/设置/导出目录/卸载程序）、运行环境、项目地址；**内存优化**（同 PCL2 百宝箱：清工作集 + 刷修改页 + 清待机列表，不杀进程）；**日志保存位置**可改（剪切语义，源文件不保留）
- **无线频段** — 软路由 AP 的实时射频状态（每 2 秒刷新，只在该页生效）：频段 / 信道 / 带宽 / 发射功率 / SSID / 客户端数，每台设备显示 MAC、信号、上下行速率、空闲时长；下方可**切换频段与信道**（下拉里只列实测可用信道，自动档 5G=36、2.4G=6），切换前先上 150 秒「死手保险」，5G 起不来自动回滚，重启后回到 netplan 的 2.4G 配置。
- **版本更新**（在「关于」页）— 查 GitHub Release、比较版本、下载并自替换重启；下载大小校验不过就拒绝替换。

另有两个便利项：

- **托盘常驻** — 点 × 默认缩到托盘继续采样（右下角蓝色路由器图标，双击打开）；右键可改成「直接退出」，也能开关断网提醒（60 秒一次心跳，掉线/恢复弹气泡）。
- **单实例锁** — 同一时间只允许开一个面板，避免流量重复统计。
- **界面图标** — 153 个图标取自统一图标库；十三个导航页（含首次设置向导）、各页按钮、状态圆点（绿/黄/红随状态变色）、输入框前缀都有图标。

数据都写在 exe 旁边的 `data\` 目录里（日志、导出的 CSV、窗口位置、连接设置、采样记录、加密的校园网账号）；设置集中在 `data\settings.ini`（中文注释，记事本可直接改）。

---


## 设备管理（拉黑 / 流量）

面板「设备」页扫描出局域网设备后，每行右侧有「拉黑」按钮，顶部有「全部解除」。

- **拉黑按 MAC，不按 IP** —— 设备换 IP、重连 DHCP 都逃不掉。规则写在 nft 表 `inet gray_dev`，`forward` 和 `input` 两条链都丢包：设备照样连着 WiFi，但完全上不了网。
- **解除**即时生效，`全部解除` 一次清空。
- **流量列**读的是内核 `iw ... station dump` 的 `rx/tx bytes`（和 OpenWrt 同一套数据源），不走自己数包，最准也最省 CPU。
- 黑名单存在 `/etc/grayrouter/devices.json`，由 `grayrouter-devices.service` 开机恢复。

装一次（Ubuntu 侧，需要 sudo）：

```bash
sudo bash Ubuntuflie/install-devmgr.sh
```

它会把 `bin/grayrouter-devices.sh` 装到 `/usr/local/bin/`、装好开机恢复单元、给遥控助手 `grayrouter-ctl.sh` 的白名单加上 5 条设备命令（会先备份原文件）。

命令白名单只接受 `aa:bb:cc:dd:ee:ff` 形式的参数，别的格式直接拒绝 —— 面板没法借这条通道执行任意命令。

## 仓库地图（2026-12-23）

| 目录 | 是什么 | 状态 |
|---|---|---|
| [`UbuntuClient/`](UbuntuClient/README.md) | **Ubuntu Soft Router 客户端**（Flutter + prism_ui，6 页） | 在用 · 1.55.3 |
| [`Ubuntuflie/`](Ubuntuflie/) | **GrayRouter 脚本包**后端（Ubuntu 软路由脚本、组件、更新包签名校验） | 在用 · 1.55.0 |
| [`openwrt-lite/`](openwrt-lite/README.md) | **GrayRouter OpenWrt Lite**（另一产品：小米路由器 4A + GrayRouter Desk 桌面端） | 在用 · 0.8.4.1（另一条维护线） |
| [`Windowsfile/`](Windowsfile/) | NetPanel 面板（.NET 10 / WPF） | 历史（≤1.52.x） |
| [`tools/`](tools/) | 发布 / 验签 / 预检脚本（`sign_release.py`、`pack_ubuntu_client.py`、`prepare_router_candidate.py`…） | 在用 |
| [`docs/`](docs/) | 历史文档（ARCHITECTURE / DEPLOY / HANDOFF…）+ 各版发布说明 `release-v*.md` | 历史 + 发布说明 |
| `plan/`、`ui-design/` | 早期方案 / 复查记录 / UI 设计稿 | 历史存档 |
| `ubunutu serverfiles/` | 早期 Ubuntu 服务器准备脚本（目录名原文如此） | 历史 |
| `.github/workflows/` | `ci.yml`（旧 NetPanel，仅 Windowsfile/tools 改动时跑）、`ubuntu-client.yml`（客户端 analyze/test）、`release-ubuntu.yml`（推 `v*` tag 自动构建并发布 Ubuntu 线 Release）、`openwrt-lite.yml`（另一产品） | 在用 |

> 旧目录一律保留不删；发布用的 zip 只放 GitHub Releases，不进 git。（原始 Ubuntu 脚本包目录说明：`Ubuntuflie/` 下 `install.sh` / `install-gui.sh` / `grayrouter-doctor.sh` / `lib/` / `bin/` / `docs/说明.txt`。）

---

## 常见问题

**装完连上热点但没网？**
先确认校园网已经在这台机器上认证过（`curl -I https://www.baidu.com` 能通）。软路由只负责转发，不负责登录。

**热点搜不到？**
网卡不支持 AP 模式，或者被 `wpa_supplicant` 占了。跑 `sudo bash bin/grayrouter-info.sh` 看 `SSID` 那行是不是空。

**回到原来的状态怎么办？**
双击「卸载」，或 `sudo bash uninstall.sh`。有线口会自动恢复自动连接，网络设置里不会留下垃圾。

**TTL 伪装一定要开吗？**
看学校。多数校园网按 IP 数或按 MAC 数限制，不查 TTL。被检测到共享再开就行。

**面板显示「远端未连接」？**
SSH 没通。检查地址对不对、那台机器有没有开 SSH（`sudo systemctl status ssh`）、用户名是否正确。密钥登录最省事：把公钥放进对端 `~/.ssh/authorized_keys`，面板就会显示「密钥登录可用」。

**要不要在这台机器上装 Python / Docker？**
不用。整个包只有 bash + NetworkManager + nftables，系统自带。

---

## 安全与隐私

- **不保存任何密码**：面板连接软路由时，密码要么走 SSH 密钥，要么在弹出的系统终端窗口里手输，程序本身不接触。
- **不内置任何人的地址**：所有 IP、用户名、SSID 都在安装时填写，仓库里没有个人配置。
- **不上传数据**：没有任何遥测、没有外部上报，唯一的网络行为是你主动触发的测速和 ping。
- **改动前先备份**：安装脚本会把原配置备份成 `*.bak_时间戳`，卸载时按备份还原。

---

## 许可

本仓库原创代码（Ubuntu 软路由脚本、NetPanel 面板、GrayRouter OpenWrt Lite 路由器端与 GrayRouter Desk 桌面端、文档）自 2026-12-22 起以 **GNU GPL-3.0** 发布，全文见 [`LICENSE`](LICENSE)。第三方组件保留各自许可，完整清单见 [`openwrt-lite/THIRD_PARTY.md`](openwrt-lite/THIRD_PARTY.md)。
