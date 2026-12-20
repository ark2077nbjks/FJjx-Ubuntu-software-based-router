// 深澜页：账号配置（写入 srun.yaml，密码走 SSH 标准输入）+ 自动认证开关 + 测试登录 + 深澜体检。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../glyphs.dart';
import '../widgets.dart';

String operatorCn(String t) {
  switch (t) {
    case 'cmcc':
      return '中国移动 (cmcc)';
    case 'cucc':
      return '中国联通 (cucc)';
    case 'ctcc':
      return '中国电信 (ctcc)';
    case '':
      return '校园网（默认，user_type 空）';
    default:
      return '$t（学校自定义）';
  }
}

class SrunPage extends StatelessWidget {
  final AppState state;
  final void Function(int index) onNavigate;

  const SrunPage({super.key, required this.state, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    if (!state.connected) {
      return const PageScroll(
        children: [
          EmptyHint(glyph: AppGlyphs.wifiOff, title: '尚未连接路由器', desc: '连接成功后才会显示深澜认证配置。'),
        ],
      );
    }
    final cs = context.colorScheme;
    final st = state.state;
    if (st == null) {
      return PageScroll(
        children: [
          EmptyHint(
            glyph: AppGlyphs.cloudDownload,
            title: '基础组件未安装',
            desc: '请先到「概览」上传安装包并安装 OpenWrt Lite。',
            action: FilledButton(onPressed: () => onNavigate(0), child: const Text('去概览安装')),
          ),
        ],
      );
    }
    if (!st.srunInstalled) {
      final info = state.components.where((c) => c.id == 'srun').toList();
      final supported = info.isEmpty || info.first.supported;
      final reason = info.isEmpty ? '' : info.first.reason;
      return PageScroll(
        children: [
          GrCard(
            radius: 30,
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
            child: Column(
              children: [
                GrIconBox(AppGlyphs.wifi, cs.outline, size: 64),
                const SizedBox(height: 16),
                Text(
                  '深澜认证组件未安装',
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: Text(
                    supported
                        ? '深澜认证组件包含 bitsrun（BitSrunLoginGo）与守护服务，用于登录校园网并在掉线后自动重登。安装后在这里填写学校门户、学号、运营商和密码。'
                        : '当前设备不支持：${reason.isEmpty ? '不满足深澜认证组件的运行条件' : reason}',
                    textAlign: TextAlign.center,
                    style: AppTextStyle.subheadline
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant, height: 1.55),
                  ),
                ),
                if (supported) ...[
                  const SizedBox(height: 20),
                  TonalButtonTheme(
                    size: TonalButtonSize.section,
                    child: FilledButton.icon(
                      onPressed: state.busy ? null : () => state.installComponent('srun'),
                      icon: GlyphIcon(AppGlyphs.cloudDownload, size: 18),
                      label: const Text('安装深澜认证组件'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    final sc = state.srunCheck;
    final formKey = ValueKey('${sc?.config ?? ''}|${sc?.domain ?? ''}|${sc?.username ?? ''}|${sc?.usertype ?? ''}');
    return PageScroll(
      children: [
        if (!st.isRouter) ...[
          const InfoBanner(
            '当前是 AP 桥接模式：可以保存账号配置，但真正登录校园网需要现场把校园网线插原 WAN 口并切到 router 模式（grayrouter-owrt router on，180 秒内用 192.168.168.1 登录并执行 router confirm）。',
            tone: GrTone.warn,
          ),
          const SizedBox(height: 14),
        ],
        const SectionTitle('深澜账号配置', glyph: AppGlyphs.account),
        _SrunForm(key: formKey, state: state, sc: sc, isRouter: st.isRouter),
        const SizedBox(height: 18),
        const SectionTitle('自动认证', glyph: AppGlyphs.sync),
        _AutoCard(state: state, st: st),
        const SizedBox(height: 18),
        SectionTitle(
          '深澜体检',
          glyph: AppGlyphs.status,
          trailing: GrGlassIconButton(
            AppGlyphs.refresh,
            tooltip: '刷新深澜体检',
            onPressed: state.busy ? null : state.loadSrunCheck,
          ),
        ),
        GrCard(
          radius: 26,
          padding: const EdgeInsets.all(12),
          child: sc == null
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    '正在读取深澜状态…',
                    style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                )
              : MonoBox(sc.text, maxHeight: 300),
        ),
      ],
    );
  }
}

class _AutoCard extends StatelessWidget {
  final AppState state;
  final RouterState st;
  const _AutoCard({required this.state, required this.st});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final on = st.srunAutoOn;
    final watch = st.watchRunning;
    final String sub;
    if (on && watch) {
      sub = '已开启：开机自动登录 + 掉线重登，守护进程运行中（每 60 秒检查）。';
    } else if (on) {
      sub = '已开启，但守护进程未运行：可先关闭再重新开启（或查看深澜体检/日志）。';
    } else {
      sub = '未开启：断线后不会自动重登。确认能登录校园网后建议开启。';
    }
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(20),
      onTap: state.busy
          ? null
          : () {
              if (on) {
                state.srunAuto(false);
              } else {
                state.srunAuto(true);
              }
            },
      child: Row(
        children: [
          GrIconBox(
            AppGlyphs.sync,
            on ? (watch ? cs.primary : cs.warning) : cs.outline,
            size: 46,
          ),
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
                      '自动认证',
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    StatusPill(on ? 'auto=on' : 'auto=off', tone: on ? GrTone.ok : GrTone.neutral),
                    StatusPill(watch ? '守护运行中' : '守护未运行', tone: watch ? GrTone.ok : GrTone.neutral),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  sub,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          GrSwitch(
            value: on,
            semanticLabel: '自动认证',
            onChanged: state.busy
                ? null
                : (v) {
                    if (v) {
                      state.srunAuto(true);
                    } else {
                      state.srunAuto(false);
                    }
                  },
          ),
        ],
      ),
    );
  }
}

class _SrunForm extends StatefulWidget {
  final AppState state;
  final SrunCheck? sc;
  final bool isRouter;

  const _SrunForm({super.key, required this.state, required this.sc, required this.isRouter});

  @override
  State<_SrunForm> createState() => _SrunFormState();
}

class _SrunFormState extends State<_SrunForm> {
  late final TextEditingController _domain;
  late final TextEditingController _username;
  late final TextEditingController _customType;
  late final TextEditingController _password;
  late String _op;
  bool _obscure = true;
  String? _error;
  String? _loginOut;
  String? _detectMsg;
  GrTone? _detectTone;

  @override
  void initState() {
    super.initState();
    final sc = widget.sc;
    _domain = TextEditingController(text: sc?.domain ?? '');
    _username = TextEditingController(text: sc?.username ?? '');
    _password = TextEditingController();
    final t = sc?.usertype ?? '';
    if (t == 'cmcc' || t == 'cucc' || t == 'ctcc' || t.isEmpty) {
      // 空 user_type = 校园网（门户默认类型）；未保存过配置时同样默认校园网。
      _op = t.isEmpty ? 'campus' : t;
      _customType = TextEditingController();
    } else {
      _op = 'custom';
      _customType = TextEditingController(text: t);
    }
  }

  @override
  void dispose() {
    _domain.dispose();
    _username.dispose();
    _customType.dispose();
    _password.dispose();
    super.dispose();
  }

  String get _userType => switch (_op) {
        'custom' => _customType.text.trim(),
        'campus' => '',
        _ => _op,
      };

  Future<void> _save() async {
    final d = _domain.text.trim();
    final u = _username.text.trim();
    final p = _password.text;
    final t = _userType;
    if (d.isEmpty || u.isEmpty) {
      setState(() => _error = '门户域名（或 IP）和学号 / 账号不能为空');
      return;
    }
    if (_op == 'custom' && t.isEmpty) {
      setState(() => _error = '请填写学校自定义的 user_type，或改选其他运营商');
      return;
    }
    if (p.isEmpty) {
      setState(() => _error = '请填写校园网密码（保存时会一并写入 srun.yaml）');
      return;
    }
    if (p.contains('\n') || p.contains('\r')) {
      setState(() => _error = '密码不能包含换行');
      return;
    }
    setState(() => _error = null);
    final ok = await widget.state.saveSrun(domain: d, username: u, userType: t, password: p);
    if (ok && mounted) {
      _password.clear();
      setState(() {});
    }
  }

  /// 自动检测门户地址：204=已直连；3xx 重定向自动填入门户；AP 模式结果仅作参考。
  Future<void> _detectPortal() async {
    final d = await widget.state.detectSrunPortal();
    if (!mounted || d == null) return;
    GrTone tone;
    if (d.direct || d.portalHost.isNotEmpty) {
      tone = GrTone.ok;
    } else if (d.code != null && d.code! >= 200 && d.code! < 300) {
      tone = GrTone.warn;
    } else {
      tone = GrTone.fail;
    }
    setState(() {
      if (d.portalHost.isNotEmpty) _domain.text = d.portalHost;
      _detectMsg = '${d.message}（接口 ${d.iface}${d.ip.isEmpty ? '' : '，IPv4 ${d.ip}'}）';
      _detectTone = tone;
    });
  }

  Future<void> _test() async {
    setState(() => _loginOut = null);
    final out = await widget.state.testSrunLogin();
    if (mounted) setState(() => _loginOut = out);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final sc = widget.sc;
    final busy = widget.state.busy;
    final cfgOk = sc?.configOk == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GrCard(
          radius: 28,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (cfgOk)
                Row(
                  children: [
                    const StatusPill('当前已保存', tone: GrTone.ok, glyph: AppGlyphs.check),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '门户 ${sc!.domain} · 学号 ${sc.username} · 运营商 ${operatorCn(sc.usertype)} · 密码已设置',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant, fontSize: 13),
                      ),
                    ),
                  ],
                )
              else
                const InfoBanner(
                  '尚未填完整：需要 门户域名 + 学号 + 运营商 + 密码。填好点「保存账号」即可写入路由器。',
                  tone: GrTone.info,
                  glyph: AppGlyphs.info,
                ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, c) {
                  final domain = _input(
                    context,
                    controller: _domain,
                    label: '门户域名 / IP（domain）',
                    hint: '全校相同，如 portal.xxx.edu.cn',
                  );
                  final username = _input(
                    context,
                    controller: _username,
                    label: '学号 / 上网账号（username）',
                    hint: '你的学号或账号',
                  );
                  if (c.maxWidth >= 520) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: domain),
                        const SizedBox(width: 14),
                        Expanded(child: username),
                      ],
                    );
                  }
                  return Column(children: [domain, const SizedBox(height: 12), username]);
                },
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TonalButtonTheme(
                    size: TonalButtonSize.section,
                    child: TonalButton(
                      size: TonalButtonSize.section,
                      glyph: AppGlyphs.search,
                      label: '自动检测门户',
                      onPressed: widget.state.busy ? null : _detectPortal,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '在路由器默认路由接口上探测 generate_204：204=已直连；3xx 重定向自动填入门户地址。AP 模式下走上级网络，结果仅作参考。',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant, height: 1.4),
                    ),
                  ),
                ],
              ),
              if (_detectMsg != null) ...[
                const SizedBox(height: 10),
                InfoBanner(_detectMsg!, tone: _detectTone ?? GrTone.info, glyph: AppGlyphs.search),
              ],
              const SizedBox(height: 16),
              Text(
                '运营商（user_type）',
                style: AppTextStyle.footnote
                    .of(context, emphasized: true)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _opChip('campus', '校园网'),
                  _opChip('cmcc', '中国移动'),
                  _opChip('cucc', '中国联通'),
                  _opChip('ctcc', '中国电信'),
                  _opChip('custom', '其他 / 学校自定义'),
                ],
              ),
              if (_op == 'custom') ...[
                const SizedBox(height: 12),
                _input(
                  context,
                  controller: _customType,
                  label: '自定义 user_type',
                  hint: '按学校要求填，例如 cmcc@xyw',
                ),
              ],
              const SizedBox(height: 16),
              _input(
                context,
                controller: _password,
                label: '校园网密码',
                hint: '保存时经 SSH 标准输入传给路由器，不出现在命令行',
                obscure: _obscure,
                suffix: MinIconButtonTheme(
                  child: IconButton(
                    tooltip: _obscure ? '显示密码' : '隐藏密码',
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: GlyphIcon(_obscure ? AppGlyphs.eye : AppGlyphs.eyeOff, size: 18),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '出于安全，已保存的密码不会回显：修改门户、学号或运营商时，也需要重新填写密码一起保存。',
                style: AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: cs.outline, height: 1.5),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: AppTextStyle.footnote.of(context).copyWith(color: cs.error, fontSize: 13),
                ),
              ],
              const SizedBox(height: 16),
              TonalButtonTheme(
                size: TonalButtonSize.section,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: busy ? null : _save,
                      icon: GlyphIcon(AppGlyphs.check, size: 18),
                      label: const Text('保存账号'),
                    ),
                    TonalButton(
                      size: TonalButtonSize.section,
                      glyph: AppGlyphs.link,
                      label: '测试登录',
                      onPressed: busy || !cfgOk ? null : _test,
                    ),
                  ],
                ),
              ),
              if (!widget.isRouter) ...[
                const SizedBox(height: 10),
                Text(
                  '测试登录只会在 router 模式下真正登录校园网；AP 模式下仅能保存配置。',
                  style: AppTextStyle.caption1.of(context).copyWith(color: cs.outline),
                ),
              ],
            ],
          ),
        ),
        if (_loginOut != null) ...[
          const SizedBox(height: 16),
          const SectionTitle('测试登录输出', glyph: AppGlyphs.logs),
          GrCard(
            radius: 26,
            padding: const EdgeInsets.all(12),
            child: MonoBox(_loginOut!, maxHeight: 280),
          ),
        ],
      ],
    );
  }

  Widget _input(
    BuildContext context, {
    required TextEditingController controller,
    required String label,
    String? hint,
    bool obscure = false,
    Widget? suffix,
  }) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyle.footnote
              .of(context, emphasized: true)
              .copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          obscureText: obscure,
          enabled: !widget.state.busy,
          style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurface),
          decoration: InputDecoration(hintText: hint, suffixIcon: suffix),
        ),
      ],
    );
  }

  Widget _opChip(String key, String label) {
    final selected = _op == key;
    return Chip(
      label: label,
      selected: selected,
      onPressed: widget.state.busy ? null : () => setState(() => _op = key),
    );
  }
}
