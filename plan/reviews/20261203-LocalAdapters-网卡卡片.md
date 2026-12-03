# 前端网卡卡片（LocalAdapters*）测试复核

日期：2026-12-03
范围：`Models/LocalAdapterInfo.cs`、`Services/ILocalAdapterService.cs`、`ViewModels/LocalAdaptersViewModel.cs`、`Views/LocalAdaptersView.xaml(.cs)` 及测试
环境：xUnit + 假 Service；未真实启停网卡、未连接软路由。

## 结论

通过（关键路径）。

## 证据

`dotnet test Windowsfile/tests/NetPanel.Tests` 中 `LocalAdaptersViewModelTests` 5/5：

1. 刷新成功：加载网卡并显示「已发现 N 块网卡」。
2. 刷新失败：保留旧列表，三段式错误字段齐全。
3. 禁用：先确认，再走 `NetworkGate` 全局锁，最后更新状态。
4. 拒绝确认：不进全局锁、不改网卡、状态为「已取消」。
5. 取消：保留旧数据，状态为「读取已取消」。

同时核对了实现：

- `RefreshAsync` 用 linked lifetime token，取消/异常都复位 `IsRefreshing`。
- `ToggleAdapterAsync` 用 `IsToggling` 防重入，确认后才进 `_runNetwork`。
- 失败时 `ShowError` 写原因/可能原因/解决三段，不清空旧列表。

## 未覆盖

- `LocalAdapterService` 的真实 PowerShell 网卡枚举与启停（需要 Windows 真机、管理员）。
- UI 绑定/视觉（XAML 可编辑性、按钮禁用态）未目视。
- 与 `NetworkGate` 真并发争锁的端到端交互（纯逻辑锁已有单独测试）。
