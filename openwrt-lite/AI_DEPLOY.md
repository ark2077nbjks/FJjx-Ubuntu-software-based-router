# AI 一键部署说明（OpenWrt Lite）

本文件给 AI 代理或接手的人使用：目标是在已有 OpenWrt 路由器（当前为小米 R4AC，
OpenWrt 25.12.6，`mipsel_24kc`）上，用最少步骤安装并启用 GrayRouter OpenWrt Lite 后端。

## 一句话定位

`openwrt-lite/` 是原项目的**独立轻量后端/移植适配层**（版本 `0.1.0`，单独走 Release
`openwrt-lite-v0.1.0`），不是 Ubuntu 后端的一个函数，也不是 LuCI 网页插件；它由
`install.sh`、`grayrouter-owrt` CLI、`procd` 服务、`nftables` 规则和 UA2F 二进制组成。
原 `Ubuntuflie/` 与 Windows 面板未改动。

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
sh /tmp/gr-bootstrap.sh --url http://<电脑IP>:<端口>/grayrouter-openwrt-lite-0.1.0.tar.gz
```

Release 包也已在仓库 Release `openwrt-lite-v0.1.0` 的 Assets 中：
`grayrouter-openwrt-lite-0.1.0.tar.gz`（附 `.sha256`）。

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
ssh ... root@<IP> 'grayrouter-owrt camo status'
ssh ... root@<IP> 'nft list tables'
ssh ... root@<IP> 'pidof ua2f; netstat -lnpt | grep 10110'
```

期望结果：

- `UA2F(明文HTTP UA) : running | nft inet ua2f=yes`
- `TTL 统一 : on (TTL=128)`
- `IPID 随机化 : on`（未分片 IPv4 随机 IPID）
- `NTP 服务器/劫持 : server=1 | 123劫持=on`
- `Flash Cookie 拦截 : 未实现`
- `nft list tables` 含 `inet ua2f`、`ip grayrouter_ttl`、`ip grayrouter_ipid`、`ip grayrouter_ntp`
- 部署后 LuCI / SSH / 现有 AP 网络仍然可用（部署前后各 ping 一次 LAN 网关/电脑）。

## 安全边界（不要做）

- 不要自动执行 `grayrouter-owrt router on`：会改 LAN 为 `192.168.168.1`，虽然带 180 秒
  自动回滚保护，但需要现场能连 R4AC 的 Wi-Fi 或 LAN 口才能确认/恢复。必须先得到明确同意，
  且执行后 180 秒内执行 `grayrouter-owrt router confirm`。
- 不要开 HTTPS 解密 / 安装证书 / MitM；UA2F 只处理明文 HTTP（跳过 443、22）。
- 不要修改 `fw4` 表；本适配层只用独立 nft 表。
- 不要重复刷写固件；不要动 Bootloader / Factory / 配置分区。
- 不要修改 `Ubuntuflie/` 与 Windows 面板来"对齐"本适配层。
- 卸载：`sh uninstall.sh` 会删除本适配层文件与 nft 表，不卸载系统依赖库、不改网络；若在
  router 模式需先 `grayrouter-owrt router off`。

## 已知限制（汇报时必须如实说明）

- 当前为 AP 桥接模式时，客户端二层转发流量不经过本机 L3 规则；伪装只对路由器自身发起的
  流量生效。对下游设备生效需要 router 模式（未真机验证）。
- UA2F 保持包长，短 UA 会被等长截断；HTTPS 不处理。
- 反 Flash Cookie 未实现（需要先按学校 AC 抓包确认特征）。
- 测试网络出站 UDP 123 不可达时，本机 NTP 回复是 `LI=3 / Stratum=16`（未同步）；可用
  `grayrouter-owrt timesync`（HTTP Date）临时校准系统时间。
- 真机 `router on/off/confirm`、真实重启恢复、router 模式下游端到端尚未验证。
- 只在 R4AC / OpenWrt 25.12.6 / 内核 6.12.112 上验证；其他版本需重配 UA2F 与内核模块。

## 常用管理命令

```sh
grayrouter-owrt status
grayrouter-owrt camo on|off|status
grayrouter-owrt camo rules      # 仅重载 nft 表（开机服务调用）
grayrouter-owrt timesync
grayrouter-owrt router on|off|confirm
grayrouter-owrt diag
```

更多说明见 [README.md](README.md)。
