# 网卡与分流页恢复点

更新时间：2026-12-04。本文件只记录本页状态。`docs/HANDOFF.md` 与 `CHANGELOG.md` 由总指挥统一汇总。

## 四态

| 状态 | 当前结论 | 证据与范围 |
|---|---|---|
| 文件已出 | 部分完成 | 本机网卡独立文件已出：`Models/LocalAdapterInfo.cs`、`Services/ILocalAdapterService.cs`、`Services/LocalAdapterService.cs`、`ViewModels/LocalAdaptersViewModel.cs`、`Views/LocalAdaptersView.xaml(.cs)`。线路、故障转移、SQM、多网卡分流仍在 `MainWindow.xaml(.cs)`，完整网卡页 VM 尚未抽出。 |
| 已接线 | 部分完成 | `MainWindow` 构造时将本机网卡 VM 接入 `LocalAdaptersHost`。本机扫描传递生命周期 token，卸载时取消；禁用本机网卡先 A 类三段确认，再经 `NetworkGate.RunAsync`；启用使用单步确认。线路与分流仍由 `MainWindow` 旧 handler 接线。 |
| 已 build | 当前阻断 | 本次暂停前运行 `dotnet build Windowsfile/src/NetPanel.csproj -c Debug --no-restore`，失败 2 错误：`Views/ConnectionView.xaml.cs:30,37` 找不到 `RemoteConfig`；定义在 `Services/Remote.cs` 的 `NetPanel.Services`。此前记录的 Debug/Release 0 错误与 51/51 测试是较早结果，不代表本次工作区当前构建通过。 |
| 已被代码审核/测试 | 部分完成 | `plan/reviews/20261203-LocalAdapters-网卡卡片.md` 记录本机网卡 ViewModel 测试 5/5、关键路径复核通过；真实启停、WPF 目视和完整线路/分流页复核未做。本次 build 失败后没有重跑测试。 |

## 当前实现事实与缺口

- 本机网卡扫描走 `StatusGather.GetPhysicalAdaptersAsync(CancellationToken)`；错误用原因、可能原因和解决建议三段显示，刷新失败保留旧列表。
- `CanReachInternetVia` 的两次调用在 `Task.Run` 内。`OnResetRoutes` 的快照回放、状态文件操作、基础重置和恢复也在后台运行；`OnApplySplitRoute`、`OnResetRoutes` 均有异常兜底和 `finally` 忙碌状态释放。
- 分流/恢复复用现有状态快照、自动回滚与 `RestoreFromState`。页头「恢复路由」和卡片「恢复自动」均进入 `OnResetRoutes`。这部分仍使用 `_netBusy` 本地互斥，尚未接入全局网络锁。
- 线路行已有置灰的「禁用」按钮，tooltip 标明「单接口禁用接口未接入」。尚未将「接口未接入」作为行内可见文字。禁止绑定 `wanfail-set disable`，它只关闭自动故障转移。
- 后端目前没有远端单接口禁用/启用白名单命令，也没有限时自动回滚；B4 不包含此能力。等待后端负责人另行定义接口、签名、状态读取和恢复保障。不要自行发明协议或假设命令。
- `LoadWanFailCoreAsync` 仍在静态兜底 IP、网关为空时填入固定示例地址。恢复时应移除示例默认值，保持为空或仅显示实际配置值。
- 页面外观状态为「未目视」。本机网卡卡片有独立 View，线路、故障转移、SQM、分流仍由旧 `MainWindow` 结构承载，尚未逐项完成 v2 视觉核验。

## 恢复步骤

1. 从 `connectinternetplan` 根目录检查 `git status --short`，保留所有并行改动。不要覆盖或清理备份，也不要提交、推送或回退 Git。
2. 先处理当前全项目 Debug 构建阻断：检查 `Windowsfile/src/Views/ConnectionView.xaml.cs` 的 `RemoteConfig` 引用及 `using`；类型声明位于 `Windowsfile/src/Services/Remote.cs`、命名空间为 `NetPanel.Services`。改动前按项目规则备份，然后重跑 Debug build。
3. 再回到 `Windowsfile/src/MainWindow.xaml.cs` 的 `RenderWanRows` 和 `LoadWanFailCoreAsync`：为置灰线路操作补行内「接口未接入」标记，移除静态 IP/网关的固定示例默认值。不要连接软路由或真机。
4. 保持 `OnApplySplitRoute`、`OnResetRoutes`、`RenderRouteRows`、`RefreshRoutesAsync`、WAN/角色/SQM handler 现有行为，直到替换控件有等价接线并完成测试。分流与恢复的网络状态与回滚依赖在这些旧 handler 中。
5. 后端接口到位后再接线路单接口启停，并由后端定义允许命令和限时回滚方案。完成网卡页后做 WPF 目视对照，记录差异，再跑 Debug/Release build 与完整测试；之后按既定顺序继续 F6。

## 暂停点与备份

- 本次暂停收到前没有改动源码；源码保持本机网卡卡片、线路占位按钮和既有恢复逻辑。本次最新 Debug 构建被 `ConnectionView.xaml.cs` 的两处 `RemoteConfig` 命名空间错误阻断。
- 暂停前已创建同目录备份：`Windowsfile/src/MainWindow.xaml.bak_f6nic_owner_20261204_000016`、`Windowsfile/src/MainWindow.xaml.cs.bak_f6nic_owner_20261204_000016`、`plan/wiring/nic.md.bak_f6nic_owner_20261204_000016`。不要用旧备份覆盖工作区。
- 本轮只更新本文件；没有改 `docs/HANDOFF.md`、`CHANGELOG.md`、设计稿或其他源码。未连接软路由或真机，未提交、未推送。
