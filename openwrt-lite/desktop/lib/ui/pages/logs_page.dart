// 日志页：认证日志 / 诊断信息 / 深澜体检 / 软件更新 四个页签（0.7.7 更新页并入；FlClash 同款 SegmentedControl）。
import 'update_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../glyphs.dart';
import '../widgets.dart';

class LogsPage extends StatefulWidget {
  final AppState state;
  final void Function(int index)? onNavigate;

  const LogsPage({super.key, required this.state, this.onNavigate});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final s = widget.state;
    if (!s.connected || s.busy) return;
    switch (_tab) {
      case 0:
        await s.loadLogs();
      case 1:
        await s.loadDiag();
      default:
        await s.loadSrunCheck();
    }
  }

  String? get _text {
    final s = widget.state;
    switch (_tab) {
      case 0:
        return s.logsText;
      case 1:
        return s.diagText;
      default:
        return s.srunCheck?.text;
    }
  }

  Widget _buildHeader(BuildContext context, AppState s, {required bool hasText, bool tabOnly = false}) {
    return Row(
      children: [
        SizedBox(
          width: 480,
          child: SegmentedControl<int>(
            segments: const [(0, '认证日志'), (1, '诊断信息'), (2, '深澜体检'), (3, '软件更新')],
            value: _tab,
            onChanged: (i) {
              if (i == _tab) return;
              setState(() => _tab = i);
              _load();
            },
          ),
        ),
        const SizedBox(width: 12),
        if (!tabOnly)
          TonalButtonTheme(
            glass: true,
            size: TonalButtonSize.bar,
            child: TonalButtonGroup(
              size: TonalButtonSize.bar,
              children: [
                IconButton(
                  tooltip: '刷新',
                  onPressed: s.busy ? null : _load,
                  icon: const GlyphIcon(AppGlyphs.refresh),
                ),
                IconButton(
                  tooltip: '复制到剪贴板',
                  onPressed: hasText
                      ? () async {
                          await Clipboard.setData(ClipboardData(text: _text!));
                          if (context.mounted) showGrBanner(context, '已复制到剪贴板');
                        }
                      : null,
                  icon: const GlyphIcon(AppGlyphs.copy),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.state.connected) {
      return const PageScroll(
        children: [
          EmptyHint(glyph: AppGlyphs.wifiOff, title: '尚未连接路由器', desc: '连接成功后才会显示认证日志与诊断信息。'),
        ],
      );
    }
    final cs = context.colorScheme;
    final s = widget.state;
    // 0.7.7：更新并入本页第四页签（更新面板自带连接检查与全部内容）。
    if (_tab == 3) {
      return PageScroll(
        children: [
          _buildHeader(context, s, hasText: false, tabOnly: true),
          const SizedBox(height: 14),
          UpdatePanel(state: s, onNavigate: widget.onNavigate ?? (_) {}),
        ],
      );
    }
    final text = _text;
    final hasText = text != null && text.trim().isNotEmpty;
    return PageScroll(
      children: [
        _buildHeader(context, s, hasText: hasText),
        const SizedBox(height: 14),
        GrCard(
          radius: 28,
          padding: const EdgeInsets.all(12),
          child: hasText
              ? MonoBox(text, maxHeight: 560)
              : Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    s.busy ? '正在读取…' : '暂无内容，点击「刷新」重新读取。',
                    style: AppTextStyle.footnote.of(context).copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            _tab == 0
                ? '认证日志来自路由器运行时文件 /tmp/grayrouter-srun.log、/tmp/grayrouter-srun.last 与守护日志（已脱敏，重启后清空）。'
                : (_tab == 1
                    ? '诊断信息由路由器端 grayrouter-owrt diag 生成：系统、网络、组件、nft 表与最近日志。'
                    : '深澜体检由路由器端 grayrouter-owrt srun check 生成：模式、接口、联网探测、配置、自动认证与建议。'),
            style: AppTextStyle.caption1.of(context).copyWith(color: cs.outline, height: 1.55),
          ),
        ),
      ],
    );
  }
}
