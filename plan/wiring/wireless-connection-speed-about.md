# 无线、连接、测速、关于页面接线

## 目标 TabItem

- 当前 MainWindow.xaml 顶层“无线”TabItem（索引 5）接 WirelessView。
- 顶层“连接”TabItem（索引 10）接 ConnectionView。
- 顶层“测速”TabItem（索引 9）接 SpeedTestView。
- 顶层“关于”TabItem（索引 14）接 AboutView。
- 索引来自当前实际 XAML TabItem 序列，仅供定位。接线时以每个页面 AutomationProperties.Name 和 Header 确认。
- 无线稿中的页内入口为“AP 设置”和“客户端”。“客户端”的设计含义是周边 AP 扫描，当前 WifiOps 只提供 Windows 本机无线扫描和已保存网络列表，不能代替远端 AP 扫描。当前页面子页签会显示该接口缺口，未接入另一种扫描。

## 四态与恢复点

| 页面 | 页面文件已创建 | 已接入 MainWindow | 已 build | 已代码审核 |
|---|---:|---:|---:|---:|
| 无线 | 是 | 否 | Debug/Release 前次均 0 错误；DEBUG 示例数据改后未 build | 否 |
| 连接 | 是 | 否 | Debug/Release 前次均 0 错误；DEBUG 示例数据改后未 build | 否 |
| 测速 | 是 | 否 | Debug/Release 前次均 0 错误；DEBUG 示例数据改后未 build | 否 |
| 关于 | 是 | 否 | Debug/Release 前次均 0 错误；DEBUG 示例数据改后未 build | 否 |

四个 ViewModel 现在都有 DEBUG-only 示例数据入口。Debug 下视图无参构造使用本地示例数据，读写网络、更新、系统设置和文件副作用均被示例模式挡住；显式选择真实模式或传入生命周期 token 会走真实 Service。Release 只保留真实 Service 构造入口。此 DEBUG seam 尚未 build 或测试。

页面由 XAML、code-behind 与独立 ViewModel 组成，尚未改动 MainWindow.xaml / .cs。DEBUG seam 增加前 Debug 与 Release build 均为 0 错误，Debug 有 2 个警告，Release 有 34 个警告。项目测试未运行。新增 XAML XML 解析、事件处理器核对和 Roslyn C# 语法检查此前已通过，代码审核尚未完成。

恢复点先 Debug 与 Release build 并验证四个 DEBUG 示例入口，然后从 MainWindow.xaml 四个 TabItem 的 ContentControl 接线开始，并在 MainWindow.xaml.cs 注入窗口生命周期 token、确认和现有窗口回调。再做统一代码审核和所需测试，处理审核发现及构建 warning 后复测 Debug 与 Release。当前连接页 code-behind 的 RemoteConfig using 缺失已补齐。

## ViewModel 和 Service 依赖

| 页面 | ViewModel / Service | 宿主接线 |
|---|---|---|
| 无线 | WirelessViewModel；ApGather.ReadAsync；RouterCtl.IsInstalledAsync、Set2GAsync、Set5GAsync；NetworkGate.RunAsync | 传入窗口生命周期 token；确认回调使用 DangerConfirm.AskA；由顶层选中状态启停可见页轮询。 |
| 连接 | ConnectionViewModel；RemoteConfig；RemoteDiscovery.DiscoverAsync；Remote.ResolveAsync、TestAsync、UploadAsync；AppPaths | 传入生命周期 token。连接 VM 的 OpenTerminalRequested 接 Remote.OpenTerminal。DeployRequested 接既有 DeployWindow。 |
| 测速 | SpeedTestViewModel；SpeedTest；SpeedHistory；SpeedHistoryWindow | 传入生命周期 token；打开既有历史窗口；提供导出路径选择；页离开时取消测速。 |
| 关于 | AboutViewModel；AppPaths；AppSettings；Updater；Traffic | SettingsChanged 将设置同步回主窗口现有 _cfg 对象；提供日志目录选择。替换当前 exe 前由 AboutView 确认。 |

## 建议删除的 MainWindow 旧成员

### 无线

- 字段 _apTick、_apBusy、_apSwitchBusy、_apSelUpdating、_apLast、Ch24、Ch5。
- InitApTab、StartApWatch、StopApWatch、ApTickAsync、OnApSelChanged、RebuildChannelItems、ApTarget、UpdateApplyState、PopulateApSelectors、OnApApply、BuildApStaRow。
- 删除 OnNavChanged 中对旧无线控件 WifiTabs 和 AP timer 的引用，使用页面 Loaded/Unloaded 控制只读刷新。

### 连接

- CollectRemote、ConnLog 及仅服务旧连接控件的 OnConnRefresh 部分。
- 字段 _detectCts、_detectTried。
- DetectRemoteAsync、OnAutoDetect、OnTestRemote、OnPickPackage、PreparePackageDir、OnOpenTerminal、OnUploadPackage、UploadPackageAsync、连接页 OnDeploy 入口。
- 继续通过 RemoteConfig 保存连接信息。

### 测速

- 字段 _samples、_speedCts、_speedRunning、_speedWindow、_lastSpeed、_lastUp、_lastPing、_lastJitter、_pingLoss、_gaugeMax、_upPoints、_downSeconds。
- ResolveSourceIpsAsync、InitSpeedTab、OnSpeedHistory、OnExportSpeed、DrawGauge、OnStartSpeed、OnStopSpeed、RedrawChart。
- 同步移除构造函数中只初始化旧测速控件的调用、旧 Canvas 尺寸处理和关闭清理引用。

### 关于

- 字段 _upd；方法 InitUpd、OnCheckUpdate、OnDoUpdate。
- 删除关于页旧事件及控件引用。检查更新、下载校验与启动替换复用 Updater。
- MainWindow 保留 _cfg 所有权。设置回调把 CloseToTray、NotifyOnOffline 等字段更新到既有实例，避免托盘仍读取旧值。

## 接线注意事项

- ApGather.ReadAsync 没有 cancellation token。页面离开时停止轮询，避免排队新查询。已经开始的 SSH 查询无法经 CTS 中断。
- 当前 ApInfo 只有当前频段/信道、带宽、发射功率、SSID、网卡和 iw station dump 客户端数据，没有“实测可用信道”或切换预演服务接口。无线 VM 显示现有 set-band.sh 支持范围，预演只读检查助手和 AP 状态，不宣称频道可用。要做到实测筛选需要补充并确认后端 API。
- AP 页内“客户端”稿义是周边 AP 扫描，Windows 的 WifiOps.ScanAsync() 只能扫描本机能看到的无线网络，两者不是同一 Service。
- RemoteDiscovery 只提供汇总日志和最终命中，没有每个设计稿探测阶段的实时计时。VM 不伪造探测步骤命中情况或耗时。
- Remote.UploadAsync(RemoteConfig, string) 接受本机解压目录，服务使用 SSH/SCP，没有密码输入参数和取消参数。UI 不记录认证信息。
- SshDeploy 和 DeployWindow 管理 SSH / sudo 密码、A 类确认、NetworkGate 和取消。部署页 VM 不收集密码。现有 DeployWindow 公共构造器只接收 host/user；新增连接视图暂通过现有 ChkDry 设置演练模式，接线前需在真实窗口中验证该映射。
- SpeedTest 有 14 个固定源、下载采样与上传 Service。界面使用 Service 的下载进度和自动最多尝试三源。HTTP 自定义地址不保证有可用的上传服务。服务无 IP 进度参数，不伪造源 IP。源列表目前不预先解析 IP。
- AboutViewModel 的 SettingsChanged 需更新主窗口现有 _cfg 实例，保持托盘及心跳的即时行为。
- 卸载程序路径复用 MainWindow 现有的 AppPaths.BaseDir 上一级“卸载程序.exe”逻辑；找不到文件时按三段式提示，不启动替代或猜测路径。
- 开机自启采用用户级 HKCU\Software\Microsoft\Windows\CurrentVersion\Run，只写当前 Updater.CurrentExePath()。没有另假设任务计划程序或机器路径。
- 新增页面使用已并入 App 资源的浅色 tokens 与现有按钮资源；玻璃不延伸到数据卡片、表格或正文区域。

## 完成检查

- 页面在 Loaded 后刷新，Unloaded 后停掉本页计时器/取消可取消的连接探测或测速。
- 无线切换先由 DangerConfirm.AskA 作三段确认，再由 NetworkGate 和 RouterCtl 执行。无线预演只读。
- 连接参数来自用户输入和 RemoteConfig，不带机器/IP 默认值。SSH 探测/测试/上传的错误提示提供原因、可能原因和解决方法。
- 测速调用 SpeedTest.Sources、RunAsync、UploadAsync 和 SpeedHistory；网络操作不在 UI 线程同步等待。
- 更新只调用现有 Updater 检查、下载及启动替换入口；替换前提示程序即将退出。
- 不运行 dotnet build，不连接软路由或真机。

- 待复核：WirelessHost 已替换无线 TabItem 旧内容；MainWindow ctor 持有 _wirelessVm，并用 #if DEBUG 传生命周期 token 和 useSampleData=true，Release 传 token 走真实 Service；WirelessView Loaded/Unloaded 控制本页轮询和取消；旧 AP handlers/timer/XAML 已删除；Debug build 待执行。
- 待复核：SpeedTestHost 替换测速 TabItem 旧内容；MainWindow 保存 _speedTestVm，Debug 传生命周期 token 与 useSampleData:true，Release 传 token 使用真实模式；旧测速初始化、handler、字段、Canvas 和图表方法清理；Debug build 0 errors（36 warnings）。
- 待复核：AboutHost 已替换「关于」TabItem 旧内容；MainWindow 持有 AboutViewModel，Debug 用 #if DEBUG 假数据、Release 注入现有 _cfg；SettingsChanged 同步回 _cfg.CloseToTray/NotifyOnOffline；旧「关于」更新、路径、日志目录 handler 与控件已清理；Debug build 0 errors。
- 待复核：ConnectionHost 已替换连接 TabItem 旧内容；确认 ConnectionView.xaml.cs 含 using NetPanel.Services;，ctor 创建带 _lifeCts.Token 的 ConnectionViewModel，Debug useSampleData:true、Release 真实模式；连接旧 handlers、字段和控件已清理；PageTick 保留原 3 分钟主窗口状态刷新；Debug build 0 errors（36 warnings）。