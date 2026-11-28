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
| 前端 | 前端设计师 | 主题令牌和样式骨架；总览 View/ViewModel（M1 已改）；总览已接进 `MainWindow` 取代旧状态页（ContentControl + OverviewViewModel，15 秒定时器转 VM，恢复上网按 A 放健康条、默认取消，切软路由/回滚/加固/重启AP/一键诊断暂放页头）；R6 已修；状态页去掉 `Gray-Router` 字面值；已读 AGENTS/ARCHITECTURE/HANDOFF 并对齐自己那行 | 总览收尾：三段确认对话框、运行模式卡、实时速率图/最近事件/下钻；视觉对齐：总览**未目视**（无 GUI/真机，不能截图），待 v2 稿后对照并经 UI设计 复核 | 设备 → 网卡与分流 → 流量 → 校园网 → 诊断 → 其余；`TrayIcon.cs` 挪出 `Services/` |
| 后端 | GPT代码 | 总览 Service；设备扫描与静态租约 Service；`Result<T>`；测试项目；ctl 加固 A1-A6；R1、R2、R3、R5 复核修复；M2 后端取消链路；通用化第 1 批备份账号、第 2 批看门狗连接名、第 3 批 WAN fail | 前端调用点仍需传入生命周期 CancellationToken | 通用化第 4 批校园网（`CampusLogin.cs`）、第 5 批安装默认；`grayrouter-traffic.py` summary 输出设备级按天数组（7 天柱状）；新增数据其余 8 项的 Service |
| 审核 | 代码审核 | 基线审查；总览里程碑审查；ctl 加固复核（结论：不通过）；接手文档核对（6 处更正，见第 3 节） | 已暂停，无改动 | 复核 GPT代码第二轮：R1/R2/R3、M2 剩余、R5/R6/R8/R9 |
| 协调 | 总指挥克劳德 | 调研成熟方案（nmcli 按设备找连接、mwan3 接口跟踪、captive portal 连通性检查、metacubexd/LuCI 界面）；拆分任务；记录所有者决定 | 无 | 按第 5 节决定派活 |

## 3. 未关闭的审核意见

全文在协调者工作区 `plan/reviews/`（不在本仓库，见 `AGENTS.md`）。摘要：

| 编号 | 内容 | 归属 | 状态 |
|---|---|---|---|
| R1 | `restore.sh` 仍复制包内整个 `etc-grayrouter/`，`wanfail.env`、`config.env` 被 root 读取执行 | 后端 | 已修复（2026-11-28） |
| R2 | `grayrouter-watch.sh`、`install-devmgr.sh`、`Watchdog.cs` 把 ctl 请求文件权限改回 666，覆盖加固 | 后端 | 已修复（2026-11-28） |
| R3 | 面板内嵌的 systemd 单元是旧版，缺 `StartLimitIntervalSec=0` | 后端 | 已修复（2026-11-28） |
| R5 | `valid_iface_list` 未加引号，glob 展开后放行 | 后端 | 已修复（2026-11-28） |
| R6 | `AsyncCommand` 静态订阅 `CommandManager.RequerySuggested` 未退订 | 前端 | 前端称已修（2026-11-28，去掉静态订阅）；代码审核称仍未关闭，待复核 |
| M2 剩余 | `OverviewViewModel`、`MainWindow` 仍传 `CancellationToken.None`；`StatusGather` 的 catch 吞取消异常 | 后端/前端 | 后端已修复 `Proc`、`StatusGather` 的取消传播（2026-11-28）；前端调用点待接 |
| C1、C2、C3、C6 | UI 线程跑 `CanReachInternetVia`、`OnResetRoutes` 直接 `netsh`；`async void` 无兜底；危险操作默认「是」 | 前端 | 迁到对应页时改 |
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
