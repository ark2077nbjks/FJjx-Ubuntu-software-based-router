// 日志页：认证日志 / 诊断信息 / 深澜体检 三个查看页签（支持刷新与复制）。
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../theme.dart';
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
          EmptyHint(icon: Icons.wifi_off_rounded, title: '尚未连接路由器', desc: '连接成功后才会显示认证日志与诊断信息。'),
        ],
      );
    }
    final s = widget.state;
    final text = _text;
    final hasText = text != null && text.trim().isNotEmpty;
    return PageScroll(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _tabBtn(0, '认证日志', Icons.receipt_long_outlined),
            _tabBtn(1, '诊断信息', Icons.monitor_heart_outlined),
            _tabBtn(2, '深澜体检', Icons.fact_check_outlined),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: s.busy ? null : _load,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('刷新'),
            ),
            OutlinedButton.icon(
              onPressed: hasText
                  ? () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制到剪贴板'), duration: Duration(seconds: 2)),
                        );
                      }
                    }
                  : null,
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('复制'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        GrCard(
          padding: const EdgeInsets.all(14),
          child: hasText
              ? MonoBox(text, maxHeight: 560)
              : Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    s.busy ? '正在读取…' : '暂无内容，点击「刷新」重新读取。',
                    style: const TextStyle(fontSize: 12.5, color: GrColors.subtext),
                  ),
                ),
        ),
        const SizedBox(height: 12),
        Text(
          _tab == 0
              ? '认证日志来自路由器运行时文件 /tmp/grayrouter-srun.log、/tmp/grayrouter-srun.last 与守护日志（已脱敏，重启后清空）。'
              : (_tab == 1
                  ? '诊断信息由路由器端 grayrouter-owrt diag 生成：系统、网络、组件、nft 表与最近日志。'
                  : '深澜体检由路由器端 grayrouter-owrt srun check 生成：模式、接口、联网探测、配置、自动认证与建议。'),
          style: const TextStyle(fontSize: 11.5, color: GrColors.faint, height: 1.55),
        ),
      ],
    );
  }

  Widget _tabBtn(int i, String label, IconData icon) {
    final sel = _tab == i;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: sel ? GrColors.primary.withValues(alpha: 0.55) : GrColors.border),
    );
    return Material(
      color: sel ? GrColors.primary.withValues(alpha: 0.18) : GrColors.card,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (_tab == i) return;
          setState(() => _tab = i);
          _load();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: sel ? GrColors.primary : GrColors.subtext),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                  color: sel ? GrColors.primary : GrColors.subtext,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
