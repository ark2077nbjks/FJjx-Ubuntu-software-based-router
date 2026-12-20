// 深澜页：账号配置（写入 srun.yaml，密码走 SSH 标准输入）+ 自动认证开关 + 测试登录 + 深澜体检。
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../theme.dart';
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
      return '未填';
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
          EmptyHint(icon: Icons.wifi_off_rounded, title: '尚未连接路由器', desc: '连接成功后才会显示深澜认证配置。'),
        ],
      );
    }
    final st = state.state;
    if (st == null) {
      return PageScroll(
        children: [
          EmptyHint(
            icon: Icons.download_rounded,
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
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const GrIconBox(Icons.wifi_tethering_rounded, GrColors.faint, size: 54),
                const SizedBox(height: 14),
                const Text('深澜认证组件未安装', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: GrColors.text)),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Text(
                    supported
                        ? '深澜认证组件包含 bitsrun（BitSrunLoginGo）与守护服务，用于登录校园网并在掉线后自动重登。安装后在这里填写学校门户、学号、运营商和密码。'
                        : '当前设备不支持：${reason.isEmpty ? '不满足深澜认证组件的运行条件' : reason}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: GrColors.subtext, height: 1.6),
                  ),
                ),
                if (supported) ...[
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: state.busy ? null : () => state.installComponent('srun'),
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text('安装深澜认证组件'),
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
            color: GrColors.warn,
            icon: Icons.warning_amber_rounded,
          ),
          const SizedBox(height: 14),
        ],
        const SectionTitle('深澜账号配置', icon: Icons.person_outline_rounded),
        _SrunForm(key: formKey, state: state, sc: sc, isRouter: st.isRouter),
        const SizedBox(height: 16),
        const SectionTitle('自动认证', icon: Icons.autorenew_rounded),
        _AutoCard(state: state, st: st),
        const SizedBox(height: 16),
        SectionTitle(
          '深澜体检',
          icon: Icons.fact_check_outlined,
          trailing: IconButton(
            tooltip: '刷新深澜体检',
            onPressed: state.busy ? null : state.loadSrunCheck,
            icon: const Icon(Icons.refresh_rounded, size: 18),
          ),
        ),
        GrCard(
          padding: const EdgeInsets.all(14),
          child: sc == null
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('正在读取深澜状态…', style: TextStyle(fontSize: 12.5, color: GrColors.subtext)),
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
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          GrIconBox(Icons.autorenew_rounded, on ? (watch ? GrColors.ok : GrColors.warn) : GrColors.faint, size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('自动认证', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: GrColors.text)),
                    const SizedBox(width: 8),
                    StatusPill(on ? 'auto=on' : 'auto=off', on ? GrColors.ok : GrColors.faint),
                    const SizedBox(width: 6),
                    StatusPill(watch ? '守护运行中' : '守护未运行', watch ? GrColors.ok : GrColors.faint),
                  ],
                ),
                const SizedBox(height: 5),
                Text(sub, style: const TextStyle(fontSize: 12.5, color: GrColors.subtext, height: 1.55)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            value: on,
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

  @override
  void initState() {
    super.initState();
    final sc = widget.sc;
    _domain = TextEditingController(text: sc?.domain ?? '');
    _username = TextEditingController(text: sc?.username ?? '');
    _password = TextEditingController();
    final t = sc?.usertype ?? '';
    if (t == 'cmcc' || t == 'cucc' || t == 'ctcc' || t.isEmpty) {
      _op = t.isEmpty ? 'cmcc' : t;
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

  String get _userType => _op == 'custom' ? _customType.text.trim() : _op;

  Future<void> _save() async {
    final d = _domain.text.trim();
    final u = _username.text.trim();
    final p = _password.text;
    final t = _userType;
    if (d.isEmpty || u.isEmpty) {
      setState(() => _error = '门户域名（或 IP）和学号 / 账号不能为空');
      return;
    }
    if (t.isEmpty) {
      setState(() => _error = '请选择运营商，或填写学校自定义的 user_type');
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

  Future<void> _test() async {
    setState(() => _loginOut = null);
    final out = await widget.state.testSrunLogin();
    if (mounted) setState(() => _loginOut = out);
  }

  @override
  Widget build(BuildContext context) {
    final sc = widget.sc;
    final busy = widget.state.busy;
    final cfgOk = sc?.configOk == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GrCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (cfgOk)
                Row(
                  children: [
                    const StatusPill('当前已保存', GrColors.ok, icon: Icons.check_rounded),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '门户 ${sc!.domain} · 学号 ${sc.username} · 运营商 ${operatorCn(sc.usertype)} · 密码已设置',
                        style: const TextStyle(fontSize: 12.5, color: GrColors.subtext),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                )
              else
                const InfoBanner(
                  '尚未填完整：需要 门户域名 + 学号 + 运营商 + 密码。填好点「保存账号」即可写入路由器。',
                  color: GrColors.info,
                  icon: Icons.info_outline_rounded,
                ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, c) {
                  final domain = _input(
                    controller: _domain,
                    label: '门户域名 / IP（domain）',
                    hint: '全校相同，如 portal.xxx.edu.cn',
                  );
                  final username = _input(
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
              const SizedBox(height: 14),
              const Text('运营商（user_type）', style: TextStyle(fontSize: 12.5, color: GrColors.subtext)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _opChip('cmcc', '中国移动'),
                  _opChip('cucc', '中国联通'),
                  _opChip('ctcc', '中国电信'),
                  _opChip('custom', '其他 / 学校自定义'),
                ],
              ),
              if (_op == 'custom') ...[
                const SizedBox(height: 10),
                _input(
                  controller: _customType,
                  label: '自定义 user_type',
                  hint: '按学校要求填，例如 cmcc@xyw',
                ),
              ],
              const SizedBox(height: 14),
              _input(
                controller: _password,
                label: '校园网密码',
                hint: '保存时经 SSH 标准输入传给路由器，不出现在命令行',
                obscure: _obscure,
                suffix: IconButton(
                  tooltip: _obscure ? '显示密码' : '隐藏密码',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '出于安全，已保存的密码不会回显：修改门户、学号或运营商时，也需要重新填写密码一起保存。',
                style: TextStyle(fontSize: 11.5, color: GrColors.faint, height: 1.5),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(fontSize: 12.5, color: GrColors.fail)),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: busy ? null : _save,
                    icon: const Icon(Icons.save_rounded, size: 17),
                    label: const Text('保存账号'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy || !cfgOk ? null : _test,
                    icon: const Icon(Icons.wifi_find_rounded, size: 17),
                    label: const Text('测试登录'),
                  ),
                ],
              ),
              if (!widget.isRouter) ...[
                const SizedBox(height: 10),
                const Text(
                  '测试登录只会在 router 模式下真正登录校园网；AP 模式下仅能保存配置。',
                  style: TextStyle(fontSize: 11.5, color: GrColors.faint),
                ),
              ],
            ],
          ),
        ),
        if (_loginOut != null) ...[
          const SizedBox(height: 14),
          const SectionTitle('测试登录输出', icon: Icons.terminal_rounded),
          GrCard(
            padding: const EdgeInsets.all(14),
            child: MonoBox(_loginOut!, maxHeight: 280),
          ),
        ],
      ],
    );
  }

  Widget _input({
    required TextEditingController controller,
    required String label,
    String? hint,
    bool obscure = false,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      enabled: !widget.state.busy,
      style: const TextStyle(fontSize: 13.5, color: GrColors.text),
      decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix),
    );
  }

  Widget _opChip(String key, String label) {
    final selected = _op == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: widget.state.busy ? null : (_) => setState(() => _op = key),
      backgroundColor: GrColors.surface,
      selectedColor: GrColors.primary.withValues(alpha: 0.22),
      side: BorderSide(color: selected ? GrColors.primary : GrColors.border),
      labelStyle: TextStyle(
        fontSize: 12.5,
        color: selected ? GrColors.primary : GrColors.subtext,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    );
  }
}
