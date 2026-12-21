import 'package:assest_tracking/models/asset_record.dart';
import 'package:assest_tracking/pages/home_page.dart';
import 'package:assest_tracking/pages/record_page.dart';
import 'package:assest_tracking/services/exchange_rate_service.dart';
import 'package:assest_tracking/state/asset_state.dart';
import 'package:assest_tracking/utils/format.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _older = AssetRecord(
  date: '2026/12/01',
  sinoStockPv: 100000,
  sinoStockCost: 90000,
  usStockPv: 1500, // 美元 → 48,000 台幣
  usStockCost: 1250, // 美元 → 40,000 台幣
  totalCash: 400000,
  usdRate: 32,
);

/// 直接寫入一筆「沒有匯率」的舊格式資料。
Future<void> _seedLegacy(FakeFirebaseFirestore db, String date, {double usPv = 1000}) {
  final json = AssetRecord(date: date, usStockPv: usPv, totalCash: 1).toJson()
    ..remove('usdTwdRate');
  return db.collection('assets').doc(date.replaceAll('/', '-')).set(json);
}

/// 假的匯率 API：特定日期回傳指定匯率，其他日期回傳 32；failDates 回傳 404。
ExchangeRateService _fakeRates({Map<String, double> rates = const {}, Set<String> failDates = const {}}) {
  return ExchangeRateService(
    client: MockClient((req) async {
      final m = RegExp(r'(\d{4}-\d{2}-\d{2}|latest)').firstMatch(req.url.toString());
      final date = m?.group(1) ?? '';
      if (failDates.contains(date)) return http.Response('not found', 404);
      return http.Response('{"date":"$date","usd":{"twd":${rates[date] ?? 32}}}', 200);
    }),
  );
}

Future<(FakeFirebaseFirestore, AssetState)> _setup({
  List<AssetRecord>? seed,
  ExchangeRateService? rates,
}) async {
  final db = FakeFirebaseFirestore();
  for (final r in seed ?? [_older]) {
    await db.collection('assets').doc(r.date.replaceAll('/', '-')).set(r.toJson());
  }
  final state = AssetState(firestore: db, rates: rates ?? _fakeRates());
  return (db, state);
}

final _saveButton = find.ancestor(
  of: find.text('儲存'),
  matching: find.byWidgetPredicate((w) => w is FilledButton),
);

Future<void> _pumpApp(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: home));
  await tester.pumpAndSettle();
}

void main() {
  group('AssetState', () {
    test('載入、排序、預填來源、刪除、緊急預備金', () async {
      final newer = _older.copyWith(date: '2026/12/10')..totalCash = 1;
      final (db, state) = await _setup(seed: [_older, newer]);
      await Future<void>.delayed(Duration.zero);

      expect(state.isLoaded, isTrue);
      expect(state.records.map((r) => r.date), ['2026/12/10', '2026/12/01']);
      expect(state.prefillSourceFor('2026/12/05')?.date, '2026/12/01');
      expect(state.prefillSourceFor('2026/12/20')?.date, '2026/12/10');
      expect(state.prefillSourceFor('2026/11/01')?.date, '2026/12/01',
          reason: '比所有紀錄都早時，取最舊的一筆');
      expect(state.previousOf('2026/12/10')?.date, '2026/12/01');
      expect(state.previousOf('2026/12/01'), isNull);

      await state.deleteRecord('2026/12/10');
      await Future<void>.delayed(Duration.zero);
      expect(state.records.map((r) => r.date), ['2026/12/01']);

      expect(state.emergencyFund, AssetState.defaultEmergencyFund);
      await state.setEmergencyFund(500000);
      await Future<void>.delayed(Duration.zero);
      expect(state.emergencyFund, 500000);
      expect((await db.collection('settings').doc('app').get()).data(),
          {'emergencyFund': 500000.0});
      state.dispose();
    });

    test('沒存匯率的舊紀錄借用日期最接近的已知匯率', () async {
      final db = FakeFirebaseFirestore();
      final known1 = _older.copyWith(date: '2026/01/01')..usdRate = 30;
      final known2 = _older.copyWith(date: '2026/12/01')..usdRate = 33;
      for (final r in [known1, known2]) {
        await db.collection('assets').doc(r.date.replaceAll('/', '-')).set(r.toJson());
      }
      await _seedLegacy(db, '2026/02/01');
      await _seedLegacy(db, '2026/11/01');
      final state = AssetState(firestore: db, rates: _fakeRates());
      await Future<void>.delayed(Duration.zero);

      expect(state.recordFor('2026/02/01')!.usdRate, 30);
      expect(state.recordFor('2026/11/01')!.usdRate, 33);
      expect(state.recordFor('2026/11/01')!.usdRateEstimated, isTrue);
      expect(state.recordsWithEstimatedRate.map((r) => r.date), ['2026/11/01', '2026/02/01']);
      state.dispose();
    });

    test('完全沒有匯率時使用預設值', () async {
      final db = FakeFirebaseFirestore();
      await _seedLegacy(db, '2026/02/01');
      final state = AssetState(firestore: db, rates: _fakeRates());
      await Future<void>.delayed(Duration.zero);
      expect(state.records.single.usdRate, AssetRecord.fallbackUsdRate);
      state.dispose();
    });
  });

  group('RecordPage', () {
    testWidgets('新日期以上一筆預填，不用改任何欄位就能直接儲存', (tester) async {
      final (db, state) = await _setup();
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/21'));

      expect(find.text('未儲存'), findsOneWidget);
      expect(find.textContaining('已先帶入 2026/12/01 的數值'), findsOneWidget);
      expect(find.text('已自動帶入 2026/12/21 的匯率'), findsOneWidget);
      // 預填的值有千分位
      expect(find.text('100,000'), findsOneWidget);

      final save = _saveButton;
      expect(tester.widget<ButtonStyleButton>(save).onPressed, isNotNull);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final doc = await db.collection('assets').doc('2026-12-21').get();
      expect(doc.exists, isTrue);
      expect(AssetRecord.fromJson(doc.data()!).sameValuesAs(_older), isTrue);
      expect(find.text('已儲存'), findsWidgets);
      expect(find.textContaining('已儲存 2026/12/21'), findsOneWidget); // snackbar
      state.dispose();
    });

    testWidgets('輸入千分位數字會正確存檔，總資產即時更新', (tester) async {
      final (db, state) = await _setup();
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/01'));

      expect(find.text('已儲存'), findsWidgets);
      final cashField = find.widgetWithText(TextField, '總現金');
      await tester.enterText(cashField, '1234567');
      await tester.pump();
      expect(find.text('1,234,567'), findsOneWidget);
      expect(find.text('已修改'), findsOneWidget);
      // 總資產 = 100,000 + 1,500×32 + 1,234,567
      expect(find.text('NT\$ ${formatAmount(1382567)}'), findsOneWidget);

      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      final doc = await db.collection('assets').doc('2026-12-01').get();
      expect(doc.data()!['totalCash'], 1234567);
      state.dispose();
    });

    testWidgets('有修改時切換日期會詢問，選「取消」就留在原日期', (tester) async {
      final (_, state) = await _setup();
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/01'));

      await tester.enterText(find.widgetWithText(TextField, '總現金'), '5');
      await tester.pump();

      await tester.tap(find.text('2026/12/01').first);
      await tester.pumpAndSettle();
      // 底部選單：挑「今天」
      await tester.tap(find.textContaining('今天（'));
      await tester.pumpAndSettle();

      expect(find.text('有尚未儲存的修改'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('2026/12/01'), findsWidgets);
      expect(find.text('已修改'), findsOneWidget);

      // 再試一次，選「不儲存」→ 切到今天
      await tester.tap(find.text('2026/12/01').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('今天（'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('不儲存'));
      await tester.pumpAndSettle();
      expect(find.text(todayKey()), findsOneWidget);
      state.dispose();
    });
  });

  group('RecordPage 美股匯率', () {
    testWidgets('美元以 US\$ 輸入，修改匯率後台幣金額即時更新並存檔', (tester) async {
      final (db, state) = await _setup();
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/01'));

      expect(find.text('US\$ '), findsWidgets);
      expect(find.text('≈ NT\$ 48,000'), findsOneWidget);
      // 美股損益：(1,500 − 1,250) × 32 = 8,000，報酬率 = 250 / 1,250 = 20%
      expect(find.text('+8,000（+20.00%）'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, '美元匯率（1 USD = ? TWD）'), '31.5');
      await tester.pump();
      // 1,500 × 31.5 = 47,250
      expect(find.text('≈ NT\$ 47,250'), findsOneWidget);
      expect(find.text('NT\$ ${formatAmount(100000 + 47250 + 400000)}'), findsOneWidget);

      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      final doc = await db.collection('assets').doc('2026-12-01').get();
      expect(doc.data()!['usdTwdRate'], 31.5);
      expect(doc.data()!['usStockPv'], 1500, reason: '美股仍以美元儲存');
      state.dispose();
    });

    testWidgets('舊紀錄沒有匯率：打開就自動抓當天匯率，儲存後補上', (tester) async {
      final (db, state) = await _setup(rates: _fakeRates(rates: {'2026-11-01': 31.8}));
      await _seedLegacy(db, '2026/11/01');
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/11/01'));

      expect(find.text('已自動帶入 2026/11/01 的匯率'), findsOneWidget);
      expect(find.text('31.8'), findsOneWidget);
      await tester.tap(_saveButton);
      await tester.pumpAndSettle();

      final doc = await db.collection('assets').doc('2026-11-01').get();
      expect(doc.data()!['usdTwdRate'], 31.8);
      expect(find.text('已儲存'), findsWidgets);
      expect(state.recordsWithEstimatedRate, isEmpty);
      state.dispose();
    });
  });

  group('RecordPage 美股入金', () {
    const depositLabel = '本次入金（自上一筆紀錄後新增）';

    testWidgets('新日期填入金，投入成本自動 = 上次成本 + 入金，並一起存檔', (tester) async {
      final (db, state) = await _setup();
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/21'));

      expect(find.text('有新入金時填這裡，投入成本會自動加上'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, depositLabel), '500');
      await tester.pump();
      expect(find.text('1,750'), findsOneWidget, reason: '1,250 + 500');
      expect(find.text('投入成本 = 1,250 + 入金 500 = 1,750'), findsOneWidget);

      // 改成 300：成本跟著變，不會一直累加
      await tester.enterText(find.widgetWithText(TextField, depositLabel), '300');
      await tester.pump();
      expect(find.text('1,550'), findsOneWidget);

      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      final doc = (await db.collection('assets').doc('2026-12-21').get()).data()!;
      expect(doc['usStockCost'], 1550);
      expect(doc['usDeposit'], 300);
      state.dispose();
    });

    testWidgets('下一個新日期：入金歸零，投入成本沿用含入金後的成本', (tester) async {
      final withDeposit = _older.copyWith(date: '2026/12/10')
        ..usDeposit = 300
        ..usStockCost = 1550;
      final (_, state) = await _setup(seed: [_older, withDeposit]);
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/21'));

      expect(find.text('1,550'), findsOneWidget);
      final deposit = tester.widget<TextField>(find.widgetWithText(TextField, depositLabel));
      expect(deposit.controller!.text, '');
      state.dispose();
    });

    testWidgets('修改已存紀錄的入金：從入金前的成本重新計算', (tester) async {
      final withDeposit = _older.copyWith(date: '2026/12/10')
        ..usDeposit = 300
        ..usStockCost = 1550;
      final (_, state) = await _setup(seed: [_older, withDeposit]);
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/10'));

      await tester.enterText(find.widgetWithText(TextField, depositLabel), '1000');
      await tester.pump();
      expect(find.text('2,250'), findsOneWidget, reason: '(1,550 − 300) + 1,000');

      // 手動改成本後，再改入金：以新的成本為基準
      await tester.enterText(find.widgetWithText(TextField, '投入成本').last, '2,000');
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, depositLabel), '0');
      await tester.pump();
      expect(find.text('1,000'), findsOneWidget, reason: '2,000 − 1,000 + 0');
      state.dispose();
    });
  });

  group('RecordPage 自動匯率', () {
    testWidgets('抓不到匯率時沿用上一筆並提示；按同步鈕可重抓', (tester) async {
      var fail = true;
      final rates = ExchangeRateService(
        client: MockClient((req) async => fail
            ? http.Response('x', 500)
            : http.Response('{"usd":{"twd":33.123456}}', 200)),
      );
      final (_, state) = await _setup(rates: rates);
      await tester.pumpAndSettle();
      await _pumpApp(tester, RecordPage(assetState: state, initialDate: '2026/12/21'));

      expect(find.text('抓不到 2026/12/21 的匯率，可以手動輸入'), findsOneWidget);
      expect(find.text('32'), findsOneWidget, reason: '沿用上一筆');

      fail = false;
      await tester.tap(find.byTooltip('自動抓取當天匯率'));
      await tester.pumpAndSettle();
      expect(find.text('33.123'), findsOneWidget, reason: '取到小數第三位');
      state.dispose();
    });
  });

  group('HomePage', () {
    testWidgets('一鍵補齊：抓各日期匯率、只把成本是 0 的紀錄填入美股成本', (tester) async {
      final (db, state) = await _setup(
        rates: _fakeRates(rates: {'2026-11-01': 31.8}, failDates: {'2026-10-01'}),
      );
      await _seedLegacy(db, '2026/11/01');
      await _seedLegacy(db, '2026/10/01');
      await tester.pumpAndSettle();
      await _pumpApp(tester, HomePage(assetState: state));

      expect(find.text('有舊紀錄需要補資料'), findsOneWidget);
      expect(find.textContaining('2 筆沒有存美元匯率'), findsOneWidget);
      expect(find.textContaining('2 筆美股成本是 0'), findsOneWidget);

      await tester.tap(find.text('一鍵補齊'));
      await tester.pumpAndSettle();
      // 預設帶入最近一筆有填的成本（_older 的 1,250）
      expect(find.text('1,250'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '美股投入成本'), '21548');
      await tester.pump();
      await tester.tap(find.text('補齊並儲存'));
      await tester.pumpAndSettle();

      final nov = (await db.collection('assets').doc('2026-11-01').get()).data()!;
      expect(nov['usdTwdRate'], 31.8);
      expect(nov['usStockCost'], 21548);
      expect(nov['usStockPv'], 1000, reason: '其他欄位不動');
      final oct = (await db.collection('assets').doc('2026-10-01').get()).data()!;
      expect(oct.containsKey('usdTwdRate'), isFalse, reason: '抓不到匯率就不寫');
      expect(oct['usStockCost'], 21548);
      final dec = (await db.collection('assets').doc('2026-12-01').get()).data()!;
      expect(dec['usStockCost'], 1250, reason: '已有成本的紀錄不動');

      expect(find.textContaining('已更新 2 筆紀錄'), findsOneWidget);
      expect(find.textContaining('抓不到匯率：2026/10/01'), findsOneWidget);
      expect(find.textContaining('2 筆美股成本是 0'), findsNothing);
      state.dispose();
    });

    testWidgets('沒有資料時顯示引導', (tester) async {
      final (_, state) = await _setup(seed: []);
      await tester.pumpAndSettle();
      await _pumpApp(tester, HomePage(assetState: state));
      expect(find.text('還沒有任何紀錄'), findsOneWidget);
      expect(find.text('記錄今日資產'), findsOneWidget);
      state.dispose();
    });

    testWidgets('重點數字包含美股，並顯示較上次變化', (tester) async {
      final newer = _older.copyWith(date: '2026/12/10')..usStockPv = 1875; // ×32 = 60,000
      final (_, state) = await _setup(seed: [_older, newer]);
      await tester.pumpAndSettle();
      await _pumpApp(tester, HomePage(assetState: state));

      // 總資產 = 100,000 + 60,000 + 400,000
      expect(find.text('NT\$ 560,000'), findsWidgets);
      expect(find.textContaining('+12,000'), findsWidgets);
      // 投資損益 = (100,000-90,000) + (60,000-40,000)
      expect(find.text('+30,000'), findsOneWidget);
      // 還可投入 = 400,000 - 300,000
      expect(find.text('100,000'), findsWidgets);
      expect(find.text('美股'), findsWidgets);
      expect(find.textContaining('US\$ 1,875 × 32'), findsOneWidget);
      expect(find.text('有舊紀錄需要補資料'), findsNothing);

      // 點歷史紀錄進入編輯頁
      await tester.tap(find.text('2026/12/01'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordPage), findsOneWidget);
      expect(find.text('已儲存'), findsWidgets);
      state.dispose();
    });
  });
}
