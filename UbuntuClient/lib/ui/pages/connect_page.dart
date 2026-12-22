import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/app_version.dart';
import '../../core/known_hosts.dart';
import '../../core/ssh_client.dart';
import '../glyphs.dart';
import '../widgets.dart';

/// 连接页：首次使用（未连接时全屏）或从侧栏「连接」进入（embedded）。
class ConnectPage extends StatefulWidget {
  final AppState state;
  final bool embedded;

  const ConnectPage({super.key, required this.state, this.embedded = false});

  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _user;
  late final TextEditingController _key;
  late final TextEditingController _pwd;

  @override
  void initState() {
    super.initState();
    final c = widget.state.config;
    _host = TextEditingController(text: c.host);
    _port = TextEditingController(text: '${c.port}');
    _user = TextEditingController(text: c.user);
    _key = TextEditingController(text: c.keyPath);
    _pwd = TextEditingController();
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _key.dispose();
    _pwd.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final s = widget.state;
    s.config
      ..host = _host.text.trim()
      ..port = int.tryParse(_port.text.trim()) ?? 22
      ..user = _user.text.trim()
      ..keyPath = _key.text.trim()
      ..password = _pwd.text;
    await s.connect();
  }

  Widget _field(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    String? hint,
    String? helper,
    bool obscure = false,
  }) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: controller,
          obscureText: obscure,
          style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurface),
          decoration: InputDecoration(hintText: hint),
        ),
        if (helper != null) ...[
          const SizedBox(height: 6),
          Text(
            helper,
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.outline, height: 1.45),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final cs = context.colorScheme;
        final busy = s.connecting;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!widget.embedded) ...[
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        GrIconBox(AppGlyphs.link, cs.primary, size: 56),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ubuntu Soft Router',
                                style: AppTextStyle.title1.of(context, emphasized: true).copyWith(color: cs.onSurface),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '连接你的 Ubuntu 软路由（SSH）',
                                style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                  ],
                  GrCard(
                    radius: 28,
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: _field(context, label: '主机地址', controller: _host, hint: '192.168.60.1')),
                            const SizedBox(width: 12),
                            Expanded(flex: 1, child: _field(context, label: '端口', controller: _port, hint: '22')),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _field(context, label: '用户名', controller: _user, hint: 'SSH 登录账号'),
                        const SizedBox(height: 14),
                        _field(
                          context,
                          label: '私钥路径（可选）',
                          controller: _key,
                          hint: r'例如 C:\Users\you\.ssh\id_ed25519',
                          helper: '留空会自动尝试 ~/.ssh/id_ed25519、id_rsa、id_ecdsa',
                        ),
                        const SizedBox(height: 14),
                        _field(
                          context,
                          label: '密码（可选，不落盘）',
                          controller: _pwd,
                          obscure: true,
                          helper: '有可用的密钥时不用填；密码只在本次运行内存里',
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '启动时自动连接',
                                style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: cs.onSurfaceVariant),
                              ),
                            ),
                            GrSwitch(
                              value: s.config.autoConnect,
                              semanticLabel: '启动时自动连接',
                              onChanged: (v) {
                                setState(() => s.config.autoConnect = v);
                                s.config.save();
                              },
                            ),
                          ],
                        ),
                        if (s.lastError.isNotEmpty && s.hostKeyPrompt == null) ...[
                          const SizedBox(height: 14),
                          InfoBanner(s.lastError, tone: GrTone.fail, glyph: AppGlyphs.error),
                        ],
                        if (s.hostKeyPrompt != null) ...[
                          const SizedBox(height: 14),
                          _HostKeyCard(prompt: s.hostKeyPrompt!, state: s),
                        ],
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            FilledButton.icon(
                              onPressed: busy ? null : _connect,
                              icon: const GlyphIcon(AppGlyphs.link),
                              label: Text(busy ? '正在连接…' : '连接并测试'),
                            ),
                            if (widget.embedded && s.connected) ...[
                              const SizedBox(width: 10),
                              TonalButton(
                                size: TonalButtonSize.section,
                                glyph: AppGlyphs.close,
                                label: '断开连接',
                                onPressed: busy ? null : s.disconnect,
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  InfoBanner(
                    '只发只读命令：连接后先跑 hostname / os-release 自检，再拉 roles-get 与 wanfail-get。'
                    ' 不走密码登录时用本机 SSH 密钥（与 ssh 命令同一套）。· 客户端 v$kAppVersion',
                    tone: GrTone.info,
                    glyph: AppGlyphs.info,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 首次连接 / 主机指纹变化 的提示条（TOFU）。
class _HostKeyCard extends StatelessWidget {
  final SshHostKeyIssue prompt;
  final AppState state;

  const _HostKeyCard({required this.prompt, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final p = prompt;
    final bg = p.changed ? cs.errorContainer : cs.warningContainer;
    final fg = p.changed ? cs.onErrorContainer : cs.onWarningContainer;
    final title = p.changed ? '警告：主机指纹变了' : '首次连接：请核对主机指纹';
    final body = p.changed
        ? '之前记录的指纹：${KnownHosts.lookup(p.host, p.port) ?? '—'} · 现在这台主机给的是：${p.fingerprint}。'
            '可能是中间人攻击，或路由器重装了系统。如确认是重装：删除 known_hosts.json 里该主机这条记录后再连接。'
        : '这台主机（${p.host}:${p.port}）还没被信任过。请先核对指纹（例如在路由器上执行 ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub）——确认一致才点「信任并继续」；会记住它，下次自动比对。';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: ShapeDecoration(color: bg, shape: AppShape.all(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GlyphIcon(AppGlyphs.warning, size: 17, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: fg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            p.fingerprint,
            style: AppTextStyle.caption1.of(context).toTabular.copyWith(color: fg, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          Text(body, style: AppTextStyle.caption1.of(context).copyWith(color: fg, height: 1.5)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!p.changed)
                FilledButton.icon(
                  onPressed: state.connecting ? null : () => state.trustHostKeyAndConnect(),
                  icon: const GlyphIcon(AppGlyphs.check),
                  label: const Text('信任并继续'),
                ),
              TonalButton(
                size: TonalButtonSize.compact,
                glyph: AppGlyphs.close,
                label: p.changed ? '知道了' : '取消',
                onPressed: state.connecting ? null : state.dismissHostKeyPrompt,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
