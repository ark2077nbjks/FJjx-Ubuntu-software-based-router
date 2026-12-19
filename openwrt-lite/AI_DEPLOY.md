# AI 一键部署说明（OpenWrt Lite）

本文件给 AI 代理或接手的人使用：目标是在已有 OpenWrt 路由器（当前为小米 R4AC，
OpenWrt 25.12.6，`mipsel_24kc`）上，用最少步骤安装并启用 GrayRouter OpenWrt Lite 后端。

## 一句话定位

`openwrt-lite/` 是原项目的**独立轻量后端/移植适配层**（版本 `0.2.1`，单独走 Release
`openwrt-lite-v0.2.1`），不是 Ubuntu 后端的一个函数，也不是 LuCI 网页插件；它由
`install.sh`、`grayrouter-owrt` CLI、`procd` 服务、`nftables` 规则、UA2F 二进制、深澜认证
bitsrun（压缩内置）和离线依赖组成，另附电脑侧助手 `tools/srun-setup.ps1`（不装进路由器）。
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
sh /tmp/gr-bootstrap.sh --url http://<电脑IP>:<端口>/grayrouter-openwrt-lite-0.2.1.tar.gz
```

Release 包也已在仓库 Release `openwrt-lite-v0.2.1` 的 Assets 中：
`grayrouter-openwrt-lite-0.2.1.tar.gz`（附 `.sha256`）。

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
ssh ... root@<IP> 'grayrouter-owrt srun status'
ssh ... root@<IP> 'grayrouter-owrt srun check'
ssh ... root@<IP> 'nft list tables'
ssh ... root@<IP> 'pidof ua2f; netstat -lnpt | grep 10110'
```

期望结果：

- `UA2F(明文HTTP UA) : running | nft inet ua2f=yes`
- `TTL 统一 : on (TTL=128)`
- `IPID 随机化 : on`（未分片 IPv4 随机 IPID）
- `NTP 服务器/劫持 : server=1 | 123劫持=on`
- `Flash Cookie 拦截 : 未实现`
- `深澜(srun)认证: 程序 bitsrun ... | 配置 /etc/grayrouter-owrt/srun.yaml（未完成: username 未填）| auto=off`
  （新装时模板故意留空；只有填入学校账号后，经用户明确同意才可 `srun login` / `srun auto on`）
- `srun check` 首行应为 `CHECK mode=ap iface=eth0.2 has_ipv4=no online=no-ip config=missing auto=off watch=off`
  （AP 模式新装）；末尾“建议”提示先填账号。填写账号优先让用户在电脑上运行
  `powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\srun-setup.ps1 -Key <key>`
  （交互输入，密码不回显）；AI 自动化也可用路由器端 `grayrouter-owrt srun set --domain D --username U --user-type T --password-stdin`（密码从 stdin 送入，不要写进命令行或日志）。
- `nft list tables` 含 `inet ua2f`、`ip grayrouter_ttl`、`ip grayrouter_ipid`、`ip grayrouter_ntp`
- 部署后 LuCI / SSH / 现有 AP 网络仍然可用（部署前后各 ping 一次 LAN 网关/电脑）。
- overlay 剩余空间应大于 3 MB（0.2.0/0.2.1 装机后实测 4.1 MB free）。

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
- 卸载：`sh uninstall.sh` 会删除本适配层文件与 nft 表（含 srun.yaml 账号密码），不卸载系统依赖库、不改网络；若在
  router 模式需先 `grayrouter-owrt router off`。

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
grayrouter-owrt diag
```

深澜配置路径：`/etc/grayrouter-owrt/srun.yaml`（权限 600，相当于原 Ubuntu 的 `~/Config.yaml`，
可直接用已验证的 Ubuntu 配置覆盖；`srun set` 会把旧文件备份为 `srun.yaml.bak`）。
电脑侧傻瓜式填写：`powershell -NoProfile -ExecutionPolicy Bypass -File openwrt-lite\tools\srun-setup.ps1 -Key <key>`
（自动探测路由器、显示体检、交互填 domain/username/user_type/密码并写入、router 模式下测试登录并询问开启 auto）。

更多说明见 [README.md](README.md)。
