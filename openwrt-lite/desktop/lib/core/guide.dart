// 0.9.0.1：桌面端纯逻辑「状态 → 一句人话 → 下一步动作」映射（不依赖 Flutter，可单测）。
// 只做呈现层决策：所有动作仍由界面调用既有 AppState 方法完成（不改路由器端、不发新命令）。
//   · Hero 下一步闭环（H/B）：resolveHeroStep 按优先级给出唯一结论与唯一按钮。
//   · 体检 12 项（A/G）：guideForCheckItem 把路由器端脚本的 text/hint 换成桌面端一句人话，
//     并按 id/status 决定是否给唯一动作按钮；sortCheckItems / summarizeCheck 只做客户端排序与结论汇总。
import 'models.dart';

/// 下一步动作：界面据此调用既有 AppState 方法或跳页（见 ui/guide_actions.dart）。
enum GuideAction {
  none,
  connect, // state.connect()
  installBase, // state.installComponent('base')
  installAll, // state.installFromScratch()
  installSrun, // state.installComponent('srun')
  installCamo, // state.installComponent('camo')
  camoOn, // state.camoOn()
  switchRouter, // 既有确认弹窗 + state.routerOn()
  openSrunConfig, // 跳组件页并展开深澜配置（pendingComponentExpand = 'srun'）
  loginNow, // state.testSrunLogin()
  enableAuto, // state.srunAuto(true)
  openUpdate, // 跳设置 →「软件更新」页签（pendingSettingsTab = 4）
}

/// 结论色调（不含 Flutter 类型；界面映射到既有 GrTone）。
enum GuideTone { ok, warn, fail, info, neutral }

// ---------------- 首页 Hero：一行结论 + 一个下一步 ----------------

class HeroStep {
  final GuideTone tone;
  final String text;
  final GuideAction action;
  final String buttonLabel;

  const HeroStep({
    required this.tone,
    required this.text,
    this.action = GuideAction.none,
    this.buttonLabel = '',
  });

  bool get hasAction => action != GuideAction.none && buttonLabel.isNotEmpty;
}

/// 按优先级只给出第一条「卡住的地方」：
/// 未连接 → 基础组件未装 → AP 桥接 → 未装深澜组件 → 未填账号 → 未认证 → 伪装未装/未开 → 绿字正常。
HeroStep resolveHeroStep({
  required bool connected,
  required bool connecting,
  RouterState? st,
}) {
  if (!connected) {
    if (connecting) {
      return const HeroStep(
        tone: GuideTone.info,
        text: '正在连接路由器…',
      );
    }
    return const HeroStep(
      tone: GuideTone.fail,
      text: '还没连上路由器',
      action: GuideAction.connect,
      buttonLabel: '连接',
    );
  }
  if (st == null) {
    return const HeroStep(
      tone: GuideTone.warn,
      text: '路由器上还没装组件',
      action: GuideAction.installAll,
      buttonLabel: '安装',
    );
  }
  if (!st.isRouter) {
    return const HeroStep(
      tone: GuideTone.info,
      text: '现在是 AP 桥接，不做校园网认证',
      action: GuideAction.switchRouter,
      buttonLabel: '切换 Router',
    );
  }
  if (!st.srunInstalled) {
    return const HeroStep(
      tone: GuideTone.warn,
      text: '路由器上还没装深澜组件',
      action: GuideAction.installSrun,
      buttonLabel: '安装深澜组件',
    );
  }
  if (!st.srunCfgOk) {
    return const HeroStep(
      tone: GuideTone.warn,
      text: '还没填深澜账号',
      action: GuideAction.openSrunConfig,
      buttonLabel: '去填账号',
    );
  }
  if (!st.onlineYes) {
    return const HeroStep(
      tone: GuideTone.warn,
      text: '校园网未认证',
      action: GuideAction.loginNow,
      buttonLabel: '立即认证',
    );
  }
  if (!st.camoInstalled) {
    return const HeroStep(
      tone: GuideTone.warn,
      text: '已认证 · 伪装未装',
      action: GuideAction.installCamo,
      buttonLabel: '安装伪装',
    );
  }
  if (!st.camoRunning) {
    return const HeroStep(
      tone: GuideTone.warn,
      text: '已认证 · 伪装未开',
      action: GuideAction.camoOn,
      buttonLabel: '开启伪装',
    );
  }
  return const HeroStep(tone: GuideTone.ok, text: '已认证 · 正常上网');
}

// ---------------- 体检 12 项：一句人话 + 至多一个动作 ----------------

class CheckItemGuide {
  final String text;
  final GuideAction action;
  final String buttonLabel;

  const CheckItemGuide(this.text, {this.action = GuideAction.none, this.buttonLabel = ''});

  bool get hasAction => action != GuideAction.none && buttonLabel.isNotEmpty;
}

/// 按体检项 id + status 映射（status 来自路由器端 check-config，不改脚本）。
/// 不再直出路由器端 hint（含「选菜单」等旧命令行口气）；无法识别的项原样显示 text 且不给按钮。
CheckItemGuide guideForCheckItem(CheckItem item, {RouterState? st}) {
  final s = item.status;
  final t = item.text;
  switch (item.id) {
    case 'base':
      if (s == 'fail') {
        return const CheckItemGuide(
          '路由器上还没装组件，装上才能体检和认证',
          action: GuideAction.installBase,
          buttonLabel: '安装基础组件',
        );
      }
      return CheckItemGuide(t);
    case 'camo':
      if (s == 'warn') {
        return const CheckItemGuide(
          '伪装没开',
          action: GuideAction.camoOn,
          buttonLabel: '开启伪装',
        );
      }
      if (s == 'info') return const CheckItemGuide('没装伪装组件（可选，不影响校园网认证）');
      return const CheckItemGuide('伪装运行中');
    case 'srun':
      if (s == 'fail') {
        return const CheckItemGuide(
          '没装深澜认证组件',
          action: GuideAction.installSrun,
          buttonLabel: '安装深澜组件',
        );
      }
      return const CheckItemGuide('深澜认证组件已安装');
    case 'srun_account':
      if (s == 'fail') {
        if (t.contains('示例')) {
          return const CheckItemGuide(
            '门户还是示例地址，要改成学校门户',
            action: GuideAction.openSrunConfig,
            buttonLabel: '去填账号',
          );
        }
        return const CheckItemGuide(
          '深澜账号还没填完',
          action: GuideAction.openSrunConfig,
          buttonLabel: '去填账号',
        );
      }
      if (s == 'info') return const CheckItemGuide('深澜组件装好后再检查账号');
      return CheckItemGuide(t); // pass：门户 / 学号 / 运营商 / 密码已设置
    case 'mode':
      if (s == 'fail') {
        return const CheckItemGuide(
          'AP 桥接模式不能登录校园网，要用时得切 Router',
          action: GuideAction.switchRouter,
          buttonLabel: '切换到 Router',
        );
      }
      return const CheckItemGuide('当前是 Router 路由模式');
    case 'iface':
      if (s == 'fail') {
        return const CheckItemGuide('校园网网线没接好或没拿到地址，检查网线是否插在路由器原 WAN 口');
      }
      if (s == 'info') return const CheckItemGuide('当前是 AP 桥接，接口等切到 Router 后再检查');
      return CheckItemGuide(t); // pass：认证接口 wan 已取得 IPv4（…）
    case 'online':
      if (s == 'pass') return const CheckItemGuide('已在线，当前已通过校园网认证');
      if (t.contains('无法探测')) return const CheckItemGuide('接口还没有地址，暂时无法探测联网');
      final canLogin = st != null && st.isRouter && st.srunInstalled && st.srunCfgOk;
      if (canLogin) {
        return const CheckItemGuide(
          '还没登录校园网（未认证）',
          action: GuideAction.loginNow,
          buttonLabel: '立即认证',
        );
      }
      return const CheckItemGuide('还没登录校园网（未认证）');
    case 'auto':
      if (s == 'warn') {
        if (t.contains('守护进程未运行')) {
          return const CheckItemGuide(
            '自动认证开着，但后台守护没在运行',
            action: GuideAction.enableAuto,
            buttonLabel: '开启自动认证',
          );
        }
        return const CheckItemGuide(
          '自动认证没开，断线后不会自动重登',
          action: GuideAction.enableAuto,
          buttonLabel: '开启自动认证',
        );
      }
      if (s == 'pass') return const CheckItemGuide('自动认证已开启，后台守护运行中');
      return const CheckItemGuide('深澜组件装好后再检查自动认证');
    case 'version':
      if (s == 'warn') {
        if (t.contains('不一致')) {
          return const CheckItemGuide(
            '路由器端版本和安装包不一致',
            action: GuideAction.openUpdate,
            buttonLabel: '去更新',
          );
        }
        return const CheckItemGuide(
          '路由器端是旧版安装，读不到版本号',
          action: GuideAction.openUpdate,
          buttonLabel: '去更新',
        );
      }
      if (s == 'info') return const CheckItemGuide('基础组件装好后再检查版本');
      return CheckItemGuide(t); // pass：程序版本一致：v…
    default:
      // system / overlay / memory 及未来新增项：原样显示路由器端 text（不含 hint）。
      return CheckItemGuide(t);
  }
}

const Map<String, int> _statusRank = {'fail': 0, 'warn': 1, 'info': 2, 'pass': 3};

/// 逐项结果排序（G）：不足 → 警告 → 提示 → 通过；同级保持路由器返回顺序（稳定排序）。
List<CheckItem> sortCheckItems(List<CheckItem> items) {
  final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
  indexed.sort((a, b) {
    final ra = _statusRank[a.$2.status] ?? 2;
    final rb = _statusRank[b.$2.status] ?? 2;
    if (ra != rb) return ra.compareTo(rb);
    return a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// 体检汇总（G）：只给结论与数量（「N 项全部通过 · 正常」/「有 N 项需要处理」/「没有必须处理的项目」）。
/// pending = 不足项 + 带动作的警告/提示项（如未认证的「立即认证」）；无动作的提醒（存储/内存）不计入。
class CheckSummary {
  final String title;
  final String sub;
  final GuideTone tone;
  final int pending;
  final int passCount;
  final int warnCount;
  final int failCount;
  final int infoCount;
  final int total;

  const CheckSummary({
    required this.title,
    required this.sub,
    required this.tone,
    required this.pending,
    required this.passCount,
    required this.warnCount,
    required this.failCount,
    required this.infoCount,
    required this.total,
  });
}

CheckSummary summarizeCheck(CheckResult chk, {RouterState? st}) {
  var pass = 0;
  var warn = 0;
  var fail = 0;
  var info = 0;
  var pending = 0;
  for (final it in chk.items) {
    switch (it.status) {
      case 'pass':
        pass++;
      case 'warn':
        warn++;
      case 'fail':
        fail++;
      default:
        info++;
    }
    if (it.status == 'fail') {
      pending++;
    } else if (it.status != 'pass' && guideForCheckItem(it, st: st).hasAction) {
      pending++;
    }
  }
  final total = chk.items.length;
  if (pending > 0) {
    return CheckSummary(
      title: '有 $pending 项需要处理',
      sub: '从下面标出的项开始，逐项处理即可。',
      tone: fail > 0 ? GuideTone.fail : GuideTone.warn,
      pending: pending,
      passCount: pass,
      warnCount: warn,
      failCount: fail,
      infoCount: info,
      total: total,
    );
  }
  if (warn == 0 && info == 0) {
    return CheckSummary(
      title: '$total 项全部通过 · 正常',
      sub: '体检只读，不改路由器配置。',
      tone: GuideTone.ok,
      pending: pending,
      passCount: pass,
      warnCount: warn,
      failCount: fail,
      infoCount: info,
      total: total,
    );
  }
  final parts = <String>[
    if (warn > 0) '$warn 项提醒',
    if (info > 0) '$info 项提示',
  ];
  return CheckSummary(
    title: '没有必须处理的项目',
    sub: '${parts.join('、')}，看一眼即可。',
    tone: warn > 0 ? GuideTone.warn : GuideTone.info,
    pending: pending,
    passCount: pass,
    warnCount: warn,
    failCount: fail,
    infoCount: info,
    total: total,
  );
}

// ---------------- 设备已连接时长（F：设备详情显示 0.8.5 已取到的 connected 秒数） ----------------

/// 路由器端 devices --json 的 connected 字段（秒数字符串；'-' / 空 / 非法 → null）。
String? connectedDurationCn(String raw) {
  final sec = int.tryParse(raw.trim());
  if (sec == null || sec < 0) return null;
  if (sec < 60) return '$sec 秒';
  if (sec < 3600) return '${sec ~/ 60} 分钟';
  if (sec < 86400) return '${sec ~/ 3600} 小时 ${(sec % 3600) ~/ 60} 分';
  return '${sec ~/ 86400} 天 ${(sec % 86400) ~/ 3600} 小时';
}
