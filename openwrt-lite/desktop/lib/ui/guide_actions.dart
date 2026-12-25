// 0.9.0.1：Hero / 体检项「下一步动作」的统一落点 —— 只调用既有 AppState 方法或跳页，
// 不新增路由器命令、不加依赖；切换 Router 仍走既有确认弹窗与 180 秒自动回滚。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';

import '../core/app_state.dart';
import '../core/guide.dart';
import 'glyphs.dart';
import 'widgets.dart';

/// 动作对应的按钮图标（沿用现有 AppGlyphs）。
Glyph guideActionGlyph(GuideAction action) {
  switch (action) {
    case GuideAction.connect:
      return AppGlyphs.link;
    case GuideAction.installBase:
    case GuideAction.installAll:
    case GuideAction.installSrun:
    case GuideAction.installCamo:
    case GuideAction.openUpdate:
      return AppGlyphs.cloudDownload;
    case GuideAction.camoOn:
      return AppGlyphs.vpn;
    case GuideAction.switchRouter:
      return AppGlyphs.swap;
    case GuideAction.openSrunConfig:
      return AppGlyphs.account;
    case GuideAction.loginNow:
      return AppGlyphs.verified;
    case GuideAction.enableAuto:
      return AppGlyphs.sync;
    case GuideAction.none:
      return AppGlyphs.info;
  }
}

/// 执行下一步动作。[navigate] 由页面注入（OverviewPage 传 onNavigateOf，CheckPage 传 onNavigate）。
Future<void> runGuideAction(
  BuildContext context,
  AppState state,
  GuideAction action, {
  required void Function(int index) navigate,
}) async {
  switch (action) {
    case GuideAction.none:
      return;
    case GuideAction.connect:
      await state.connect();
    case GuideAction.installBase:
      await state.installComponent('base');
    case GuideAction.installAll:
      await state.installFromScratch();
    case GuideAction.installSrun:
      await state.installComponent('srun');
    case GuideAction.installCamo:
      await state.installComponent('camo');
    case GuideAction.camoOn:
      await state.camoOn();
    case GuideAction.switchRouter:
      await modeAction(context, state, 'on');
    case GuideAction.openSrunConfig:
      state.pendingComponentExpand = 'srun';
      navigate(1);
    case GuideAction.loginNow:
      await state.testSrunLogin();
    case GuideAction.enableAuto:
      await state.srunAuto(true);
    case GuideAction.openUpdate:
      state.pendingSettingsTab = 4;
      navigate(3);
  }
}

/// AP/Router 模式切换（原 overview_page.dart 私有 _modeAction，0.9.0.1 抽出供 Hero / 体检 / 模式分段条共用）。
Future<void> modeAction(BuildContext context, AppState state, String action) async {
  final s = state;
  if (s.busy || s.connecting || !s.connected) return;
  if (action == 'on') {
    final ok = await confirmDialog(
      context,
      title: '切换到 Router 模式',
      message: '将执行 grayrouter-owrt router on：\n\n· LAN 会变更为 192.168.168.1，本软件连接会断开；\n· 需在 180 秒内用 192.168.168.1 重新连上并点「确认模式」，否则自动回滚 AP；\n· 切换后可用「设置 → 自动探测路由器」找回。\n\n确认切换？',
      confirmLabel: '切换 Router',
      danger: true,
    );
    if (ok != true) return;
    await s.routerOn();
    if (context.mounted) {
      showGrBanner(context, '已下发 router on：180 秒内用 192.168.168.1 连上后点「确认模式」');
    }
  } else if (action == 'off') {
    final ok = await confirmDialog(
      context,
      title: '切回 AP 桥接模式',
      message: '将执行 grayrouter-owrt router off：LAN 恢复 192.168.60.2，本软件连接会断开，可用「自动探测路由器」找回。\n\n确认切回 AP？',
      confirmLabel: '切回 AP',
      danger: true,
    );
    if (ok != true) return;
    await s.routerOff();
    if (context.mounted) showGrBanner(context, '已切回 AP 桥接模式');
  } else {
    await s.routerConfirm();
    if (context.mounted) showGrBanner(context, '已确认网络模式（不再自动回滚）');
  }
}
