# GrayRouter OpenWrt Lite 后端适配

面向小米路由器 4A 百兆版（R4AC / MT7628 / `mipsel_24kc`）的轻量 OpenWrt 后端。
不依赖 NetworkManager、systemd、apt、netplan，使用 OpenWrt 25.12 原生组件：

- `uci`、`procd`/`rc.common`、`busybox`
- `nftables`（使用独立表保存伪装规则，不改写 `fw4` 表）
- 系统自带 `sysntpd`
- 第三方 UA2F 4.10.2（从官方 v5.2.0 release 的 `ua2f_4.10.2-r1_mipsel_24kc-24.10.0.ipk` 提取二进制 + init）

实测环境：OpenWrt 25.12.6 r33311，内核 6.12.112，`R4AC-AP`，当前为同网段 AP（`192.168.60.2/24`）。

当前版本：`0.1.0`，GitHub Release：`openwrt-lite-v0.1.0`（资产 `grayrouter-openwrt-lite-0.1.0.tar.gz`）。
定位：独立的 OpenWrt **轻量后端/移植适配层**（CLI + procd 服务 + nftables 规则 + UA2F，附离线依赖），
不是 LuCI 网页插件，也不是 Ubuntu 后端的子功能；原 `Ubuntuflie/` 与 Windows 面板未改动。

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

或从 Release Assets 下载 `grayrouter-openwrt-lite-0.1.0.tar.gz` 传到路由器，解包后 `sh install.sh --install-deps`。
`bootstrap.sh` 支持 `--url <镜像/局域网地址>`；校验 `.sha256` 存在时自动核对。

AI 代理可通过 [`AI_DEPLOY.md`](AI_DEPLOY.md) 按固定步骤完成部署与验收。

## 安装

把整个 `openwrt-lite/` 目录传到路由器（例如 `/tmp/openwrt-lite`），以 root 执行：

```sh
sh install.sh
```

安装写入：

| 路径 | 说明 |
|---|---|
| `/usr/bin/ua2f` | UA2F 二进制（758 KB，动态链接） |
| `/etc/init.d/ua2f` | UA2F 的 procd 服务脚本 |
| `/etc/init.d/grayrouter-owrt` | 开机恢复 TTL/IPID/NTP nft 规则、后台 HTTP 校时 |
| `/usr/sbin/grayrouter-owrt` | 总控命令 |
| `/etc/grayrouter-owrt/config` | 配置（已存在时保留） |

安装脚本本身**不会**开启伪装、启用服务或改动网络。安装时会备份同名的既有文件到
`/etc/grayrouter-owrt/backup-install-<时间>/`。

### 依赖

UA2F 动态链接以下库：

- 已内置：`libc`、`libgcc_s.so.1`、`libuci.so.20250120`、`libmnl.so.0`
- 需要安装：`libnetfilter-queue1`、`libnetfilter-conntrack3`、`libnfnetlink0`
- 另需：`libatomic.so.1`（R4AC 原系统已有；不属于本包内容）

本目录的 `deps/` 带有 R4AC / OpenWrt 25.12.6（内核 6.12.112）的离线 APK：

- `libnetfilter-queue1-1.0.5-r4.apk`
- `libnetfilter-conntrack3-1.1.0-r1.apk`
- `libnfnetlink0-1.0.2-r1.apk`
- `kmod-nf-conntrack-netlink-6.12.112-r1.apk`（与内核版本绑定，其他内核不可直接混用）

缺依赖时可运行 `sh install.sh --install-deps`；它会一次性离线安装 `deps/*.apk`。
其他架构/内核请用官方 `apk` 源安装匹配版本。本包仅适配 `mipsel_24kc`。

## 命令

```sh
grayrouter-owrt status                  # 模式、LAN/WAN、时间、伪装层、资源
grayrouter-owrt camo on                 # 开启伪装层并设为开机恢复
grayrouter-owrt camo off                # 关闭并清理 nft 规则/UA2F 服务
grayrouter-owrt camo status             # 仅查看伪装层
grayrouter-owrt camo rules              # 仅重载 nft 规则（开机服务调用）
grayrouter-owrt timesync                # 用 HTTP Date 头校准系统时间
grayrouter-owrt router on|off|confirm   # 切换路由模式 / 恢复 AP 模式 / 确认不回滚
grayrouter-owrt diag                    # 排障信息
```

配置在 `/etc/grayrouter-owrt/config`，常用项：

- `GR_TTL=128`
- `GR_UA2F_PORT=10110`
- `GR_IPID_RANDOMIZE=1`
- `GR_NTP_REDIRECT=1`
- `GR_HTTP_TIMESYNC=1`、`GR_TIME_URLS="http://www.baidu.com http://www.qq.com"`
- `GR_LAN_IP=192.168.168.1`（仅 router 模式使用）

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
| Overlay 占用 | 8.8 MB 中已用 1.4 MB，剩余约 7.4 MB |
| 16 MB 明文 HTTP 下载（路由器发起，本机 100M 链路） | 绕过 UA2F：3 s / 3 s；经 UA2F：3 s / 4 s；UA2F 额外 CPU 约 0.28–1.0 s/16 MB |

结论：

- **当前 AP 模式**：下游设备流量是二层桥接，不进入本机 L3/nft 规则，伪装层目前只影响路由器
  自身发起的流量，对手机/电脑上网基本无感。
- **router 模式**：TTL/IPID 是每包一条 nft 规则，开销很小；NTP 劫持只匹配 udp 123；
  UA2F 会把除 22/443 外的所有 TCP 重定向到用户态（明文 HTTP 及其它非 443 端口），
  大流量 HTTP 下载会有可见的 CPU 占用和少量吞吐下降；HTTPS 直接放行，不经过 UA2F。
  真正瓶颈仍是 MT7628AN 的 NAT/转发能力和 100M 口，普通网页/视频使用问题不大，
  不建议在这台设备上跑大流量明文 HTTP 下载或叠加更多重型服务。
- 以上为 AP 模式下的路由器本机测试，**router 模式下下游客户端吞吐尚未实测**。

## 第三方组件与许可

UA2F 4.10.2 来自 <https://github.com/Zxilly/UA2F>（GPL-3.0，许可证全文见
[`licenses/UA2F-GPL-3.0.txt`](licenses/UA2F-GPL-3.0.txt)）；`deps/` 为 OpenWrt 25.12.6 官方
`mipsel_24kc` 构建产物。完整清单、来源与许可见 [`THIRD_PARTY.md`](THIRD_PARTY.md)。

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

未验证 / 已知限制：

- 真机 `router on/off/confirm` 流程及 180 秒自动回滚；
- 真实重启后的开机规则恢复（仅模拟了 init 脚本 start；未实际重启）；
- router 模式下下游客户端的 UA/TTL/IPID/NTP 劫持端到端效果；
- 上游 NTP 可达性（当前测试网络 UDP 123 出站均超时，NTP 回复未同步）；
- 反 Flash Cookie；
- 原始 `Ubuntuflie/` 后端未改动，Windows 面板未接线到本适配层；
- 本适配层仅在 R4AC（mipsel_24kc / 25.12.6）上验证，其他 OpenWrt 版本需核对 UA2F ABI 与内核。

## 卸载

```sh
sh uninstall.sh
```

要求当前处于 AP 模式（router 模式需先 `grayrouter-owrt router off`）。卸载会停止并禁用
UA2F/开机服务，删除本适配层程序和 `/etc/grayrouter-owrt`，清理自定义 nft 表；
**不会**卸载 `libnetfilter-*` 等系统依赖库，也不改动网络配置。
