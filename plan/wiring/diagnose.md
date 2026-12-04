# 诊断页接线说明

## 目标位置

`Windowsfile/src/MainWindow.xaml` 中 `AutomationProperties.Name="诊断"` 的顶层 `TabItem`。保留顶层导航项，将其中旧诊断内容替换为 `views:DiagnoseView`，包括旧 `DiagTabs`。新页面自带网络诊断、站点连通、代理与出口、游戏延迟四个子页签，并在本页范围内实现活动指示条滑动和内容淡入。

`DiagnoseView` 提供无参构造函数供 XAML 使用，也提供 `DiagnoseView(RemoteConfig? remoteConfig, CancellationToken lifetime)`。正式接线时将已有生命周期令牌传入，并给 `CampusLoginRequested` 接事件，将视图中的“去校园网登录”按钮路由到校园网页；否则该按钮只显示，不会导航。

## ViewModel 与服务

- `DiagnoseViewModel` 复用 `Diagnose.RunAsync` 与 `RemoteConfig.Load()` 获取只读网络诊断结果。
- 站点检测使用 `SiteCheck.CheckAsync`，并发上限为 6，结果可按首字节耗时排序、筛选和导出 CSV。现有三个分组共 29 个站点候选，其中 GitHub 分组是 7 个站点。
- 代理及出口检查使用 `ProxyCheck.RunAsync`，按需触发，并提供三段单独复制。
- 游戏延迟使用 `GamePing.RunAsync` 与 `GamePing.Judge`，默认连测 3 次，操作可取消。
- 命令均在后台线程启动外部探测服务。ViewModel 提供 `IsLoading`、`IsStale`、取消操作、分段诊断结论，以及“失败事项 / 可能原因 / 怎么解决”三段式错误字段。
- `DiagnoseViewModel.UseSampleData` 仅在 Debug 编译中存在，默认开启并提供四个子页签的示例数据，不调用真实探测服务；调试器可将其设为 `false` 切回真实服务。Release 不包含示例入口，继续使用现有服务。

## 替换 MainWindow 旧代码

删除旧顶栏按钮“打开网络诊断窗口”及其 `OnDiagnose` handler，并移除仅供该弹窗使用的 `DiagnoseWindow.xaml`、`DiagnoseWindow.xaml.cs`。如仍需顶栏入口，可改为切到诊断顶层页，再让该页执行重新诊断。

将旧 `DiagTabs` 内容替换为新 View 后，删除依赖这些旧 XAML 名称的诊断逻辑：

- 子页签切换与代理定时刷新：`OnDiagTabChanged`、`StartProxyWatch`、`StopProxyWatch`、`InitProxyTab`、`ProxyLocalTickAsync`、`ProxyRemoteTickAsync`、`ComposeProxyDetail`、`UpdateProxyVerdict`、`OnProxyCheck`、`OnProxyCopy`、`_proxyLocalTick`、`_proxyRemoteTick`、`_pLocal`、`_pRemote`、`_pLat`、`_pLocalBusy`、`_pRemoteBusy`，以及旧代理卡片的 `ImgProxyDot`、`TxtProxyVerdict`、`TxtProxyDetail`、`BtnProxyCheck`、`BtnProxyCopy` 控件。
- 站点检测：`InitSites`、`FillPresets`、`ParseSites`、`OnCheckSites`、`OnCheckAllPresets`、`RunSiteChecks`、`OnExportSites`、`Csv`、`RenderSites`、`EnsureSitesEmptyHint`、`SaveSites`、`_siteRunning`、`_lastSiteResults`、`PresetsCn`、`PresetsForeign`、`PresetsGitHub`、`AllPresets`，以及旧控件 `TxtSites`、`BtnCheckSites`、`BtnExportSites`、`PanelPresetsCn`、`PanelPresetsForeign`、`PanelPresetsGitHub`、`TxtSiteHint`、`PanelSiteResults`。
- 游戏延迟：`InitGameTab`、`OnStartGamePing`、`OnStopGamePing`、`_gameCts`、`_gameRunning`、`_packetLog`，以及旧控件 `CmbGameTarget`、`TxtGameHost`、`CmbGameCount`、`CmbGameRounds`、`BtnGameStart`、`BtnGameStop`、`TxtGameHint`。
- MainWindow 中诊断相关的其他旧控件和接线包括 `DiagTabs`、`TxtNetDiagHost`、`TxtNetDiagHint`、`TxtNetDiagOut`、`OnNetDiagTrace`、`OnNetDiagMtu`、`RunNetDiagAsync` 及旧路由追踪 / MTU 按钮。构造函数还调用 `InitProxyTab`、`InitSites`、`InitGameTab`。导航、窗口激活时的旧代理刷新和空态代码还会引用 `DiagTabs`、`TxtSiteHint`、`PanelSiteResults`、两个代理 DispatcherTimer。逐处清理 `OnNavChanged`、页面切换 / 窗口激活处理中的这些引用后，再删除旧 XAML 控件。

删除旧 `DiagTabs` 的高级“路由追踪 / 路径 MTU”Expander 与 `OnNetDiagTrace`、`OnNetDiagMtu`、`RunNetDiagAsync` 前，需要决定如何保留该现有功能。新页面设计没有列出该功能，且当前 `RouterCtl.RunAsync` 没有取消令牌，无法满足本页统一的可取消操作要求，因此本批没有迁入。若需保留，先给服务增加可取消执行接口，再安排到页面中的明确位置。

## 注意事项与未解决项

- 不要改动 `Services/Diagnose.cs`。该服务在无 IPv4 或网关不通时会提前返回，页面只显示它实际返回的检查项。它在 DNS 或 HTTP 检查失败后仍可能继续探测，因此现服务行为不完全满足设计稿中“失败后停止后续层”的描述。页面不会把已执行的结果伪装成“未执行”。
- 一键诊断支持取消，但 `Diagnose.RunAsync` 内部发出的单次 Ping 最多要等 600 ms；软路由 SSH 命令没有把 ViewModel 的取消令牌传入 `Remote.RunAsync`，取消时可能要等服务的 15 秒超时返回。代理检测中的 `netsh` / 进程查询调用最多等待服务设定的 4 秒。游戏 Ping 单包最多等待 2 秒，取消在当前包返回后生效。
- `SiteCheck.CheckAsync`、`ProxyCheck.RunAsync`、`GamePing.RunAsync` 内部捕获部分异常或取消。页面调用返回后会再核对取消令牌；被这些服务吞掉的取消可能要等当前网络请求或 ping 超时后才能结束。
- 页面默认加载时自动运行一次网络诊断。其余三个页签按需执行；重新诊断按钮执行当前页签的刷新或检测。
- 不添加服务端依赖、硬编码本机地址或玻璃效果。只使用现有样式与动态颜色资源。
- 不在本派工中改动 `MainWindow.xaml`、`MainWindow.xaml.cs`、`App.xaml`、主题资源或服务实现。由主代理统一完成主窗口接线和构建验证。

- 待复核：DiagnoseHost 已替换诊断 TabItem 旧内容，MainWindow ctor 创建 DiagnoseViewModel(null, _lifeCts.Token) 并接入 DiagnoseView；旧诊断/站点/代理/游戏 handler 与控件已移除；当前 Debug build 被 SystemViewModel/ISystemUpdateService 并发定义冲突阻断，未能取得本页独立 0-error 结果。