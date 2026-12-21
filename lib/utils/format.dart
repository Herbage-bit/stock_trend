import 'package:flutter/services.dart';

/// 金額加上千分位，小數最多兩位（尾端 0 去掉）。例：1234567.5 → 1,234,567.5
String formatAmount(double value, {int maxDecimals = 2}) {
  final negative = value < 0;
  var text = value.abs().toStringAsFixed(maxDecimals);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
  final parts = text.split('.');
  final intPart = _groupThousands(parts[0]);
  final result = parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
  return negative && result != '0' ? '-$result' : result;
}

/// 帶正負號的金額（預設取整數），例：+12,345 / -800
String formatSignedAmount(double value, {int maxDecimals = 0}) {
  final text = formatAmount(value, maxDecimals: maxDecimals);
  return value > 0 && text != '0' ? '+$text' : text;
}

/// 以「萬」為單位的簡短金額，例：1,234,567 → 123.46萬
String formatWan(double value, {int decimals = 2}) {
  if (value.abs() < 10000) return formatAmount(value, maxDecimals: 0);
  return '${formatAmount(value / 10000, maxDecimals: decimals)}萬';
}

/// 百分比，例：3.256 → +3.26%
String formatPercent(double value, {bool signed = true}) {
  final text = '${value.abs().toStringAsFixed(2)}%';
  if (!signed) return value < 0 ? '-$text' : text;
  if (value > 0) return '+$text';
  if (value < 0) return '-$text';
  return text;
}

String _groupThousands(String digits) {
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// 解析使用者輸入的金額（允許千分位逗號與空白）。空字串回傳 0；無法解析回傳 null。
double? parseAmount(String input) {
  final cleaned = input.replaceAll(RegExp(r'[,\s]'), '');
  if (cleaned.isEmpty) return 0;
  return double.tryParse(cleaned);
}

/// 輸入時即時加上千分位；只接受數字與一個小數點（預設最多兩位小數）。
class ThousandsInputFormatter extends TextInputFormatter {
  final int maxDecimals;
  ThousandsInputFormatter({this.maxDecimals = 2});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var raw = newValue.text.replaceAll(RegExp(r'[^0-9.]'), '');
    final firstDot = raw.indexOf('.');
    if (firstDot != -1) {
      final decimals = raw.substring(firstDot + 1).replaceAll('.', '');
      raw = '${raw.substring(0, firstDot)}.'
          '${decimals.length > maxDecimals ? decimals.substring(0, maxDecimals) : decimals}';
    }
    if (raw.isEmpty) return const TextEditingValue();

    // 游標前有幾個「有效字元」（數字或小數點），格式化後放回同樣位置
    final cursor = newValue.selection.baseOffset.clamp(0, newValue.text.length);
    final significantBefore = newValue.text
        .substring(0, cursor)
        .replaceAll(RegExp(r'[^0-9.]'), '')
        .length;

    final parts = raw.split('.');
    var intPart = parts[0].replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final removedZeros = parts[0].length - intPart.length;
    if (intPart.isEmpty) intPart = '0';
    final formatted = parts.length > 1
        ? '${_groupThousands(intPart)}.${parts[1]}'
        : _groupThousands(intPart);

    var target = (significantBefore - removedZeros).clamp(0, raw.length);
    var offset = 0;
    var seen = 0;
    while (offset < formatted.length && seen < target) {
      if (formatted[offset] != ',') seen++;
      offset++;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

/// 日期 ↔ 字串（Firestore 上的格式為 yyyy/MM/dd）
String dateKey(DateTime d) =>
    '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

DateTime? parseDateKey(String s) {
  final p = s.split('/');
  if (p.length != 3) return null;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]), d = int.tryParse(p[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

String todayKey() => dateKey(DateTime.now());
