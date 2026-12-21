import 'package:assest_tracking/services/exchange_rate_service.dart';
import 'package:assest_tracking/utils/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('取指定日期的匯率並四捨五入到小數第三位', () async {
    final urls = <String>[];
    final svc = ExchangeRateService(
      client: MockClient((req) async {
        urls.add(req.url.toString());
        return http.Response('{"date":"2026-04-17","usd":{"twd":31.56651631}}', 200);
      }),
    );
    expect(await svc.usdTwd('2026/04/17'), 31.567);
    expect(urls.single, contains('@2026-04-17/'));
    // 第二次走快取
    expect(await svc.usdTwd('2026/04/17'), 31.567);
    expect(urls, hasLength(1));
  });

  test('主站失敗時改用備援站；全部失敗回傳 null', () async {
    final urls = <String>[];
    final svc = ExchangeRateService(
      client: MockClient((req) async {
        urls.add(req.url.host);
        if (req.url.host.contains('jsdelivr')) return http.Response('err', 503);
        return http.Response('{"usd":{"twd":33}}', 200);
      }),
    );
    expect(await svc.usdTwd('2026/01/02'), 33);
    expect(urls, ['cdn.jsdelivr.net', '2026-01-02.currency-api.pages.dev']);

    final broken = ExchangeRateService(
      client: MockClient((req) async => throw Exception('offline')),
    );
    expect(await broken.usdTwd('2026/01/02'), isNull);
  });

  test('今天的資料還沒出來時改用最新一筆', () async {
    final svc = ExchangeRateService(
      client: MockClient((req) async {
        if (req.url.toString().contains('latest')) {
          return http.Response('{"usd":{"twd":32.5}}', 200);
        }
        return http.Response('not yet', 404);
      }),
    );
    expect(await svc.usdTwd(todayKey()), 32.5);
  });
}
