// 设置页（0.7.8 起兼做诊断中心）：顶部 6 段切换——连接与信任 / 认证日志 / 诊断信息 / 深澜体检 / 软件更新 / 外观。
// 0.7.8：日志页并入设置页（导航 5→4），原「日志」页四页签原样迁入（单层，不再嵌套）。
// 0.8.4：新增「外观」段（液态玻璃档位 + 页面切换动画档位，FlClash 同款可选程度）。
// 0.8.4.1：切换动画改为 FlClash 同款三档「无 / 平滑 / 淡出」。
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/theme_presets.dart';
import '../../core/ui_prefs.dart';
import '../glyphs.dart';
import '../theme.dart';
import '../widgets.dart';
import 'update_page.dart';

class SettingsPage extends StatefulWidget {
  final AppState state;
  final void Function(int index)? onNavigate;

  /// 仅预览/截图用：直接落到某个页签（生产恒为 0 = 连接与信任）。
  final int initialTab;

  const SettingsPage({super.key, required this.state, this.onNavigate, this.initialTab = 0});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _user;
  late final TextEditingController _keyPath;
  late final TextEditingController _passphrase;
  late final TextEditingController _password;
  late String _auth;
  late bool _remember;
  bool _obscure = true;
  String? _error;

  // 顶部 6 段：0 连接与信任（本页原四张卡）、1 认证日志、2 诊断信息、3 深澜体检、4 软件更新、5 外观（0.8.4）。
  late int _tab;

  /// 上一次看到的全局刷新时间：顶栏「刷新」完成后 lastSync 变化，当前日志页签随之重新读取。
  DateTime? _lastSyncSeen;
  bool _reloadQueued = false;

  /// 0.9.0.1（D）：底部「OpenWrt 原生功能」长文默认折叠（2–3 行摘要），展开后显示原文。
  bool _nativeExpanded = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 5);
    // 0.9.0.1：一次性深链请求（Hero / 体检的「去更新」）——直接落到目标页签后清空。
    final pendingTab = widget.state.pendingSettingsTab;
    if (pendingTab != null) {
      _tab = pendingTab.clamp(0, 5);
      widget.state.pendingSettingsTab = null;
    }
    widget.state.uiPrefs.addListener(_onPrefs);
    widget.state.addListener(_onState);
    _lastSyncSeen = widget.state.lastSync;
    final c = widget.state.config;
    _host = TextEditingController(text: c.host);
    _port = TextEditingController(text: '${c.port}');
    _user = TextEditingController(text: c.user);
    _keyPath = TextEditingController(text: c.keyPath);
    _passphrase = TextEditingController();
    _password = TextEditingController();
    _auth = c.authType == 'password' ? 'password' : 'key';
    _remember = c.rememberPassword;
    if (_tab != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadLog());
    }
  }

  /// 外观偏好变化（Settings → 外观 的档位切换）后刷新本页选中态。
  void _onPrefs() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    widget.state.uiPrefs.removeListener(_onPrefs);
    _host.dispose();
    _port.dispose();
    _user.dispose();
    _keyPath.dispose();
    _passphrase.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final s = widget.state;
    final port = int.tryParse(_port.text.trim());
    if (port == null) {
      setState(() => _error = '端口必须是数字（默认 22）');
      return;
    }
    if (_auth == 'key' && _keyPath.text.trim().isEmpty) {
      setState(() => _error = '私钥方式需要填写私钥文件路径');
      return;
    }
    if (_auth == 'key' && !File(_keyPath.text.trim()).existsSync()) {
      setState(() => _error = '私钥文件不存在：${_keyPath.text.trim()}');
      return;
    }
    setState(() => _error = null);
    await s.applyConfig(
      host: _host.text,
      port: port,
      user: _user.text,
      authType: _auth,
      keyPath: _keyPath.text,
      passphrase: _passphrase.text,
      password: _password.text,
      rememberPassword: _remember,
    );
    if (mounted) _password.clear();
  }

  /// 自动探测路由器：成功后把找到的地址回填到输入框。
  Future<void> _discover() async {
    await widget.state.discoverRouter();
    if (mounted) setState(() => _host.text = widget.state.config.host);
  }

  Future<void> _browseKey() async {
    // 0.9.0.1（F）：改用项目已有的 file_selector（与配置导入/导出同一个文件选择框实现，不再调 PowerShell 弹框）。
    if (Platform.isAndroid) {
      // Android：选到的私钥复制进应用私有目录（缓存路径会被系统清）。
      try {
        final f = await openFile();
        if (f == null) return;
        final dir = Directory('${AppConfig.dirPath}${Platform.pathSeparator}keys');
        if (!await dir.exists()) await dir.create(recursive: true);
        final safeName = (f.name.isEmpty ? 'id_key' : f.name).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final dest = '${dir.path}${Platform.pathSeparator}$safeName';
        await File(dest).writeAsBytes(await f.readAsBytes(), flush: true);
        if (mounted) setState(() => _keyPath.text = dest);
      } catch (e) {
        if (mounted) showGrBanner(context, '无法选择私钥文件：$e', error: true);
      }
      return;
    }
    try {
      final f = await openFile();
      if (f != null && mounted) {
        setState(() => _keyPath.text = f.path);
      }
    } catch (e) {
      if (mounted) showGrBanner(context, '无法打开文件选择框：$e', error: true);
    }
  }

  /// 设置页不再单独放「刷新」按钮（顶栏「刷新」是唯一入口）：全局刷新完成（lastSync 变化）后，
  /// 若正停在认证日志 / 诊断信息页签，把对应文本也重新读一遍。
  /// 深澜体检结果（srunCheck）已由 AppState._refreshInner 随全局刷新一起更新，无需再读一次。
  void _onState() {
    final s = widget.state;
    if (!mounted) return;
    if (s.lastSync == _lastSyncSeen) return;
    _lastSyncSeen = s.lastSync;
    if (_tab < 1 || _tab > 3) return;
    if (_tab == 3) return;
    if (!s.connected || s.busy || s.connecting) return;
    if (_reloadQueued) return;
    _reloadQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reloadQueued = false;
      if (mounted) _loadLog();
    });
  }

  Future<void> _loadLog() async {
    final s = widget.state;
    if (!s.connected || s.busy || s.connecting) return;
    switch (_tab) {
      case 1:
        await s.loadLogs();
      case 2:
        await s.loadDiag();
      case 3:
        await s.loadSrunCheck();
    }
  }

  String? get _logText {
    final s = widget.state;
    switch (_tab) {
      case 1:
        return s.logsText;
      case 2:
        return s.diagText;
      default:
        return s.srunCheck?.text;
    }
  }

  /// 顶部 6 段导航：设置与日志同层平铺，一次点击直达（不嵌套第二层页签）。
  Widget _hubHeader(BuildContext context, AppState s, {required bool hasText}) {
    final logging = _tab >= 1 && _tab <= 3;
    return LayoutBuilder(
      builder: (context, box) {
        // 6 段页签 660 封顶；右侧只给「复制到剪贴板」按钮留位（刷新统一在顶栏，0.8.5.1 去重），
        // 窄窗自动收窄（分段文字省略）而不是溢出。
        final reserve = logging ? 12.0 + 52.0 : 0.0;
        final width = math.min(660.0, math.max(0.0, box.maxWidth - reserve));
        return Row(
          children: [
            SizedBox(
              width: width,
              child: SegmentedControl<int>(
                segments: const [
                  (0, '连接与信任'),
                  (1, '认证日志'),
                  (2, '诊断信息'),
                  (3, '深澜体检'),
                  (4, '软件更新'),
                  (5, '外观'),
                ],
                value: _tab,
                onChanged: (i) {
                  if (i == _tab) return;
                  setState(() => _tab = i);
                  _loadLog();
                },
              ),
            ),
            if (logging) ...[
              const SizedBox(width: 12),
              TonalButtonTheme(
                glass: true,
                size: TonalButtonSize.bar,
                child: TonalButtonGroup(
                  size: TonalButtonSize.bar,
                  children: [
                    IconButton(
                      tooltip: '复制到剪贴板',
                      onPressed: hasText
                          ? () async {
                              await Clipboard.setData(ClipboardData(text: _logText!));
                              if (context.mounted) showGrBanner(context, '已复制到剪贴板');
                            }
                          : null,
                      icon: const GlyphIcon(AppGlyphs.copy),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _logTab(BuildContext context, AppState s) {
    if (!s.connected) {
      return PageScroll(
        children: [
          _hubHeader(context, s, hasText: false),
          const SizedBox(height: 14),
          const EmptyHint(glyph: AppGlyphs.wifiOff, title: '尚未连接路由器', desc: '连接成功后才会显示认证日志与诊断信息。'),
        ],
      );
    }
    final cs = context.colorScheme;
    final text = _logText;
    final hasText = text != null && text.trim().isNotEmpty;
    return PageScroll(
      children: [
        _hubHeader(context, s, hasText: hasText),
        const SizedBox(height: 14),
        GrCard(
          radius: 28,
          padding: const EdgeInsets.all(12),
          child: hasText
              ? MonoBox(text, maxHeight: 560)
              : Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    s.busy ? '正在读取…' : '暂无内容。',
                    style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    if (_tab == 0) {
      final c = s.config;
      return PageScroll(
        children: [
          _hubHeader(context, s, hasText: false),
          const SizedBox(height: 14),
          _connectionCard(s),
          const SizedBox(height: 14),
          _trustCard(context, s, c),
          const SizedBox(height: 14),
          _nativeCard(s),
          const SizedBox(height: 14),
          _aboutCard(),
        ],
      );
    }
    if (_tab == 4) {
      // 0.7.7：软件更新并入日志；0.7.8 起为设置页第 5 段（更新面板自带连接检查与全部内容）。
      return PageScroll(
        children: [
          _hubHeader(context, s, hasText: false),
          const SizedBox(height: 14),
          UpdatePanel(state: s, onNavigate: widget.onNavigate ?? (_) {}),
        ],
      );
    }
    if (_tab == 5) {
      // 0.8.4：外观——液态玻璃档位 + 页面切换动画档位（不依赖路由器连接）。
      return PageScroll(
        children: [
          _hubHeader(context, s, hasText: false),
          const SizedBox(height: 14),
          _appearanceCard(context, s),
        ],
      );
    }
    return _logTab(context, s);
  }

  /// 设置 → 外观（0.8.4 起）：像 FlClash 一样把液态玻璃与切换动画做成可选档位。
  /// 0.8.4.1：切换动画改为 FlClash 同款三档「无 / 平滑 / 淡出」（平滑 = 手机同款水平翻页滑动）。
  /// 0.9.1.1：多主题——8 套内置主题预设 + 深色/浅色/跟随系统 + 纯黑背景（OLED），点选立即生效。
  /// 只改本机界面观感（ui_prefs.json），不改路由器任何配置。
  Widget _appearanceCard(BuildContext context, AppState s) {
    final cs = context.colorScheme;
    final prefs = s.uiPrefs;
    final labelStyle = AppTextStyle.footnote
        .of(context, emphasized: true)
        .copyWith(color: cs.onSurfaceVariant);
    final hintStyle = AppTextStyle.caption1
        .of(context)
        .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 12);
    // 主题预览用的实际亮度：跟随系统时取当前系统亮度，预览与真实生效一致。
    final effectiveDark = switch (prefs.brightnessMode) {
      ThemeBrightnessMode.dark => true,
      ThemeBrightnessMode.light => false,
      ThemeBrightnessMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    final previewBrightness = effectiveDark ? Brightness.dark : Brightness.light;
    final isDefault = prefs.isDefault;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GrIconBox(AppGlyphs.liquidGlass, cs.primary, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '外观',
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (isDefault)
                const StatusPill('默认', tone: GrTone.info)
              else
                const StatusPill('已自定义', tone: GrTone.warn),
            ],
          ),
          const SizedBox(height: 20),
          Text('主题', style: labelStyle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in kThemePresets)
                _ThemeSwatch(
                  key: ValueKey('gr-theme-${p.id}'),
                  preset: p,
                  selected: prefs.themeId == p.id,
                  previewBrightness: previewBrightness,
                  onTap: () {
                    prefs.setTheme(p.id);
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('当前：${prefs.themePreset.name} · ${prefs.themePreset.source}', style: hintStyle),
          const SizedBox(height: 20),
          Text('明暗', style: labelStyle),
          const SizedBox(height: 8),
          SizedBox(
            width: 440,
            child: SegmentedControl<ThemeBrightnessMode>(
              segments: const [
                (ThemeBrightnessMode.dark, '深色（默认）'),
                (ThemeBrightnessMode.light, '浅色'),
                (ThemeBrightnessMode.system, '跟随系统'),
              ],
              value: prefs.brightnessMode,
              onChanged: (v) {
                prefs.setBrightnessMode(v);
              },
            ),
          ),
          if (prefs.brightnessMode != ThemeBrightnessMode.light) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: Text('纯黑背景（OLED）', style: labelStyle)),
                const SizedBox(width: 12),
                GrSwitch(
                  key: const ValueKey('gr-oled-switch'),
                  value: prefs.pureBlack,
                  semanticLabel: '纯黑背景（OLED）',
                  onChanged: (v) {
                    prefs.setPureBlack(v);
                  },
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Text('液态玻璃', style: labelStyle),
          const SizedBox(height: 8),
          SizedBox(
            width: 440,
            child: SegmentedControl<GlassMode>(
              segments: const [
                (GlassMode.off, '关闭'),
                (GlassMode.standard, '标准'),
                (GlassMode.ultra, '极致（默认）'),
              ],
              value: prefs.glass,
              onChanged: (v) {
                prefs.setGlass(v);
              },
            ),
          ),
          const SizedBox(height: 20),
          Text('页面切换动画', style: labelStyle),
          const SizedBox(height: 8),
          SizedBox(
            width: 440,
            child: SegmentedControl<MotionMode>(
              segments: const [
                (MotionMode.none, '无'),
                (MotionMode.smooth, '平滑（默认）'),
                (MotionMode.fade, '淡出'),
              ],
              value: prefs.motion,
              onChanged: (v) {
                prefs.setMotion(v);
              },
            ),
          ),
          const SizedBox(height: 18),
          TonalButtonTheme(
            size: TonalButtonSize.section,
            child: TonalButton(
              size: TonalButtonSize.section,
              glyph: AppGlyphs.refresh,
              label: '恢复默认外观',
              onPressed: isDefault
                  ? null
                  : () async {
                      await prefs.resetDefaults();
                      if (context.mounted) showGrBanner(context, '已恢复默认外观');
                    },
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    BuildContext context, {
    required String label,
    required TextEditingController controller,
    String? hint,
    int flex = 1,
    bool obscure = false,
    Widget? suffix,
    bool enabled = true,
  }) {
    final cs = context.colorScheme;
    final column = Column(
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
          enabled: enabled,
          obscureText: obscure,
          style: AppTextStyle.subheadline.of(context).copyWith(color: cs.onSurface),
          decoration: InputDecoration(hintText: hint, suffixIcon: suffix),
        ),
      ],
    );
    return flex == 1 ? column : Expanded(flex: flex, child: column);
  }

  Widget _connectionCard(AppState s) {
    final cs = context.colorScheme;
    final busy = s.busy;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GrIconBox(AppGlyphs.settings, cs.primary, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '连接设置',
                      style: AppTextStyle.title3
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (s.connecting)
                const StatusPill('连接中…', tone: GrTone.info)
              else if (s.connected)
                const StatusPill('已连接', tone: GrTone.ok)
              else
                const StatusPill('未连接', tone: GrTone.warn),
            ],
          ),
          if (s.connError != null && !s.connected) ...[
            const SizedBox(height: 12),
            InfoBanner(s.connError!, tone: GrTone.fail, glyph: AppGlyphs.error),
          ],
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _field(
                context,
                label: '路由器地址',
                controller: _host,
                hint: '留空自动发现（如 192.168.168.1）',
                flex: 4,
                enabled: !busy,
              ),
              const SizedBox(width: 12),
              _field(
                context,
                label: 'SSH 端口',
                controller: _port,
                hint: '22',
                flex: 2,
                enabled: !busy,
              ),
              const SizedBox(width: 12),
              _field(
                context,
                label: '用户名',
                controller: _user,
                hint: 'root',
                flex: 2,
                enabled: !busy,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              TonalButtonTheme(
                size: TonalButtonSize.section,
                child: TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.search,
                  label: s.connecting || s.busy ? '探测中…' : '自动探测路由器',
                  onPressed: busy ? null : _discover,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            '登录方式',
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 380,
            child: SegmentedControl<String>(
              segments: const [('key', '私钥登录（推荐）'), ('password', '密码登录')],
              value: _auth,
              onChanged: (v) {
                if (busy) return;
                setState(() => _auth = v);
              },
            ),
          ),
          const SizedBox(height: 16),
          if (_auth == 'key') ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _field(
                    context,
                    label: '私钥文件路径',
                    controller: _keyPath,
                    hint: r'C:\Users\你\.ssh\id_rsa',
                    enabled: !busy,
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: TonalButton(
                    size: TonalButtonSize.section,
                    glyph: AppGlyphs.importFile,
                    label: '浏览…',
                    onPressed: busy ? null : _browseKey,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _field(
              context,
              label: '私钥口令（可选）',
              controller: _passphrase,
              obscure: true,
              enabled: !busy,
            ),
          ] else ...[
            _field(
              context,
              label: '路由器密码',
              controller: _password,
              hint: '留空则使用已保存的密码',
              obscure: _obscure,
              enabled: !busy,
              suffix: MinIconButtonTheme(
                child: IconButton(
                  tooltip: _obscure ? '显示密码' : '隐藏密码',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: GlyphIcon(_obscure ? AppGlyphs.eye : AppGlyphs.eyeOff, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: busy ? null : () => setState(() => _remember = !_remember),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '记住密码',
                        style: AppTextStyle.subheadline
                            .of(context)
                            .copyWith(color: cs.onSurface, height: 1.4),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Checkbox(
                      value: _remember,
                      onChanged: busy ? null : (v) => setState(() => _remember = v ?? false),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: AppTextStyle.footnote.of(context).copyWith(color: cs.error, fontSize: 13),
            ),
          ],
          const SizedBox(height: 18),
          TonalButtonTheme(
            size: TonalButtonSize.section,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: busy || s.connecting ? null : _apply,
                  icon: GlyphIcon(AppGlyphs.link, size: 18),
                  label: Text(s.connected ? '保存并重新连接' : '保存并连接'),
                ),
                TonalButton(
                  size: TonalButtonSize.section,
                  glyph: AppGlyphs.block,
                  label: '断开连接',
                  onPressed: s.connected && !busy ? s.disconnect : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _trustCard(BuildContext context, AppState s, AppConfig c) {
    final cs = context.colorScheme;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GrIconBox(AppGlyphs.lock, cs.success, size: 46),
              const SizedBox(width: 12),
              Text(
                '安全与信任',
                style: AppTextStyle.title3
                    .of(context, emphasized: true)
                    .copyWith(color: cs.onSurface),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '首次连接自动记住主机指纹；指纹变化时会拒绝连接。',
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: cs.onSurfaceVariant, height: 1.55, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: ShapeDecoration(
              color: SurfaceLevel.inset.colorOf(cs),
              shape: AppShape.all(16),
            ),
            child: SelectableText(
              c.hostKey.isEmpty ? '尚未信任任何主机密钥' : c.hostKey,
              style: TextStyle(
                fontFamily: 'JetBrainsMono',
                fontFamilyFallback: const ['Consolas', 'Courier New'],
                fontSize: 12,
                height: 1.5,
                color: c.hostKey.isEmpty ? cs.outline : cs.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TonalButton(
                size: TonalButtonSize.section,
                glyph: AppGlyphs.refresh,
                label: '重置信任指纹',
                onPressed: s.busy || c.hostKey.isEmpty
                    ? null
                    : () async {
                        final ok = await confirmDialog(
                          context,
                          title: '重置信任指纹',
                          message: '将清除已记住的主机指纹并断开连接；下次连接会重新信任新指纹。',
                          confirmLabel: '重置并断开',
                          danger: true,
                        );
                        if (ok) await s.resetHostKey();
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _nativeCard(AppState s) {
    final cs = context.colorScheme;
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GrIconBox(AppGlyphs.openExternal, cs.primary, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'OpenWrt 原生功能',
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // 0.9.0.1（D）：长文默认折叠为一行摘要，展开后显示原文（内容一字不删）。
          if (!_nativeExpanded) ...[
            Text(
              'Wi-Fi、重启、改密码、固件升级等请到 LuCI 操作。',
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
            ),
            const SizedBox(height: 10),
            TonalButtonTheme(
              size: TonalButtonSize.section,
              child: TonalButton(
                size: TonalButtonSize.section,
                glyph: AppGlyphs.chevronDown,
                label: '展开全部',
                onPressed: () => setState(() => _nativeExpanded = true),
              ),
            ),
          ] else ...[
            MonoBox(s.nativeHelpText, maxHeight: 300),
            const SizedBox(height: 10),
            TonalButtonTheme(
              size: TonalButtonSize.section,
              child: TonalButton(
                size: TonalButtonSize.section,
                glyph: AppGlyphs.chevronUp,
                label: '收起',
                onPressed: () => setState(() => _nativeExpanded = false),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _aboutCard() {
    final cs = context.colorScheme;
    final pkg = widget.state.packageVersion.isEmpty ? '未内置' : 'v${widget.state.packageVersion}';
    return GrCard(
      radius: 28,
      padding: const EdgeInsets.all(22),
      child: Row(
        children: [
          GrIconBox(AppGlyphs.dashboard, cs.primary, size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GrayRouter Desk',
                  style: AppTextStyle.title3
                      .of(context, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
                const SizedBox(height: 4),
                Text(
                  '桌面端 v$kAppVersion · 内置安装包 $pkg · GPL-3.0',
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant, height: 1.5, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 外观 → 主题 的预览小卡（0.9.1.1）：按当前实际明暗展示该预设的面板底色 + 主/第三/第二色点，
/// 点选立即生效；选中态用当前主题的主色描边（沿用 PressSurface 的按压/焦点反馈）。
class _ThemeSwatch extends StatelessWidget {
  final ThemePreset preset;
  final bool selected;
  final Brightness previewBrightness;
  final VoidCallback onTap;

  const _ThemeSwatch({
    super.key,
    required this.preset,
    required this.selected,
    required this.previewBrightness,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final preview = buildGrTheme(previewBrightness, preset: preset).colorScheme;
    return PressSurface(
      fill: preview.surface,
      shape: AppShape.all(14),
      side: BorderSide(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 2 : 1),
      selected: selected,
      onPressed: onTap,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dot(preview.primary),
              const SizedBox(width: 5),
              _dot(preview.tertiary),
              const SizedBox(width: 5),
              _dot(preview.secondary),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            preset.name,
            style: AppTextStyle.footnote.of(context, emphasized: selected).copyWith(
              color: selected ? cs.primary : cs.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dot(Color color) => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}
