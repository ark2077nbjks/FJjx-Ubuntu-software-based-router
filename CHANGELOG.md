## 未发布 · 2026-11-28

### 协调与文档

- 保存点提交 `e33f533`：后端 B1 总览/设备 Service、ctl 加固、通用化第 1-3 批、前端总览接线、`ui-design/` 设计稿与三份交接文档。未推送。
- 更新 `docs/HANDOFF.md`（各线状态、R8/R9、所有者新决定、`tmp/` 实况）与 `docs/ARCHITECTURE.md`（取消令牌与 systemd 同源标为目标未全达成）。
- 通用化范围定为 A+B 类；设备 7 天流量改为改脚本做柱状；视觉对齐与 `Themes/` 转交决定见 HANDOFF 第 5 节。

### 前端 · 总览收尾（2026-12-01）

- 新增可复用三段确认对话框 `Views/ConfirmDangerDialog.xaml(.cs)`（影响 → 勾选确认 → 执行；第 1 步默认「取消」、Esc 退出；第 3 步可关窗、后台继续；失败三段式 + [重试][去诊断]）。「恢复上网」改用它（默认取消，对应审核 C6）。
- 总览新增「运行模式」卡（模式文案 + 切软路由 / 回滚热点 / 加固伪装）；旧页头这三个按钮移除，操作经事件转 `MainWindow`。
- M2 前端：`OverviewViewModel` 接收窗口生命周期 `CancellationToken` 并在采集时传入；窗口关闭即取消。
- `dotnet build` Debug/Release 均 0 错误。视觉对齐未目视（无 GUI/真机）。

### 前端 · F2/F3/F4 基础设施与设备页骨架（2026-12-01）

- `NetworkGate`：新增统一入口 `RunAsync`（全局网络锁：被占即拒绝不排队、`finally` 必释放、记录操作名/开始时间、无自动超时）；拆出纯逻辑 `NetworkGateCore` 与 `NetworkGateState`（供 F7 灵动岛绑定，不用静态事件）。恢复上网、校园网登录/注销、快照回滚、模式切换 5 个调用点已改走该入口。
- `ConfirmDangerDialog` + `DangerConfirm`(AskA/AskB)：校园网注销改 A、登录 B；清空日志/改日志目录/恢复默认日志目录走 AskB；删除死代码 `OnClearLogFile`；快照回滚 A（不断网用「改动网络配置」文案）；SnapshotDiff 回滚执行中禁用按钮。
- F8 建议改：恢复上网去掉旧双确认；进度回调判 `IsLoaded`；运行模式卡 `_modeBusy` 防重入 + 外层 try/catch；「去诊断」先关模态对话框。
- F4：`WindowBackdrop` DWM Mica（Win10/不支持降级实色，日志如实）、`UiMotion` 减少动效仅淡入淡出。
- 设备页 `DeviceViewModel`：扫描 + 列表 + 静态租约骨架（动作命令等 B4 接口）。
- 验证：`dotnet build` Debug/Release 0 错误；`dotnet test` 7/7；真机/目视未做。

### 后端 · B1 N1 运行时 IPC 安装（2026-12-02）

- `install-extras.sh` 从 `ctl.conf` 读取 `GR_USER`，缺失时使用 `SUDO_USER`，以账号主组渲染 `60-grayrouter.conf`，立即运行 `systemd-tmpfiles --create`；账号无法确定或创建失败时输出三段式错误并返回非零。`install.sh` 传播附加安装器失败。
- `grayrouter-watch.sh` 检测到状态目录或 `mode.request` 缺失时按 root:面板主组创建目录 0750 和请求文件 0660；不要求该脚本不消费的 `restart.request`。无法读取账号组时记录三段式错误并退出。
- `RouterCtl.Install` 对 tmpfiles 创建失败显式返回非零；`install-devmgr.sh` 对模板缺失报明确错误；ctl 队列注释说明目录由 tmpfiles 预建。
- `tools/test-ctl-validate.sh` 加入假安装环境、权限参数、账号缺失、tmpfiles 失败和看门狗自建测试；R1 改为解包假 tar 后断言 root source 文件确实被剔除。总计 69/69；相关 `bash -n` 通过；`dotnet build` 0 错误（2 条 SSH.NET NU1903）；`dotnet test` 7/7。未做真机安装。

## 1.51.13 · 2026-11-28

### 安全加固：ctl 请求通道 A1-A6

- 请求文件改为 root:面板账号主组、`0660`，`/run/grayrouter` 与结果目录改为 `0750`，安装脚本同步设置权限。
- 请求 `rid` 限制为 `^[A-Za-z0-9_-]{1,40}$`，结果使用受保护目录、临时文件和原子替换，避免路径穿越与符号链接写入。
- `restore-file` 拒绝 `..`/重复斜杠路径，恢复包拒绝链接成员并排除 `etc-grayrouter/ctl.conf`，ctl 配置改为只解析并校验 `GR_USER` 一行。
- `wanfail-set` 在 ctl 和脚本两层校验网口、IPv4、数字参数，配置写入使用 shell 安全转义。
- 面板安装改为嵌入并上传仓库唯一的 `Ubuntuflie/bin/grayrouter-ctl.sh`，移除 C# 内嵌旧副本，避免加固回退。
- ctl 队列每轮重置 `ARGS`、`DEVCAP`、`SCRIPT`，并补齐 `limit-set`、`roles-set`、`drift-check` 参数校验。
- 新增 `tools/test-ctl-validate.sh`，覆盖 A1-A6 及拒绝/放行假输入。

## 1.51.12 · 2026-11-23

### 修复：点「一键分流」界面冻结 8-15 秒

根因：`OnApplySplitRoute` 标了 `async void`，但内部 20+ 次外部命令（netsh / PowerShell / route）都是同步的 `Process.Start + WaitForExit`，全跑在 UI 线程上。

改动 8 处：

| # | 改动 | 解决 |
|---|---|---|
| 1 | `UiFeedback.Toast` 加 `Dispatcher.CheckAccess()` 检查，后台线程调时 `BeginInvoke` 切回 UI | 后台线程建控件会抛 `InvalidOperationException` |
| 2 | 分流执行体提取成 `ExecuteSplitSteps()`（154 行），主流程 `await Task.Run(...)` | 界面不再冻结 |
| 3 | `OnResetRoutes` 的 `RestoreFromState(st)` 同样包 `Task.Run` | 恢复也不冻结 |
| 4 | `RefreshRoutesAsync` 的 `ReadNicMetrics()` 包 `Task.Run` | 刷新时不再卡 100-300ms |
| 5 | **防重入**：`Interlocked.CompareExchange` + `try/finally` 包住整个方法体 | 连点两次会并发跑两个 Task.Run 互相踩 |
| 6 | **`RollbackSplit` 包 `Task.Run`** | 验证门失败时的回滚也要 8 秒+，同步调一样冻结 |
| 7 | **`RunTool` / `RunToolOk` 改成并行读 stdout/stderr + 超时 Kill** | 原来先读完 stdout 再读 stderr，stderr 写满 4KB 管道缓冲会让子进程卡死 → `ReadToEnd` 永久阻塞 |
| 8 | 分流和恢复**共用一把 `_netBusy` 锁** | 原来各用一把，先点分流再点恢复会交叉并行 |

第 5-8 项是 AI 审查（qwen3.8-27b）抓出来的——第 6/7/8 项都是「只修了成功路径、漏了失败路径」这类问题。

### 已知结构问题（未改）

- `MainWindow.xaml.cs` 7536 行，UI 与业务逻辑混在一起，没有 MVVM 分层
- 要根治「逻辑跑 UI 线程」这类问题，需要把业务逻辑从 code-behind 抽出去

---

## 1.51.11 · 2026-11-15

### 安全修复

- **面板命令通道的本地提权 / RCE**（`grayrouter-ctl.sh:138`）：`snapshot-restore` 的快照名未做字符校验（同组的 `snapshot-restore-soft` 有校验，这条漏了）。请求文件是 666 权限、任何本地用户可写，名字里带 `/` 会被当成任意路径传给 `grayrouter-snapshot.sh`，那里以 root 跑 `tar -xzf -C /` —— 等于本地用户可在 `/tmp` 放恶意 tar 包触发 root 任意文件写入。修：补同款正则校验（`^[A-Za-z0-9_.+-]+$`），非法名直接拒绝并记日志

### 修复

- **`ip_forward` 被覆盖导致 NAT 失效**（`grayrouter-opt.sh:37` ↔ `install.sh:363`）：两个脚本都用 `>` 写同一个 `/etc/sysctl.d/99-grayrouter.conf`，install 写 `ip_forward=1`、opt 写 `bbr/fq`，后跑的赢。opt 在 install 之后跑，重启加载 sysctl 时 `ip_forward=0`，NAT 直接失效、内网设备上不了网。修：两边都改成**合并写 + 原子替换**（先读现有内容、缺哪条补哪条，写 `.tmp` 再 `mv`）
- **部署失败检测不到**（`SshDeploy.cs`）：SSH 命令尾接 `echo __GRC=$?` 会让 `ExitStatus` 恒为 echo 的 0，`install.sh` 真失败也被当成成功。修：从输出里正则解析 `__GRC=N` 拿真实退出码
- **文件上传无超时，连接僵死会永久卡住**（`SshDeploy.cs`）：`sftp.UploadFile` 没有整体超时，`ct` 只在进度回调里检查，卡住时回调不触发 → 部署界面永远转圈。修：超时路径 `CancelAsync` 后 `await` 后台任务收尾（顺带消除 Dispose 竞态）
- **重连时 SshClient 泄漏**（`SshDeploy.cs`）：`Connect()` 里连接抛异常时实例没释放，重连每 4 秒重试、最长 180 秒会累积几十个泄漏实例。修：try/catch 内先 Dispose 再抛
- **RemoteDir 未转义拼 shell**（`SshDeploy.cs`）：`rm -rf` / `find` 直接拼 `o.RemoteDir`，路径含特殊字符会破坏命令（SSID/密码已走 `Q()` 转义，这个漏了）。修：同样过 `Q()`
- **状态采集的静态字段写竞争**（`StatusGather.cs`）：`LastWatchMode` / `LastMode` 是公开静态可变字段，面板有 15s / 30s 多个 `DispatcherTimer` 可能并发调 `CollectAsync`。修：改成属性 + 锁

### 改进

- **4 个脚本补上 `set -uo pipefail`**：`grayrouter-traffic.sh`、`grayrouter-usage.sh`、`netpanel-info.sh`、`switch-5g.sh`（原来只有 shebang，命令失败会静默继续）。现在 48/48 个脚本都有错误保护

### 已知遗留（未在本版修复）

- `grayrouter-restore-scripts.sh:112` 的 `tar -P` 直接解到 `/`，没有成员白名单校验（`grayrouter-configbackup.sh` 有）
- `grayrouter-configbackup.sh:316` 的 restore 无锁，两次并发会撞同一秒级的 `pre-restore-$TS` 名字
- `install.sh:337` 的 `config.env` 里 SSID 未加引号，热点名含空格时会被截断
- SSH.NET 依赖 2025.1.0 有 2 个已知 CVE（`CVE-2026-48798` / `CVE-2026-85756`，修复版 2026.0.0）。我们只用 `SshClient` + `SftpClient.UploadFile`，不触发 `ScpClient` 那个漏洞点，暂不升级

---

## 1.51.10 · 2026-11-15

### 修复（多网卡分流 · 第二轮 AI 审查 + 自查）

- **连续分流会把「半分流态」当成新基线**（基线污染）：上一轮恢复没成功时 json 还在，再点分流会把当前（半分流）状态采集为新基线并覆盖 json，原始基线永久丢失，且错误会逐轮累积。修法：分流前检查 json 是否已存在，存在则弹窗警告并要求先恢复（用户可强制忽略，会记日志）
- **验证门⑥ 只测一次，容易误判回滚**：分流刚做完时路由收敛和 DNS 缓存刷新都需要时间，单次测量会把「还没缓过来」判成失败，白白触发回滚。修法：改成重试 3 次（间隔 800ms，最多多花 2.4 秒），先测 TCP 再验 DNS

### 修复（多网卡分流 · 实测抓出来的）

- **跃点数无法恢复「默认」**（用户报的）：点「恢复自动」后 `InterfaceMetric` 数值回来了，但 `AutomaticMetric` 一直停在 `Disabled`。根因是两处：
  1. `OnResetRoutes` 里是一份**独立的内联实现**，只执行 `netsh ... metric=原值`，从不碰 `AutomaticMetric`；真正修好的逻辑在 `RestoreFromState()` 里，而只有「验证门失败自动回滚」才调它
  2. 采集 `AutomaticMetric` 用 `Equals("Enabled")`，PowerShell 输出经 GBK 解码可能带 BOM/乱码前缀 → 恒 false → 存成「手动」→ 恢复走 `netsh` 分支

  修法：恢复路径统一到 `RestoreFromState()`（一份实现）；采集改**黑名单判断**（只认 `Disabled`，其余当自动）+ 打日志记录原始值；恢复后两种状态都回读验证
  
  实测：恢复后 `WLAN metric=50 / AutomaticMetric=Enabled` ✅

- **选反了不报错**：分流只校验「外网卡有没有网关」，但内网卡（连软路由）也有网关，选反了照样执行、验证门还全过。新增 `CanReachInternetVia()`：加临时主机路由强制走目标网卡 → 测公网 → 删路由（`Socket.Bind` 只约束源地址、不约束出接口，双默认路由下不可靠）；选反直接拒绝并提示该选哪块

- **L2 快照回放失败不降级**：`netsh -f` 失败后直接 return，错的 metric 留在系统里。改为失败时自动执行 `SoftResetNetwork()` 并**如实报告**（不再无条件宣布成功）

- **`SoftResetNetwork` 删路由会连带删掉 On-link 直连**：原来 `route delete x.x.x.0 mask 255.255.255.0` 不带网关，会把 Windows 的直连路由一起删掉 → 内网失联（这个坑踩过一次）。改成只删「带网关那条」，删完调 `EnsureOnLinkRoute` 补回

- **兜底逻辑在缓存为空时空转**：`_routeNicsCache` 只在点「刷新」后才有值，启动面板直接点恢复时所有兜底循环都不执行。新增 `GetAllNics()` 实时枚举 + `NicsForFallback()`

- **恢复失败也删状态文件**：失败后失去精确重试依据。改为 `fails.Count == 0` 才删，失败保留并记日志

- **恢复与守卫任务有竞争窗口**：先恢复再删守卫任务，守卫可能在恢复中途把 DNS 改回去。改为先删守卫再恢复

- **无原值时宽清理**：状态文件丢了的情况下，原来会遍历所有网卡去「启用 IPv6 / NetBIOS=0 / DNS 交回 DHCP」，会连无关网卡一起改。改为只做安全的最小重置（metric/DNS/路由），IPv6/NetBIOS 交给独立的「一键恢复网络.bat」

### 新增

- **六道验证门**：①默认路由收敛 ②网段路由挂对接口（`Get-NetRoute` 精确匹配）③内网可达（TCP22→80→ARP）④DNS 指向外网 ⑤IPv6/NetBIOS 已关 ⑥**外网仍能上（DNS 解析 + 直连）**——前五道全在保内网，第六道补上「内网全对但外网挂了」
- **三级恢复**：`routediv.json` 精确还原 → `netsh -f` 快照回放 → `SoftResetNetwork` 基础重置
- **独立救援工具** `一键恢复网络.bat` + `恢复网络默认.ps1`：不依赖面板和状态文件，全量重置 + 重启网卡
- **DNS 防泄漏守卫任务** `NetPanel-DnsLeakGuard`：登录时修正内网 DNS、巡检内网默认路由；状态文件不存在时自删，不留孤儿

### 变更

- 验证门说明合并：原「五道验证门」+「第六道」两条记录合并为完整六道门描述

### 已知问题（未在本版修复）

- 点「一键分流」时 UI 冻结 8-15 秒（20+ 次外部命令同步跑在 UI 线程）
- `mask` 硬编码 `255.255.255.0`，内网非 /24 时会算错网段
- 选反检测在「软路由已认证校园网」时无法区分内外网（两块都能出公网，属环境特性）
- `IgnoreDefaultRoutes` 实测不适用（不删已有默认路由 + 设了之后外网不通），继续用现有方案
- 长期方向：网络操作从 `Process.Start` 调 netsh/PowerShell 迁移到 CIM 直调（`MSFT_NetIPInterface` 等），根治编码/退出码/引号转义问题


---

## 1.51.9 · 2026-11-08

### 修复
- **ctl 命令静默丢失（根因）**：面板把命令写进单文件 `/run/grayrouter/request`，后写覆盖前写；且 ctl.service 忙碌时 systemd `.path` 不再触发——两条叠加导致命令彻底丢失（「导出配置备份」一直转圈就是这么来的）。改为队列化：`mv` 原子抢占、处理完循环检查新请求、`flock` 防双实例、`mv` 后立即重建空 request(666) 保证写者可用；崩溃残留的高危命令（还原/重启/切模式/改角色）不自动重放
- **配置审计静默失败 7 天**：审计仓库属主是普通用户、timer 却以 root 运行，被 git 的 dubious ownership 拒绝；脚本 `set -uo pipefail` 无 `-e`，失败被吞后仍写「成功」日志。修复：仓库属主统一 root:root(700)、每步显式检查、提交前后计数断言、心跳文件 + `verify` 子命令、systemd `OnFailure` 告警
- **面板「导出配置备份」失效**：原调用 `~/grayrouter-backup.sh`（该脚本已不存在），改走 ctl 通道调新备份脚本
- **面板 SQM 统计挤占命令通道**：每 2 秒一次 `sqm-stats` 把通道占满，改为 ssh 直读（`sqm stats` 不需要 root）

### 新增
- **配置备份/还原**（`grayrouter-configbackup.sh`）：白名单全量快照（tar + manifest + 标准 sha256 清单），`save/list/verify/restore/export` 五个命令；还原前自动存 pre-restore 还原点、两阶段提交（先写 `.tmp` 再原子 mv）、路径穿越校验、保留最近 10 份
- **日志轮转**：`/etc/logrotate.d/grayrouter`（1MB 或每周，留 4 份压缩，copytruncate）
- **审计无变化日志**：每小时都留一行 `run: 无变化`，日志不再看起来像停摆

### 改进
- **面板多网卡分流：六道验证门 + 自动回滚**：①默认路由收敛 ②网段路由挂对接口（Get-NetRoute 精确匹配）③内网可达（TCP22→80→ARP）④DNS 指向外网 ⑤IPv6/NetBIOS 已关 ⑥**外网仍能上（DNS 解析 + 直连，避免「内网全对但外网挂了」）**；任一失败立即按状态文件回滚；状态文件用网卡 GUID 而非会漂移的接口索引
- **多网卡分流：回滚与恢复收编**：抽出 RestoreFromState()，RollbackSplit 直接调它，不再有两份还原实现
- **多网卡分流：守卫任务巡默认路由**：DHCP 续租会把内网默认路由带回，登录任务每次清理
- **多网卡分流：计划任务自愈**：状态文件不存在时任务自删
- **多网卡分流：三级恢复**：routediv.json 精确还原 → netsh dump 快照回放 → 面板基础重置；另附独立工具 `一键恢复网络.bat`（不依赖面板）
- **面板多网卡路由增加 DNS 防泄漏**：外网走热点、内网走网线时，把内网网卡的 DNS 指到外网网卡，域名解析不再经校园网；配套计划任务 `NetPanel-DnsLeakGuard` 登录时自动修正；「恢复自动」会还原原 DNS
- 面板状态页刷新 60 秒 → 15 秒
- ctl 命令失败自动换新 id 重试（最多 3 次），配合队列化双保险
- `.gitignore` 排除编译产物 `Windowsfile/publish*/`

### 部署注意
- 本版 ctl 需要 root 安装：`install -m 755 bin/grayrouter-ctl.sh /usr/local/bin/`
- 备份脚本需同时安装 `grayrouter-configbackup.sh`，否则 ctl 的 backup-* 命令会提示找不到脚本

## 1.51.8 · 2026-11-02

### 新增
- **WiFi 名称自定义**（「无线」页）：SSID 从只读改为可编辑。输入框实时显示 UTF-8 字节数（802.11 标准上限 32 字节，一个汉字算 3 字节），保存后远端改 NetworkManager 配置、重启 AP、读回验证；面板走有线，不受 WiFi 重启影响
- **日志页级别徽章**：纯文本改为 INFO / WARN / ERROR 彩色徽章列表。日志文件本身不带级别字段，展示层按关键字推断，**不改写入格式**
- **导航栏品牌区 + 底部状态卡**（照设计图）：Logo + NetPanel + 副标题，底部「NetPanel 运行中 / 版本号」
- **关于页双列布局**：`WrapPanel` + `ItemWidth`，窗口变窄自动退回单列
- **流量页实时速率胶囊 KPI**

### 改进
- **组件库**：`App.xaml` 新增 8 个通用样式（`CardBorder` / `CardTitle` / `CardTitleText` / `TableHeadText` / `TableRowLine` / `StatValue` / `StatLabel` / `PageHeaderIcon` / `CardAccent`），改一次样式全站生效
- **37 处卡片统一**为白底 + 圆角 16 + 细边框 #E6EDF7。`CardBorder` 不设 Margin/Padding，各卡片保留原间距，**布局零位移**
- **11 处卡片标题加蓝色竖线**（系统页 7 处、网卡页 4 处），网卡页补「线路状态」标题
- 卡片圆角 10 → 16，内边距 18,14，标题图标 34px，统计数值 18px

### 修复
- **日志页打开即无响应（严重）**：列表一次实例化 3800+ 行。根因是页面内容被包在导航模板的 `ScrollViewer` 里，ListBox 拿不到有限高度，**WPF 虚拟化失效**。实测内存 345 MB、UI 卡死。改为只渲染最近 300 行（做法同 Windows 事件查看器限制条数），内存降到 227 MB、响应正常，信息栏提示省略行数
- **改 WiFi 名会连带断有线**：远端脚本原用 `nmcli con down`，会让 NetworkManager 重排整卡网络，有线一起失联；连续操作还会因时序问题失败。改为只 `modify` + `con up` + 轮询 20 秒验证；**失败不再自动回滚**（回滚要多断一次，伤害更大），只报告并给出改回命令
- **底部状态卡显示误导**：硬编码「系统运行正常」在远端离线时照样显示绿点，改为中性的「NetPanel 运行中」

### 校验
见发布资产 digest。

## 1.51.7 · 2026-11-02

### 新增
- **状态页顶部总览仪表盘**（参考 pfSense Dashboard widget / iKuai 系统概况）：一屏看全 9 个关键指标——外网认证、软路由连接、CPU 负载、远端内存、在线客户端、并发连接、磁盘、已运行时长、网关延迟
- **网关延迟**：每次刷新对远端网关做一次 ICMP 探测，显示 RTT（不通时标红）
- **加载动画**：`Controls/Spinner` 接入智能队列状态读取，加载时转圈、结束后收起（异常也会收起）

### 说明
- 总览数据全部复用现有远端采集（`StatusGather` 的 `kvInfo`），**不增加额外 SSH 请求**（网关延迟是唯一新增的一次本机 ping）
- 卡片用 `WrapPanel` 排列，窗口变窄自动换行

### 校验
见发布资产 digest。

## 1.51.6 · 2026-11-01

### 修复
- **6 个页面无法滚动**：校园网 / 设备 / 流量 / 测速 / 连接 / 日志 的内容超出窗口后被裁掉，下半部分按钮**永远点不到**。在导航内容区统一包一层滚动容器，一次修复全部页面（以后新增页面也自动带滚动）
- **窗口变窄时按钮被裁**：11 处横向按钮行改为**自动换行**（WrapPanel），放不下就换行，不会消失
- **表格在窄窗口溢出**：多网卡路由表格列宽由固定像素（170/150/150/70）改为**弹性星号 + 最小宽度**

### 改进
- **左侧导航完整可见**：导航项高度 46px → **30px**，最小窗口 1120×640 也能容纳全部 15 项，不再依赖滚动
- **导航分组重名**：分组「系统」改为 **「维护」**，避免与页面「系统」混淆
- **按钮尺寸统一**：高度五种混用（24/26/28/30/32）→ **全部 30px**；图标与文字间距六种 → **统一 6px**

### 参考
响应式布局按微软官方「响应式设计技术」的**「重新排列」**方案实现（小窗换行、大窗横排）。

### 校验
见发布资产 digest。

## 1.51.5 · 2026-11-01

### 新增
- **面板「多网卡路由」卡片**（网卡页）：列出网卡 / IP / 默认网关 / 跃点数 / 状态，一键实现「外网走热点、内网走网线」分流
- 分流前的原跃点数写入 `data\routediv.json`，「恢复自动」按记录**精确还原**（不是简单设回 automatic）
- 新增「备份与恢复」卡片（系统页）：导出配置备份 / 恢复配置 / 检查配置漂移 / 快照对比

### 改进（界面信息架构：按「作用对象」分区）
- 「其他」页更名 **「关于」**，只保留面板自身信息（版本 / 路径 / 运行环境 / 项目地址）
- **内存优化** → 状态页**左栏（本机区）**；**版本更新** → 关于页；**自动备份** → 系统页
- 左侧导航新增 **「系统」分组**（日志 / 系统），不再散在末尾
- 系统页副标题标为「远端软路由 · …」，关于页标为「面板自身 · …」——明确每页改的是谁

### 修复
- **窗口变矮时左侧导航底部项被裁掉、点不到**：`NavTabControl` 模板里给 `TabPanel` 加 `ScrollViewer`，导航现在可滚动
- **`--page=sys` 启动参数无效**：补上系统页英文别名（原来只能传中文）

### 校验
见发布资产 digest。

## 1.51.4 · 2026-11-01

### 修复
- **审计仓库属主错误**：`/var/lib/grayrouter/etcsnap` 由 root 拥有，普通用户 `git log` 报 dubious ownership。`audit init` 后把属主交还 `$SUDO_USER` 并写入 `safe.directory`
- **多余的跨段 nft 表**：`forward` 策略为 `accept` 时本来就能互通，`lan-usb.sh rules` 不再建 `gray_lan2`，并清掉旧表
- **`opt-backup` 无限增长**：每次开机 `apply` 新增一份，现在只保留最近 2 份

### 校验
包内 `SHA256SUMS` 为逐文件哈希；`Ubuntuflie/SHA256SUMS` 为 zip + exe 哈希。

## 1.51.3 · 2026-10-31

### 修复（安装器，仅影响新装机器）
- **`grayrouter-limit.service` 路径写死**：ExecStart 硬编码 `/usr/local/bin/grayrouter-limit.sh`，而安装器把脚本装到 `/opt/grayrouter/bin`，新机器限速单元起不来。现在跟随 `$GR_OPT` 并带兜底
- **安装器只装 4 个单元**：新增 `install-extras.sh` + `etc/units/` 15 个模板，补齐 sqm / opt / audit / devices / lan2 / watch / traffic / beacon / wanfail / usbnet@
- **122 处硬编码 `/usr/local/bin`**：`install.sh` 安装后建符号链接指向 `/opt/grayrouter/bin`，两种布局通用；`uninstall.sh` 同步清理链接
- **包内 `SHA256SUMS` 是旧的**（指向上一版 zip，用户校验必然失败）：改为列出包内每个文件的哈希

### 校验
包内 `SHA256SUMS` 为逐文件哈希；仓库里的 `Ubuntuflie/SHA256SUMS` 为 zip + exe 哈希。

## 1.51.2 · 2026-10-31

### 修复
- **AP 频段重启后回落到 2.4G**：Ubuntu 26.04 的 AP 连接由 netplan 在 `/run` 下重建，`nmcli con modify` 的改动不持久。现在 `set-band.sh` 成功后写 `/etc/grayrouter/band.env`，并由 `grayrouter-band.service` 在开机后补一次；起不来自动回退 2.4G 并改写 env（对齐 OpenWrt auto-fallback）
- **仓库缺 `grayrouter-audit.sh`**：此前只在实机上，新装用户执行安装会失败，已补入
- **审计不记录频段**：新增 `ap-band.txt`（只含 SSID/band/channel，不含密码），频段被改可追溯
- **`install.sh` 少装 `grayrouter-band.service`**：已补，新装机器自带

### 校验
见 `SHA256SUMS`。

# 更新日志

版本号规则照 Minecraft 那套：**主.次**，新功能就把次版本 +1（1.35 → 1.36 → 1.37），同一个版本只修 bug 才加补丁位（1.36.1、1.36.2）。不跳号、不写多余的 `.0`。

安装包跟着面板号走：`GrayRouter-1.35.zip` 配面板 1.35，一眼对得上。

---

## 1.51.1 · 2026-10-31

新功能
- **实时负载卡**（系统页）：CPU / 内存双线曲线，3 秒一采样、只看最近 3 分钟，离开页面立刻停（单条 SSH 长连接，不额外占带宽）
- **快照软回滚**：快照对比窗口新增「回滚到 A」，先自动存 `pre-restore`，恢复时不重启 NetworkManager（不断网）
- **系统调优卡**（系统页）：只读显示 BBR / fq / 日志限额与占用 / DNS 缓存 / AP 频段 / 开机自愈状态；支持「重新应用」「撤销」（免 sudo，走遥控通道）
- **「系统」页（第 12 栏）**：服务表（grayrouter-* / ssh / NetworkManager / docker，单个重启，二次确认）、电源（重启网络 / 重启设备 / 关机）、系统更新（只检查不安装，标注是否含内核）、进程 Top5
- **变更守卫（commit-confirm）**：切模式前自动布防，120 秒内不点「保留」→ 远端自动回滚；面板弹出倒计时确认窗
- **配置审计**：`/etc/grayrouter`、`sysctl.d`、`journald.conf.d`、`dnsmasq-shared.d`、`cron.d` 每小时快照进本地 git（`/var/lib/grayrouter/etcsnap`），可查「谁在什么时候删了什么」

稳定性
- BBR / fq / 日志限额 / DNS 缓存 / 5G 频段 全部改为 `grayrouter-opt.service`（oneshot，开机幂等），重启不再丢
- DNS 生效改用 `nmcli general reload dns-rc`，不再重启 NetworkManager（不断链接）
- 诊断改为并发 + 网关 6 包 + 可取消 + 非模态，修掉「程序卡死 / 丢包 33%」误判

修复
- ToolTip 深底深字看不见（全局 TextBlock 样式覆盖了气泡内文字颜色）
- 重启后优化配置消失、无线回落到 2.4G
- 流量页空状态把 TextBlock 插进 DataGrid 导致 `ItemsSource` 异常
- 设备名统一走 `DisplayName()`，无信息量名字退回 IP

---

## 1.51.0 · 2026-10-30

界面全面重做（本次主线）
- 控件全部自绘：按钮 / 输入框 / 下拉框 / 复选框 / 表格表头 / 滚动条 / 提示框，去掉系统默认 Win10 外观
- 按钮统一三级：Primary / Secondary / Danger；尺寸收敛为 32 / 26 两档；禁用态改灰底灰字（原来半透明看不清）
- 图标改用 **Lucide（ISC 许可，可商用）**：62 个图标 × 4 色 × 24/32px = 496 张，导航、按钮、代码生成控件共用一套
- 卡片统一 10px 圆角 + 中性描边；键盘焦点环可见
- 新增**实时流量曲线**（近 2 分钟，下行/上行双线，纵轴自动取整），只在本页采样，离页即停
- 新增 **Toast 提示**（右下角，3 秒消失）与按钮**忙碌转圈**
- 设备列表为空时显示引导空状态

功能
- 静态 IP 租约：同网段校验、异段提示、一键清空
- 配置备份导出、恢复（白名单校验 + 恢复前自动备份 + 属主校正）
- 配置漂移检测、快照对比（逐文件 md5，输出新增/改动/删除）
- 设备上下线事件（写 `events.csv`，不弹窗）、流量日/月统计
- 诊断增强：traceroute（ICMP 被吞时自动走 TCP 443）、路径 MTU（按 TLS 握手交叉验证）
- 智能队列（cake）状态查询与实时读数

修复
- 图标放子目录不被打包 → 改扁平命名 `ui_*.png`
- `grayrouter-ctl.path` 2 秒轮询触发 systemd 启动频率上限 → `StartLimitIntervalSec=0`
- `sqm stats` 在 `set -u` 下 `WAN` 未绑定变量
- 快照 diff 的 `trap` 引用函数内 `local` 变量 → 改全局
- 备份脚本 `$HOME` 为空、备份目录不存在 → 兜底查找 + 自动建目录
- 恢复后 `/etc/grayrouter` 属主被改成普通用户 → 强制 `root:root` + `644`
- 设备页空状态一直不显示 → 三条绑定路径统一更新
- 按钮样式名存实亡（103 处硬编码颜色）→ 全部走样式类

---

## 1.50.1 · 2026-10-30

- **修复 rtw88 假在线**（手机搜不到 `Gray-Router`，系统里接口仍是 up）：内核日志刷 `error beacon valid` / `failed to download drv rsvd page` 后信标不再广播。新增 `/etc/modprobe.d/rtw88-stable.conf`（`rtw88_pci disable_aspm=1`、`rtw88_core disable_lps_deep=1`），NetworkManager 无线省电 `3 → 2`
- 新增 **信标自愈** `grayrouter-beacon.timer`：5 分钟一检；双判据（10 分钟内 ≥20 次 beacon 错误 / ≥1 次 rsvd page 失败，**且** 15 分钟无客户端、24 小时内有连接记录）才动手；两级动作（`nmcli down/up` → 重载 `rtw88_8821ce`）；1 小时最多自愈 1 次
- 新增 **开机自动恢复软路由** `grayrouter-boot.service`：读 `/etc/grayrouter/boot-mode`，只有 `router` 才拉 WAN/NAT/TTL；`router-up.sh` 写 `router`、`router-down.sh` 写 `hotspot`，热点模式下开机什么都不做，不会偷认证
- 状态页重构为三段式（总览 / 线路 / 折叠网卡明细）：只读 `netsh wlan show interfaces` 的当前连接，不再把保存过的配置当 SSID；`State` 中文化；APIPA 显示「未获取到 IP（169.254.x.x）」；删除【判定】组和公网出口/WAN IP/LAN IP 等 4 处重复
- 流量页同一设备重复：ARP 查不到 MAC 时存成 `ip:192.168.50.100` 导致 7 行 4 台 → 面板先按 IP 补 MAC 再按 MAC 合并（流量相加、在线取或、时间取最新）；远端 `grayrouter-traffic.py` 同步合并
- 校园网页在非校园网 WAN（CPE / 手机热点）下：新增 1 秒只读预检（出口是否属 `10.149/16`、`10.150/16`），不满足时登录直接提示、**不跑 bitsrun、不写 Config.yaml**；注销不发签名请求；查状态显示「当前出口不是校园网，认证不适用」

## 1.50 · 2026-10-27

- 设备页新增 **实时 ↑/↓**：每 3 秒取一次 nft 计数差值折成速率；只在设备页可见且窗口在前台时跑，失焦/最小化立即停，进页面预热两次采样 1.2 秒内出数
- 刷新策略统一：状态页 60 秒改为「仅本页可见时刷新」；所有远端轮询加**失败退避**（连续失败翻倍，上限 5 分钟，成功立刻回落）
- 设备枚举跨网段：`ip neigh` + DHCP 租约 + `iw station dump` 三源合并、按 MAC 去重，LAN 口从 NetworkManager shared 连接自动推导（加网口不用改代码）
- 每设备流量改用 **nft 动态集合计数**（`table inet gray_acct`），有线无线一起算；网段不变不重建，累计不会被安装清零
- 遥控结果按请求 ID 分文件（`/run/grayrouter/res/<id>.json`），轮询与手动命令不再互相覆盖
- 设备表列宽自适应：名称列星号，可用宽度 <1000px 自动隐藏「延迟」列；窗口最小宽 1120
- 全站配色统一（`#2D8CFF` / `#00B894` / `#FF4D4F` / `#8A99B8`），圆角 10
- 网卡断开时 IP/网关显示「上次 …」，不再误以为还连着
- 修复状态页「无线」行显示成 USB 有线 LAN 地址（`iw dev` 输出带制表符导致识别失败）；「客户端」改显示台数
- RTL8153 USB 网卡加 udev 规则禁用自动挂起，安装脚本自动安装

## 1.48.1 · 2026-10-27

- 网卡页布局修复：行高 `*` 从「网口角色」挪到「网卡列表」，消除中间约 250px 空白，无线/以太网卡片不再被挤到页面底部
- 三个下拉宽度 130/130/150 → 200，长网卡名不再截断
- 去掉同页重名按钮：网口角色的「恢复自动」→「自动识别」，多 WAN 的「恢复自动」→「恢复系统路由」，静态兜底的「保存」→「保存网段」
- 网卡页 6 个按钮补 ToolTip，点之前就知道会做什么

## 1.48 · 2026-10-27

- 「切到所选」切到**校园网那条**（地址属于 `10.149.x`）时自动跑一次认证；切手机 USB / 其他 WAN 不认证
- 多 WAN 候选列表带地址段（`wanfail get` 第 4 字段），面板据此判断线路类型
- 新增 `grayrouter-auth.sh` + 白名单 `auth-now`
- 安装包内不再包含任何个人路径（`grayrouter-ctl.sh` 全用 `$HOMEDIR`）

## 1.47.1 · 2026-10-27

- `wanfail get` 补输出 `STATIC_IP` / `STATIC_GW`（面板回填）
- 面板「静态兜底」输入框无值时用默认 `192.168.42.100 / .129` 占位

## 1.47 · 2026-10-27

- 网卡页「多 WAN」卡片新增第三行：**立即激活 USB 网卡**、**静态兜底 IP / 网关可改**、保存
- 静态兜底参数不再写死（`wanfail-set staticip / staticgw`），面板可直接改
- 新增 `grayrouter-usbnet-now.sh` + 白名单 `usbnet-now`：不依赖 udev，点一下就立刻激活

## 1.46 · 2026-10-27

**兜底恢复（一键救网）**
- 新增 `grayrouter-rescue.sh`：关自动切换 → 清临时默认路由 → 主 WAN 没路由就重连 → 主 WAN 没 IP 就拉起并等地址 → 校园网重新认证 → 自检
- 面板状态页右上角新增红色「恢复上网」按钮（二次确认）
- 遥控白名单新增 `rescue`

**手机 USB 共享自动上线**
- 定时器每 15 秒检查 `enx*` / `usb*` / `rndis*` / `wwan*`：没 IP 就自动建连接要地址
- 连接固定 `ipv4.never-default=yes` + `route-metric 700` —— **永不抢默认路由**（之前手动 `nmcli device connect` 会把全网搞断就出在这）
- DHCP 连续 3 次拿不到 → 自动试静态 `192.168.42.100/24` 网关 `.129`（安卓共享常见网段），实测可用
- udev 规则 + 模板服务一并提供（插上即触发）

**手动切换加硬校验**
- `wanfail switch <网口>` 先做一次只读探测，探不通**直接拒绝**并说明原因

**修**
- `restore_system` 之前漏清主线上残留的 `metric 50` 默认路由
- 遥控请求 ID 改毫秒 + 面板侧串行队列（1.45.1 的续）

## 1.45.1 · 2026-10-26

- 修：遥控请求 ID 原来是「秒」，同秒多个请求互相顶掉（网口角色卡片空白）→ 改毫秒 ID + 面板侧串行队列
- 改：卡片标题「双 WAN」→「多 WAN」

## 1.45 · 2026-10-26

**多 WAN 故障转移（不再写死主/备两条）**
- 自动发现所有能当出口的网口：默认路由口 → 插线有线口 → USB 网卡 / 手机共享（`usb*`/`enx*`/`rndis*`）→ 无线 STA（排除 AP 口）
- 最多同时探测 4 条；顺序即优先级
- 当前出口连续 3 次失败 → 换下一条通的；更高优先级连续 2 次恢复 → 切回去
- 面板卡片：候选列表与延迟、当前出口、最近切换、开/关、优先网口下拉、「切到所选」「恢复自动」
- 探测只读（ICMP + HTTP 204 兜底），不触发切换不动路由；日志 `/var/log/grayrouter-wanfail.log`

## 1.44 · 2026-10-26

## 1.43 · 2026-10-26

**网口角色（自动 + 手动）**
- 新增 `grayrouter-roles.sh`：`WAN_IF` = 默认路由所在网口，`LAN_IF` = AP 模式网口（没有就取 192.168.x 那个）
- 网卡页新增「网口角色」卡片：下拉可手动指定出口 / 热点网口，一键「恢复自动」
- 模式切换、热点、设备流量、看门狗、校园网默认网卡全部跟着角色走（`router-up.sh` / `router-down.sh` 的 WAN、WAN 连接名也动态取）
- 遥控白名单新增 `roles-get` / `roles-set`

**双 WAN 故障转移**
- 新增 `grayrouter-wanfail.sh` + systemd timer（15 秒一次）：主 WAN 连续 3 次探测失败 → 切备用；连续 2 次恢复 → 切回
- 探测只读：ICMP + HTTP 204 兜底（校园网网关不答 ICMP，已适配），不改路由除非真触发切换
- 支持两种备线：手机 USB 共享（`usb0` / `enx*`）、USB 无线网卡当 STA
- 网卡页新增「双 WAN 故障转移」卡片：主/备在线状态与延迟、当前出口、最近切换、开/关、手动切备用 / 切回主用
- **默认关闭**，需在面板里手动开启；日志 `/var/log/grayrouter-wanfail.log`

**遥控白名单** 新增 `wanfail-get` / `wanfail-set` / `wanfail-switch`

## 1.42 · 2026-10-26

**设备名自动补全（不用再手动扫设备页）**

- 远端新增 `dev-names`：从 NetworkManager 的 dnsmasq 租约里读「MAC → 主机名」（root 侧读，走遥控通道）
- 面板打开流量页时自动拉一次，名字缓存在 `data\devnames.json`，**离线设备也记得住**
- 租约里没有的再退回 PTR 反查（这个网络里 PTR 基本只回 `bogon`，所以只当兜底）
- 实测：电脑主机名、手机型号都能自动读到

## 1.41 · 2026-10-26

**流量图 Y 轴标出最新一小时的数值**

- 左轴除「总量 / 0」外，新增**绿色（下行）**和**蓝色（上行）**两个数值，贴在最新那组柱子的高度上，带同色小刻线
- 两个标签和顶部总量刻度撞位时，自动不画总量刻度，避免文字糊在一起
- 新增隐藏参数 `--multi`（等价 `NETPANEL_MULTI=1`，提权启动时环境变量会丢，所以留个命令行口子，方便开第二个实例自检）

## 1.40 · 2026-10-26

**流量页收口：一个刷新、占比回来、数据可导出可清空**

- **只留一个「刷新」**（右上）：本机采样 + 让远端立刻采样 + 重画图和表。表格里那个「刷新（立刻采样）」删掉
- **加回「占比」列**：该设备今日（上+下）占所有设备的百分比
- 「设备」列 170 → 210，表格占满剩余空间，设备多了直接滚
- 删掉「打开数据目录」（容易误解成本机目录），换成：
  - **「导出」**：把当前设备流量表导出成 CSV，位置自己选（默认文件名带时间）
  - **「清空历史」**：清空远端 32 天设备流量记录，二次确认默认「否」，只删流量不动黑名单
- 远端白名单新增 `traffic-reset`

## 1.39.1 · 2026-10-26

**修流量页布局空洞**

- 原来设备表卡片高度写死 200，下面留一大片空白；现在图表固定 300，设备表占满剩余空间
- 顺手清掉切行时残留的一个空 RowDefinition（它才是空白真正的来源）

## 1.39 · 2026-10-26

**流量页布局重排：一张总图 + 一张设备表**

之前页面里同时有「本机网卡每小时图」「本机网卡表」「设备流量表」，等于两套口径分开算。现在：

- 上方条形图 = **所有设备合计的每小时用量**（本机也是其中一台），数据来自软路由侧 CSV
- 下方表格 = **每台设备各自**：设备 / IP / 状态 / 今日 ↑↓ / 近 30 天 ↑↓ / 最后在线
- 撤掉「本机网卡」那张表；只有**软路由没连上**时才回退显示本机网卡数据（图下方有文字说明）
- 顶部一行汇总：今天 ↓↑、近 30 天 ↓↑、每小时采样、保留 32 天
- 远端 `traffic-summary` 新增 `hours` 字段（今天 24 个小时桶）
- 自检参数新增 `--page=traffic`（另加 `conn` / `campus` 别名）

## 1.38 · 2026-10-26

**每设备流量统计（软路由侧，保留一个月）**

- 远端 systemd timer **每小时** 读一次 `iw station dump` 的每客户端累计字节，与上次做差，写进 `/var/lib/grayrouter/traffic/YYYYMMDD.csv`
- **只读内核计数器，不发包、不经过数据面**，对网速零影响
- 保留 32 天，超期自动删；10 台设备一个月约几 MB
- 设备离线后历史保留，表格标「离线」+ 最后在线时间
- 设备重连 / AP 重启导致计数器归零时，该轮记 0，不会写负数
- 面板「流量」页新增「设备流量」表：设备 / IP / 状态 / 今日 ↑↓ / 近 30 天 ↑↓ / 最后在线
- 按钮「刷新（立刻采样）」= 让远端马上采一次再取汇总；进页自动读一次汇总，页内每 60 秒刷新汇总（不重复采样）
- 遥控白名单新增 `traffic-now` / `traffic-summary` 两条

> 采样粒度 1 小时：常连设备的累计**精确**；只连几分钟就走的设备，其最后不足一小时的那段流量会丢。

## 1.37 · 2026-10-26

**各页面自动刷新频率按需求定死**

| 页面 | 自动 | 手动 |
|---|---|---|
| 状态 | 1 分钟 | 「刷新」 |
| 校园网 | 无（登录/注销都是你点） | — |
| 网址检测 | 无 | 「开始检测」 |
| 网卡 | **无**（去掉原来 8 秒轮询） | 进页查一次 +「刷新」 |
| 设备 | 3 分钟（轻量快速扫描 + 黑名单/流量） | 「扫描」、「深度扫描」 |
| WiFi | 无 | 「扫描」 |
| 游戏延迟 | 无 | 「开始」 |
| 测速 | 无 | 「开始测速」 |
| 流量 | 1 分钟（原 15 秒） | — |
| 连接 | 3 分钟 | 「刷新」 |
| 代理检测 | 进页才测，离开即停（10 秒/60 秒） | 「检测」 |
| 日志 | 10 分钟 | 「刷新」 |
| 无线频段 | 进页 3 秒热检测，离开即停 | 「应用」 |
| 其他 / 更新 | 无 | 「检查更新」「立即更新」 |

实现方式：一个 30 秒节拍器 + 每页时间戳，**只对当前页生效**，切走就不刷，不会在后台空转。

## 1.36 · 2026-10-26

**网口全部改成自动探测（不再写死 `eno1` / `wlp2s0`）**

| 位置 | 之前 | 现在 |
|---|---|---|
| 远端采集 `netpanel-info.sh` | 整份脚本写死 `eno1` / `wlp2s0` | `WAN_IF` = 默认路由出口；`LAN_IF` = AP 模式网口 → 192.168.x 口 → 兜底；新增输出 `WAN_IF=` / `LAN_IF=` |
| 校园网网卡下拉 | 只有 `eno1`、`wlp2s0` 两个死项 | 远端实际网口 + 本机物理网卡，自动选中 WAN 口，5 分钟缓存 |
| 无线频段 / AP 页 | 取第一个 `iw` 网口 | 明确挑 `type AP` 的网口 |
| 设备流量统计 | 写死 `wlp2s0` | 自动挑 AP 口 |
| 看门狗 | `IFACE=${IFACE:-wlp2s0}` | 自动挑 AP 口（装一次 `install-devmgr.sh` 生效） |

换机器、换网卡名（`enp3s0`、`eth0`…）以后不用改代码。

## 1.35.1 · 2026-10-26

**只补文档，代码逻辑没动**

- 安装包内 `docs/说明.txt`：抬头版本号从 `1.0` 改成 `1.35`，新增「设备管理（拉黑 / 流量）」整节
- `README.md` 的功能清单里，「设备」那条补上拉黑 / 解除 / 全部解除 / 每设备流量
- 安装包重新打包（`GrayRouter-1.35.zip`，VERSION 1.35），面板内置包同步

## 1.35 · 2026-10-26

**设备管理（第一档）**

- 设备页新增「流量 ↑/↓」和「操作」两列，顶部新增「全部解除」
- 按 MAC 拉黑：nft 表 `inet gray_dev`，`forward` 与 `input` 双链丢包 —— 设备连着 WiFi 但完全没网；换 IP、重连 DHCP 都逃不掉
- 每设备流量读内核 `iw dev <AP接口> station dump` 的 `rx/tx bytes`（和 OpenWrt 同一套数据源）
- 黑名单存 `/etc/grayrouter/devices.json`，`grayrouter-devices.service` 开机恢复
- 遥控助手新增 5 条白名单命令（`dev-block` / `dev-unblock` / `dev-unblock-all` / `dev-apply` / `dev-list`），参数只认 MAC
- **没做**：限速（上传/下载）

**版本号统一**

- 版本只在 `NetPanel.csproj` 写一次，界面从程序集读，删掉 XAML 里硬编码的 `v1.29.2`
- 安装包从 `1.1.2` 改为跟随面板号：`GrayRouter-1.35.zip`

**修掉的坑**

| 现象 | 根因 |
|---|---|
| nft 表建不起来且静默失败 | `set type ether_addr` 不能带 `flags interval` |
| `chain fwd {` 语法错 | `fwd`、`in` 是 nft 保留字，不能当链名 |
| 下行流量恒 0 | `forward` 钩子上 `ether daddr` 还是路由器自己，`ip daddr` 受 NAT 时序影响 |
| 设备列表空 | `ip neigh show dev <接口>` 的输出里没有 `dev` 字段 |

---

## 1.34 · 2026-10-26（旧编号 1.34.0 ~ 1.34.9）

- 一键部署：SSH.NET 直连、内置安装包、7 步进度、9 项自检、断线自愈、演练模式
- 自更新：查 Release → 下载 → 校验大小 → 自替换 → 失败写 `update.log` 并拉起旧版
- 日志轮转：4 MB × 5 份，导出 / 剪切迁移 / 软删 / 硬删
- XAML 格式化 + 抽公共样式；`MainWindow.xaml` 从一行 79 KB 拆成可读结构
- 无线频段页、频段切换（4 层回滚 + `systemd-run` 死手保险）
- 看门狗两阶段上线、7 类诊断建议、虚拟网卡折叠、流量图时间轴

## 1.33 及更早（旧编号 1.0 ~ 1.33）

- 软路由脚本体系（拓扑 A/B/C 自动探测）、UA3F 伪装层（TTL / UA / IPID，MitM 关）
- 面板 14 个栏目：状态、校园网、网址检测、网卡、设备、WiFi、游戏延迟、测速、流量、连接、代理检测、日志、无线频段、其他
- 校园网登录/注销（srun，运营商可选，密码走 Windows DPAPI）

> 旧编号的 Release 和 tag 保持原样，不改写历史。
## 1.51.14 · 2026-11-28

### 复核修复：ctl 通道 R1-R3、R5

- restore 恢复包继续排除会被 root 读取的配置文件，运行时权限统一由 `60-grayrouter.conf` 的 tmpfiles 模板创建，目录为 `0750`，面板账号主组可写文件为 `0660`。
- 看门狗、设备管理器安装脚本和面板遥控安装器不再通过 `chmod 666/777` 补建 `/run/grayrouter`，统一使用同一份 tmpfiles 模板。面板嵌入资源改为引用仓库的 `60-grayrouter.conf`，删除重复模板。
- ctl 的 `valid_iface_list` 改为数组读取并逐项校验，避免未引用展开造成 glob 绕过。
- `tools/test-ctl-validate.sh` 增加全仓危险权限扫描并覆盖上述路径。静态校验 39/39 通过，脚本 `bash -n` 通过，`dotnet build` 0 错误，`dotnet test` 7/7 通过。构建仍报告既有 NU1903 与编译警告，SSH.NET 未升级。

## 1.51.15 · 2026-11-28

### M2：状态采集取消传播

- `Proc.RunAsync`、`Proc.CmdAsync` 接受并传递 `CancellationToken`，主动取消会终止子进程并继续抛出取消异常，超时仍返回原有超时结果。
- `StatusGather` 将令牌传入本机命令、校园网 HTTP、远端 SSH、网关 Ping 和网卡查询，取消异常不再被普通降级 catch 吞掉。
- 前端 `OverviewViewModel` 与 `MainWindow.xaml.cs` 的令牌调用点仍由前端接线，后端没有修改已交接的 `MainWindow.xaml.cs`。

## 1.51.16 · 2026-11-28

### 通用化第 1 批：备份导出账号

- `grayrouter-configbackup.sh` 从 `ctl.conf` 解析 `GR_USER`，无效或缺失时按当前登录账号查询 `getent passwd`，仍找不到就报错退出。
- 备份白名单的用户配置路径由解析出的家目录生成，导出默认目标同样使用该账号，不再回退到固定用户名。
- `grayrouter-ctl.sh backup-export` 不再拼接固定账号参数。测试覆盖检测成功、账号缺失拒绝和静态无固定用户名检查，ctl 测试总计 44/44 通过。

## 1.51.17 · 2026-11-28

### 通用化第 2 批：看门狗活动连接

- Ubuntu 看门狗按 AP/角色接口查询 NetworkManager 活动连接，依次使用设备连接、默认路由接口和活动连接列表，最后读取现有配置中的 `LAN_CON`。
- 面板内嵌看门狗脚本同步采用相同检测和配置回退逻辑，找不到连接时停止并输出现象、可能原因、解决方法三段式提示。
- 测试加入固定连接名扫描和无连接运行用例。静态脚本测试 51/51，通过 `bash -n`；`dotnet build` 0 错误，`dotnet test` 7/7。既有 NU1903 与编译警告仍存在，SSH.NET 未升级。

## 1.51.18 · 2026-11-28

### 通用化第 3 批：WAN fail 静态回退

- WAN fail 的静态回退地址默认留空。配置未提供时按所选接口现有 IPv4 地址和网关推导，推导失败输出三段式错误并跳过静态回退。
- 删除固定地址比较，改为比较当前接口真实地址；`staticip` 与 `staticgw` 支持清空以恢复自动推导。
- 同步修复 WAN fail 自身接口列表的 glob 展开问题。测试静态回退默认、网关推导入口、失败提示和清空配置，脚本测试 59/59 通过，`bash -n`、`dotnet build` 0 错误，`dotnet test` 7/7。既有 NU1903 与编译警告仍存在。

