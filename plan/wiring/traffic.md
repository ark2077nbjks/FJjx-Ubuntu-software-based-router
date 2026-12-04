# 流量页接线说明

## TabItem

- 目标控件名：`TabTraffic`
- 导航名称：`AutomationProperties.Name="流量"`，与旧 `CurrentPage == "流量"` 判断一致。
- 内容实例：`new TrafficView(_trafficVm)`，由 MainWindow 提供窗口生命周期令牌。

## ViewModel 构造依赖

- `new TrafficViewModel(_lifeCts.Token)`。VM 使用现有静态 `NetPanel.Services.Traffic`，没有新增 Service 接口或远端协议调用。
- Debug 设计器可通过 `new TrafficViewModel()` 进入 `#if DEBUG` 的 `DesignTimeTrafficService`，显示内存示例的今日/昨日/近 7 天历史与网卡占比，不访问真实网卡或本机历史文件；应用页面传入生命周期令牌时仍使用真实 `Traffic`。Release 不包含设计器假数据入口，继续使用现有真实数据路径。
- `TrafficView` 负责设置 CSV 保存对话框回调，并在页面可见时启动 60 秒刷新计时器；采样、CSV 读取和导出读写均在后台任务执行。
- 页面的本机卡片使用 `Traffic.Sample`、`Traffic.Append`、`Traffic.ReadDay`、`Traffic.PerAdapter` 和 `Traffic.SizeText`。
- 软路由设备表和清空历史功能暂未接线。仓库没有对应流量 Service 接口；设备表显示空态，清空按钮禁用。旧设备流量 CSV 导出行为由本页本机采样 CSV 导出替代。

## 可复用资源键

- 表面与文字：`BgSurface`、`BgSubtle`、`BgChip`、`BorderHair`、`TextPrimary`、`TextSecondary`、`TextTertiary`、`TextDisabled`
- 图表与状态：`ChartDown`、`ChartUp`、`ChartGrid`、`AccentFill`、`AccentSoft`、`AccentText`、`WarningSoft`、`WarningText`、`DangerSoft`、`DangerText`、`OverlayHover`
- 控件：`BtnSecondary`、`BtnGhost`、`CardStyle`、`CardTitleStyle`
- 未新增主题、资源字典或颜色值。数据内容区域保持实色，页面没有使用玻璃资源。

## 从 MainWindow 迁移时清理

- 删除旧流量 Tab 内容中的 `CvTraffic`、`DgDevTraffic`、`TxtTrafficEmpty`、`TxtTrafficInfo`、`TxtTrafficLive`、`TxtDevTrafficInfo`、`TxtUsageSummary` 控件及旧 `OnTrafficRefresh`、`OnTrafficExport`、`OnTrafficClear`、`OnTrafficOpenDir` 事件绑定。
- 迁移 `InitTrafficTab` 调用；旧 `_trafficTick`、`_trafficCount`、`TrafficTickAsync`、`RefreshTrafficView`、`RenderTrafficChart` 不再与新页同时运行，移除 `Closed` 中旧采样计时器的 Stop 调用。
- 删除设备流量旧加载链：`LoadDevTrafficAsync`、`LoadUsageAsync`、`LoadDevNames`、`FillDevNamesAsync`，以及 `_devTrafficStamp`、`_devHourDown`、`_devHourUp`、`_devHourHasData` 和设备名加载状态字段。`ExtractJson`、`_devNames`、`_devNamesLoaded`、`SaveDevNames` 与 `DevNamesFile` 还被其他页面的远端 JSON 或设备改名逻辑使用，须保留公用部分，只抽离流量页对它们的调用。
- 从 `ResumeTicksForPage`、页面导航切换处理及 `PageTickAsync` 删除旧的 `LoadUsageAsync(true)` 和 `LoadDevTrafficAsync(false)` 流量调用。页面首次显示由 `TrafficView.Loaded` 触发，刷新计时器由 View 管理。`_pageTick` 仍被其他页面复用，不能删除整个计时器。
- `Traffic.Prune(30)` 如仍需保留，应由明确的流量数据生命周期调用，避免跟随旧 `InitTrafficTab` 一并消失；本页目前不自动删除历史文件。

## 注意事项

- `Traffic` 仅提供本机物理网卡计数器和本机 CSV。软路由设备、IP、在线状态、设备 30 天历史、远端清空操作仍需后端提供正式 Service 后再接线。
- 每小时双柱图使用 WPF `ItemsControl` 和 `UniformGrid` 绘制 24 组数据。图表库增加依赖而当前图表规模简单，因此没有引入第三方包。
- `Traffic.ReadDay` 与 `Traffic.PerAdapter` 的同步 CSV 读取会在内部捕获读文件异常并写日志后返回空结果，`Traffic.Append` 也会捕获写入异常，因此这些 Service 内部处理的文件错误无法由页面转换成三段式提示；采样和导出可观察到的异常会显示三段式错误。
- 不要把旧演示数据、机器名、IP 地址或非令牌颜色值迁入新页。

- 待复核：TrafficHost 已接入，MainWindow Debug 传生命周期 token 与设计时示例数据，Release 传生命周期 token 走真实本机流量；旧流量计时器和旧控件入口已清理；Debug build 0 errors。
