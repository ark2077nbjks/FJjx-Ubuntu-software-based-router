/// 响应式断点集中常量（2026-12-22 前端增强 F5）。
///
/// 改断点只改这里；行为与 2026-12-21 优化轮一致：
///   总览（FlClash 同款）：≥640 桌面 / ≥860 标准四列 / ≥1040 四列
///   无线、系统：≥900 两栏
///   设备页：≥740 表格；≥860 租约两卡并排
///   系统页统计格：≥900 4 列 / ≥560 2 列 / 否则 1 列
///   侧栏：窗口宽 <1080 自动收起（拉宽自动展开）
class GrBreakpoints {
  const GrBreakpoints._();

  static const double overviewMinDesktop = 640;
  static const double overviewMinFourColumn = 860;
  static const double overviewMinStandardFourColumn = 1040;

  static const double wideTwoColumn = 900;
  static const double statsTwoColumn = 560;

  static const double deviceTable = 740;
  static const double deviceLeaseTwoColumn = 860;

  static const double sidebarAutoCollapse = 1080;
}
