# v3 方向：FlClash 风格（草案）

日期：2026-12-06。作者：总指挥（UI设计 两次未产出，先由总指挥依据 FlClash 源码起草，UI设计 后续在此基础上改稿、出规格）。
来源：[FlClash](https://github.com/chen08209/FlClash) 仓库 `lib/views/dashboard/{layout,style}.dart`、`widgets/{card,outbound_mode,traffic}.dart` 等。只参考做法，不拷代码。

## 1. FlClash 界面特征（来自源码的事实）

| 项 | FlClash 的做法 | 出处 |
|---|---|---|
| 总览 = 卡片网格 | 宽度 < 860 排 2 列，≥ 860 排 4 列；每个功能一张卡 | `layout.dart` dashboardColumnsOf |
| 三档密度 | standard / compact / mobile；宽 < 640 为 mobile，窄四列或高 < 824 为 compact；固定高度随密度缩放 | `layout.dart` DashboardDensity |
| 卡片内边距 | standard 22×20，compact 20×16，mobile 20×18 | `card.dart` |
| 四级表面 | page / card / block（tone）/ inset（tone2），层层叠深 | `style.dart` DashboardColors |
| 语义色成对 | ok、warn 各带 container 与 onContainer 三件套 | `style.dart` |
| 阴影分两档 | e1、e2，深浅主题各一套，注释说明 CSS blur 与 Flutter sigma 换算 | `style.dart` DashboardShadows |
| 连续圆角 | 用 prism_ui 的 squircle 形状，桌面卡与手机卡圆角不同 | `card.dart` |
| 按压反馈 | ElasticPress：按下时控件轻微弹性膨胀，卡片不裁剪以便溢出绘制 | `card.dart` |
| 连体按钮组 | 出站模式用 ConnectedButtonGroup：外圆角 26、内圆角 12、高 52，图标加文字 | `outbound_mode.dart` |
| 卡片目录 | 流量、实时状态、出站、当前出口、内网 IP、内存、连接统计、代理组、配置文件、网络接管、服务状态 | `widgets/` 目录 |
| 可编辑布局 | `edit.dart`、`widget_registry.dart`：卡片可增删与排序 | `dashboard/` |
| 设计语言 | README：Material You 配苹果式交互，动态取色、深浅主题、连续圆角、吸附面板 | README |

## 2. 与我们现状对照

| FlClash | 我们（tokens 1.4.0 + 现有 Themes） | 差距 |
|---|---|---|
| page/card/block/inset 四级表面 | BgCanvas / BgSurface / BgSubtle / BgChip | **可一一对应**，只需检查层次对比 |
| ok/warn 容器色 | 有成功/警告/危险前景色，缺 container 与 onContainer | 令牌级补键 |
| 阴影 e1/e2 | 无统一阴影令牌 | 令牌级补键（WPF DropShadowEffect，需控制性能） |
| 连续圆角 | CornerRadius 字面或 RadiusMd/Sm | WPF 无原生 squircle，用更大圆角近似；真连续圆角要自绘 Geometry，放 rc 后评估 |
| 弹性按压 | UiMotion 已有基础动效 | 令牌/样式级：按下 scale 0.97 回弹 |
| 连体按钮组 | 分段按钮高 32 | 样式级：可做高 44–52 带图标的版本，用于「运行模式」等 |
| 2/4 列卡片网格 + 三档密度 | 总览为固定版式 | **版式级**：需要自适应面板（宽度触发列数） |
| 卡片编辑/排序 | 无 | 版式级且需自定义代码，**rc 后再议，可能不做** |
| Material You 动态取色 | 固定蓝 | 可读 Windows 强调色，低优先 |
| 自绘 glyph 图标 | Lucide | **保留 Lucide**，不必换 |

## 3. 每页改动规模（相对 v2/现状）

| 页 | 规模 | 说明 |
|---|---|---|
| 总览 | **大** | 改成 2/4 列卡片网格：流量、运行模式、网络健康、设备数、内存/本机、最近事件、守卫状态 |
| 设备 | 中 | 保留列表，套卡片外壳与行密度；详情抽屉按补充规格 |
| 流量 | 中 | 图表放卡内，上下行双色（主色与 α0.45 混色） |
| 校园网 | 中 | 状态卡 + 认证记录卡 |
| 网卡与分流 | 中 | 每网卡一卡，线路行保持 |
| 系统 | 中 | 救援、更新、版本各一卡 |
| 诊断、无线、测速、连接、日志、关于、向导 | 小 | 套卡片外壳、圆角、阴影、按压反馈即可 |

## 4. 分两期

**一期（rc 前，只做令牌/样式级，低风险，不动版式）**
1. 令牌补键：container/onContainer 语义色、阴影 e1/e2（含深色）、卡片圆角与内边距三档。
2. 样式：卡片统一外壳（BgSurface + 圆角 + e1）、弹性按压反馈、连体按钮组样式（供「运行模式」用）。
3. 不改任何页面版式、不改绑定；改完 Debug build + precheck，前端复核第二批截图。

**二期（rc 通过之后）**
1. 总览 2/4 列自适应卡片网格与三档密度（自定义 Panel 或 VisualState）。
2. 其余中规模页按卡片外壳重排。
3. 评估连续圆角自绘、动态取色、卡片编辑排序，决定做不做。
4. v2 十三张页面稿按 v3 重出（取代 PLAN §20 的 G9）。

## 5. 待所有者看到截图后再定的点

- 总览要不要卡片可拖动排序（FlClash 有，我们是网络管理面板，建议不做）。
- 深色主题是否与浅色同等优先。

## 6. 下一步

1. UI设计 在本草案基础上出：令牌补键清单（键名、浅/深取值）、卡片外壳规格、总览 v3 版式稿。
2. 前端设计师按一期清单实现；实现前先确认不与外观收尾冲突。

## 7. 补充参考：bilalgursen/liquid-glass（2026-12-07，MIT，约 2000 星，React + WebGL2）

结论：**不能直接拿代码用**（React/WebGL2 组件，WPF 里没法引用），只借**交互词汇**。借鉴项：
| 借鉴 | 对应我们 | 阶段 |
|---|---|---|
| Slide to confirm（拖动滑块到底才执行一次危险操作，没拖到底就回弹） | 断网、切换、回滚等危险按钮，作为三步确认的补充或替代，天然防误触 | v3 二期，先评估 |
| 按下时控件「鼓起」（swell under pointer）+ 弹簧回弹 | 与 FlClash 的 ElasticPress 同类，做成统一按压样式 | v3 一期 |
| 分段控件的选中态像透镜一样滑动 | 我们诊断页已有子页签指示条动画，可统一到分段按钮 | v3 一期 |
| 对话框「升起」+ 背景变暗等待；Toast 毛玻璃 | 现有 ConfirmDangerDialog 与失败 Toast 的动效 | v3 二期 |
| 折射/色散的 WebGL 渲染 | WPF 需 HLSL ShaderEffect 自绘，成本高，只在灵动岛/侧栏小范围试，且必须带不透明兜底 | 最后评估 |
不照搬：整套组件库、WebGL 渲染管线。
