# 交接记录（当前状态）

更新：2026-12-03（R1-b/R8 修复待审核）。每个里程碑后由完成者更新对应行。
读法：先读 `AGENTS.md`、`docs/PLAN.md` 和 `docs/RESUME-GUIDE.md`，再读 `docs/ARCHITECTURE.md` 与本文件。标「自报」的是代理自己的说法，未经独立核实。

## 1. 基线

- 仓库基线提交：`66f98da`（桌面仓库同一提交）。2026-11-28 按所有者要求做了本地保存点提交 `e33f533`（分支 `main`，134 个文件，含各线全部进展），**未推送**。`tmp/` 和测试项目 `bin/obj` 是构建产物，未提交。不要回退保存点。
- 软路由**不在线**，所有者要求不要连接。下面所有内容都没有在真机上验证过。
- `Windowsfile/src/MainWindow.xaml.cs`：约 7276 行（后端交接时的数字；LF 换行，用 PowerShell `Get-Content` 数会得到不同数字，别被口径差误导）。已交接给前端，后端不再改。

## 2. 各线状态

| 线 | 角色 | 已完成 | 进行中 | 下一步 |
|---|---|---|---|---|
| 界面设计 | UI 设计 | （2026-12-03 新增，v2 浅色稿，未目视、未经主人确认）M1 首次设置向导（`ui-design/v2/首次设置-浅色-v2.html`，含必填校验与三段式错误两态）；S6 救援卡片、M6 更新卡片（`ui-design/v2/系统-救援与更新-浅色-v2.html`，更新卡三部分分开、脚本包含预演结果）；源在 `v2/_src`（`p-wizard.*`、`p-system-rescue.*`），由 `build-v2-m.ps1` 生成；未改 `Windowsfile/`，未提交。12 页浅色稿 + 1 张状态稿（总览·恢复上网：外网异常 + 三段确认第 1 步）；总览/设备/流量 3 页深色稿（下阶段）；00 参考笔记（含第 13 节入口调研）、令牌、信息架构、组件规范、新增数据需求、WPF 备注；入口调整（看门狗/内存优化 → 系统；总览只留只读摘要 +「去处理」）；总览「恢复上网」快捷动作；D2 图标/布局调研已写 00 第 14–16 节（建议保留 Lucide，换库待所有者定）；D1-r v2 三页已改（精简、按钮两档、两端对齐、灵动岛、指示条滑动，规则在 03 第 17 节、WPF 做法在 06 第 14 节），所有者 12-02 已确认 v2 方向、图标保留 Lucide；D3 已做（玻璃只在外壳层、过程动画、A/B/C 确认分级，03 第 18 节、06 第 15 节、tokens 1.3 只加 glass.* 键）；D5 已出 9 页：网卡、校园网、诊断、日志、系统、无线、连接、测速、关于（12-02，v2 共 12 页浅色稿齐）；设备近 7 天按天流量：已按所有者决定改回 7 天柱状（2026-12-02），05 第 8 条改为 summary 每设备加 `days7`、旧稿与 v2 设备稿已重出；tokens 1.2：v2 稿 4 个散色（#FFE7C2/#F9D7D3/#98A2B3/#F4B4AE）已在 tokens.json，01 清单标「（新）」 | 后端：`grayrouter-traffic.py` summary 加 `days7`（05 第 8 条） | D6 外观转交（先报总指挥，主人点头后才改 AGENTS.md「待启用」）。2026-12-04 补充：新增 `ui-design/v2/补充状态-v2.md`、`ui-design/v2/状态补充-浅色-v2.html`（截图 `v2-状态补充.png`）、`ui-design/偏差清单-向导与系统.md`、`ui-design/深色稿说明.md`、v2 深色 3 页（总览/设备/流量）；均未经主人确认，数值为建议值，未改 `Windowsfile/` |
| 前端 | 前端设计师 | 文件已出：13 页 View/VM（总览、校园网、设备、日志、流量、诊断、无线、测速、关于、连接、网卡、系统、灵动岛）+ 首次设置向导 + FirstRunSettingsStore + M2 迁移类。已接线：总览、校园网、设备、日志、流量、诊断、无线、测速、关于、连接、灵动岛、系统；向导与 DataMigration 已接 App.OnStartup。已 build：逐页 Debug build 0 错误、precheck 通过（测速/关于/连接最后三项均 0 错误/36 警告）；SystemHost 编译已包含在后续 build 中通过。已被复核：日志页通过（2 条低优先级待修）；其余页面已发前端复核，但其会话异常未回。 | 未完成/恢复点：网卡远端线路收口被本次暂停中断，状态以 plan/wiring/nic.md 为准（C1/C2/C3：netsh 移后台、async void 兜底、ToggleAdapterAsync A 类+全局锁；线路禁用/启用置灰「接口未接入」不绑 wanfail-set）。恢复先读该文件与 HANDOFF，重跑 Debug build + tools/precheck.sh 确认网卡页，再接完收口；全部接完通知总指挥宣布功能冻结。偏差前10、苹果审查、空态稿均排冻结后。 | 不提交、不推送、不连软路由、不清理 .bak。 |
| 后端 | GPT代码 | S2/S3 文件已出并接入现有救援入口，历史假环境 22/22，当前 S3 修改未重新 build、测试或复核。B2 文件已有并已接线，历史单测 46/46，当前轮未重跑。R9 文件已出、restore 路径已接，build 未跑，假根复核 5/5。B4 文件已出、后端 DeviceService/RouterCtl/ctl/限速脚本已接，前端未接，build 未跑，兼容修订后的独立复核未完成。R1-b/R8 文件已出、导出恢复脚本内部已接，build 未跑，最新复核未闭环。B5 文件已出、ctl 已接、F9 未接，build 与审核未做。B6 文件已出、安装和 SshDeploy 已接，DeployWindow 仍有旧默认值，build 与审核未做。B7 文件已出、Script/Service 已接，UI 接线未核实，build 与审核未做。B8 八个 Service 文件已出，未核实接线，build 未跑。健康服务修复暂停，新增两项定向测试在旧实现下 0/2。M6 文件已出、后端 RouterCtl/ctl 已接、前端 VM 待接，build 与审核未做。M7/S5 文件已出并由 M6 路由接入，build 与审核未做。T2 文件已出，bash -n 曾通过，Windows 执行与审核未做。T4 稳定版打包脚本已有，RC 参数、versions.json、空 data 说明和 exe 同级救援文件未实现，RC 未构建、未审核。 | 未完成项为 B8 健康服务隔离修复、T4 RC 打包、DEPLOY 手册补充 B4/B5/R9/M6 操作说明、B4/B5/B6/B7/M6/M7/S5 的统一预检与独立复核、前端系统页消费 M6 契约。M5 仍等待 R1-b/R8 复核通过。 | 暂停恢复点见 plan/reviews/2026-12-04-GPT代码-暂停点.md。先完成 NetworkHealthService.cs 的逐项异常隔离并运行定向测试，再在所有并行编辑停止后运行 bash tools/precheck.sh、更新待测条目并通知复核者。随后完成 tools/make_release.py 的 RC 参数和目录内容，生成 release-test/NetPanel-1.52.0-rc.N。M5 仅在 R1-b/R8 通过后启动。未提交、未推送、未连接软路由或 SSH，未清理备份。 |
| 审核 | 代码审核 | 基线审查；总览里程碑审查；ctl 加固复核；接手文档核对；**2026-12-01** 复核 GPT代码第二轮：R1/R2/R3/R5 复核通过，M2 后端+前端已接，R6 已核销；追加复核前端总览收尾：C6 默认取消/回车不误触/失败三段式通过，后台继续不碰已释放控件（RV-F1–RV-F4 建议改，见 `plan/reviews/`）；**2026-12-02 V1 复核**：B1/R2（`install.sh` -x→-f，ctl 71/71，回归测试可区分旧/新）通过；RV-F1、RV-F3 通过（无残留）；RV-F2/F4 复核通过；S6「异常/取消必释放」测试通过（dotnet test 15/15）；F10 导航改名/TrayIcon 移位通过；R9 只读评估已出（`plan/reviews/20261202-R9只读评估.md`） | **2026-12-03/04 独立基线复核**：`dotnet build -c Debug` 退出码 0、0 错误 / 4 警告（全为既有 NU1903 SSH.NET）；`dotnet test` 51/51 通过（含 B2 `CampusNetworkRulesTests`、S6 锁内核）；`bash -n` 64 个脚本 0 语法错；`tools/test-ctl-validate.sh` 80/80；`Ubuntuflie/bin`+`tools` 全部纯 LF（CRLF=0）；B5 `bash -n grayrroutter-guard.sh` rc=0、B7 `python3 -m py_compile` rc=0、B6 `bash -n install.sh`/`router-up.sh`/`router-down.sh` rc=0。**R9 白名单未实现**：`Ubuntuflie/bin/grayrouter-restore.sh:314-318` 仍整体 `cp -a dnsmasq-shared.d/.`，`dhcp-script`/`conf-file`/`log-facility` 注入仍成立 → 必须改。**阻断**：`Windowsfile/src/Views/ConnectionView.xaml.cs:30,37` 用 `RemoteConfig` 但缺 `using NetPanel.Services;`，Debug/Release 均编译失败，未修前不能出包 | R1-b/R8 本机实现与隔离测试完成，等待独立复验（80/80 早于最后两处脚本改动）；真机导出→恢复验收列入 T2。R9 白名单实现待 GPT；F6 日志页、R1-b/R8 的独立复核因工具通道中断未产出；V2–V4 按任务 handoff 复核；**2026-12-04 复核**：R9 白名单通过（假包 5/5：dhcp-script/conf-file/log-facility 各拒，合法包与旧包放行）；B4 上下行限速静态通过（DeviceService.cs:141-166，ctl.sh:301 映射 limit-set <ip> <down> <up>）；B5/B6/B7 bash -n 与 py_compile 通过；B2 单元测试受整体编译失败阻断；阻断：dotnet test 编译失败（NetPanel.Tests.csproj:26 引 CampusViewModel，缺 CampusService 与 NetworkGate.RunAsync）；前端 FirstRun 已出未接线、DataMigration 仅 Service 无 View、System 未交付，批量接线仅 Overview/Campus/Log 三个 Host。四态：R9/B4 已测通过；前端 8 页未接线未测；系统页/迁移页未交付；**2026-12-04 收尾**：预检复测通过（全量 EXIT 0；失败路径如实打印 `dotnet: command not found`），旧 `/tmp/precheck.out` 互踩已改为按 PID 的临时文件；`tools/make_release.py` 只读预审通过（产出 release-test/NetPanel-1.52.0-rc.N、救援工具同级、versions.json 面板 rc.N/脚本 1.51.4、不含 bin/obj、不碰桌面旧版）；已建 `plan/reviews/放行核对.md`（7 条全部未核）；全量 bash -n 68/68、test-ctl-validate 82/82、Debug 0 错误 17 警告；R9 假包 5/5、B4 双向限速静态通过、B5/B6/B7 通过；dotnet test 仍编译失败（NetPanel.Tests.csproj:26 引 CampusViewModel，缺 CampusService 与 NetworkGate.RunAsync） |
| 前端复核 | 前端复核 | 四态（截至 2026-12-04 23:50，静态复核 + build）：文件已出＝复核记录 `plan/reviews/2026-12-04-前端复核.md`（前端-0～16）；已接线＝A 队列 Traffic、Campus、Diagnose、Wireless、LocalAdapters、FirstRun、System、SpeedTest、About、Connection 共 10 页＋DataMigration 服务级，总览/灵动岛此前里程碑已复核；已 build＝Debug/Release 均 0 错误（32 警告，NU1903×2，其余既有），SpeedTest/About/Connection 复验后 precheck EXIT 0；已被复核测过＝上述页面 View/VM 配对、`#if DEBUG` 设计时入口、绑定根、资源键静态复核通过。未测：T1 桌面逐页显示、网卡远端线路收口。 | 无在写文件。T1 桌面目视/批量逐页显示（前端-13）未测：本会话模型不能读图，NetPanel 的 app.manifest 为 requireAdministrator 使 Orca computer-use 的 UIA 被提权阻断；仅确认向导窗口出现、迁移写 schema.version=1、app.log 无未处理异常。网卡远端线路收口（A 队列第 14 项）复核未开始——前端尚未完成接线。 | 恢复点：1) T1 换到能读图或管理员权限的会话重跑（先关掉 18:12 启动的 PID 38020 测试实例，或经授权临时去掉 requireAdministrator）；记录在 `E:\Ai laptop work\Orca workplace\ruanluyou\plan\reviews\T1-桌面自检.md`，截图 `T1-shots/01-wizard.png`，本仓未放 T1。2) 前端完成网卡远端线路收口接线后，按 `plan/reviews/待测清单.md` A 队列第 14 项与 `plan/wiring/nic.md` 复核（不发真命令、不连真机）。3) 功能冻结前补批量逐页显示并关闭前端-13；偏差前 10/苹果审查/空态稿在冻结后。只读不改源码，不提交、不推送、不连软路由、不清理 .bak。 |
| 安全复核 | 安全复核 | 四态：R1-b/R8 已出、导出恢复假环境验证通过、shell build 不适用、复核通过；B4 已出、脚本双向限速与 ctl 参数校验通过、完整 Debug build 被 MainWindow.xaml.cs 的 5 个其他错误阻断且无专项 C# 行为测试、部分复核通过；B5 已出、超时回滚成功路径验证通过、失败路径 fire 错误返回 0 并删除快照、必须改；T2 已出、bash 语法与救援门槛阻断通过、Windows PowerShell 5.1 无法解析 field-test.ps1、必须改；S3 当前仅验证 RescueTargets 候选函数的三种假数据情形通过，主脚本流程未测。 | 详细证据与恢复点见 plan/reviews/2026-12-04-安全复核.md。 | 恢复时先复测 B5 修订，再复测 field-test.ps1 修订，然后完成 S3 主脚本假环境流程。当前 Windowsfile/rescue/救命(离线用).ps1 与同名 .bat 已从工作树删除，救命(SSH).ps1 是新增替代入口，不能据此声称原 S3 完成。未连软路由、未 SSH、未运行救援工具、未提交推送、未清理 .bak。 |
| 协调 | 总指挥克劳德 | 调研成熟方案（nmcli 按设备找连接、mwan3 接口跟踪、captive portal 连通性检查、metacubexd/LuCI 界面）；拆分任务；记录所有者决定 | 无 | 按第 5 节决定派活 |

### F6 网卡与分流页恢复点（2026-12-02 暂停）

- **当前进度**：总览、设备、日志页已有成果均保留。本轮只读核对网卡页与设计稿、创建 `.bak_f6nic_20261202_220408_383` 备份，没有新增/修改源码或测试，也没有迁移网卡页。网卡稿静态参考 `ui-design/v2/网卡-浅色-v2.html`、`ui-design/v2/网卡-v2.md`、`ui-design/v2/v2-网卡.png`；实际程序未目视，视觉状态为「未目视」。
- **入口位置**：`MainWindow.xaml` 的网卡 `TabItem` 在约 1320 行，本机网卡卡片仍用 `PanelNics`/`OnRefreshNics`；`MainWindow.xaml.cs` 的本机列表链为 `RefreshNicsAsync`（5538）→`BuildNicRows`（5547）→`ToggleAdapterAsync`（5739）。当前没有 `OnToggleNic` 方法，禁用入口实际经动态行按钮调用 `ToggleAdapterAsync(name, false)`。
- **C1**：`CanReachInternetVia`（4126）通过同步 `RunTool` 暂时添加/删除测试路由并做 TCP 探测；`OnApplySplitRoute`（4830）在 UI 线程直接调用它两次（4878、4880）。应移到可取消的后台执行路径，并保留 finally 删除临时路由及失败检查。
- **C2**：`OnResetRoutes`（5107）在 UI 线程调用 `LoadRouteDivState`（4620）、`File.Exists`、`RunToolOk("netsh", "-f ...")`、`SoftResetNetwork`（4391）和删除守卫任务；`RestoreFromState` 分支已有 `Task.Run`。恢复时把其余同步文件/外部命令工作移出 UI，并保留当前的状态文件/快照/基础重置恢复顺序。
- **C3**：`OnApplySplitRoute` 与 `OnResetRoutes` 是 `async void`，当前有 `try/finally` 但没有覆盖整段操作的 `catch`。应补异常记录和三段式失败提示，确保 `_netBusy`/按钮在 finally 复位。
- **禁用网卡**：`AdapterOps.SetEnabledAsync(name, enable)` 当前在 `AdapterOps.cs`，尚未接收 `CancellationToken`；禁用前目前是双按钮 `MessageBox.YesNo`，没有 `NetworkGate.RunAsync`。恢复时按 03 §18 改为 A 类三段确认并走全局锁；任务明确的 A 类例子是禁用网卡。
- **可复用依赖**：`StatusGather.GetPhysicalAdaptersAsync(CancellationToken)` 已支持取消；`Proc.CmdAsync` 支持超时与令牌；`AdapterOps` 负责启停；`DangerConfirm.RunAAsync` 与 `NetworkGate.RunAsync` 已存在。恢复时先从这些入口提取本机网卡列表 View/VM/Service，不复制另一套进程执行器，不改变现有分流快照与回滚算法。
- **本轮验证**：`dotnet build Windowsfile/src/NetPanel.csproj --configuration Debug` 成功，0 错误、4 个既有 NU1903 警告；`dotnet test Windowsfile/tests/NetPanel.Tests --configuration Debug` 24/24。Release 本轮未重跑；上一轮日志页里程碑记录 Release build 0 错误、tests 24/24。本轮未连接软路由/真机，未提交/推送。
- **恢复步骤**：保留当前共享工作树与已有未提交改动，不要把备份自动覆盖回去。先检查 `git status --short`，从 `MainWindow.xaml:1320`、`MainWindow.xaml.cs:4126/4830/5107/5538/5547/5739` 和 `Services/AdapterOps.cs` 接续；先迁出本机网卡卡片，按取消令牌和三段失败状态接好扫描，再处理 C1/C2/C3 与禁用操作；每页 Debug/Release build 与全量 test 后更新 HANDOFF、CHANGELOG、ARCHITECTURE。待网卡页完成后顺序是校园网→诊断→系统→无线→连接→测速→关于，流量页不在本轮要求的后续顺序内。
- **备份范围**：`Windowsfile/src/MainWindow.xaml`、`MainWindow.xaml.cs`、`Services/AdapterOps.cs`、`迁移清单.md`、测试 `.csproj`/`OverviewServiceTestStubs.cs`，以及 `docs/HANDOFF.md`、`docs/ARCHITECTURE.md`、`CHANGELOG.md`；同目录备份后缀为 `.bak_f6nic_20261202_220408_383`。
### R1-b/R8 当前状态（2026-12-03，待独立审核）

- 工作区仍为 E:/Ai laptop work/Orca workplace/ruanluyou/connectinternetplan，HEAD 25c5ae2；保留工作区内并行未提交改动。
- 本批已有文件备份（同目录）：Ubuntuflie/bin/grayrouter-configbackup.sh.bak_R1bR8_resume_20261202_211257、Ubuntuflie/bin/grayrouter-restore.sh.bak_R1bR8_resume_20261202_211257、Ubuntuflie/install.sh.bak_R1bR8_resume_20261202_211257、tools/test-ctl-validate.sh.bak_R1bR8_resume_20261202_211257、docs/HANDOFF.md.bak_R1bR8_resume_20261202_211257、CHANGELOG.md.bak_R1bR8_resume_20261202_211257。
- 已验证基线（发生在最后一轮改动前）：bash tools/test-ctl-validate.sh 退出码 0，80/80；dotnet build Windowsfile/src/NetPanel.csproj 退出码 0、0 错误、4 条既有 SSH.NET NU1903 警告；dotnet test Windowsfile/tests/NetPanel.Tests 退出码 0、24/24。脚本语法检查在最后新增 readlink -f 和安装目录 track_dir 后未复跑，以上测试数不能作为最后工作树的最终通过声明。
- 未完成验证：恢复 Ubuntuflie/bin/grayrouter-configbackup.sh 与 grayrouter-restore.sh 最近改动后，逐个运行五个 shell 文件的 bash -n，再运行 bash tools/test-ctl-validate.sh、dotnet build/test 并记录最新结果。ctl 集成用例目前走脚本源码路径，尚未验证实际 /usr/local/bin 兼容符号链接入口。
- 已修复测试根模式下把 getent 家目录直接拼到假根目录的路径逃逸。独立复核发现原拒绝用例指向的根外目录实际不存在，本轮改为假根的已存在兄弟目录，并要求输出匹配「超出临时根目录」。
- R8 集成夹具从 configbackup 实际输出中解析 bundle 路径，确认其规范化路径位于临时根内；save/export/restore 经 fake `/usr/local/bin` 符号链接入口执行，脚本与共用路径清单位于 fake `/opt/grayrouter/bin`。独立复核发现默认 MSYS 会将 `ln -s` 降级为普通文件，本轮固定 `MSYS=winsymlinks:lnk` 并断言入口为符号链接。
- 审核代理本轮实测：默认环境全量脚本首个 R1-b 保存用例失败；设置 MSYS 符号链接模式后 R1-b/R8 用例全部通过，但全量脚本仍有一个 `limit-set valid IP` 失败，属于 ctl 参数格式与另一条线测试不一致，不在本任务范围内。本轮遵守当前 no-testing 约束，没有运行测试或构建；已请审核代理对修订后的夹具复验并给出明确结论。明确通过前不算完成。真机导出→恢复由 T2 验收；未开始 R9。不得连接软路由、提交或推送。

## 3. 未关闭的审核意见

全文在协调者工作区 `plan/reviews/`（不在本仓库，见 `AGENTS.md`）。摘要：

| 编号 | 内容 | 归属 | 状态 |
|---|---|---|---|
| R1 | `restore.sh` 仍复制包内整个 `etc-grayrouter/`，`wanfail.env`、`config.env` 被 root 读取执行 | 后端 | 临时树隔离测试 80/80 曾通过（待复验与独立审核）：归档里的 `ctl.conf`、`*.env`、`cron.conf`、`limits.conf` 不恢复，现有值保留；生成区域按意图白名单处理，旧包逐项跳过。其后修改脚本真实路径解析及安装目录卸载登记，尚无新验证证据。未做软路由真机验证 |
| R2 | `install.sh` 曾以 `-x` 跳过 Git 模式 100644 的 `install-extras.sh`；其余 tmpfiles / 看门狗权限修复见 N1 | 后端 | 代码审核通过并已合入主工作区（2026-12-02）：安装器改用 `-f`；非执行位回归测试 71/71，相关 `bash -n` 通过；`dotnet build` 0 错误，首次完整构建 34 个警告（含 NU1903、CS8625/CS8321/CS8601/CS8602/CS8604/CS0414、WFO0003）；`dotnet test` 16/16。未连接软路由，未做真机安装 |
| R3 | 面板内嵌的 systemd 单元是旧版，缺 `StartLimitIntervalSec=0` | 后端 | 复核通过（2026-12-01）：`.service`/`.path`/tmpfiles 均改为嵌入资源，DLL 中可见 `StartLimitIntervalSec=0` |
| R5 | `valid_iface_list` 未加引号，glob 展开后放行 | 后端 | 复核通过（2026-12-01）：改为 `read -r -a` + 引号循环，`wans ????`/`wans *`/`prio ????` 实测被拒 |
| R6 | `AsyncCommand` 静态订阅 `CommandManager.RequerySuggested` 未退订 | 前端 | 已复核关闭（2026-12-01）：`AsyncCommand.cs` 已移除静态订阅 |
| M2 剩余 | `OverviewViewModel`、`MainWindow` 仍传 `CancellationToken.None`；`StatusGather` 的 catch 吞取消异常 | 后端/前端 | 已复核关闭（2026-12-01）：`Proc`/`StatusGather` 透传 ct、取消时 Kill 并重抛；`OverviewViewModel` 用生命周期令牌建 linked token，`MainWindow` `Closed` 取消 |
| C1、C2、C3、C6 | UI 线程跑 `CanReachInternetVia`、`OnResetRoutes` 直接 `netsh`；`async void` 无兜底；危险操作默认「是」 | 前端 | 2026-12-02 更新：C6 已复核关闭；RV-F1（恢复上网单道三段确认 + `_rescuing` 到执行结束才复位 + 完成/失败提示）、RV-F2（对话框关窗不写控件）、RV-F3（模式卡 `_modeBusy` 防重入 + 整段 try/catch）、RV-F4（去诊断先关窗）均已落地；剩余 A 类 handler 已升级三段确认并走 `NetworkGate.RunAsync`（清单 §14 除 restore-scripts 入口未定位外已完成）。C1/C2（`CanReachInternetVia`、`OnResetRoutes` 的 UI 线程 netsh）随网卡页迁移处理，C3 同类待随页迁移；`_netBusy` 仍为本地防重入，未并入全局锁；2026-12-02 V1 复核：M1 一键部署已包进 `NetworkGate.RunAsync`，M2 把拿锁/执行/finally 释放收进 `NetworkGateCore.RunAsync` 并补异常/取消必释放测试（`dotnet test` 16/16）；复审后再把 `onEntered` 回调移进 try 第一行（回调异常也释放）并加 1 条测试；`Services/Diagnose.cs:104/253/306` 三处用户可见「状态」文案属后端文件，未动，交 GPT代码 一并改「总览」 |
| R8 | `configbackup` 导出包（`etc/grayrouter`、`manifest.json`）与 `restore.sh` 白名单（`./etc-grayrouter`）格式不匹配，导出后恢复很可能被拒 | 后端 | 独立复核确认导出路径实现逻辑通过，指出测试夹具在 MSYS 下可能把 `ln -s` 降级成普通文件，且根外拒绝用例的目标目录不存在。本轮已固定 MSYS 符号链接类型并加 `[ -L ]` 断言；根外目录改为假根的已存在兄弟目录，且必须匹配「超出临时根目录」错误。已请审核代理复验，明确通过前不算完成；真机验收列入 T2 |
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
- `tmp/` 已于 2026-12-02 清理，两份代理报告移到 `plan/reports/`。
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