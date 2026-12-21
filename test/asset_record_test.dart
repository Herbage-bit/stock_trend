import 'package:assest_tracking/models/asset_record.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final r = AssetRecord(
    date: '2026/12/01',
    sinoStockPv: 110,
    sinoStockCost: 100,
    skisStockPv: 90,
    skisStockCost: 100,
    sinoBondPv: 50,
    sinoBondCost: 40,
    skisBondPv: 10,
    skisBondCost: 10,
    usStockPv: 300, // 美元
    usStockCost: 200, // 美元
    totalCash: 1000,
    usdRate: 30,
  );

  test('美股以匯率換算成台幣後納入彙總', () {
    expect(r.twStockPv, 200);
    expect(r.bondPv, 60);
    expect(r.usStockPvTwd, 9000);
    expect(r.usStockCostTwd, 6000);
    expect(r.pvOf(AssetCategory.usStock), 9000);
    expect(r.totalPv, 200 + 60 + 9000 + 1000);
    // 四類加總 = 總資產
    final sum = AssetCategory.values.fold(0.0, (s, c) => s + r.pvOf(c));
    expect(sum, r.totalPv);
  });

  test('損益與報酬率（現金不計，美股以台幣計）', () {
    expect(r.pnlOf(AssetCategory.twStock), 0);
    expect(r.pnlOf(AssetCategory.bond), 10);
    expect(r.pnlOf(AssetCategory.usStock), 3000);
    expect(r.pnlOf(AssetCategory.cash), 0);
    expect(r.totalPnl, 3010);
    expect(r.returnRate, closeTo(3010 / 6250 * 100, 1e-9));
    expect(AssetRecord(date: 'x', totalCash: 5).returnRate, isNull);
  });

  test('JSON 來回轉換與 copyWith（含匯率）', () {
    final json = r.toJson();
    expect(json['usdTwdRate'], 30);
    expect(json['usDeposit'], 0);
    expect(AssetRecord.fromJson({...json, 'usDeposit': 500}).usDeposit, 500);
    final back = AssetRecord.fromJson(json);
    expect(back.sameValuesAs(r), isTrue);
    expect(back.usdRateEstimated, isFalse);

    final copy = r.copyWith(date: '2026/12/02');
    expect(copy.date, '2026/12/02');
    expect(copy.sameValuesAs(r), isTrue);
    copy.usStockPv = 1;
    expect(copy.sameValuesAs(r), isFalse);
    expect(r.usStockPv, 300, reason: 'copyWith 必須是獨立的複本');
  });

  test('舊資料沒有匯率：標記為估計值，copyWith 保留標記', () {
    final rec = AssetRecord.fromJson({'date': '2025/01/01', 'totalCash': 5});
    expect(rec.totalCash, 5.0);
    expect(rec.usStockPv, 0);
    expect(rec.usdRateEstimated, isTrue);
    expect(rec.usdRate, AssetRecord.fallbackUsdRate);
    expect(rec.copyWith().usdRateEstimated, isTrue);
    expect(AssetRecord.fromJson({'date': 'x', 'usdTwdRate': 0}).usdRateEstimated, isTrue);
    expect(AssetRecord(date: 'x').isEmpty, isTrue);
  });
}
