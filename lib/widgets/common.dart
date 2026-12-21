import 'package:flutter/material.dart';

import '../models/asset_record.dart';
import '../utils/format.dart';

class AppColors {
  static const primary = Color(0xFF6366F1);
  static const text = Color(0xFF1E293B);
  static const textMuted = Color(0xFF64748B);
  static const textSubtle = Color(0xFF94A3B8);
  static const border = Color(0xFFE2E8F0);
  static const gain = Color(0xFF059669);
  static const loss = Color(0xFFDC2626);
  static const save = Color(0xFF10B981);
  static const warning = Color(0xFFF59E0B);

  static Color category(AssetCategory c) => switch (c) {
        AssetCategory.twStock => const Color(0xFF3B82F6),
        AssetCategory.bond => const Color(0xFFA855F7),
        AssetCategory.usStock => const Color(0xFF10B981),
        AssetCategory.cash => const Color(0xFFF59E0B),
      };

  static Color pnl(double v) =>
      v > 0 ? gain : (v < 0 ? loss : textMuted);
}

/// 全頁漸層背景，內容限制最大寬度並置中。
class AppBackground extends StatelessWidget {
  final Widget child;
  const AppBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF8FAFC), Color(0xFFEEF2FF), Color(0xFFF3E8FF)],
          stops: [0.0, 0.6, 1.0],
        ),
      ),
      child: child,
    );
  }
}

class MaxWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const MaxWidth({super.key, required this.child, this.maxWidth = 1100});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1, // 高度貼合內容，避免在底部列等處撐滿整個畫面
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: radius,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class CardHeader extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const CardHeader({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.text,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 損益小標籤：+12,345（+3.21%）
class PnlBadge extends StatelessWidget {
  final double pnl;
  final double? rate;
  final bool compact;

  const PnlBadge({super.key, required this.pnl, this.rate, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.pnl(pnl);
    final text = rate == null
        ? formatSignedAmount(pnl)
        : '${formatSignedAmount(pnl)}（${formatPercent(rate!)}）';
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: compact ? 12 : 13,
        ),
      ),
    );
  }
}

/// 狀態小標籤（已儲存 / 草稿）
class StatusChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

void showAppSnackBar(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: error ? AppColors.loss : AppColors.save,
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// 輸入金額的對話框（例如設定緊急預備金）。
Future<double?> showAmountDialog(
  BuildContext context, {
  required String title,
  required double initial,
  String? helper,
}) {
  final controller = TextEditingController(text: formatAmount(initial));
  return showDialog<double>(
    context: context,
    builder: (c) {
      void submit() {
        final v = parseAmount(controller.text);
        if (v != null) Navigator.pop(c, v);
      }

      return AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [ThousandsInputFormatter()],
          decoration: InputDecoration(
            prefixText: 'NT\$ ',
            helperText: helper,
          ),
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
          FilledButton(onPressed: submit, child: const Text('確定')),
        ],
      );
    },
  );
}
