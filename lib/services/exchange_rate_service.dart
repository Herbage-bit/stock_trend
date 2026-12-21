import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../utils/format.dart';

/// 依日期查詢美元兌新台幣匯率。
///
/// 資料來源：fawazahmed0/currency-api（免費、免金鑰、每日更新，可查歷史日期），
/// 主站 jsDelivr，備援 Cloudflare Pages。只會送出日期，不含任何個人資料。
class ExchangeRateService {
  final http.Client _client;
  final Duration timeout;
  final Map<String, double> _cache = {};

  ExchangeRateService({http.Client? client, this.timeout = const Duration(seconds: 8)})
      : _client = client ?? http.Client();

  static List<Uri> _urlsFor(String apiDate) => [
        Uri.parse(
            'https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@$apiDate/v1/currencies/usd.min.json'),
        Uri.parse('https://$apiDate.currency-api.pages.dev/v1/currencies/usd.min.json'),
      ];

  /// 回傳 [date]（yyyy/MM/dd）當天 1 USD = ? TWD，取到小數第三位；查不到回傳 null。
  /// 今天或未來的日期若還沒有資料，改用最新一筆。
  Future<double?> usdTwd(String date) async {
    final cached = _cache[date];
    if (cached != null) return cached;

    final apiDate = date.replaceAll('/', '-');
    final urls = [
      ..._urlsFor(apiDate),
      if (date.compareTo(todayKey()) >= 0) ..._urlsFor('latest'),
    ];
    for (final url in urls) {
      try {
        final res = await _client.get(url).timeout(timeout);
        if (res.statusCode != 200) continue;
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final twd = (json['usd'] as Map<String, dynamic>?)?['twd'];
        if (twd is num && twd > 0) {
          final rate = (twd * 1000).round() / 1000;
          _cache[date] = rate;
          return rate;
        }
      } catch (e) {
        debugPrint('匯率查詢失敗 $url：$e');
      }
    }
    return null;
  }
}
