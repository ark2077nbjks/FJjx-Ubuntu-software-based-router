// 组件页 0.7.2：基础 / 伪装 / 深澜三个组件的统一管理中心 ——
// 安装、修复、卸载、开关与详细配置（伪装/深澜不再单独一页）全部在这里，
// 另有配置导出/导入（含深澜账号，明文，提示妥善保管）。
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';
import 'camo_config.dart';
import 'srun_config.dart';

class ComponentsPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const ComponentsPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return const PageScroll(
        children: [
          EmptyHint(
            glyph: AppGlyphs.wifiOff,
            title: '尚未连接路由器',
            desc: '连接成功后才会显示组件列表，请先到「设置」完成连接。',
          ),
        ],
      );
    }
    if (state.state == null) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: AppGlyphs.cloudDownload,
            title: '基础组件未安装',
            desc: '路由器上还没有 OpenWrt Lite 基础组件，先到「仪表盘」点「上传安装包并安装」。',
            action: FilledButton(
              onPressed: () => onNavigate(0),
              child: const Text('去仪表盘安装'),
            ),
          ),
        ],
      );
    }
    final list = state.components;
    // 0.9.0.1：一次性深链请求（如首页/体检的「去填账号」）——目标组件首次构建时自动展开详细配置，
    // 读完即清空，之后再次进入组件页恢复默认折叠。
    final wantExpand = state.pendingComponentExpand;
    if (wantExpand != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (state.pendingComponentExpand == wantExpand) state.pendingComponentExpand = null;
      });
    }
    return PageScroll(
      children: [
        const InfoBanner(
          '伪装与深澜已并入本页：安装 / 卸载 / 开关 / 修复 / 详细配置都在对应组件卡里完成。'
          '安装、修复时会把内置安装包上传到路由器 /tmp 临时目录，完成后自动清理；卸载某个组件不会影响其它组件与账号配置。',
          tone: GrTone.info,
          glyph: AppGlyphs.info,
        ),
        const SizedBox(height: 14),
        if (list.isEmpty)
          const EmptyHint(
            glyph: AppGlyphs.puzzle,
            title: '没有组件信息',
            desc: '路由器端未返回组件表（可能是旧版后端），请先到「更新」页升级。',
          )
        else
          for (final c in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _ComponentCard(
                state: state,
                c: c,
                onNavigate: onNavigate,
                initiallyExpanded: wantExpand == c.id,
              ),
            ),
        const SizedBox(height: 2),
        _MaintenanceCard(state: state),
      ],
    );
  }
}

class _IdChip extends StatelessWidget {
  final String text;
  const _IdChip(this.text);

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: ShapeDecoration(color: SurfaceLevel.inset.colorOf(cs), shape: AppShape.sm),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontFamilyFallback: const ['Consolas', 'Courier New'],
          fontSize: 11.5,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ComponentCard extends StatefulWidget {
  final AppState state;
  final ComponentInfo c;
  final void Function(int index) onNavigate;
  final bool initiallyExpanded;

  const _ComponentCard({
    required this.state,
    required this.c,
    required this.onNavigate,
    this.initiallyExpanded = false,
  });

  @override
  State<_ComponentCard> createState() => _ComponentCardState();
}

class _ComponentCardState extends State<_ComponentCard> {
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  AppState get state => widget.state;
  ComponentInfo get c => widget.c;

  Glyph get _glyph {
    switch (c.id) {
      case 'base':
        return AppGlyphs.memory;
      case 'camo':
        return AppGlyphs.vpn;
      case 'srun':
        return AppGlyphs.wifi;
      default:
        return AppGlyphs.puzzle;
    }
  }

  GrTone _tone(BuildContext context) {
    switch (c.id) {
      case 'camo':
        return c.installed && c.running ? GrTone.ok : (c.installed ? GrTone.warn : GrTone.neutral);
      case 'srun':
        return c.installed ? (c.running ? GrTone.ok : GrTone.info) : GrTone.neutral;
      default:
        return GrTone.info;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tone = _tone(context);
    final blocked = state.busy || !c.supported;
    final st = state.state!;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GrIconBox(_glyph, grToneFg(context, tone), size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          c.name,
                          style: AppTextStyle.title3
                              .of(context, emphasized: true)
                              .copyWith(color: cs.onSurface),
                        ),
                        _IdChip(c.id),
                        if (c.installed)
                          StatusPill('已安装', tone: GrTone.ok, glyph: AppGlyphs.check)
                        else
                          StatusPill('未安装', tone: GrTone.neutral),
                        if (c.installed) _runningPill(context),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      c.desc,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        GlyphIcon(AppGlyphs.layers, size: 14, color: cs.outline),
                        const SizedBox(width: 5),
                        Text(
                          '安装约需 ${formatKb(c.needKb)} 空间${c.id == 'base' ? ' · 程序版本 v${state.state?.ver ?? '?'}' : ''}',
                          style: AppTextStyle.caption1.of(context).copyWith(color: cs.outline),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!c.supported) ...[
            const SizedBox(height: 12),
            InfoBanner(
              '当前设备不支持：${c.reason.isEmpty ? '不满足该组件的运行条件' : c.reason}。基础组件及体检、更新等通用功能仍可正常使用。',
              tone: GrTone.warn,
              glyph: AppGlyphs.block,
            ),
          ],
          const SizedBox(height: 14),
          TonalButtonTheme(
            size: TonalButtonSize.section,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _actions(context, blocked),
            ),
          ),
          // 0.7.7：详细配置默认折叠（chevron + AnimatedSize 展开），节省页面空间；
          // 基础卡展开显示 4 项功能说明，伪装/深澜展开各自的完整配置。
          if (c.installed && c.supported &&
              (c.id == 'base' || c.id == 'camo' || c.id == 'srun')) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    GlyphIcon(
                      _expanded ? AppGlyphs.chevronUp : AppGlyphs.chevronDown,
                      size: 15,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _expanded ? '收起详细配置' : '展开详细配置与说明',
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Easing.standard,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (c.id == 'base') _BaseInfoSection(state: state, st: st),
                          if (c.id == 'camo') CamoConfigSection(state: state),
                          if (c.id == 'srun') SrunConfigSection(state: state),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ],
      ),
    );
  }

  Widget _runningPill(BuildContext context) {
    if (c.id == 'camo') {
      return c.running
          ? StatusPill('运行中', tone: GrTone.ok)
          : StatusPill('未开启', tone: GrTone.warn);
    }
    if (c.id == 'srun') {
      return c.running
          ? StatusPill('守护运行中', tone: GrTone.ok)
          : StatusPill('未开启自动认证', tone: GrTone.neutral);
    }
    return StatusPill('程序 v${state.state?.ver ?? '?'}', tone: GrTone.info);
  }

  Widget _destructive(BuildContext context, Glyph glyph, String label, VoidCallback? onPressed) {
    final cs = context.colorScheme;
    return TextButton.icon(
      onPressed: onPressed,
      style: ButtonStyle.from(
        foregroundColor: cs.destructive,
        minimumSize: Size(64, TonalButtonSize.section.button),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      icon: GlyphIcon(glyph, size: 18),
      label: Text(label),
    );
  }

  List<Widget> _actions(BuildContext context, bool blocked) {
    final busy = state.busy;
    switch (c.id) {
      case 'base':
        return [
          FilledButton.icon(
            onPressed: blocked ? null : () => state.installComponent('base'),
            icon: GlyphIcon(AppGlyphs.wrench, size: 18),
            label: const Text('重装基础组件（保留配置）'),
          ),
        ];
      case 'camo':
        if (!c.installed) {
          return [
            FilledButton.icon(
              onPressed: blocked ? null : () => state.installComponent('camo'),
              icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
              label: const Text('安装伪装组件'),
            ),
          ];
        }
        return [
          TonalButton(
            size: TonalButtonSize.section,
            glyph: AppGlyphs.wrench,
            label: '修复安装',
            onPressed: busy ? null : () => state.installComponent('camo'),
          ),
          _destructive(context, AppGlyphs.delete, '卸载', busy ? null : () => _removeCamo(context)),
        ];
      case 'srun':
        if (!c.installed) {
          return [
            FilledButton.icon(
              onPressed: blocked ? null : () => state.installComponent('srun'),
              icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
              label: const Text('安装深澜认证组件'),
            ),
          ];
        }
        return [
          TonalButton(
            size: TonalButtonSize.section,
            glyph: AppGlyphs.wrench,
            label: '修复安装',
            onPressed: busy ? null : () => state.installComponent('srun'),
          ),
          _destructive(context, AppGlyphs.delete, '卸载', busy ? null : () => _removeSrun(context)),
        ];
      default:
        return const <Widget>[];
    }
  }

  Future<void> _removeCamo(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: '卸载伪装组件',
      message: '将移除 UA2F 程序、服务、配置及 4 张伪装 nft 表，并恢复 NTP 服务开关。\n\n基础组件与深澜认证组件保留，srun 账号配置不受影响。',
      confirmLabel: '卸载',
      danger: true,
    );
    if (ok) await state.removeComponent('camo');
  }

  Future<void> _removeSrun(BuildContext context) async {
    final choice = await showFloatingDialog<String>(
      context: context,
      child: Builder(
        builder: (ctx) => AlertDialog(
          title: '卸载深澜认证组件',
          destructive: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('keep'),
              child: const Text('仅卸载（保留账号）'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('purge'),
              child: const Text('卸载并删除账号'),
            ),
          ],
          child: const Text(
            '将移除 bitsrun 程序、值守服务与运行时日志，并关闭自动认证。\n\n账号配置 /etc/grayrouter-owrt/srun.yaml 默认保留，重装组件后可直接使用；如不再使用，可选择一并删除。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14),
          ),
        ),
      ),
    );
    if (choice == null) return;
    await state.removeComponent('srun', purge: choice == 'purge');
  }
}

/// 基础组件功能说明（0.7.7：基础卡展开内容，逐项标明是什么、干什么）。
class _BaseInfoSection extends StatelessWidget {
  final AppState state;
  final RouterState st;

  const _BaseInfoSection({required this.state, required this.st});

  static const List<(String, String)> _items = [
    ('grayrouter-owrt 总控脚本', '所有功能命令的入口：状态、伪装、深澜、体检、更新、导出导入都由它执行'),
    ('开机规则服务', '开机自动恢复伪装规则与深澜自动认证守护（procd 服务）'),
    ('ua2f 程序', '明文 HTTP User-Agent 改写引擎（伪装核心二进制，GPL-3.0 上游）'),
    ('/etc/grayrouter-owrt 配置', 'config 总配置、伪装开关标志、NTP 备份、深澜账号模板与 manifest 校验清单'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, item) in _items.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(color: cs.success, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$1,
                      style: AppTextStyle.footnote
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    Text(
                      item.$2,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, fontSize: 12, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Text(
          '程序文件校验：${st.verifyOk ? '全部一致（ok）' : '存在差异（${st.verify}）'} · 固件升级（sysupgrade）按 keep.d 自动保留本组件配置。',
          style: AppTextStyle.caption1
              .of(context)
              .copyWith(color: cs.onSurfaceVariant, fontSize: 12, height: 1.4),
        ),
      ],
    );
  }
}

class _MaintenanceCard extends StatelessWidget {
  final AppState state;
  const _MaintenanceCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final st = state.state;
    if (st == null) return const SizedBox.shrink();
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '校验与维护',
            style: AppTextStyle.title3.of(context, emphasized: true).copyWith(color: cs.onSurface),
          ),
          const SizedBox(height: 6),
          Text(
            '已安装程序文件按 /etc/grayrouter-owrt/manifest.sha256 校验：${st.verifyOk ? '全部一致（ok）' : '存在差异（${st.verify}）'}。'
            '固件升级（sysupgrade）会按 /lib/upgrade/keep.d/grayrouter-owrt 保留 /etc/grayrouter-owrt/ 与 /etc/config/ua2f。',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, height: 1.55, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TonalButtonTheme(
            size: TonalButtonSize.section,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.refresh,
                  label: '重新校验状态',
                  onPressed: state.busy ? null : state.refresh,
                ),
                TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.profiles,
                  label: '导出配置',
                  onPressed: state.busy ? null : () => _exportConfig(context),
                ),
                TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.cloudDownload,
                  label: '导入配置',
                  onPressed: state.busy ? null : () => _importConfig(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '导出内容为 /etc/grayrouter-owrt/ 整包（含伪装配置与深澜账号，明文保存），用于换路由器 / 重装后一键恢复；导入会用导出文件覆盖当前配置并重启相关服务。',
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }

  static const List<XTypeGroup> _tarTypes = [
    XTypeGroup(label: 'tar.gz', extensions: ['tar.gz', 'gz']),
  ];

  Future<void> _exportConfig(BuildContext context) async {
    final now = DateTime.now();
    final defaultName =
        'grayrouter-config-${state.state?.ver ?? '0.7.2'}-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}.tar.gz';
    final loc = await getSaveLocation(suggestedName: defaultName, acceptedTypeGroups: _tarTypes);
    if (loc == null) return;
    await state.exportConfig(loc.path);
  }

  Future<void> _importConfig(BuildContext context) async {
    final f = await openFile(acceptedTypeGroups: _tarTypes);
    if (f == null) return;
    if (!context.mounted) return;
    final ok = await confirmDialog(
      context,
      title: '导入配置',
      message: '将用 ${f.name} 覆盖路由器当前 /etc/grayrouter-owrt/ 配置（含伪装配置与深澜账号），并重启相关服务。\n\n当前配置会先自动备份到路由器。确认导入？',
      confirmLabel: '导入',
      danger: true,
    );
    if (!ok) return;
    await state.importConfig(f.path);
  }
}
