# 历史：根 README 里的 OpenWrt Lite 早期摘要（2026-12-19 起）

> 2026-12-23 从根 `README.md` 原样搬出（原第 68–137 行），仅作历史参考；最新 OpenWrt 文档以 [`openwrt-lite/README.md`](../openwrt-lite/README.md) 为准。

## OpenWrt 轻量后端（可选，2026-12-19 新增）

在小米路由器 4A 百兆版（R4AC / MT7628 / `mipsel_24kc`）上新增了不依赖 systemd / NetworkManager / apt 的 OpenWrt 25.12 轻量适配层，位于 [`openwrt-lite/`](../openwrt-lite/README.md)。原 Ubuntu 后端与 Windows 面板保持不变。当前版本与下载见 [`openwrt-lite/README.md`](../openwrt-lite/README.md) 与 [Releases](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases)（tag 前缀 `openwrt-lite-v*`）。

0.3.0 起程序按**组件**管理（基础组件 / 伪装组件 / 深澜认证组件，可随时单独安装、修复、卸载），并附带电脑端全中文**组件管理器**（`openwrt-lite/tools/manage.ps1`，桌面启动器 `组件管理器.cmd`）。0.3.1 起组件管理器会精确检测目标系统是否为 OpenWrt（要求 `/etc/openwrt_release` 中 `DISTRIB_ID='OpenWrt'`，横幅显示系统版本/架构，不是 OpenWrt 则拒绝操作）。0.4.0 起组件管理器会在每个操作前**预检组件是否存在、overlay 空间是否够**（缺组件直接中文提示），并新增**更新 OpenWrt Lite**（菜单 `u`，保留账号与配置）和**配置体检**（菜单 `c`，检测配置够不够并给出结论）。0.5.0 起路由器端提供一整套**机读接口**（`capabilities`、`component status/list/verify`、`check-config`、`component update` 的 `--json`），`install.sh` 带架构守卫并同时适配 `apk`/`opkg`（面向任意 OpenWrt 设备软硬件）；电脑端新增 **GrayRouter Desk 桌面端**（[`openwrt-lite/desktop/`](../openwrt-lite/desktop/README.md)，Flutter + dartssh2 直连 SSH，小白双击即用，8 页：概览 / 组件 / 伪装 / 深澜 / 体检 / 更新 / 日志 / 设置），`manage.ps1` 全部动作支持 `-Json` 并保留为命令行/兜底入口。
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
- **许可**：UA2F 为 GPL-3.0；bitsrun（BitSrunLoginGo）为 AGPL-3.0；许可全文与来源见 [`openwrt-lite/THIRD_PARTY.md`](../openwrt-lite/THIRD_PARTY.md)。
- **性能**：R4AC 实测 UA2F 空闲 RSS 约 1–2 MB、CPU 几乎为 0；AP 模式下下游流量不经过本机 L3 规则，对手机/电脑基本无感；router 模式下大流量明文 HTTP 会经过 UA2F 用户态，HTTPS 直接放行。详见 [`openwrt-lite/README.md`](../openwrt-lite/README.md) 的「性能开销」。
- **链路层限制**：AP 模式下客户端是二层桥接，不经过本机 L3 伪装；下游设备需切到 `router` 模式。`router on/off/confirm` 尚未真机切换验证，详见 [`openwrt-lite/README.md`](../openwrt-lite/README.md) 的验证记录与限制；AI 部署步骤见 [`openwrt-lite/AI_DEPLOY.md`](../openwrt-lite/AI_DEPLOY.md)。

---
