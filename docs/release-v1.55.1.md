# Ubuntu Soft Router 1.55.1 · 客户端 + GrayRouter 脚本包 1.55.0（2026-12-23）

Ubuntu 小主机的 GrayRouter 软路由脚本包 + Windows 桌面客户端 **Ubuntu Soft Router**（Flutter，6 页）的正式发布。
这是 Ubuntu 线自新版客户端（1.53.0 起）以来的第一个 GitHub Release；更早的 `v1.52.x`（NetPanel，.NET）为旧客户端，源码仍保留在 `Windowsfile/`。

## 下载

| 文件 | 大小 | SHA256 |
|---|---:|---|
| `UbuntuSoftRouter-1.55.1-windows-x64.zip` | 12,624,694 字节 | `155f780d5692308dab31914eb0c6790709b2e8a5a721fd25043fe19f286f955d` |
| `GrayRouter-1.55.0.zip` | 6,590,150 字节 | `b3bc6e0894831ded44cac1ad1b80b3af5412c8179fd1e41069e9a2a583008e2b` |
| `SHA256SUMS` | — | 上面两行（`sha256sum -c SHA256SUMS` 可直接校验） |

- Windows 校验：`certutil -hashfile UbuntuSoftRouter-1.55.1-windows-x64.zip SHA256`
- `GrayRouter-1.55.0.zip` 是**已签名**的更新包（zip 根 `SHA256SUMS.sig`，Ed25519 key `k1`）；`script-update` 的 preview / apply 都会验签，缺签名或降级会被拒绝。

## 客户端 Ubuntu Soft Router 1.55.1（Windows x64）

下载 `UbuntuSoftRouter-1.55.1-windows-x64.zip` → 解压 → 双击 `ubuntu_soft_router.exe`。
包里**不含任何本机配置**（`config.json` / `known_hosts.json` / `window.json` 都不含，首次运行自动生成）。

- **连接**：主机地址 / 端口 / 用户名 / 私钥路径（可选）/ 密码（可选，仅内存不落盘）；SSH 主机指纹 TOFU（首次核对指纹后「信任并继续」，之后自动比对，变了报警拒连）。
- **连接探测（1.55.1 新增）**：打开连接页自动做轻量发现——本机 IPv4 / 默认网关 → 候选（上次地址 / 已信任主机 / 默认网关 / 局域网邻居 ARP）→ TCP 22 + SSH banner；候选卡点一下填入主机地址；连接失败会再测 22 端口给一句诊断；连上后顶部身份条显示 `已连接 · Ubuntu 软路由 · GrayRouter x.y.z · hostname`。
- **总览**：FlClash 同款仪表盘布局（4/2/1 列自适应）；运行状态、上传/下载速率曲线（2s 采样）、内存/存储进度条（点详情从右侧滑出）、服务状态、物理网卡、在线设备摘要；**流量趋势**（近 7 / 30 天堆叠柱状图，只读 `traffic-report`）。
- **设备**：设备 / DHCP 租约 / 静态租约（段控 + 搜索）；拉黑/解黑、静态租约增删、立即生效（均有确认框）。
- **无线**：热点概况、5G/2.4G 频段与信道切换（120 秒变更守卫）、Wi-Fi 客户端。
- **组件（脚本包 1.55.0）**：4 组（基础 / 深澜认证 / 伪装 / 自定义）17 个组件；**每个都可以 开启 / 关闭 / 重装 / 卸载**（带影响说明确认框）；`selftest` 自检组件可用来验证这 4 个动作；`core` 关闭/卸载后给出 SSH 恢复命令。
- **系统**：快照 / 备份 / 脚本更新回滚 / 时间校准（HTTPS Date 对时 + 每小时）/ 只读一键体检与日志（45 个日志源，右侧 SideSheet）。
- 窗口：无边框自绘标题栏、最小 1000×640、几何记忆；**最小化/隐藏时暂停 2s 采样**（1.54.2）。

## 脚本包 GrayRouter 1.55.0（Ubuntu 22.04 / 24.04，systemd + NetworkManager + nftables）

- **1.53.0** 组件分区后端：`grayrouter-components.sh`（list/detail + enable/disable/reinstall/remove，每个写动作自带 快照→备份→执行→校验→失败回滚）+ 自定义组件清单规范。
- **1.53.1** 时间校准 `grayrouter-time.sh`（UDP 123 被封时走 HTTPS Date）+ 快照保留分目录。
- **1.53.2** 只读体检 / 日志 `grayrouter-diagnose.sh` + ctl `diag` / `log-sources` / `log-tail`。
- **1.53.3** 能力发现 `grayrouter-caps.sh`（ctl `caps`）+ 时间源可配置。
- **1.54.0** 更新包 **Ed25519 签名**（`SHA256SUMS.sig`，preview/apply 都验；缺签名/被改/未知 key → 16）+ **防降级**（17）。
- **1.55.0** 组件**全量自定义管理**：内置组件统一 `en,dis,re,rm`；`usbnet` 用 `/etc/grayrouter/usbnet.off` 标志开关；`core` 只动 `grayrouter-ctl.path`（恢复：`sudo bash /opt/grayrouter/bin/grayrouter-components.sh enable core`）；新增自检组件 `selftest`。

安装：把 `GrayRouter-1.55.0.zip` 解压到 Ubuntu，双击 `GrayRouter-安装.desktop`，或 `sudo bash install.sh`。
升级（已有旧脚本包）：用客户端的「脚本更新」或 ctl `script-update`（签名校验不过不会动现有文件）。回滚：`script-rollback previous`。

## 已知限制

- 连接探测 P2（mDNS `_grayrouter._tcp`、`/24` 扫描）与 P3（1.56.0 脚本包 avahi 自愈）尚未做。
- 「设备类型识别 · 只连 Ubuntu」门禁（1.55.2）尚未做（方案已出）。
- 锁屏不暂停采样（只做最小化 / 隐藏暂停）。
- 组件 `core` 被关闭 / 卸载后客户端无法恢复，只能 SSH 执行上面那条 `grayrouter-components.sh … core`。
- 旧 .NET NetPanel（`v1.52.1` 及以前）仍可下载其原 Release；新客户端为 `UbuntuClient/`（Flutter）。
