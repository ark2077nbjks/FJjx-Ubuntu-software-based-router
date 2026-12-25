// 0.9.0.1 判定表真值表测试（纯 Dart，不依赖网络/Flutter 界面）：
//   · Hero 下一步 resolveHeroStep：按优先级只给唯一结论 + 唯一动作（B/H）
//   · 体检 12 项 guideForCheckItem：id + status + text 特征 → 一句人话 + 至多一个动作（A/G）
//   · sortCheckItems：不足 → 警告 → 提示 → 通过，同级稳定（G）
//   · summarizeCheck：结论式汇总，pending 计数（G）
//   · connectedDurationCn：设备已连接时长中文格式化（F）
import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/guide.dart';
import 'package:grayrouter_desk/core/models.dart';

Map<String, dynamic> _routerJson([Map<String, dynamic> over = const {}]) => {
      'base': 'on',
      'camo': 'on',
      'camo_run': 'on',
      'srun': 'on',
      'srun_cfg': 'ok',
      'srun_auto': 'on',
      'watch': 'on',
      'mode': 'router',
      'iface': 'wan',
      'has_ipv4': 'yes',
      'online': 'yes',
      'ver': '1.56.0',
      'verify': 'ok',
      ...over,
    };

RouterState _st([Map<String, dynamic> over = const {}]) => RouterState.fromJson(_routerJson(over));

CheckItem _ci(String id, String status, {String text = '', String hint = ''}) =>
    CheckItem(id: id, name: id, status: status, text: text, hint: hint);

CheckResult _chk(List<CheckItem> items) {
  var pass = 0, warn = 0, fail = 0, info = 0;
  for (final it in items) {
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
  }
  return CheckResult(
    ok: fail == 0,
    ver: '1.56.0',
    expect: '1.56.0',
    pass: pass,
    warn: warn,
    fail: fail,
    info: info,
    items: items,
  );
}

void main() {
  group('Hero 下一步真值表（resolveHeroStep）', () {
    test('未连接且不在连接中：给出「连接」动作', () {
      final step = resolveHeroStep(connected: false, connecting: false, st: null);
      expect(step.tone, GuideTone.fail);
      expect(step.text, '还没连上路由器');
      expect(step.action, GuideAction.connect);
      expect(step.buttonLabel, '连接');
      expect(step.hasAction, isTrue);
    });

    test('正在连接：只给提示，不给按钮（避免重复触发连接）', () {
      final step = resolveHeroStep(connected: false, connecting: true, st: null);
      expect(step.tone, GuideTone.info);
      expect(step.text, '正在连接路由器…');
      expect(step.action, GuideAction.none);
      expect(step.hasAction, isFalse);
    });

    test('已连接但未装基础组件：给出「安装」（一键安装全套）', () {
      final step = resolveHeroStep(connected: true, connecting: false, st: null);
      expect(step.tone, GuideTone.warn);
      expect(step.text, '路由器上还没装组件');
      expect(step.action, GuideAction.installAll);
      expect(step.buttonLabel, '安装');
    });

    test('AP 桥接优先于组件检查（AP 下不做校园网认证）', () {
      final step = resolveHeroStep(
        connected: true,
        connecting: false,
        st: _st({'mode': 'ap', 'srun': 'off', 'srun_cfg': 'no', 'online': 'no'}),
      );
      expect(step.tone, GuideTone.info);
      expect(step.text, '现在是 AP 桥接，不做校园网认证');
      expect(step.action, GuideAction.switchRouter);
      expect(step.buttonLabel, '切换 Router');
    });

    test('Router 但未装深澜组件：安装深澜组件（即使伪装也没装，先装深澜）', () {
      final step = resolveHeroStep(
        connected: true,
        connecting: false,
        st: _st({'srun': 'off', 'srun_cfg': 'no', 'camo': 'off', 'camo_run': 'off', 'online': 'no'}),
      );
      expect(step.tone, GuideTone.warn);
      expect(step.text, '路由器上还没装深澜组件');
      expect(step.action, GuideAction.installSrun);
      expect(step.buttonLabel, '安装深澜组件');
    });

    test('未填深澜账号优先于未认证：去填账号', () {
      final step = resolveHeroStep(
        connected: true,
        connecting: false,
        st: _st({'srun_cfg': 'no', 'online': 'no'}),
      );
      expect(step.tone, GuideTone.warn);
      expect(step.text, '还没填深澜账号');
      expect(step.action, GuideAction.openSrunConfig);
      expect(step.buttonLabel, '去填账号');
    });

    test('账号已填、未认证：立即认证', () {
      final step = resolveHeroStep(
        connected: true,
        connecting: false,
        st: _st({'online': 'no'}),
      );
      expect(step.tone, GuideTone.warn);
      expect(step.text, '校园网未认证');
      expect(step.action, GuideAction.loginNow);
      expect(step.buttonLabel, '立即认证');
    });

    test('已认证但伪装未装：安装伪装（不提示开启）', () {
      final step = resolveHeroStep(
        connected: true,
        connecting: false,
        st: _st({'camo': 'off', 'camo_run': 'off'}),
      );
      expect(step.tone, GuideTone.warn);
      expect(step.text, '已认证 · 伪装未装');
      expect(step.action, GuideAction.installCamo);
      expect(step.buttonLabel, '安装伪装');
    });

    test('已认证、伪装已装但未开：开启伪装', () {
      final step = resolveHeroStep(
        connected: true,
        connecting: false,
        st: _st({'camo': 'on', 'camo_run': 'off'}),
      );
      expect(step.tone, GuideTone.warn);
      expect(step.text, '已认证 · 伪装未开');
      expect(step.action, GuideAction.camoOn);
      expect(step.buttonLabel, '开启伪装');
    });

    test('全部正常：绿字结论、无按钮', () {
      final step = resolveHeroStep(connected: true, connecting: false, st: _st());
      expect(step.tone, GuideTone.ok);
      expect(step.text, '已认证 · 正常上网');
      expect(step.action, GuideAction.none);
      expect(step.hasAction, isFalse);
    });

    test('优先级总表：沿优先级链逐项放行（后一步只有在前面都满足时才出现）', () {
      // st==null → installAll；AP → switchRouter；未装深澜 → installSrun；
      // 未填账号 → openSrunConfig；未认证 → loginNow；伪装未装 → installCamo；伪装未开 → camoOn；否则 ok。
      final scenarios = <Map<String, dynamic>, GuideAction>{
        {'mode': 'ap'}: GuideAction.switchRouter,
        {'srun': 'off', 'srun_cfg': 'no', 'online': 'no'}: GuideAction.installSrun,
        {'srun_cfg': 'no', 'online': 'no'}: GuideAction.openSrunConfig,
        {'online': 'no', 'camo': 'off', 'camo_run': 'off'}: GuideAction.loginNow,
        {'camo': 'off', 'camo_run': 'off'}: GuideAction.installCamo,
        {'camo_run': 'off'}: GuideAction.camoOn,
        {}: GuideAction.none,
      };
      for (final e in scenarios.entries) {
        final step = resolveHeroStep(connected: true, connecting: false, st: _st(e.key));
        expect(step.action, e.value, reason: '场景 ${e.key}');
        if (e.value != GuideAction.none) {
          expect(step.buttonLabel.isNotEmpty, isTrue, reason: '场景 ${e.key} 应有按钮文案');
        }
      }
    });
  });

  group('体检项映射真值表（guideForCheckItem）', () {
    void expectGuide(
      String id,
      String status, {
      String raw = '',
      required String text,
      GuideAction action = GuideAction.none,
      String label = '',
      RouterState? st,
    }) {
      final item = _ci(id, status, text: raw, hint: '选菜单 9 体检 --json');
      final g = guideForCheckItem(item, st: st);
      expect(g.text, text, reason: '$id/$status');
      expect(g.action, action, reason: '$id/$status');
      expect(g.buttonLabel, label, reason: '$id/$status');
      if (action == GuideAction.none) {
        expect(g.hasAction, isFalse, reason: '$id/$status');
      } else {
        expect(g.hasAction, isTrue, reason: '$id/$status');
      }
      // 任何项的映射文案都不应直出路由器端 hint 里的 CLI 字眼。
      expect(g.text.contains('选菜单'), isFalse, reason: '$id/$status');
      expect(g.text.contains('--json'), isFalse, reason: '$id/$status');
      expect(g.text.contains('check-config'), isFalse, reason: '$id/$status');
    }

    test('基础组件（base）', () {
      expectGuide('base', 'fail', text: '路由器上还没装组件，装上才能体检和认证',
          action: GuideAction.installBase, label: '安装基础组件');
      expectGuide('base', 'pass', raw: '基础组件已安装 v1.56.0', text: '基础组件已安装 v1.56.0');
    });

    test('伪装（camo）三态', () {
      expectGuide('camo', 'warn', raw: '伪装已安装但未开启', text: '伪装没开',
          action: GuideAction.camoOn, label: '开启伪装');
      expectGuide('camo', 'info', raw: '未安装伪装组件', text: '没装伪装组件（可选，不影响校园网认证）');
      expectGuide('camo', 'pass', raw: '伪装层运行中', text: '伪装运行中');
    });

    test('深澜组件（srun）', () {
      expectGuide('srun', 'fail', raw: '未安装深澜组件', text: '没装深澜认证组件',
          action: GuideAction.installSrun, label: '安装深澜组件');
      expectGuide('srun', 'pass', raw: '深澜组件已安装', text: '深澜认证组件已安装');
    });

    test('深澜账号（srun_account）：示例地址与未填完都指向深澜配置', () {
      expectGuide('srun_account', 'info', raw: '组件未安装，未检查', text: '深澜组件装好后再检查账号');
      expectGuide('srun_account', 'fail', raw: '门户是示例地址 www.msftconnecttest.com',
          text: '门户还是示例地址，要改成学校门户',
          action: GuideAction.openSrunConfig, label: '去填账号');
      expectGuide('srun_account', 'fail', raw: '未配置学号 / 密码', text: '深澜账号还没填完',
          action: GuideAction.openSrunConfig, label: '去填账号');
      expectGuide('srun_account', 'pass', raw: '门户 portal.x.edu.cn · 学号 20230001 · 运营商 校园网',
          text: '门户 portal.x.edu.cn · 学号 20230001 · 运营商 校园网');
    });

    test('路由模式（mode）', () {
      expectGuide('mode', 'fail', raw: '当前为 AP 桥接', text: 'AP 桥接模式不能登录校园网，要用时得切 Router',
          action: GuideAction.switchRouter, label: '切换到 Router');
      expectGuide('mode', 'pass', raw: '当前为 router 模式', text: '当前是 Router 路由模式');
    });

    test('接口（iface）：fail 只给一句说明、无按钮', () {
      expectGuide('iface', 'fail', raw: '认证接口 wan 未取得 IPv4',
          text: '校园网网线没接好或没拿到地址，检查网线是否插在路由器原 WAN 口');
      expectGuide('iface', 'info', raw: 'AP 模式，跳过接口检查', text: '当前是 AP 桥接，接口等切到 Router 后再检查');
      expectGuide('iface', 'pass', raw: '认证接口 wan 已取得 IPv4（10.0.0.2）', text: '认证接口 wan 已取得 IPv4（10.0.0.2）');
    });

    test('联网（online）：只有 Router + 深澜已装 + 账号已填时才给「立即认证」', () {
      expectGuide('online', 'pass', raw: '联网探测成功', text: '已在线，当前已通过校园网认证');
      expectGuide('online', 'info', raw: '接口无 IPv4，无法探测联网', text: '接口还没有地址，暂时无法探测联网');
      // 可登录条件满足
      expectGuide('online', 'info', raw: '尚未在线', text: '还没登录校园网（未认证）',
          action: GuideAction.loginNow, label: '立即认证', st: _st({'online': 'no'}));
      // 条件不满足：仅文案，无按钮
      expectGuide('online', 'info', raw: '尚未在线', text: '还没登录校园网（未认证）',
          st: _st({'mode': 'ap', 'online': 'no'}));
      expectGuide('online', 'info', raw: '尚未在线', text: '还没登录校园网（未认证）',
          st: _st({'srun': 'off', 'srun_cfg': 'no', 'online': 'no'}));
      expectGuide('online', 'info', raw: '尚未在线', text: '还没登录校园网（未认证）',
          st: _st({'srun_cfg': 'no', 'online': 'no'}));
      expectGuide('online', 'info', raw: '尚未在线', text: '还没登录校园网（未认证）');
    });

    test('自动认证（auto）', () {
      expectGuide('auto', 'warn', raw: '自动认证已开启，但守护进程未运行',
          text: '自动认证开着，但后台守护没在运行',
          action: GuideAction.enableAuto, label: '开启自动认证');
      expectGuide('auto', 'warn', raw: '自动认证未开启', text: '自动认证没开，断线后不会自动重登',
          action: GuideAction.enableAuto, label: '开启自动认证');
      expectGuide('auto', 'pass', raw: '自动认证已开启，守护进程运行中', text: '自动认证已开启，后台守护运行中');
      expectGuide('auto', 'info', raw: '深澜组件未安装，未检查', text: '深澜组件装好后再检查自动认证');
    });

    test('版本（version）：警告指向软件更新', () {
      expectGuide('version', 'warn', raw: '路由器端版本与安装包不一致', text: '路由器端版本和安装包不一致',
          action: GuideAction.openUpdate, label: '去更新');
      expectGuide('version', 'warn', raw: '路由器端未记录版本号（旧版安装）', text: '路由器端是旧版安装，读不到版本号',
          action: GuideAction.openUpdate, label: '去更新');
      expectGuide('version', 'info', raw: '基础组件未安装，未检查', text: '基础组件装好后再检查版本');
      expectGuide('version', 'pass', raw: '程序版本一致：v1.56.0', text: '程序版本一致：v1.56.0');
    });

    test('系统 / 存储 / 内存 / 未知项：原样显示 text、不给按钮、不使用 hint', () {
      expectGuide('system', 'pass', raw: '系统为 OpenWrt 25.12.6', text: '系统为 OpenWrt 25.12.6');
      expectGuide('overlay', 'warn', raw: 'overlay 剩余空间 12%', text: 'overlay 剩余空间 12%');
      expectGuide('memory', 'warn', raw: '内存紧张：剩余 9 MB', text: '内存紧张：剩余 9 MB');
      expectGuide('future_item', 'fail', raw: '未来新增项', text: '未来新增项');
    });
  });

  group('体检排序（sortCheckItems）', () {
    test('不足 → 警告 → 提示 → 通过，同级保持原顺序（稳定），且不修改入参', () {
      final input = [
        _ci('p1', 'pass', text: 'p1'),
        _ci('w1', 'warn', text: 'w1'),
        _ci('i1', 'info', text: 'i1'),
        _ci('f1', 'fail', text: 'f1'),
        _ci('w2', 'warn', text: 'w2'),
        _ci('f2', 'fail', text: 'f2'),
        _ci('p2', 'pass', text: 'p2'),
      ];
      final snapshot = input.map((e) => e.text).toList();
      final sorted = sortCheckItems(input);
      expect(sorted.map((e) => e.text).toList(), ['f1', 'f2', 'w1', 'w2', 'i1', 'p1', 'p2']);
      expect(input.map((e) => e.text).toList(), snapshot, reason: '不修改原列表顺序');
    });

    test('未知 status 归入「提示」档（不丢项）', () {
      final sorted = sortCheckItems([
        _ci('a', 'pass'),
        _ci('b', 'weird'),
        _ci('c', 'fail'),
      ]);
      expect(sorted.map((e) => e.id).toList(), ['c', 'b', 'a']);
    });
  });

  group('体检汇总（summarizeCheck）', () {
    test('全部通过', () {
      final items = [for (var i = 0; i < 12; i++) _ci('ok$i', 'pass', text: '通过')];
      final s = summarizeCheck(_chk(items));
      expect(s.title, '12 项全部通过 · 正常');
      expect(s.sub, '体检只读，不改路由器配置。');
      expect(s.tone, GuideTone.ok);
      expect(s.pending, 0);
      expect(s.passCount, 12);
      expect(s.total, 12);
    });

    test('存在不足项：按「需要处理」汇总，色调 fail', () {
      final s = summarizeCheck(_chk([
        _ci('base', 'fail', text: '未安装'),
        _ci('mode', 'pass', text: 'router'),
        _ci('system', 'pass', text: 'ok'),
      ]));
      expect(s.title, '有 1 项需要处理');
      expect(s.sub, '从下面标出的项开始，逐项处理即可。');
      expect(s.tone, GuideTone.fail);
      expect(s.pending, 1);
      expect(s.failCount, 1);
      expect(s.passCount, 2);
      expect(s.total, 3);
    });

    test('不足 + 带动作的警告都计入「需要处理」', () {
      final s = summarizeCheck(_chk([
        _ci('base', 'fail', text: '未安装'),
        _ci('camo', 'warn', text: '未开启'),
        _ci('system', 'pass', text: 'ok'),
      ]));
      expect(s.title, '有 2 项需要处理');
      expect(s.tone, GuideTone.fail);
      expect(s.pending, 2);
    });

    test('仅带动作的警告（伪装未开）：计入需要处理，色调 warn', () {
      final s = summarizeCheck(_chk([
        _ci('camo', 'warn', text: '未开启'),
        _ci('system', 'pass', text: 'ok'),
      ]));
      expect(s.title, '有 1 项需要处理');
      expect(s.tone, GuideTone.warn);
      expect(s.pending, 1);
    });

    test('带动作的提示（未认证 + 可登录条件）：计入需要处理', () {
      final s = summarizeCheck(
        _chk([
          _ci('online', 'info', text: '尚未在线'),
          _ci('mode', 'pass', text: 'router'),
        ]),
        st: _st({'online': 'no'}),
      );
      expect(s.title, '有 1 项需要处理');
      expect(s.tone, GuideTone.warn);
      expect(s.pending, 1);
    });

    test('未认证但不可登录（AP 模式）：不计入需要处理', () {
      final s = summarizeCheck(
        _chk([
          _ci('online', 'info', text: '尚未在线'),
          _ci('mode', 'pass', text: 'router'),
        ]),
        st: _st({'mode': 'ap', 'online': 'no'}),
      );
      expect(s.title, '没有必须处理的项目');
      expect(s.sub, '1 项提示，看一眼即可。');
      expect(s.tone, GuideTone.info);
      expect(s.pending, 0);
    });

    test('只有无动作的提醒（存储/内存）：不算必须处理，结论为「没有必须处理的项目」', () {
      final s = summarizeCheck(_chk([
        _ci('system', 'pass', text: 'ok'),
        _ci('overlay', 'warn', text: 'overlay 剩余 12%'),
        _ci('memory', 'warn', text: '内存紧张'),
      ]));
      expect(s.title, '没有必须处理的项目');
      expect(s.sub, '2 项提醒，看一眼即可。');
      expect(s.tone, GuideTone.warn);
      expect(s.pending, 0);
      expect(s.warnCount, 2);
    });

    test('只有无动作的提示（可选伪装未装）', () {
      final s = summarizeCheck(_chk([
        _ci('system', 'pass', text: 'ok'),
        _ci('camo', 'info', text: '未安装'),
      ]));
      expect(s.title, '没有必须处理的项目');
      expect(s.sub, '1 项提示，看一眼即可。');
      expect(s.tone, GuideTone.info);
      expect(s.pending, 0);
      expect(s.infoCount, 1);
    });

    test('提醒与提示并存：文案两者都列出', () {
      final s = summarizeCheck(_chk([
        _ci('system', 'pass', text: 'ok'),
        _ci('overlay', 'warn', text: '空间低'),
        _ci('camo', 'info', text: '未安装'),
      ]));
      expect(s.title, '没有必须处理的项目');
      expect(s.sub, '1 项提醒、1 项提示，看一眼即可。');
      expect(s.tone, GuideTone.warn);
    });
  });

  group('设备已连接时长（connectedDurationCn）', () {
    test('非法 / 空 / 负数返回 null', () {
      expect(connectedDurationCn(''), isNull);
      expect(connectedDurationCn('-'), isNull);
      expect(connectedDurationCn('abc'), isNull);
      expect(connectedDurationCn('-5'), isNull);
    });

    test('秒 / 分 / 小时 / 天的中文格式', () {
      expect(connectedDurationCn('0'), '0 秒');
      expect(connectedDurationCn('45'), '45 秒');
      expect(connectedDurationCn('125'), '2 分钟');
      expect(connectedDurationCn('3725'), '1 小时 2 分');
      expect(connectedDurationCn('90061'), '1 天 1 小时');
      expect(connectedDurationCn(' 3600 '), '1 小时 0 分');
    });
  });
}
