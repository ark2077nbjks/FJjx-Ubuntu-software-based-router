// 组件页（组件分区）：基础 / 认证 / 伪装 / 自定义 4 组卡片。
// 每个组件：状态点 + 名称 + 版本 + 一句话说明 + 细项展开（unit 状态 / 文件 / 最近操作）
// + 开启 / 关闭（二选一）/ 重装 / 卸载（危险确认）。
//
// 数据：ctl comp-list（列表）/ comp-detail（细项）；动作：ctl comp-enable/disable/reinstall/remove。
// 服务端每个写动作自带兜底（快照 → 备份 → 执行 → 校验 → 失败回滚），这里只做确认 + 结果提示。

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/ctl_client.dart';
import '../../core/models.dart';
import '../breakpoints.dart';
import '../glyphs.dart';
import '../widgets.dart';

TextStyle _cardTitle(BuildContext c) =>
    AppTextStyle.footnote.of(c, emphasized: true).copyWith(color: c.colorScheme.onSurface);

TextStyle _cap(BuildContext c) =>
    AppTextStyle.caption1.of(c).toTabular.copyWith(color: c.colorScheme.onSurfaceVariant);

String _opText(String op) => switch (op) {
      'enable' => '开启',
      'disable' => '关闭',
      'reinstall' => '重装',
      'remove' => '卸载',
      _ => op,
    };

String _stateText(String state) => switch (state) {
      'running' => '运行中',
      'stopped' => '已停止',
      'missing' => '未安装',
      'broken' => '异常',
      _ => state,
    };

GrTone _stateTone(String state) => switch (state) {
      'running' => GrTone.ok,
      'stopped' => GrTone.neutral,
      'missing' => GrTone.warn,
      'broken' => GrTone.fail,
      _ => GrTone.neutral,
    };

String _resultMsg(CtlResult? r) {
  if (r == null) return '没有响应';
  final m = r.msg.trim();
  if (m.isEmpty) return '退出码 ${r.exit}';
  return m.split('\n').first;
}

/// 关闭 / 卸载某个组件会发生什么（确认框里的影响说明）。
String _impactOf(ComponentInfo c) {
  switch (c.id) {
    case 'auth':
      return '影响：校园网认证组件关闭后，面板「立即认证」会被拒绝（联网不受影响）。';
    case 'camo':
      return '影响：伪装层停用（TTL/IPID 不再改写），联网不受影响。';
    case 'watch':
      return '影响：看门狗停止定时自检（不再自动拉起挂掉的服务），联网不受影响。';
    case 'wanfail':
      return '影响：多 WAN 自动切换停止（外网断了不会自动切到备用 WAN）。';
    case 'beacon':
      return '影响：无线信标不再定时自愈（WiFi 出问题不会自动恢复）。';
    case 'audit':
      return '影响：配置审计停止（配置改动不再留痕）。';
    case 'traffic':
      return '影响：流量统计停止（设备流量不再按小时采样）。';
    case 'sqm':
      return '影响：SQM 限速停止（重启后不再恢复限速规则）。';
    case 'opt':
      return '影响：系统优化停止（重启后不再应用优化参数）。';
    case 'band':
      return '影响：开机不再自动恢复上次无线频段。';
    case 'boot':
      return '影响：开机不再自动拉起 LAN/AP 与 TTL/伪装规则——重启后可能断网，需要手动恢复。';
    case 'limit':
      return '影响：每设备限速（tc）不再开机恢复。';
    case 'devices':
      return '影响：黑名单 / 静态租约不再开机应用。';
    case 'lan2':
      return '影响：LAN-USB 网口规则不再开机恢复。';
    case 'usbnet':
      return '影响：关闭后 udev 不再把 USB 共享网络自动上线（插手机 / USB 网卡无反应，可再开启恢复）。';
    case 'selftest':
      return '影响：自检组件没有任何实际功能（不联网），专门用来验证 开 / 关 / 重装 / 卸载 是否正常。';
    case 'core':
      return '影响：core 是面板的 ctl 遥控通道本身。关闭 / 卸载后本客户端所有操作都会超时，也没法再从面板重新开启它——只能在设备 SSH 上恢复：sudo bash /opt/grayrouter/bin/grayrouter-components.sh enable core（卸载后把 enable 换成 reinstall）。';
    default:
      return '影响：该组件将停止运行（联网一般不受影响）。';
  }
}

String _confirmMessage(ComponentInfo c, String op) {
  switch (op) {
    case 'disable':
      return '${_impactOf(c)}\n\n会先做配置快照 + 组件备份，失败自动回滚；文件保留，随时可以再「开启」。';
    case 'reinstall':
      return '重装 = 恢复该组件的文件 / unit 并重新启用 → 校验运行状态（有组件备份用备份，否则用当前文件）。\n\n会先做配置快照 + 组件备份。';
    case 'remove':
      return '卸载 = 停用 + 删除该组件的文件 / unit。会先备份到路由器 /var/lib/grayrouter/comp-backup/，之后可「重装」恢复。\n\n${_impactOf(c)}';
    default:
      return '';
  }
}

class ComponentsPage extends StatefulWidget {
  final AppState state;
  const ComponentsPage({super.key, required this.state});

  @override
  State<ComponentsPage> createState() => _ComponentsPageState();
}

class _ComponentsPageState extends State<ComponentsPage> {
  final Set<String> _expanded = {};
  final Map<String, ComponentDetail> _details = {};
  final Set<String> _loading = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.state.refreshComponents(quiet: true);
    });
  }

  Future<void> _toggleDetail(String id) async {
    if (_expanded.contains(id)) {
      setState(() => _expanded.remove(id));
      return;
    }
    setState(() => _expanded.add(id));
    await _loadDetail(id);
  }

  Future<void> _loadDetail(String id) async {
    if (_loading.contains(id)) return;
    _loading.add(id);
    final d = await widget.state.componentDetail(id);
    _loading.remove(id);
    if (!mounted) return;
    if (d != null) setState(() => _details[id] = d);
  }

  Future<void> _run(ComponentInfo c, String op) async {
    final s = widget.state;
    final coreCut = c.id == 'core' && (op == 'disable' || op == 'remove');
    if (op != 'enable') {
      final ok = await confirmDialog(
        context,
        title: '${_opText(op)} ${c.name}？',
        message: _confirmMessage(c, op),
        confirmLabel: _opText(op),
        danger: op == 'remove',
      );
      if (!ok || !mounted) return;
      if (coreCut) {
        // core = ctl 通道本体：关闭/卸载后面板就操作不了了 → 再确认一次 + 给 SSH 恢复命令
        final again = await confirmDialog(
          context,
          title: '再确认：${_opText(op)} core？',
          message: 'core 是面板的 ctl 遥控通道本身。\n${_opText(op)} 之后本客户端所有操作都会超时，只能到设备 SSH 上恢复：\n\n'
              'sudo bash /opt/grayrouter/bin/grayrouter-components.sh ${op == 'disable' ? 'enable' : 'reinstall'} core',
          confirmLabel: '我知道，继续',
          danger: true,
        );
        if (!again || !mounted) return;
      }
    }
    final r = await s.componentAction(c.id, op);
    if (!mounted) return;
    if (r != null && r.ok) {
      if (coreCut) {
        final cmd = 'sudo bash /opt/grayrouter/bin/grayrouter-components.sh ${op == 'disable' ? 'enable' : 'reinstall'} core';
        await showFloatingDialog<void>(
          context: context,
          child: Builder(
            builder: (ctx) => AlertDialog(
              title: 'core 已${_opText(op)}，面板遥控已断开',
              actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('好'))],
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('本客户端后续操作会超时。请在设备 SSH 上执行下面的命令恢复：', style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 10),
                  SelectableText(cmd, style: const TextStyle(fontSize: 13, fontFamily: 'JetBrainsMono')),
                ],
              ),
            ),
          ),
        );
      } else {
        showGrBanner(context, '${_opText(op)} ${c.name} 成功');
      }
    } else {
      showGrBanner(context, '${_opText(op)} ${c.name} 失败：${_resultMsg(r)}', error: true);
    }
    if (!coreCut && _expanded.contains(c.id)) await _loadDetail(c.id);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final comps = s.components;
    final children = <Widget>[
      const GrPageHeader(
        title: '组件管理',
        subtitle: '基础 / 认证 / 伪装 / 自定义组件的开关与卸载重装',
      ),
      const SizedBox(height: 14),
    ];

    if (s.lastError.isNotEmpty) {
      children.add(InfoBanner(s.lastError, tone: GrTone.fail, glyph: AppGlyphs.error));
      children.add(const SizedBox(height: 12));
    }
    if (s.componentsUnsupported) {
      return PageScroll(storageKey: 'scroll-components', children: [
        ...children,
        const InfoBanner(
          '当前软路由脚本包还没有组件管理（comp-list）。请先到「系统」页做「脚本更新」升级脚本包（1.53.0+），再回来。',
          tone: GrTone.warn,
          glyph: AppGlyphs.warning,
        ),
      ]);
    }

    final txn = s.compTxn;
    if (txn != null) {
      children.add(InfoBanner(
        '上次组件操作未完成：${txn.id} · ${_opText(txn.op)}（${txn.phase}，${txn.ts}）。可对该组件点「重装」从备份恢复。',
        tone: GrTone.warn,
        glyph: AppGlyphs.warning,
      ));
      children.add(const SizedBox(height: 12));
    }

    if (comps.isEmpty) {
      children.add(EmptyHint(
        glyph: AppGlyphs.puzzle,
        title: s.componentsLoaded ? '没有组件' : '正在读取组件…',
        desc: s.componentsLoaded ? '后端没有返回组件列表。' : '从软路由读取组件列表（comp-list）。',
      ));
      return PageScroll(storageKey: 'scroll-components', children: children);
    }

    final groups = <String, List<ComponentInfo>>{'base': [], 'auth': [], 'camo': [], 'custom': []};
    for (final c in comps) {
      (groups[c.group] ?? groups['custom']!).add(c);
    }

    children.add(_groupSection(
      context,
      '基础组件',
      AppGlyphs.layers,
      groups['base']!,
      '基础脚本包组件：可开启 / 关闭 / 重装，不可卸载；总控 core 由「脚本更新」维护。',
    ));
    children.add(_groupSection(context, '认证组件', AppGlyphs.key, groups['auth']!, ''));
    children.add(_groupSection(context, '伪装组件', AppGlyphs.eyeOff, groups['camo']!, ''));
    children.add(_groupSection(
      context,
      '自定义组件',
      AppGlyphs.puzzle,
      groups['custom']!,
      '自定义组件：把 <id>.json 清单放到 /etc/grayrouter/components.d/、脚本放 /opt/grayrouter/components/<id>/（root 所有）。规范见 docs/组件清单规范.md',
    ));
    return PageScroll(storageKey: 'scroll-components', children: children);
  }

  Widget _groupSection(BuildContext context, String title, Glyph glyph, List<ComponentInfo> items, String hint) {
    if (items.isEmpty) {
      if (hint.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(title, glyph: glyph),
            Text(hint, style: _cap(context)),
            const SizedBox(height: 6),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title, glyph: glyph, trailing: Text('${items.length}', style: _cap(context))),
          if (hint.isNotEmpty) Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(hint, style: _cap(context)),
          ),
          LayoutBuilder(
            builder: (context, c) {
              final cards = [
                for (final it in items)
                  _CompCard(
                    state: widget.state,
                    info: it,
                    expanded: _expanded.contains(it.id),
                    detail: _details[it.id],
                    onExpand: () => _toggleDetail(it.id),
                    onAction: (op) => _run(it, op),
                  ),
              ];
              if (c.maxWidth < GrBreakpoints.wideTwoColumn) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final w in cards) Padding(padding: const EdgeInsets.only(bottom: 10), child: w)],
                );
              }
              final w = (c.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [for (final card in cards) SizedBox(width: w, child: card)],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CompCard extends StatelessWidget {
  final AppState state;
  final ComponentInfo info;
  final bool expanded;
  final ComponentDetail? detail;
  final VoidCallback onExpand;
  final void Function(String op) onAction;

  const _CompCard({
    required this.state,
    required this.info,
    required this.expanded,
    this.detail,
    required this.onExpand,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final c = info;
    final busy = state.busy || state.connecting;
    final running = c.state == 'running';
    final missing = c.state == 'missing';

    final btns = <Widget>[];
    if (c.canDo('dis') && running) {
      btns.add(_tbtn(AppGlyphs.block, '关闭', busy, () => onAction('disable')));
    }
    if (c.canDo('en') && !running && !missing) {
      btns.add(_tbtn(AppGlyphs.check, '开启', busy, () => onAction('enable')));
    }
    if (c.canDo('re')) {
      btns.add(_tbtn(AppGlyphs.sync, '重装', busy, () => onAction('reinstall')));
    }
    if (c.canDo('rm')) {
      btns.add(TextButton.icon(
        onPressed: busy ? null : () => onAction('remove'),
        style: ButtonStyle.from(foregroundColor: cs.destructive),
        icon: GlyphIcon(AppGlyphs.delete, size: 15),
        label: const Text('卸载'),
      ));
    }

    return GrCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 8,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: ShapeDecoration(color: grToneFg(context, _stateTone(c.state)), shape: AppShape.circle),
              ),
              Expanded(
                child: Tooltip(message: c.name, child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _cardTitle(context))),
              ),
              if (c.ver.isNotEmpty && c.ver != '-') Text('v${c.ver}', style: _cap(context)),
              StatusPill(_stateText(c.state), tone: _stateTone(c.state)),
            ],
          ),
          const SizedBox(height: 6),
          Text(c.desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: _cap(context)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: onExpand,
                style: ButtonStyle.from(foregroundColor: cs.onSurfaceVariant),
                icon: GlyphIcon(expanded ? AppGlyphs.chevronUp : AppGlyphs.chevronDown, size: 15),
                label: Text(expanded ? '收起' : '细项'),
              ),
              ...btns,
            ],
          ),
          if (expanded) _detailView(context),
        ],
      ),
    );
  }

  Widget _tbtn(Glyph glyph, String label, bool busy, VoidCallback cb) {
    return TonalButtonTheme(
      size: TonalButtonSize.compact,
      child: TonalButton(
        size: TonalButtonSize.compact,
        glyph: glyph,
        label: label,
        onPressed: busy ? null : cb,
      ),
    );
  }

  Widget _detailView(BuildContext context) {
    final tk = GrTokens.of(context);
    final d = detail;
    if (d == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Text('读取细项中…', style: _cap(context)),
      );
    }
    final lines = <Widget>[];
    for (final u in d.units) {
      lines.add(Row(
        spacing: 6,
        children: [
          GlyphIcon(
            u.isActive ? AppGlyphs.checkCircle : AppGlyphs.removeCircle,
            size: 13,
            color: u.isActive ? tk.ok : tk.outline,
          ),
          Expanded(
            child: Tooltip(message: u.name, child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _cap(context).copyWith(color: tk.textPrimary))),
          ),
          Text('${u.active} · ${u.enabled}', style: _cap(context)),
        ],
      ));
    }
    for (final f in d.files) {
      lines.add(Row(
        spacing: 6,
        children: [
          GlyphIcon(f.ok ? AppGlyphs.check : AppGlyphs.close, size: 13, color: f.ok ? tk.ok : tk.fail),
          Expanded(child: Tooltip(message: f.path, child: Text(f.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: _cap(context)))),
          if (!f.ok) Text('缺失', style: _cap(context).copyWith(color: tk.fail)),
        ],
      ));
    }
    if (d.manifest.isNotEmpty) lines.add(Text('清单：${d.manifest}', style: _cap(context)));
    if (d.last.isNotEmpty) lines.add(Text('最近：${d.last}', style: _cap(context)));
    if (lines.isEmpty) lines.add(Text('没有细项数据', style: _cap(context)));

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: GrInset(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 5, children: lines),
      ),
    );
  }
}
