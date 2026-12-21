/// 資產類別：首頁圖表、配置比例與損益表都用這四類。
enum AssetCategory { twStock, bond, usStock, cash }

extension AssetCategoryInfo on AssetCategory {
  String get label => switch (this) {
        AssetCategory.twStock => '台股',
        AssetCategory.bond => '債券',
        AssetCategory.usStock => '美股',
        AssetCategory.cash => '現金',
      };
}

/// 某一天的資產快照。美股（usStock*）以美元記錄，其餘以新台幣計。
class AssetRecord {
  /// 完全找不到任何匯率時使用的預設值。
  static const double fallbackUsdRate = 32.0;

  String date; // yyyy/MM/dd
  double sinoStockPv, sinoStockCost, sinoBondPv, sinoBondCost;
  double skisStockPv, skisStockCost, skisBondPv, skisBondCost;
  double usStockPv, usStockCost; // 美元

  /// 美股這次（自上一筆紀錄後）新增的入金，美元。已包含在 usStockCost 裡。
  double usDeposit;
  double totalCash;

  /// 當天美元兌新台幣匯率（1 USD = ? TWD）。
  double usdRate;

  /// 這筆紀錄在 Firestore 上沒有存匯率，usdRate 是估計值（不會寫回）。
  bool usdRateEstimated;

  AssetRecord({
    required this.date,
    this.sinoStockPv = 0,
    this.sinoStockCost = 0,
    this.sinoBondPv = 0,
    this.sinoBondCost = 0,
    this.skisStockPv = 0,
    this.skisStockCost = 0,
    this.skisBondPv = 0,
    this.skisBondCost = 0,
    this.usStockPv = 0,
    this.usStockCost = 0,
    this.usDeposit = 0,
    this.totalCash = 0,
    this.usdRate = fallbackUsdRate,
    this.usdRateEstimated = false,
  });

  static double _num(Object? v) => v is num ? v.toDouble() : 0;

  factory AssetRecord.fromJson(Map<String, dynamic> json) {
    return AssetRecord(
      date: json['date'] as String? ?? '',
      sinoStockPv: _num(json['sinoStockPv']),
      sinoStockCost: _num(json['sinoStockCost']),
      sinoBondPv: _num(json['sinoBondPv']),
      sinoBondCost: _num(json['sinoBondCost']),
      skisStockPv: _num(json['skisStockPv']),
      skisStockCost: _num(json['skisStockCost']),
      skisBondPv: _num(json['skisBondPv']),
      skisBondCost: _num(json['skisBondCost']),
      usStockPv: _num(json['usStockPv']),
      usStockCost: _num(json['usStockCost']),
      usDeposit: _num(json['usDeposit']),
      totalCash: _num(json['totalCash']),
      usdRate: json['usdTwdRate'] is num && (json['usdTwdRate'] as num) > 0
          ? (json['usdTwdRate'] as num).toDouble()
          : fallbackUsdRate,
      usdRateEstimated: json['usdTwdRate'] is! num || (json['usdTwdRate'] as num) <= 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'date': date,
      'sinoStockPv': sinoStockPv,
      'sinoStockCost': sinoStockCost,
      'sinoBondPv': sinoBondPv,
      'sinoBondCost': sinoBondCost,
      'skisStockPv': skisStockPv,
      'skisStockCost': skisStockCost,
      'skisBondPv': skisBondPv,
      'skisBondCost': skisBondCost,
      'usStockPv': usStockPv,
      'usStockCost': usStockCost,
      'usDeposit': usDeposit,
      'totalCash': totalCash,
      'usdTwdRate': usdRate,
    };
  }

  AssetRecord copyWith({String? date}) {
    return AssetRecord.fromJson({...toJson(), 'date': date ?? this.date})
      ..usdRateEstimated = usdRateEstimated;
  }

  /// 各欄位數值是否完全相同（不比較日期）。
  bool sameValuesAs(AssetRecord other) {
    final a = toJson()..remove('date');
    final b = other.toJson()..remove('date');
    return a.keys.every((k) => a[k] == b[k]);
  }

  // ── 分類彙總 ────────────────────────────────────────────

  double get twStockPv => sinoStockPv + skisStockPv;
  double get twStockCost => sinoStockCost + skisStockCost;
  double get bondPv => sinoBondPv + skisBondPv;
  double get bondCost => sinoBondCost + skisBondCost;

  /// 美股換算成新台幣。
  double get usStockPvTwd => usStockPv * usdRate;
  double get usStockCostTwd => usStockCost * usdRate;

  /// 以下金額皆為新台幣。
  double pvOf(AssetCategory c) => switch (c) {
        AssetCategory.twStock => twStockPv,
        AssetCategory.bond => bondPv,
        AssetCategory.usStock => usStockPvTwd,
        AssetCategory.cash => totalCash,
      };

  /// 現金的成本視為等於現值（損益為 0）。
  double costOf(AssetCategory c) => switch (c) {
        AssetCategory.twStock => twStockCost,
        AssetCategory.bond => bondCost,
        AssetCategory.usStock => usStockCostTwd,
        AssetCategory.cash => totalCash,
      };

  double pnlOf(AssetCategory c) => pvOf(c) - costOf(c);

  /// 總資產（含現金）。
  double get totalPv => twStockPv + bondPv + usStockPvTwd + totalCash;

  /// 總成本（含現金）。
  double get totalCost => twStockCost + bondCost + usStockCostTwd + totalCash;

  /// 投資部位（不含現金）的現值與成本。
  double get investedPv => twStockPv + bondPv + usStockPvTwd;
  double get investedCost => twStockCost + bondCost + usStockCostTwd;

  /// 總損益（現金不計）。
  double get totalPnl => investedPv - investedCost;

  /// 投資報酬率（%），沒有成本時回傳 null。
  double? get returnRate =>
      investedCost > 0 ? totalPnl / investedCost * 100 : null;

  bool get isEmpty => totalPv == 0 && totalCost == 0;
}
