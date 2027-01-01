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
/// 0.10.0：IP 不再写死——取 capabilities.lan_ip 与切换命令返回的 new_lan_ip（拿不到才回退旧常量）；
/// 设备网络结构不支持自动切换（mode_switch=false，如 dsa/none）时不弹「IP 会变」警告，只按实际结果提示。
Future<void> modeAction(BuildContext context, AppState state, String action) async {
  final s = state;
  if (s.busy || s.connecting || !s.connected) return;
  final caps = s.caps;
  final canSwitch = caps?.modeSwitch ?? true;
  final curIp = (caps?.lanIp ?? '').trim();
  // 旧常量仅作兜底（R4AC 的 Router / AP 地址）；通用设备应以上面动态取值为准
  const fallbackRouterIp = '192.168.168.1';
  const fallbackApHint = '原 AP 地址';

  if (action == 'on') {
    if (canSwitch) {
      final ok = await confirmDialog(
        context,
        title: '切换到 Router 模式',
        message: '切换到 Router 模式后 LAN 地址会改变（当前 ${curIp.isEmpty ? fallbackApHint : curIp}），当前连接会断开。\n\n'
            '180 秒内用新地址重新连接并点「确认模式」，否则自动回滚 AP。',
        confirmLabel: '切换 Router',
        danger: true,
      );
      if (ok != true) return;
    }
    final res = await s.routerOn();
    if (!context.mounted || res == null) return;
    if (!res.switched) {
      final sw = res.switchStyle.isNotEmpty ? res.switchStyle : (caps?.switchStyle ?? '未知');
      showGrBanner(context, '当前网络结构为 $sw，未自动切换；WAN 配好即可认证（如需 router 模式请手动配置 LAN/WAN）');
      return;
    }
    final newIp = res.newLanIp.trim().isNotEmpty ? res.newLanIp.trim() : fallbackRouterIp;
    showGrBanner(context, '180 秒内用 $newIp 重连并点「确认模式」');
  } else if (action == 'off') {
    if (canSwitch) {
      final ok = await confirmDialog(
        context,
        title: '切回 AP 桥接模式',
        message: '切回 AP 后 LAN 将恢复为切换前的 AP 地址（当前为 ${curIp.isEmpty ? fallbackRouterIp : curIp}），当前连接会断开。\n\n确认切回 AP？',
        confirmLabel: '切回 AP',
        danger: true,
      );
      if (ok != true) return;
    }
    final res = await s.routerOff();
    if (!context.mounted || res == null) return;
    if (!res.switched) {
      final sw = res.switchStyle.isNotEmpty ? res.switchStyle : (caps?.switchStyle ?? '未知');
      showGrBanner(context, '当前网络结构为 $sw，未做自动切换，无需切回 AP');
      return;
    }
    final ip = res.newLanIp.trim();
    showGrBanner(context, ip.isEmpty ? '已切回 AP 桥接模式' : '已切回 AP 桥接模式（管理地址 http://$ip/）');
  } else {
    await s.routerConfirm();
    if (context.mounted) showGrBanner(context, '已确认模式。');
  }
}
