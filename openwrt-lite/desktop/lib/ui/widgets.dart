// 通用小组件：卡片、状态胶囊、区块标题、空态、横幅、确认框、等宽文本块。
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

class GrCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  final double radius;

  const GrCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.borderColor,
    this.onTap,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? GrColors.card;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor ?? GrColors.border),
    );
    if (onTap != null) {
      return Material(
        color: c,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );
    }
    return Material(color: c, shape: shape, child: Padding(padding: padding, child: child));
  }
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const StatusPill(this.label, this.color, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color, height: 1.15),
          ),
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final IconData? icon;

  const SectionTitle(this.text, {super.key, this.trailing, this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: GrColors.primary),
            const SizedBox(width: 6),
          ],
          Text(
            text,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: GrColors.subtext, letterSpacing: 0.4),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

class PageScroll extends StatelessWidget {
  final List<Widget> children;
  const PageScroll({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(26, 18, 26, 30),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class GrIconBox extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const GrIconBox(this.icon, this.color, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, color: color, size: size * 0.52),
    );
  }
}

class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String desc;
  final Widget? action;

  const EmptyHint({super.key, required this.icon, required this.title, required this.desc, this.action});

  @override
  Widget build(BuildContext context) {
    return GrCard(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
      child: Column(
        children: [
          GrIconBox(icon, GrColors.primary, size: 56),
          const SizedBox(height: 16),
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: GrColors.text)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(desc, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: GrColors.subtext, height: 1.6)),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    );
  }
}

class InfoBanner extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;

  const InfoBanner(this.text, {super.key, this.color = GrColors.warn, this.icon = Icons.info_outline});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12.5, color: color.withValues(alpha: 0.95), height: 1.55)),
          ),
        ],
      ),
    );
  }
}

class MonoBox extends StatelessWidget {
  final String text;
  final double maxHeight;

  const MonoBox(this.text, {super.key, this.maxHeight = 380});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: GrColors.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: GrColors.border),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          text,
          style: const TextStyle(
            fontFamily: 'Consolas',
            fontFamilyFallback: ['Cascadia Mono', 'Courier New'],
            fontSize: 12,
            color: Color(0xFFC9D3E3),
            height: 1.55,
          ),
        ),
      ),
    );
  }
}

Color checkStatusColor(String status) {
  switch (status) {
    case 'pass':
      return GrColors.ok;
    case 'warn':
      return GrColors.warn;
    case 'fail':
      return GrColors.fail;
    default:
      return GrColors.info;
  }
}

IconData checkStatusIcon(String status) {
  switch (status) {
    case 'pass':
      return Icons.check_circle_rounded;
    case 'warn':
      return Icons.warning_amber_rounded;
    case 'fail':
      return Icons.cancel_rounded;
    default:
      return Icons.info_rounded;
  }
}

String checkStatusCn(String status) {
  switch (status) {
    case 'pass':
      return '通过';
    case 'warn':
      return '警告';
    case 'fail':
      return '不足';
    default:
      return '提示';
  }
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(message),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消', style: TextStyle(color: GrColors.subtext)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: danger ? GrColors.fail : GrColors.primary),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}
