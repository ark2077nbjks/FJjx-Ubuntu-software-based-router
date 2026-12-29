import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/app_version.dart';
import '../../core/device_type.dart';
import '../../core/known_hosts.dart';
import '../../core/net_probe.dart';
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
  String _diag = ''; // 连接失败后的 TCP22 诊断一句话

  @override
  void initState() {
    super.initState();
    final c = widget.state.config;
    _host = TextEditingController(text: c.host);
    _port = TextEditingController(text: '${c.port}');
    _user = TextEditingController(text: c.user);
    _key = TextEditingController(text: c.keyPath);
    _pwd = TextEditingController();
    if (!widget.embedded) {
      // 打开连接页（未连接）→ 自动跑一次轻量发现（本机网络 + 候选；只读）
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.state.runLightDiscovery();
      });
    }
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
    setState(() => _diag = '');
    await s.connect();
    if (!mounted || s.connected || s.hostKeyPrompt != null || s.deviceGate != null) return;
    // 失败后再测一次 TCP 22 + banner：告诉用户卡在哪一层（只读）。
    final pr = await probeHost(s.config.host, s.config.port);
    if (!mounted || s.connected) return;
    setState(() => _diag = pr.ok
        ? '端口 22 可达（${pr.banner.isEmpty ? 'SSH 有响应' : pr.banner}）→ 失败在 SSH 握手/认证阶段，看上面的报错。'
        : '端口 22 探测：${pr.statusText} → 确认地址对不对、是否同一网段、软路由的 SSH 是否在跑。');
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
                  if (widget.embedded) ...[
                    const GrPageHeader(
                      title: '连接配置',
                      subtitle: 'SSH 主机、凭据与身份校验',
                    ),
                    const SizedBox(height: 14),
                  ],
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
                    const SizedBox(height: 12),
                  ],
                  if (!widget.embedded) ...[
                    _LocalNetBar(state: s),
                    const SizedBox(height: 8),
                    _CandidatesPanel(state: s, onPick: (c) {
                      setState(() {
                        _host.text = c.host;
                        _port.text = '${c.port}';
                      });
                    }),
                    const SizedBox(height: 12),
                  ],
                  if (widget.embedded && s.connected) ...[
                    _IdentityBar(state: s),
                    const SizedBox(height: 12),
                  ],
                  GrCard(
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
                        if (_diag.isNotEmpty && s.hostKeyPrompt == null) ...[
                          const SizedBox(height: 6),
                          Text(_diag, style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant)),
                        ],
                        if (s.hostKeyPrompt != null) ...[
                          const SizedBox(height: 14),
                          _HostKeyCard(prompt: s.hostKeyPrompt!, state: s),
                        ],
                        if (s.deviceGate != null) ...[
                          const SizedBox(height: 14),
                          _DeviceGateCard(gate: s.deviceGate!, state: s),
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
                    ' 默认只连 Ubuntu；其它设备会被拦下（可手动放行）。'
                    ' 不走密码登录时用本机 SSH 密钥（与 ssh 命令同一套）。客户端 v$kAppVersion',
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
    final tk = GrTokens.of(context);
    final p = prompt;
    final bg = p.changed ? tk.failContainer : tk.warnContainer;
    final fg = p.changed ? tk.onFailContainer : tk.onWarnContainer;
    final title = p.changed ? '警告：主机指纹变了' : '首次连接：请核对主机指纹';
    final body = p.changed
        ? '之前记录的指纹：${KnownHosts.lookup(p.host, p.port) ?? '—'} · 现在这台主机给的是：${p.fingerprint}。'
            '可能是中间人攻击，或路由器重装了系统。如确认是重装：删除 known_hosts.json 里该主机这条记录后再连接。'
        : '这台主机（${p.host}:${p.port}）还没被信任过。请先核对指纹（例如在路由器上执行 ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub）——确认一致才点「信任并继续」；会记住它，下次自动比对。';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: ShapeDecoration(color: bg, shape: AppShape.all(12)),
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

// ---------------------------------------------------------------------------
// 连接探测（自动发现·轻量）用的小组件
// ---------------------------------------------------------------------------

/// 本机网络一条：`本机 192.168.50.23 · 网关 192.168.50.1` 或「未发现局域网连接」。
class _LocalNetBar extends StatelessWidget {
  final AppState state;
  const _LocalNetBar({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final net = s.localNet;
    final String text;
    if (net == null) {
      text = '正在读取本机网络…';
    } else if (!net.hasLan) {
      text = s.discoveryNote.isNotEmpty ? s.discoveryNote : '未发现局域网连接（检查网线 / Wi-Fi）';
    } else {
      text = '本机 ${net.addresses.join(' / ')}${net.gateway == null ? '' : ' · 网关 ${net.gateway}'}';
    }
    return Row(
      children: [
        GlyphIcon(AppGlyphs.wifi, size: 16, color: cs.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        if (s.discoveryBusy) ActivityIndicator(size: 14, color: cs.primary),
      ],
    );
  }
}

/// 候选列表：IP:端口 · 来源 · 状态（延迟 / banner / 已信任）；点一行 → 填入主机地址。
class _CandidatesPanel extends StatelessWidget {
  final AppState state;
  final ValueChanged<NetCandidate> onPick;
  const _CandidatesPanel({required this.state, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final s = state;
    final list = s.candidates;
    return GrCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GlyphIcon(AppGlyphs.search, size: 16, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.discoveryBusy ? '正在查找候选…' : '发现候选（${list.length}）',
                  style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: cs.onSurface),
                ),
              ),
              TonalButton(
                size: TonalButtonSize.compact,
                glyph: AppGlyphs.refresh,
                label: '重新查找',
                onPressed: s.discoveryBusy || s.scanning ? null : () => s.runLightDiscovery(),
              ),
              const SizedBox(width: 6),
              TonalButton(
                size: TonalButtonSize.compact,
                glyph: AppGlyphs.locate,
                label: '扫描局域网',
                onPressed: s.discoveryBusy || s.scanning ? null : () => s.scanLan(),
              ),
            ],
          ),
          if (s.scanning) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                ActivityIndicator(size: 12, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.scanTotal > 0 ? '正在扫描局域网 ${s.scanDone}/${s.scanTotal}…' : '正在准备扫描…',
                    style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                TonalButton(
                  size: TonalButtonSize.compact,
                  glyph: AppGlyphs.close,
                  label: '取消扫描',
                  onPressed: s.cancelScan,
                ),
              ],
            ),
          ] else if (s.scanNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              s.scanNote,
              style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          if (!s.discoveryBusy && list.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '没有找到候选。可以直接手填地址，或确认电脑和软路由在同一个局域网后点「重新查找」。',
              style: AppTextStyle.caption1.of(context).copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          for (final c in list) ...[
            const SizedBox(height: 6),
            _CandidateRow(candidate: c, onPick: () => onPick(c)),
          ],
        ],
      ),
    );
  }
}

/// 候选行：IP:端口 · 来源 · 状态 · 类型徽标（非 Ubuntu 用失败语义色标出）· 指纹已信任。
class _CandidateRow extends StatelessWidget {
  final NetCandidate candidate;
  final VoidCallback onPick;
  const _CandidateRow({required this.candidate, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final c = candidate;
    final bk = classifyBanner(c.probe.banner);
    final badge = c.probe.ok && c.probe.banner.isNotEmpty ? bannerBadge(bk, c.probe.banner) : '';
    final badgeColor = bk == BannerKind.dropbear ? tk.fail : tk.textSecondary;
    return PressSurface(
      fill: tk.block,
      shape: AppShape.all(tk.radiusInset),
      onPressed: onPick,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: c.probe.ok ? tk.ok : tk.outline,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${c.host}:${c.port}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote.of(context, emphasized: true).toTabular.copyWith(color: tk.textPrimary),
                  ),
                  Text.rich(
                    TextSpan(
                      style: AppTextStyle.caption1.of(context).copyWith(color: tk.textSecondary),
                      children: [
                        TextSpan(text: '${candidateSourceLabel(c.source)} · ${c.probe.statusText}'),
                        if (badge.isNotEmpty) TextSpan(text: ' · $badge', style: TextStyle(color: badgeColor)),
                        if (c.known) const TextSpan(text: ' · 指纹已信任'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            GlyphIcon(AppGlyphs.chevronForward, size: 16, color: tk.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// 「只连 Ubuntu」门禁卡片：L1 banner 预检（未认证）/ L2 认证后判定（已自动断开）。
class _DeviceGateCard extends StatelessWidget {
  final DeviceGate gate;
  final AppState state;
  const _DeviceGateCard({required this.gate, required this.state});

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final g = gate;
    final bg = tk.warnContainer;
    final fg = tk.onWarnContainer;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: ShapeDecoration(color: bg, shape: AppShape.all(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GlyphIcon(AppGlyphs.warning, size: 17, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  g.title,
                  style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: fg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            g.evidence,
            style: AppTextStyle.caption1.of(context).toTabular.copyWith(color: fg, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          Text(g.body, style: AppTextStyle.caption1.of(context).copyWith(color: fg, height: 1.5)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: state.connecting ? null : () => state.approveDeviceGateAndConnect(),
                icon: const GlyphIcon(AppGlyphs.check),
                label: const Text('仍然连接（不推荐）'),
              ),
              TonalButton(
                size: TonalButtonSize.compact,
                glyph: AppGlyphs.close,
                label: g.stage == DeviceGateStage.banner ? '取消' : '知道了',
                onPressed: state.connecting ? null : state.dismissDeviceGate,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 已连接时的身份条：按设备类型（GrayRouter / Ubuntu 无脚本包 / 非 Ubuntu 已放行）。
class _IdentityBar extends StatelessWidget {
  final AppState state;
  const _IdentityBar({required this.state});

  @override
  Widget build(BuildContext context) {
    final tk = GrTokens.of(context);
    final s = state;
    final d = s.device;
    final kind = d?.kind;
    final host = s.hostname.isNotEmpty ? ' · ${s.hostname}' : '';
    final Color bg;
    final Color fg;
    final String text;
    if (kind == DeviceKind.ubuntu) {
      bg = tk.warnContainer;
      fg = tk.onWarnContainer;
      text = '已连接 · Ubuntu · 未检测到 GrayRouter 脚本包$host';
    } else if (kind == DeviceKind.otherLinux || kind == DeviceKind.unknown) {
      bg = tk.failContainer;
      fg = tk.onFailContainer;
      text = '已连接 · ${d!.describe}（已手动放行）$host';
    } else {
      final gv = (d?.grayVersion ?? '').isNotEmpty ? d!.grayVersion : s.scriptVersion;
      final ver = gv.isEmpty ? '' : ' · GrayRouter $gv';
      bg = tk.okContainer;
      fg = tk.onOkContainer;
      text = '已连接 · Ubuntu 软路由$ver$host';
    }
    final ok = kind == null || kind == DeviceKind.grayRouter;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: ShapeDecoration(color: bg, shape: AppShape.all(16)),
      child: Row(
        children: [
          GlyphIcon(ok ? AppGlyphs.checkCircle : AppGlyphs.warning, size: 16, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote.of(context, emphasized: true).copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
