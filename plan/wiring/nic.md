# 网卡与分流页恢复点

更新时间：2026-12-04。本文件只记录本页状态。`docs/HANDOFF.md` 与 `CHANGELOG.md` 由总指挥统一汇总。

## 四态

| 状态 | 当前结论 | 证据与范围 |
|---|---|---|
| 文件已出 | 部分完成 | 本机网卡独立文件已出：`Models/LocalAdapterInfo.cs`、`Services/ILocalAdapterService.cs`、`Services/LocalAdapterService.cs`、`ViewModels/LocalAdaptersViewModel.cs`、`Views/LocalAdaptersView.xaml(.cs)`。线路、故障转移、SQM、多网卡分流仍在 `MainWindow.xaml(.cs)`，完整网卡页 VM 尚未抽出。 |
| 已接线 | 当前范围已接 | `MainWindow` 构造时将本机网卡 VM 接入 `LocalAdaptersHost`。本机网卡启用/禁用均走 A 类三段确认，确认后通过 `NetworkGate.RunAsync` 全局锁；线路和分流保留现有 handler。线路单接口禁用/启用仍置灰，行内标记「接口未接入」，未绑定 `wanfail-set`。 |
| 已 build | Debug 与预检通过 | 本次 `dotnet build Windowsfile/src/NetPanel.csproj -c Debug`：0 错误；`bash tools/precheck.sh`：通过，退出码 0。Release build 与全量测试未在本项执行。 |
| 已被代码审核/测试 | 部分完成，线路待复核 | `plan/reviews/20261203-LocalAdapters-网卡卡片.md` 记录本机网卡 ViewModel 测试 5/5、关键路径复核通过；真实启停、WPF 目视和完整线路/分流页复核仍待复核。 |

## 当前实现事实与缺口

- 本机网卡扫描走 `StatusGather.GetPhysicalAdaptersAsync(CancellationToken)`；错误用原因、可能原因和解决建议三段显示，刷新失败保留旧列表。
- `CanReachInternetVia` 的两次调用在 `Task.Run` 内。`OnResetRoutes` 的快照回放、状态文件操作、基础重置和恢复也在后台运行；`OnApplySplitRoute`、`OnResetRoutes` 均有异常兜底和 `finally` 忙碌状态释放。
- 分流/恢复复用现有状态快照、自动回滚与 `RestoreFromState`。页头「恢复路由」和卡片「恢复自动」均进入 `OnResetRoutes`。这部分仍使用 `_netBusy` 本地互斥，尚未接入全局网络锁。
- 线路行的「禁用/启用」占位按钮保持置灰，并显示行内「接口未接入」；不绑定 `wanfail-set` 单接口命令。`wanfail-set disable` 仍只用于关闭自动故障转移。
- 后端目前没有远端单接口禁用/启用白名单命令，也没有限时自动回滚；B4 不包含此能力。等待后端负责人另行定义接口、签名、状态读取和恢复保障。不要自行发明协议或假设命令。
- `LoadWanFailCoreAsync` 不再用固定示例 IP/网关填充空值；仅显示服务返回的实际值，未配置时保持空白。
- 页面外观状态为「未目视」。本机网卡卡片有独立 View，线路、故障转移、SQM、分流仍由旧 `MainWindow` 结构承载，尚未逐项完成 v2 视觉核验。

## 恢复步骤

1. 从 `connectinternetplan` 根目录检查 `git status --short`，保留所有并行改动。不要覆盖或清理备份，也不要提交、推送或回退 Git。
2. `ConnectionView.xaml.cs` 的 `RemoteConfig` 引用已修复；本轮 Debug build 与预检均通过。
3. `MainWindow.xaml.cs` 的 `RenderWanRows` 和 `LoadWanFailCoreAsync` 已补行内「接口未接入」标记并移除静态 IP/网关示例默认值。未连接软路由或真机。
4. 保持 `OnApplySplitRoute`、`OnResetRoutes`、`RenderRouteRows`、`RefreshRoutesAsync`、WAN/角色/SQM handler 现有行为，直到替换控件有等价接线并完成测试。分流与恢复的网络状态与回滚依赖在这些旧 handler 中。
5. 后端接口到位后再接线路单接口启停，并由后端定义允许命令和限时回滚方案。完成网卡页后做 WPF 目视对照，记录差异，再跑 Debug/Release build 与完整测试；之后按既定顺序继续 F6。

## 暂停点与备份

- 本次暂停收到前没有改动源码；源码保持本机网卡卡片、线路占位按钮和既有恢复逻辑。本次最新 Debug 构建被 `ConnectionView.xaml.cs` 的两处 `RemoteConfig` 命名空间错误阻断。
- 暂停前已创建同目录备份：`Windowsfile/src/MainWindow.xaml.bak_f6nic_owner_20261204_000016`、`Windowsfile/src/MainWindow.xaml.cs.bak_f6nic_owner_20261204_000016`、`plan/wiring/nic.md.bak_f6nic_owner_20261204_000016`。不要用旧备份覆盖工作区。
- 上次暂停时只更新本文件；没有改 `docs/HANDOFF.md`、`CHANGELOG.md` 或设计稿。当前网卡线路收口见下节。未连接软路由或真机，未提交、未推送。

## 2026-12-04 网卡线路收口（待复核）

- `MainWindow.xaml.cs`：线路单接口禁用/启用继续置灰，行内显示「接口未接入」；`LoadWanFailCoreAsync` 空配置不再填固定示例 IP/网关；本机网卡启用与禁用均使用 A 类三段确认，确认后进入既有 `NetworkGate.RunAsync` 全局锁。
- C1/C2 核对：`CanReachInternetVia` 的调用由 `Task.Run` 执行；`OnResetRoutes` 的 netsh、状态文件、基础重置和恢复操作均在后台；`OnApplySplitRoute` 与 `OnResetRoutes` 的 `async void` 入口有异常兜底和 `finally` 忙碌状态释放，本项未改写这些已有路径。
- 验证：`dotnet build Windowsfile/src/NetPanel.csproj -c Debug` 0 错误；`bash tools/precheck.sh` 通过（退出码 0）。
- 待测：前端复核查看行内标记、置灰状态、空配置显示、A 类确认及全局锁接线；不连软路由或真机。页面仍未目视。

## 2026-12-05 收口验证（前端设计师）

- 核对 C1：`OnApplySplitRoute` 内 `CanReachInternetVia` 两次调用均为 `await Task.Run(...)`（`MainWindow.xaml.cs` 约 3010、3014），不再占用 UI 线程；`CanReachInternetVia` 内临时路由的 finally 删除与失败检查保留。
- 核对 C2：`OnResetRoutes` 的 `LoadRouteDivState`、`netsh -f` 快照回放、`SoftResetNetwork`、`schtasksDeleteDnsGuard` 均已 `await Task.Run(...)`（约 3261、3274、3278、3279、3287、3318、3325、3338），状态文件/快照/基础重置恢复顺序不变。
- 核对 C3：`OnApplySplitRoute` 与 `OnResetRoutes` 两个 `async void` 均有整段 `catch`（异常写日志 + 三段式提示）与 `finally` 复位 `_netBusy`/按钮。
- 本机网卡启停：`LocalAdaptersViewModel.ToggleAdapterAsync` 先 `_confirm`（`MainWindow` 接 `DangerConfirm.AskA` 三段确认）再 `_runNetwork`（接 `NetworkGate.RunAsync` 全局锁）；`LocalAdapterService` 走 `StatusGather`/`AdapterOps`，支持取消令牌。
- 线路单接口禁用/启用：`RenderWanRows` 保持置灰并显示行内「接口未接入」，未绑定 `wanfail-set`；`LoadWanFailCoreAsync` 空配置不再填固定示例 IP/网关。
- 验证（2026-12-05）：`dotnet build Windowsfile/src/NetPanel.csproj -c Debug` 0 错误、4 警告（NU1903 SSH.NET ×2）；`bash tools/precheck.sh` 全部 OK、EXIT 0（含 test-ctl-validate、Debug build）。未跑 `dotnet test`（测试归复核）；未连软路由/真机，页面视觉仍「未目视」。
- 结论：网卡远端线路收口代码侧已完成并通过 build+precheck，可通知总指挥宣布功能冻结；待前端复核做桌面目视与 A 类/全局锁接线确认。
