# 06 WPF 实现备注

版本：1.0（2026-11-28）　作者：UI设计
给前端设计师：这是设计侧知道的实现坑与降级办法，不代替你的技术方案。
页面稿在 `04-页面稿/`，每页浅/深各一份，**单文件、浏览器直接打开、无外链**。
`_src/` 是生成页面稿的源（公共外壳 `shell.html`、令牌 `tokens.css`、基础组件 `base.css`、每页片段），
后续 9 页照 `pages.json` 加一行即可重新生成；交付以 `04-页面稿` 的成品为准。
画布固定 1280×800；窗口最小 1000×640，两档缩放下按 `02-信息架构.md` 第 8 节降级。

---

## 1. 主题切换

- 两套令牌做成 `Themes/Tokens.Light.xaml` 与 `Themes/Tokens.Dark.xaml`，**同名键、不同值**，
  在 `App.xaml` 里 `MergedDictionaries` 只保留一套；切主题就换字典并重建少量模板引用。
- 现有 `App.xaml` 里的 `TextT1/TextT2/TextT3/LineHair/SurfaceSoft/AccentBrush/StatusOk…` 先**保留为别名**
  （指向新键），避免迁移到一半的页面突然没颜色；全部页面迁完再删别名。
- 现有代码里散落写死的颜色（例如 `#FF2D8CFF`、`#FF1E8E5A`、`#FFDFE3EA`、`#FFF7FAFE`、
  卡片模板里的 `#0F1E2A3B` 悬停层）必须换成令牌，否则深色下会出现白块/蓝字看不清。
  用正则搜 `#FF`、`#F0`、`Background="#` 逐页清。
- 跟随系统：读注册表 `HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize\AppsUseLightTheme`，
  监听 `SystemEvents.UserPreferenceChanged` 再切；读不到就当浅色，不要抛异常。
  用户手动选过「浅色/深色」后，把选择写进 `settings.ini`，不再跟随。
- 窗口标题栏深色需要 `DwmSetWindowAttribute(DWMWA_USE_IMMERSIVE_DARK_MODE=20)`（Win10 1809+）。
  调用失败就保持系统默认标题栏，**不要自绘标题栏**——自绘要处理最大化边距、Aero Snap、缩放，代价远超收益。
  设计稿顶栏 56 高不含系统标题栏。

## 2. 控件模板与深色坑

| 控件 | 坑 | 做法 |
|---|---|---|
| `Button` | 默认模板不认 `CornerRadius`；禁用态会自动改灰 | 自写 ControlTemplate（`Border`+`ContentPresenter`），触发器覆盖 `IsMouseOver/IsPressed/IsEnabled/IsKeyboardFocused` |
| `TextBox` | 默认白底、聚焦蓝框、清除按钮缺失 | 自写模板；占位文字用 `VisualBrush` 或覆盖层 TextBlock（`IsHitTestVisible=False`） |
| `ComboBox` | 下拉 Popup 默认白底、系统高亮蓝 | 重写 `ControlTemplate` + `ComboBoxItem` 样式；Popup 的 `Border` 也要设背景与阴影 |
| `DataGrid` | 行背景、列头、滚动条、选中色全套默认 | 覆盖 `ColumnHeaderStyle`、`RowStyle`、`CellStyle`、`DataGridColumnHeader`、`ScrollBar`；`GridLinesVisibility=Horizontal`，竖线关掉 |
| `CheckBox` / `RadioButton` | 勾选框是位图、深色下发灰 | 自绘 16×16 方框 + Path 勾；保留 `AutomationProperties.Name` |
| `ScrollViewer` | 默认滚动条宽、白轨 | 自绘 10px 细滚动条，悬停变 12px；轨道 `bg.chip` |
| `TabControl`（导航） | 默认页签样式完全不适用 | 见第 5 节 |
| `ToolTip` | 默认浅黄底黑字，深色下刺眼 | 全局 `ToolTip` 样式：`bg.surface` + `border.hair` + 12px 字 + `shadow.1` |

焦点：不要用 `FocusVisualStyle` 的虚线框；在模板里放一个 `Border`（`BorderBrush=Accent.Fill`，
`BorderThickness=2`，`Margin=-2`，`Visibility` 绑 `IsKeyboardFocused`）。这样深浅两套都清楚。

## 3. 字体与字号

- 全局 `FontFamily = Microsoft YaHei UI`，正文 13（tokens 1.4.0，2026-12-06 定案；页标题 28、次级 22、小字 12）；现有 10.5/11/11.5/12.5 全部收敛到 12 起（设计令牌第 2 节）。
- 数字（速率、延迟、IP、MAC、时间、版本、百分比）用 `Consolas`，并开
  `TextOptions.TextFormattingMode="Display"`、`UseLayoutRounding="True"`，避免 12px 字发虚。
- 中文不用人工加字间距；英文与数字不用 `CharacterSpacing`。
- `TextTrimming=CharacterEllipsis` 只用在「名称、路径」这类单行可省略处；数值列不许省略，宁可加宽或换行。
- 中文标签不要为了塞下而缩写（「校园网」不写成「校园」）。

## 4. 图表

现有四个自绘控件可继续用：`SparkChart`（迷你图）、`TrafficChart`（曲线/柱）、`Spinner`、`UiFeedback`（提示）。
改造点：

- **颜色**：从控件里的写死色改成传入 `Brush`（`Chart.Down/Up/Grid`）；暗色下 `Chart.Grid` 换成 `#22303E`。
- **像素对齐**：Canvas 画 1px 线在 125%/150% 会糊。用 `GuidelineSet` + 0.5 偏移（100% 时），
  或 `RenderOptions.SetEdgeMode(EdgeMode.Aliased)` 只对网格线生效；曲线仍用抗锯齿。
- **缺数据**：折线遇空采样要断开（`StreamGeometry` 分段），不要 `0` 兜底连成直线。
- **实时刷新的性能**：2 秒一次只重画可见页；窗口最小化或页面切走立即停（现有 `_timer`/`_devTick` 已这么做，保留）。
- **柱状图的当前小时**：40% 透明度 + 顶部虚线，虚线用 `Pen(DashStyle)`；未到的小时画 1px 基线，不画零高柱。
- **仪表盘（测速）**：现有安兔兔式实现保留，只换颜色与字号（主数值 32px）。

## 5. 导航改造（TabControl → 侧边栏）

现状：`NavTabs` 是 `TabControl`，`TabStripPlacement=Left`，组标题是 `NavGroupLabel` 样式的 `TabItem`，
`SelectionChanged=OnNavChanged`，页面切换靠 `AutomationProperties.Name`（「状态」「设备」…）匹配，
代码里另有 `"status" => "状态"` 这类映射和 `CurrentPage` 字符串判断（定时器都按页面名启停）。

改造建议（风险最小）：
1. 保留 `TabControl` 与现有事件/映射，只换 `ItemContainerStyle`（208 宽、36 高、图标 20、选中左侧 3px 条）
   和 `TabControl` 模板（去掉边框，内容区左 padding 24）。
2. `NavGroupLabel` 的 `TabItem` 仍然保留（不可选中），但组间加 14px 上间距。
3. **页面键改名要一次性对齐**：`状态→总览`、`关于` 保留，`无线/诊断` 的子页签名不变。
   `OnNavChanged`、`CurrentPage` 判断、`SelectPage` 映射、定时器启停、`TrayIcon` 双击打开的页面，
   全部要在同一次提交里改，否则会出现「点总览但定时器按状态页跑」的错位。
4. 折叠态（1000 宽）：给 `TabControl` 一个 64 宽的紧凑样式（只显图标 + tooltip），
   不要做动画折叠（每帧重排表格会卡）。

## 6. 覆盖层（抽屉 / 对话框 / Toast）

- **抽屉**：放在内容区根 `Grid` 的最后一层，`HorizontalAlignment=Right`、`Width=400`、
  `Panel.ZIndex` 高于内容；遮罩层 `Background=#520F141B`（深色 `#7A000000`）+ `IsHitTestVisible=True`
  用来拦截点击。不要用 `Popup`：`Popup` 不随窗口裁剪、在最大化/多屏下会跑位。
- **焦点**：抽屉打开时 `KeyboardNavigation.TabNavigation=Cycle` 并 `Focus()` 第一个控件；
  关闭后 `Focus()` 回原表格行（记录 `SelectedItem` 与 `DataGridRow`）。
- **对话框**：`Window` + `ShowInTaskbar=False` + `Owner=主窗口` + `WindowStartupLocation=CenterOwner`，
  自绘内容但**保留系统边框**（不要 `WindowStyle=None`，否则 Esc/标题/DPI 都要自己处理）。
- **危险确认的三步**：一个窗口内用 `Grid` 三段切换（不新建三个窗口）；第 3 步的 5 秒倒计时用
  `DispatcherTimer` 改按钮 `IsEnabled` 与文案；`Esc` 只在第 1、2 步有效。
- **Toast**：主窗口右下角 `ItemsControl`（`Panel.ZIndex` 高），容器 `IsHitTestVisible=False`，
  单条 `True`；4 秒/8 秒计时用 `DispatcherTimer`，悬停暂停用 `MouseEnter/Leave`。

## 7. 写操作与「回读验证」

- 所有命令（拉黑、固定 IP、切模式、改信道、改服务、限速）成功后，**再读一次真实状态**：
  能用现有 `StatusGather`/`RouterCtl` 的读命令就用，读回一致才发成功 Toast。
- 命令返回 0 但回读不一致 → 警告 Toast：「已下发，但对端报告的值仍是 X」。这是 Zeeli 参考里最值得抄的一条。
- 危险操作仍要遵守现有「变更守卫」：切模式后 120 秒内不确认自动回滚，界面上要显示倒计时与「保留更改」。

## 8. 线程与定时器

- 红线不变：`Process.Start`、SSH、文件 IO 全在后台；`ViewModel` 回 UI 线程只用 `Dispatcher.InvokeAsync`。
- 每页定时器在 `OnNavChanged` 里先停旧的再启新的（现有代码已这么做，改造时别丢）。
- 页面内长任务（扫描、测速、部署）必须可取消：`CancellationTokenSource` + 按钮变「停止」；
  `Esc` 只取消可取消的任务，不关页面。

## 9. 缩放与多屏

- `app.manifest` 保持 PerMonitorV2；新控件不要写死像素宽高以外的东西（图标按 DIP）。
- 125% 下表格行高 44 实际 55px，仍能放两行 12px 小字；不要用固定 `Height` 卡文字。
- 1000 宽时按 02 第 8 节：侧边栏折叠、总览 KPI 2 列、设备详情改 400 宽浮层、流量表隐藏 3 列（进「列设置」）。
- 表格横向滚动条常驻，不允许把内容压到截断。

## 10. 无障碍与键盘

- 新控件补齐 `AutomationProperties.Name`（图标按钮尤其）；状态胶囊的圆点加 `AutomationProperties.ItemStatus`。
- Tab 顺序 = 视觉顺序；抽屉/对话框是独立焦点域（`FocusManager.IsFocusScope=True`）。
- 消息不能只靠颜色：状态圆点旁必须有文字；图表图例带文字。
- 键盘：`Ctrl+K`、`F5`、`Esc`、`↑/↓` 选行、`Enter` 开详情——按 02 第 6 节实现，不要吞 Tab。

## 11. 降级与「不做」

- 不做 Mica/Acrylic/背景模糊（要额外 API 且 Win10 没有）；半透明只用遮罩一层。
- 不做带动画的拓扑图、粒子、渐变装饰；动画只用于状态变化（见令牌第 7 节）。
- 不用位图素材；空状态用大图标 + 文字。
- 不做右侧冻结列（`DataGrid` 不支持），横向滚动时操作列跟随滚动——设计稿已按此画。
- 不做自定义窗口标题栏（见第 1 节）。

## 12. 自检清单（前端交付前逐条过）

- [ ] 浅/深两套逐页对照页面稿：颜色全部来自令牌，没有写死 `#FF…`。
- [ ] 1280×800 与 1000×640 都不出现截断、不出现横向滚动条（表格自身滚动除外）。
- [ ] 125% 与 150% 缩放各看一遍：1px 线不发虚、12px 字可读、表格行不裁字。
- [ ] 所有控件六态齐全（默认/悬停/按下/禁用/聚焦/错误），错误态有文字说明。
- [ ] 每个列表有空状态、加载骨架、出错重试；远端离线时页面显示「最后一次数据 + 时间」。
- [ ] 危险操作走一个对话框三步、默认按钮是「取消」、执行后回读验证。
- [ ] 定时器离开页面即停；最小化不跑。
- [ ] 键盘可完成主流程（扫描→选设备→限速→确认→Toast）。
- [ ] 深浅切换不重启程序、不闪白；跟随系统可切回。
- [ ] 日志里不出现密码、密钥、完整 SSID 密码；Toast 不显示密码。
## 13. v1.1 交互态的 WPF 做法（对应 03 第 16 节）

| 交互 | 页面稿（CSS/JS） | WPF |
|---|---|---|
| 四态 S1 | `:hover/:active/:focus-visible` | 控件模板里 `VisualStateManager` 的 CommonStates（Normal/MouseOver/Pressed/Disabled）+ FocusStates；`ColorAnimation` Duration 0:0:0.1 / 0:0:0.05，`CubicEase`/`KeySpline="0.33,0,0.67,1"` |
| 按下下移 1px | `transform:translateY(1px)` | `TranslateTransform.Y` 0→1，DoubleAnimation 50ms |
| 焦点环 | `outline 2px` | `FocusVisualStyle` 自定义：Border 2px `Focus` 色，Margin -2 |
| 选中态 | `.on/.sel` | `IsChecked`/`IsSelected` Trigger；导航用 `ListBox` + `SelectedItem` |
| 执行中 S2 | 禁用 + 转圈 + 取消 | 命令用 `AsyncRelayCommand`（CanExecute 在执行中为 false 防连点）+ `CancellationTokenSource`；转圈用 `RotateTransform` + `RepeatBehavior=Forever` Storyboard；Esc 绑 `KeyBinding` 到取消命令 |
| 超时 S3 | setTimeout 3/6 秒（演示缩短） | `Task.WhenAny(work, Task.Delay(10s))` 改提示；`CancelAfter(30s)` 转失败 |
| Toast S4/S5 | 固定层 div | 主窗口最上层 `ItemsControl`（Grid 叠放，不用 Popup，避免失焦漂移）；成功项 `DispatcherTimer` 4 秒移除 |
| 骨架/更新中 S6 | 渐变动画、opacity .55 | 骨架：`LinearGradientBrush` 平移 `TranslateTransform`；更新中：绑定 `IsRefreshing` → `Opacity` 0.55，旧数据不清 |
| 过期 S7 | `.stale` | `DataTrigger` on `LastUpdated` 超龄 → Foreground `Stale` |
| 确认框 S9 | 默认聚焦取消 | 自绘对话框，取消按钮 `IsCancel=True` + `FocusManager.FocusedElement` 指向取消；不设 `IsDefault` 在确认上 |
| 降级 S10 | `body.offline` 灰度 | 页面根加 `IsRemoteOnline` 绑定：红条 Visibility；内容 `Opacity 0.6`（WPF 无廉价灰度滤镜，**不用 Effect 灰度**，只降透明度 + 禁用） |
| 演示面板 | 页面稿专用 | 不实现 |

减少动效：`SystemParameters.ClientAreaAnimation` 为 false 时所有 Duration 置 0，转圈改静态「…」。

## 14. D1-r 动画与灵动岛的 WPF 做法（2026-12-02）

| 效果 | WPF 做法 |
|---|---|
| 导航指示条滑动 | 指示条是导航 `ListBox` 外层 `Grid` 里的一个独立 `Border`（3×18，圆角 0,3,3,0），不放在每个 `ListBoxItem` 模板里。`SelectionChanged` 时取新项 `TransformToAncestor` 的 Y，用 `DoubleAnimation` 改 `TranslateTransform.Y`，`Duration=0:0:0.15`，`EasingFunction=CubicEase EaseOut`。参考 WinUI NavigationView 的做法；wpfui 只做透明度切换，不够 |
| 分段底块滑动 | 分段控件自定义模板：`Grid` 里放底块 `Border` 和 `ItemsPresenter`（`RadioButton` 组）；选中变化时动画改底块的 `TranslateTransform.X` 和 `Width`，150ms 同上。图表区同时跑 200ms 的 `Opacity 0→1` + `TranslateTransform.Y 4→0` |
| 切页淡入 | 内容区 `ContentControl` 换页后跑 `Opacity 0→1` + `TranslateTransform.Y 8→0`，200ms；动画进行中忽略再次导航（PLAN 第 2 节第 4 条） |
| 灵动岛 | 顶栏中间一个 `Border`（`CornerRadius=15`，高 30），里面用 `Grid` 叠三层（平时 / 执行中 / 结束），用 `Opacity` 动画切换。宽度：外层 `Width` 从当前 `ActualWidth` 动画到新内容 `DesiredSize.Width`（先 `Measure`），250ms。绑定 `NetworkGate` 的当前操作：`IsBusy`、`OperationName`、`Elapsed`、`Progress?`（`null` 时进度条用来回滑动的 `Storyboard`）、`CancelCommand`。结束后 `DispatcherTimer` 2 秒收回。由前端 F7 实现，UI 设计出样式 |
| 全局锁下的按钮 | 会改网络的命令 `CanExecute` 绑 `!NetworkGate.IsBusy`；`ToolTipService.ShowOnDisabled=True`，提示「正在执行：{OperationName}」 |
| 减少动效 | `SystemParameters.ClientAreaAnimation=false` 时以上 `Duration` 置 0；灵动岛进度条不来回滑，改为 50% 透明的满条 |

## 15. D3 液态玻璃、过程动画、确认分级的 WPF 做法（2026-12-02）

| 效果 | WPF 做法 | 不做 |
|---|---|---|
| 窗口底 Mica | `DwmSetWindowAttribute(hwnd, DWMWA_SYSTEMBACKDROP_TYPE=38, DWMSBT_MAINWINDOW=2)`（Win11 22H2+）；窗口 `Background=Transparent`，并用 `DwmExtendFrameIntoClientArea` 把边距设成 -1。前端已有 `Views/WindowBackdrop`。Win10 / 失败 / 系统关透明（注册表 `EnableTransparency=0`）→ 窗口底改实色 `shell.backdrop` | `AllowsTransparency=True`（整窗软件渲染） |
| 顶栏、页脚、侧栏玻璃 | 在 Mica 上叠半透明 `SolidColorBrush`（`glass.chrome` / `glass.nav`）即可，Mica 本身已经模糊了桌面；描边 `Border BorderThickness=0,0,0,1`，高光用一个 1px 高的 `Border` 放在顶部 | 自绘 `BlurEffect` |
| 抽屉、对话框、灵动岛 | 它们压在实色内容区上，Mica 透不过来：用 `glass.overlay`（白 86%）实色近似 + `DropShadowEffect`（只加在外框 `Border` 上，不加在含文字的容器上，避免文字发虚）。稿里的 `backdrop-filter` 模糊在 WPF 里不做 | 着色器模糊 |
| 首次加载骨架 | 每张卡片里放一个 `SkeletonPanel`（3 个 `Border` + 平移的 `LinearGradientBrush`），`Visibility` 绑 `IsFirstLoad`；数据到后 `Opacity` 1→0 200ms 再 Collapsed | — |
| 抽屉进入 | `TranslateTransform.X` 24→0 + `Opacity` 0→1，250ms，`CubicEase EaseOut`；遮罩 `Opacity` 0→0.32 | — |
| 三段确认 | `Views/ConfirmDangerDialog` 一个窗口三个面板（`Grid` 里 3 个 `StackPanel` 切 `Visibility`）。第 ② 步「执行」的 `IsEnabled` 绑勾选框 `IsChecked`；第 ① 步 `FocusManager.FocusedElement` 指向「取消」；`IsCancel` 只在 ①② 生效，第 ③ 步关闭按钮禁用直到结束 | — |
| B 类单步 | 同一个对话框类的单步模式，标题旁黄色胶囊 | — |
| 降级 | `SystemParameters.ClientAreaAnimation=false` → 时长置 0；透明效果关 → 全部玻璃换实色 | — |
