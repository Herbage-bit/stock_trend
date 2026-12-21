import 'package:assest_tracking/utils/format.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

TextEditingValue _type(String text, {int? cursor}) {
  return ThousandsInputFormatter().formatEditUpdate(
    TextEditingValue.empty,
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor ?? text.length),
    ),
  );
}

void main() {
  group('formatAmount', () {
    test('千分位與小數', () {
      expect(formatAmount(0), '0');
      expect(formatAmount(999), '999');
      expect(formatAmount(1000), '1,000');
      expect(formatAmount(1234567.5), '1,234,567.5');
      expect(formatAmount(1234567.0), '1,234,567');
      expect(formatAmount(-1234.56), '-1,234.56');
      expect(formatAmount(1234.567, maxDecimals: 0), '1,235');
    });

    test('帶正負號', () {
      expect(formatSignedAmount(1200), '+1,200');
      expect(formatSignedAmount(-1200), '-1,200');
      expect(formatSignedAmount(0), '0');
      expect(formatSignedAmount(-1136079.64), '-1,136,080');
      expect(formatSignedAmount(0.2), '0');
    });

    test('萬為單位', () {
      expect(formatWan(9999), '9,999');
      expect(formatWan(300000), '30萬');
      expect(formatWan(1234567), '123.46萬');
    });

    test('百分比', () {
      expect(formatPercent(3.256), '+3.26%');
      expect(formatPercent(-1.5), '-1.50%');
      expect(formatPercent(40, signed: false), '40.00%');
    });
  });

  group('parseAmount', () {
    test('接受千分位，空字串為 0，亂打回傳 null', () {
      expect(parseAmount('1,234,567'), 1234567);
      expect(parseAmount(' 12,000.5 '), 12000.5);
      expect(parseAmount(''), 0);
      expect(parseAmount('abc'), isNull);
    });
  });

  group('ThousandsInputFormatter', () {
    test('輸入時加上千分位', () {
      expect(_type('1234567').text, '1,234,567');
      expect(_type('1234.5').text, '1,234.5');
      expect(_type('1234.567').text, '1,234.56');
      expect(_type('12a3').text, '123');
      expect(_type('1.2.3').text, '1.23');
      expect(_type('007').text, '7');
      expect(_type('').text, '');
    });

    test('游標停在同一個數字後面', () {
      // 在 "1234" 的 "12" 後面輸入 → 游標應在 "1,2" 後面
      final v = _type('1234', cursor: 2);
      expect(v.text, '1,234');
      expect(v.selection.baseOffset, 3);
    });
  });

  group('日期', () {
    test('dateKey / parseDateKey', () {
      expect(dateKey(DateTime(2026, 3, 5)), '2026/03/05');
      expect(parseDateKey('2026/03/05'), DateTime(2026, 3, 5));
      expect(parseDateKey('bad'), isNull);
    });
  });
}
