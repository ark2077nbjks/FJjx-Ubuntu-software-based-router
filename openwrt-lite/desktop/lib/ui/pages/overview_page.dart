// 概览：FlClash 仪表盘风格 —— 顶部状态卡 + 6 张圆角状态卡 + 液态玻璃快捷操作条。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';

class OverviewPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const OverviewPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: state.connecting ? AppGlyphs.sync : AppGlyphs.wifiOff,
            title: state.connecting ? '正在连接路由器…' : '尚未连接路由器',
            desc: state.connError ??
                '请确认电脑已连接到路由器网络，并在「设置」里填写路由器地址、私钥或密码，然后点击连接。',
            action: TonalButtonTheme(
              size: TonalButtonSize.section,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: state.connecting ? null : () => state.connect(),
                    icon: GlyphIcon(AppGlyphs.link, size: 18),
                    label: const Text('连接路由器'),
                  ),
                  TonalButton(
                    size: TonalButtonSize.section,
                    glyph: AppGlyphs.settings,
                    label: '连接设置',
                    onPressed: () => onNavigate(7),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final st = state.state;
    if (st == null) {
      return PageScroll(children: [_NotInstalled(state: state)]);
    }
    final caps = state.caps;
    final chk = state.check;
    return PageScroll(
      children: [
        _HeroCard(state: state, st: st, caps: caps),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1);
            const gap = 14.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(width: w, child: _baseCard(context, st)),
                SizedBox(width: w, child: _camoCard(context, st, () => onNavigate(2))),
                SizedBox(width: w, child: _srunCard(context, st, () => onNavigate(3))),
                SizedBox(width: w, child: _resCard(context, caps)),
                SizedBox(width: w, child: _checkCard(context, chk, () => onNavigate(4))),
                SizedBox(width: w, child: _netCard(context, st, () => onNavigate(3))),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        _QuickActions(state: state, onNavigate: onNavigate),
      ],
    );
  }

  Widget _baseCard(BuildContext context, RouterState st) => _StatCard(
        glyph: AppGlyphs.memory,
        tone: GrTone.info,
        title: '基础组件',
        value: 'v${st.ver}',
        sub: st.verifyOk ? '程序文件完整（sha256 校验通过）' : '程序文件校验：${st.verify.isEmpty ? '未知' : st.verify}',
        pill: StatusPill(st.verifyOk ? '校验 ok' : '校验异常', tone: st.verifyOk ? GrTone.ok : GrTone.warn),
      );

  Widget _camoCard(BuildContext context, RouterState st, VoidCallback onTap) {
    final tone = st.camoRunning ? GrTone.ok : (st.camoInstalled ? GrTone.warn : GrTone.neutral);
    return _StatCard(
      glyph: AppGlyphs.vpn,
      tone: tone,
      title: '伪装组件',
      value: !st.camoInstalled ? '未安装' : (st.camoRunning ? '运行中' : '未开启'),
      sub: 'UA2F · TTL · IPID · NTP 劫持',
      pill: st.camoInstalled ? StatusPill(st.camoRunning ? '运行中' : '已关闭', tone: tone) : null,
      onTap: onTap,
    );
  }

  Widget _srunCard(BuildContext context, RouterState st, VoidCallback onTap) {
    String value;
    GrTone tone;
    if (!st.srunInstalled) {
      value = '未安装';
      tone = GrTone.neutral;
    } else if (!st.srunCfgOk) {
      value = '待填写账号';
      tone = GrTone.warn;
    } else if (st.onlineYes) {
      value = '已在线';
      tone = GrTone.ok;
    } else if (st.srunAutoOn) {
      value = st.watchRunning ? '自动认证中' : '自动认证（守护未运行）';
      tone = st.watchRunning ? GrTone.ok : GrTone.warn;
    } else {
      value = '未开启自动认证';
      tone = GrTone.info;
    }
    return _StatCard(
      glyph: AppGlyphs.wifi,
      tone: tone,
      title: '深澜认证',
      value: value,
      sub: '接口 ${st.iface.isEmpty ? '-' : st.iface} · ${st.modeCn}',
      pill: st.srunInstalled
          ? StatusPill(st.srunAutoOn ? 'auto on' : 'auto off', tone: st.srunAutoOn ? GrTone.ok : GrTone.neutral)
          : null,
      onTap: onTap,
    );
  }

  Widget _resCard(BuildContext context, Capabilities? caps) => _StatCard(
        glyph: AppGlyphs.dataUsage,
        tone: GrTone.info,
        title: '存储与内存',
        value: 'overlay 剩余 ${formatKb(caps?.overlayFreeKb)}',
        sub: '可用内存 ${formatKb(caps?.memAvailKb)}',
      );

  Widget _checkCard(BuildContext context, CheckResult? chk, VoidCallback onTap) {
    final tone = chk == null
        ? GrTone.neutral
        : (chk.ok ? GrTone.ok : (chk.fail > 0 ? GrTone.fail : GrTone.warn));
    return _StatCard(
      glyph: AppGlyphs.verified,
      tone: tone,
      title: '配置体检',
      value: chk == null ? '未检查' : (chk.ok ? '配置够用' : '${chk.fail} 项不足'),
      sub: chk == null ? '点击进入体检页刷新' : '${chk.pass} 通过 · ${chk.warn} 警告 · ${chk.fail} 不足 · ${chk.info} 提示',
      pill: chk == null ? null : StatusPill(chk.ok ? '通过' : '待处理', tone: tone),
      onTap: onTap,
    );
  }

  Widget _netCard(BuildContext context, RouterState st, VoidCallback onTap) {
    final tone = st.onlineYes ? GrTone.ok : GrTone.info;
    return _StatCard(
      glyph: AppGlyphs.target,
      tone: tone,
      title: '联网探测',
      value: st.onlineYes ? '已在线（HTTP 204）' : (st.hasIpv4On ? '尚未认证' : '无 IPv4'),
      sub: '出口 ${st.iface.isEmpty ? '-' : st.iface} ${st.hasIpv4On ? '已获取 IPv4' : '未获取 IPv4'}',
      pill: StatusPill(st.onlineYes ? '在线' : '离线', tone: tone),
      onTap: onTap,
    );
  }
}

class _HeroCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  final Capabilities? caps;

  const _HeroCard({required this.state, required this.st, required this.caps});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final model = (caps?.model.isNotEmpty ?? false) ? caps!.model : 'OpenWrt 路由器';
    final osText = caps?.osText ?? 'OpenWrt（系统信息未知）';
    final tinted = Color.alphaBlend(cs.primary.withValues(alpha: 0.16), SurfaceLevel.card.colorOf(cs));
    return GrCard(
      radius: 32,
      padding: const EdgeInsets.all(22),
      fill: tinted,
      child: Row(
        children: [
          GrIconBox(AppGlyphs.dashboard, cs.primary, size: 58),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  model,
                  style: AppTextStyle.title2
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
                const SizedBox(height: 4),
                Text(
                  '$osText · ${state.config.host}',
                  style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(st.modeCn, tone: st.isRouter ? GrTone.ok : GrTone.warn, glyph: AppGlyphs.swap),
                    StatusPill('架构 ${caps?.arch.isEmpty ?? true ? '-' : caps!.arch}', tone: GrTone.info, glyph: AppGlyphs.cpu),
                    StatusPill(
                      st.verifyOk ? '程序校验 ok' : '程序校验 ${st.verify.isEmpty ? '未知' : st.verify}',
                      tone: st.verifyOk ? GrTone.ok : GrTone.warn,
                      glyph: AppGlyphs.checkCircle,
                    ),
                    StatusPill('包管理 ${caps?.pkg.isEmpty ?? true ? '-' : caps!.pkg}', tone: GrTone.neutral, glyph: AppGlyphs.puzzle),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          TonalButtonTheme(
            glass: true,
            size: TonalButtonSize.bar,
            child: FilledButton.icon(
              onPressed: state.openWeb,
              icon: GlyphIcon(AppGlyphs.openExternal, size: 18),
              label: const Text('OpenWrt 网页'),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final Glyph glyph;
  final GrTone tone;
  final String title;
  final String value;
  final String sub;
  final StatusPill? pill;
  final VoidCallback? onTap;

  const _StatCard({
    required this.glyph,
    required this.tone,
    required this.title,
    required this.value,
    required this.sub,
    this.pill,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GlyphIcon(glyph, size: 17, color: cs.onSurfaceVariant),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              ?pill,
            ],
          ),
          const SizedBox(height: 14),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.title2
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface, letterSpacing: -0.3),
          ),
          const SizedBox(height: 5),
          Text(
            sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, height: 1.4, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;
  const _QuickActions({required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final st = state.state!;
    return GrCard(
      glass: true,
      radius: 26,
      padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '常用操作：装组件 → 填深澜账号 → 体检 → 测试登录 → 开启自动认证；伪装组件可随时开关。',
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant, fontSize: 13, height: 1.45),
            ),
          ),
          const SizedBox(width: 12),
          TonalButtonTheme(
            size: TonalButtonSize.section,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (!st.camoInstalled)
                  TonalButton(
                    size: TonalButtonSize.section,
                    glyph: AppGlyphs.vpn,
                    label: '安装伪装',
                    onPressed: state.busy ? null : () => onNavigate(1),
                  ),
                if (!st.srunInstalled)
                  TonalButton(
                    size: TonalButtonSize.section,
                    glyph: AppGlyphs.wifi,
                    label: '安装深澜',
                    onPressed: state.busy ? null : () => onNavigate(1),
                  ),
                FilledButton.icon(
                  onPressed: () => onNavigate(4),
                  icon: GlyphIcon(AppGlyphs.verified, size: 18),
                  label: const Text('查看体检'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NotInstalled extends StatelessWidget {
  final AppState state;
  const _NotInstalled({required this.state});

  @override
  Widget build(BuildContext context) {
    final ver = state.packageVersion.isEmpty ? '（未内置安装包）' : 'v${state.packageVersion}';
    return EmptyHint(
      glyph: AppGlyphs.cloudDownload,
      title: '路由器上还没有安装 OpenWrt Lite 基础组件',
      desc:
          '已连接到 ${state.config.host}，检测到 OpenWrt，但还没有 grayrouter-owrt。点击下面按钮会把桌面端内置安装包 $ver 上传到路由器，并安装基础组件与当前设备支持的组件（不支持的架构会自动跳过）。',
      action: FilledButton.icon(
        onPressed: state.busy ? null : state.installFromScratch,
        icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
        label: const Text('上传安装包并安装'),
      ),
    );
  }
}
