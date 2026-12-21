import 'package:flutter/material.dart';

import '../utils/format.dart';
import 'common.dart';

/// 金額輸入框：即時千分位、NT$ 前綴、可顯示上次數值。
class MoneyField extends StatefulWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  /// 上一筆紀錄的同欄位數值；有值且與目前不同時顯示在下方。
  final double? previous;

  /// 前綴（預設 NT$）與最多小數位數。
  final String prefix;
  final int decimals;

  /// 額外說明，優先於「上次」提示。
  final String? helper;

  /// 欄位右側的按鈕等。
  final Widget? suffix;

  const MoneyField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.previous,
    this.prefix = 'NT\$ ',
    this.decimals = 2,
    this.helper,
    this.suffix,
  });

  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();

  String _textFor(double v) =>
      v == 0 ? '' : formatAmount(v, maxDecimals: widget.decimals);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _textFor(widget.value));
    _focus.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(MoneyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部換了資料（切換日期、重新載入）時同步顯示；使用者正在輸入時不打擾。
    final current = parseAmount(_controller.text);
    if (current != widget.value && !_focus.hasFocus) {
      _controller.text = _textFor(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prev = widget.previous;
    final showPrev = prev != null && prev != widget.value;
    return TextField(
      controller: _controller,
      focusNode: _focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [ThousandsInputFormatter(maxDecimals: widget.decimals)],
      textAlign: TextAlign.right,
      style: const TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: 16,
        color: AppColors.text,
      ),
      decoration: InputDecoration(
        labelText: widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
        hintText: '0',
        hintStyle: const TextStyle(color: Colors.black26),
        prefixText: widget.prefix,
        prefixStyle: const TextStyle(color: AppColors.textSubtle, fontSize: 13),
        suffixIcon: widget.suffix,
        helperText: widget.helper ??
            (showPrev ? '上次 ${formatAmount(prev, maxDecimals: widget.decimals)}' : null),
        helperMaxLines: 2,
        helperStyle: const TextStyle(color: AppColors.textSubtle, fontSize: 11),
        isDense: true,
        filled: true,
        fillColor: _focus.hasFocus ? Colors.white : const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
      onChanged: (text) => widget.onChanged(parseAmount(text) ?? 0),
    );
  }
}
