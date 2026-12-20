// 日志页：认证日志 / 诊断信息 / 深澜体检 三个页签（FlClash 同款 SegmentedControl，支持刷新与复制）。
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/app_state.dart';
import '../glyphs.dart';
import '../widgets.dart';

class LogsPage extends StatefulWidget {
  final AppState state;
  const LogsPage({super.key, required this.state});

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
    final text = _text;
    final hasText = text != null && text.trim().isNotEmpty;
    return PageScroll(
      children: [
        Row(
          children: [
            SizedBox(
              width: 400,
              child: SegmentedControl<int>(
                segments: const [(0, '认证日志'), (1, '诊断信息'), (2, '深澜体检')],
                value: _tab,
                onChanged: (i) {
                  if (i == _tab) return;
                  setState(() => _tab = i);
                  _load();
                },
              ),
            ),
            const SizedBox(width: 12),
            TonalButtonTheme(
              size: TonalButtonSize.section,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: s.busy ? null : _load,
                    icon: GlyphIcon(AppGlyphs.refresh, size: 17),
                    label: const Text('刷新'),
                  ),
                  OutlinedButton.icon(
                    onPressed: hasText
                        ? () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            if (context.mounted) showGrBanner(context, '已复制到剪贴板');
                          }
                        : null,
                    icon: GlyphIcon(AppGlyphs.copy, size: 16),
                    label: const Text('复制'),
                  ),
                ],
              ),
            ),
          ],
        ),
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
