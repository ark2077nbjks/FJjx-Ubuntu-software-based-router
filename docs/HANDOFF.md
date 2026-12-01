# 交接记录（当前状态）

更新：2026-11-28（保存点提交 `e33f533` 之后），由协调者（总指挥克劳德）按各代理汇报和读文件整理。每个里程碑后由完成者更新对应行。
读法：先读 `AGENTS.md`，再读 `docs/ARCHITECTURE.md`，最后读本文件。标「自报」的是代理自己的说法，未经独立核实。

## 1. 基线

- 仓库基线提交：`66f98da`（桌面仓库同一提交）。2026-11-28 按所有者要求做了本地保存点提交 `e33f533`（分支 `main`，134 个文件，含各线全部进展），**未推送**。`tmp/` 和测试项目 `bin/obj` 是构建产物，未提交。不要回退保存点。
- 软路由**不在线**，所有者要求不要连接。下面所有内容都没有在真机上验证过。
- `Windowsfile/src/MainWindow.xaml.cs`：约 7276 行（后端交接时的数字；LF 换行，用 PowerShell `Get-Content` 数会得到不同数字，别被口径差误导）。已交接给前端，后端不再改。

## 2. 各线状态

| 线 | 角色 | 已完成 | 进行中 | 下一步 |
|---|---|---|---|---|
| 界面设计 | UI 设计 | 12 页浅色稿 + 1 张状态稿（总览·恢复上网：外网异常 + 三段确认第 1 步）；总览/设备/流量 3 页深色稿（下阶段）；00 参考笔记（含第 13 节入口调研）、令牌、信息架构、组件规范、新增数据需求、WPF 备注；入口调整（看门狗/内存优化 → 系统；总览只留只读摘要 +「去处理」）；总览「恢复上网」快捷动作；设备近 7 天按天流量：所有者 2026-11-28 后来改决定为「改脚本，做 7 天柱状」，05 与设备稿需按此改回（之前降级为 30 天合计的改动作废） | 无 | 按前端逐页迁移的反馈改稿；不主动新增页面 |
| 前端 | 前端设计师 | 主题令牌/样式骨架；总览 View/ViewModel 并接进 `MainWindow`（恢复上网健康条、运行模式卡、生命周期令牌）；`ConfirmDangerDialog` 三段确认 + `DangerConfirm`(AskA/AskB) + 确认门；`NetworkGate` 全局入口 `RunAsync`（拿锁/被占即拒绝不排队/finally 必释放/`NetworkGateCore` 纯逻辑/`NetworkGateState` 供 F7）并接入 5 个调用点（恢复上网、校园网登录/注销、快照回滚、模式切换）；SnapshotDiff 回滚防重入；F8 建议改 F1–F4；F4 `WindowBackdrop`(DWM Mica+降级、日志如实)/`UiMotion`(减动效仅淡入淡出)；F3 清单核对与首批（注销 A/登录 B/清日志/改日志目录/快照回滚 A）；设备页 `DeviceViewModel` 扫描+列表+静态租约骨架；状态页去 `Gray-Router`；删除死代码 `OnClearLogFile` | 未完成/恢复点：① 剩余 A 类 handler 逐个升级三段确认并走 `RunAsync`（清单 `迁移清单.md §14`）；② S6 锁测试：`NetworkGateCore` 已纯化，需新建 net10.0-windows 测试项目补「并发只进一个/异常取消必释放」；③ F7 灵动岛（VM + 订阅 `NetworkGateState`，外观等 D1-r）；④ F9 依赖 B5+F7（接口待与 GPT 商定，见 §16）；⑤ 设备页动作命令等 B4 接口；⑥ 切页动画导航守卫等 F4/D3；⑦ 视觉对齐未目视。核心代码：`NetworkGate.cs`、`AsyncCommand.cs`、`ConfirmDangerDialog`、`DangerConfirm.cs`、`DeviceViewModel.cs`、`MainWindow.xaml.cs`、`SnapshotDiffWindow.cs` | 设备 → 网卡与分流 → 流量 → 校园网 → 诊断 → 其余；`TrayIcon.cs` 挪出 `Services/`。验证：Debug/Release build 0 错误（34 警告），dotnet test 7/7；真机/目视未做 |
| 后端 | GPT代码 | 总览 Service；设备扫描与静态租约 Service；`Result<T>`；测试项目；ctl 加固 A1-A6；R1、R2、R3、R5 复核修复；M2 后端取消链路；通用化第 1-3 批；B1 N1 安装与看门狗权限修复 | 收尾停下；B2 CampusLogin 仅有未接线起步改动 | 恢复从 `Ubuntuflie/install-extras.sh` 的 tmpfiles 安装逻辑、`Ubuntuflie/bin/grayrouter-watch.sh` 的 660 自建测试结果开始；随后 R1-b、B2、B3、B4、B5。R1-b 推荐方案尚未实现；CampusLogin/CampusNetworkRules 尚未接线 |
| 审核 | 代码审核 | 基线审查；总览里程碑审查；ctl 加固复核；接手文档核对；**2026-12-01** 复核 GPT代码第二轮：R1/R2/R3/R5 复核通过，M2 后端+前端已接，R6 已核销；追加复核前端总览收尾：C6 默认取消/回车不误触/失败三段式通过，后台继续不碰已释放控件（F1-F4 建议改，见 `plan/reviews/`）（细节见第 3 节） | 无 | R8（需真机）、R9；R1 残留（`ttl.nft`/`ua3f.yaml` 注入、env 设置不再恢复）；R2 新回归（`install.sh` 未装 tmpfiles，看门狗空转）；前端 F1（后台继续无完成反馈、_rescuing 提前复位）、F3（模式卡防重入） |
| 协调 | 总指挥克劳德 | 调研成熟方案（nmcli 按设备找连接、mwan3 接口跟踪、captive portal 连通性检查、metacubexd/LuCI 界面）；拆分任务；记录所有者决定 | 无 | 按第 5 节决定派活 |

## 3. 未关闭的审核意见

全文在协调者工作区 `plan/reviews/`（不在本仓库，见 `AGENTS.md`）。摘要：

| 编号 | 内容 | 归属 | 状态 |
|---|---|---|---|
| R1 | `restore.sh` 仍复制包内整个 `etc-grayrouter/`，`wanfail.env`、`config.env` 被 root 读取执行 | 后端 | 复核通过（2026-12-01）：root `source` 的 `*.env`/`config.env`/`cron.conf`/`limits.conf`/`ctl.conf` 已从包内剔除，shell 执行面关闭。残留：`ttl.nft`、`ua3f.yaml`、`devices.json`、`boot-mode` 仍随包恢复并被 root 读取；且合法备份里的 env 设置不再被恢复（现有文件保留、不覆盖），取舍待所有者定 |
| R2 | `grayrouter-watch.sh`、`install-devmgr.sh`、`Watchdog.cs` 把 ctl 请求文件权限改回 666，覆盖加固 | 后端 | N1 已修复并验证（2026-12-02）：`install.sh`/`install-extras.sh` 安装 tmpfiles，tmpfiles 失败时退出；看门狗缺 `mode.request` 时按 root:面板主组 660 自建，不再硬要求未消费的 `restart.request`。验证脚本 69/69，`bash -n` 通过，`dotnet build` 0 错误，`dotnet test` 7/7；未做真机安装、未连软路由 |
| R3 | 面板内嵌的 systemd 单元是旧版，缺 `StartLimitIntervalSec=0` | 后端 | 复核通过（2026-12-01）：`.service`/`.path`/tmpfiles 均改为嵌入资源，DLL 中可见 `StartLimitIntervalSec=0` |
| R5 | `valid_iface_list` 未加引号，glob 展开后放行 | 后端 | 复核通过（2026-12-01）：改为 `read -r -a` + 引号循环，`wans ????`/`wans *`/`prio ????` 实测被拒 |
| R6 | `AsyncCommand` 静态订阅 `CommandManager.RequerySuggested` 未退订 | 前端 | 已复核关闭（2026-12-01）：`AsyncCommand.cs` 已移除静态订阅 |
| M2 剩余 | `OverviewViewModel`、`MainWindow` 仍传 `CancellationToken.None`；`StatusGather` 的 catch 吞取消异常 | 后端/前端 | 已复核关闭（2026-12-01）：`Proc`/`StatusGather` 透传 ct、取消时 Kill 并重抛；`OverviewViewModel` 用生命周期令牌建 linked token，`MainWindow` `Closed` 取消 |
| C1、C2、C3、C6 | UI 线程跑 `CanReachInternetVia`、`OnResetRoutes` 直接 `netsh`；`async void` 无兜底；危险操作默认「是」 | 前端 | C6 已复核关闭（2026-12-01）；F3 建议（模式卡防重入、`RunModeAsync` 整段 try）已修：加 `_modeBusy` + 外层 try/catch；C1/C2/C3 仍待迁对应页 |
| R8 | `configbackup` 导出包（`etc/grayrouter`、`manifest.json`）与 `restore.sh` 白名单（`./etc-grayrouter`）格式不匹配，导出后恢复很可能被拒 | 后端 | 待改，需真机 |
| R9 | restore 的 `dnsmasq-shared.d` 里 `dhcp-script` 注入风险 | 后端 | 待改 |
| 文档 | `ARCHITECTURE.md` 写「取消令牌一路传到 Proc 和 SSH」「总览 View/ViewModel 通过审核」，代码审核认为是目标未达成；`RouterCtl.cs` 的 `.service/.path` 同源也要核对 | 协调 | 待核对后改 |
| 其他 | `RouterCtl.cs:191-192` echo 单引号拼接可逃逸；`SplitCidrs` 不切 `\n`；restore 链接检查放行 FIFO/设备文件 | 后端 | 待改 |

## 4. 需要真机验证的项（软路由上线前全部未验证）

1. ctl 请求文件改 660 后，面板登录账号能否写入、命令是否仍可用。
2. ctl 加固后各命令正常放行、攻击输入被拒（本机假输入已测，真机未测）。
3. 第六道验证门（外网连通加 DNS 解析）。
4. `一键恢复网络.bat`。
5. 二级恢复（json 丢了用 netsh 快照回放）、三级恢复（软重置）。
6. 计划任务自愈。
7. 验证门失败分支（自动回滚是否真生效）。
8. `rescue`、`panic`、`restore-scripts` 各跑一次。
9. 离线时 `install.sh` 里 curl 自检失败的表现。
10. 新总览页在真实数据下的显示。

## 5. 所有者已做的决定

- 深色主题本期不做，只做浅色，深色下阶段；令牌的深色那套保留。
- 看门狗安装和内存优化挪到系统页；重启 AP 和模式切换留在总览；「恢复上网」放总览健康条旁，确认对话框默认「取消」。
- 设备近 7 天按天流量：所有者最终决定改 `grayrouter-traffic.py` 做 7 天柱状（覆盖此前降级为 30 天合计的决定）。
- SSH.NET 暂不升级，软路由上线再说。
- 测试项目允许 xUnit 三个包，仅限测试项目。
- 通用化：不写死个人信息，靠自动检测，检测不到给三段式提示。范围定为 A 类（备份账号、看门狗连接名、WAN fail 回退、校园网识别）加 B 类（安装默认值），C 类注释示例和 D 类公共探测地址不做。
- 发布自包含版，不动桌面上的旧版，放单独文件夹；时机是总览和设备页迁完并过审核之后。

### 5.0 2026-11-28 其他决定

- 视觉对齐：截图先标「未目视」，后补；`MainWindow.xaml`、`DeployWindow.xaml` 等窗口 `.xaml` 随 `Themes/`、`Views/` 在 v2 后一起转 UI 设计；`Themes/` 整体在 v2 后转交，转交前前端先把通用模板做在 `Themes/Styles.xaml`。
- tokens v1.1 做不到「键名不变只改值」：新增键照清单加，删改键名（如 motion 的 fast/base/slow 换成 hover/state/enter）须在清单标注并先通知实现方。规则文字尚未改进 `AGENTS.md`，待所有者同意。
- 收进 tokens 1.2 之前，前端不要照 v2 稿里的 `#FFE7C2`、`#F9D7D3`、`#98A2B3`、`#F4B4AE` 实现。
- 参考成熟项目只借鉴思路，不拷代码（LuCI 等为 GPL）。

### 5.1 视觉重做与视觉对齐（2026-11-28 新增）

- 所有者看过现有设计稿，认为整体风格不行，要求：有对比；悬停、点击、点击后都有明确反应；考虑成熟 UI 的防卡死（执行中态、可取消、超时、骨架或占位、刷新保留旧数据、数据过期标记、长表分页或虚拟化、危险操作默认取消、软路由不在线时整页降级）。
- UI 设计正在做 v2：先出总览、设备、流量三页，放 `ui-design/v2/`，旧稿保留。**等所有者确认方向后**才铺其余 9 页。
- 所有者同意：v2 方向确认后，`Themes/` 和 `Views/*.xaml` 的归属从前端转给 UI 设计，ViewModel、接线、Service 对接仍归前端。转交要同时更新 `AGENTS.md` 文件归属表（已写好，标「待启用」）。
- 视觉对齐规则见 `AGENTS.md`「视觉对齐」：令牌单一来源、每页做设计稿对照加截图、设计方复核后才算完成。

## 6. 已知问题

- 安装包版本不一致：zip 到 1.51.7，`Ubuntuflie/VERSION` 写 1.51.9。发布前核对。
- 本机没有 shellcheck，`tools/shellcheck-baseline.sh` 无法当作已通过。
- 工作区的 `tmp/` 不是空目录：有 `generic-hardcoded-inventory-status.md`、`handoff-docs-status.txt` 两份代理报告，加 `tmp/bin`、`tmp/obj` 构建产物。是否清理等所有者决定。
- 保存点 `e33f533` 只在本地，未推送。推送：所有者的 `推送代码到GitHub.bat` 指向桌面仓库，不是本工作区仓库。推送前先决定推哪一份。
- 对外：GitHub 远端 `ark2077nbjks/FJjx-Ubuntu-software-based-router`。

## 7. 接手检查清单（新代理第一次进来）

1. 读 `AGENTS.md`、`docs/ARCHITECTURE.md`、本文件。
2. 跑 `dotnet build Windowsfile/src/NetPanel.csproj` 和 `dotnet test Windowsfile/tests/NetPanel.Tests`，确认基线是绿的，记下警告数。
3. 看 `git status`，认出哪些是别人的未提交改动，不要碰。
4. 在第 2 节找到自己的线，只改自己的文件范围。
5. 动手前给出一页方案，等所有者同意。
6. 做完更新第 2、3 节，并在 `CHANGELOG.md` 追加。
7. 改界面的，完成后做 `AGENTS.md`「视觉对齐」的对照，别只看编译通过。
