import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/asset_record.dart';
import '../services/exchange_rate_service.dart';
import '../utils/format.dart';

class AssetState extends ChangeNotifier {
  static const double defaultEmergencyFund = 300000;

  final FirebaseFirestore _firestore;
  StreamSubscription? _assetsSub;
  StreamSubscription? _settingsSub;

  /// 依日期由新到舊排序。
  List<AssetRecord> records = [];

  /// 第一次從 Firestore 收到資料後才為 true。
  bool isLoaded = false;
  String? loadError;

  /// 緊急預備金（還可投入 = 現金 − 緊急預備金）。
  double emergencyFund = defaultEmergencyFund;

  /// 匯率查詢。
  final ExchangeRateService rates;

  AssetState({FirebaseFirestore? firestore, ExchangeRateService? rates})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        rates = rates ?? ExchangeRateService() {
    _init();
  }

  CollectionReference<Map<String, dynamic>> get _assets =>
      _firestore.collection('assets');
  DocumentReference<Map<String, dynamic>> get _settings =>
      _firestore.collection('settings').doc('app');

  void _init() {
    _assetsSub = _assets.snapshots().listen((snapshot) {
      final allRecords =
          snapshot.docs.map((doc) => AssetRecord.fromJson(doc.data())).toList();
      // 同一 date 只保留一筆
      final seen = <String>{};
      records = allRecords.where((r) => r.date.isNotEmpty && seen.add(r.date)).toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      _estimateMissingRates(records);
      isLoaded = true;
      loadError = null;
      notifyListeners();
    }, onError: (Object error) {
      debugPrint('Error fetching assets: $error');
      isLoaded = true;
      loadError = '$error';
      notifyListeners();
    });

    _settingsSub = _settings.snapshots().listen((doc) {
      final v = doc.data()?['emergencyFund'];
      emergencyFund = v is num ? v.toDouble() : defaultEmergencyFund;
      notifyListeners();
    }, onError: (Object error) {
      debugPrint('Error fetching settings: $error');
    });
  }

  /// 沒存匯率的舊紀錄：借用日期最接近、有存匯率的那一筆；都沒有就用預設值。
  static void _estimateMissingRates(List<AssetRecord> sorted) {
    final known = sorted.where((r) => !r.usdRateEstimated).toList();
    for (final r in sorted.where((r) => r.usdRateEstimated)) {
      final d = parseDateKey(r.date);
      AssetRecord? best;
      var bestGap = 1 << 30; // web 上位元運算是 32 位元
      for (final k in known) {
        final kd = parseDateKey(k.date);
        final gap = (d == null || kd == null) ? 0 : (kd.difference(d).inDays).abs();
        if (gap < bestGap) {
          bestGap = gap;
          best = k;
        }
      }
      r.usdRate = best?.usdRate ?? AssetRecord.fallbackUsdRate;
    }
  }

  /// 匯率是估計值、而且有美股部位的紀錄。
  List<AssetRecord> get recordsWithEstimatedRate => records
      .where((r) => r.usdRateEstimated && (r.usStockPv != 0 || r.usStockCost != 0))
      .toList();

  /// 有美股現值、但美股成本是 0 的紀錄（損益會被高估）。
  List<AssetRecord> get recordsMissingUsCost =>
      records.where((r) => r.usStockPv > 0 && r.usStockCost == 0).toList();

  /// 需要補資料的紀錄（新 → 舊）。
  List<AssetRecord> get recordsNeedingFix {
    final dates = {
      ...recordsWithEstimatedRate.map((r) => r.date),
      ...recordsMissingUsCost.map((r) => r.date),
    };
    return records.where((r) => dates.contains(r.date)).toList();
  }

  AssetRecord? recordFor(String date) {
    for (final r in records) {
      if (r.date == date) return r;
    }
    return null;
  }

  bool hasRecord(String date) => recordFor(date) != null;

  /// 用來預填新日期的紀錄：早於該日期、最近的一筆；沒有則取最舊的一筆。
  AssetRecord? prefillSourceFor(String date) {
    for (final r in records) {
      if (r.date.compareTo(date) < 0) return r;
    }
    return records.isEmpty ? null : records.last;
  }

  /// 同上，但取「緊接在前」的一筆，用來算變化量。沒有則回傳 null。
  AssetRecord? previousOf(String date) {
    for (final r in records) {
      if (r.date.compareTo(date) < 0) return r;
    }
    return null;
  }

  static String _docId(String date) => date.replaceAll('/', '-');

  Future<void> saveRecord(AssetRecord record) =>
      _assets.doc(_docId(record.date)).set(record.toJson());

  /// 只更新指定欄位（不影響其他欄位）。
  Future<void> patchRecord(String date, Map<String, Object> fields) =>
      _assets.doc(_docId(date)).set(fields, SetOptions(merge: true));

  Future<void> deleteRecord(String date) => _assets.doc(_docId(date)).delete();

  Future<void> setEmergencyFund(double value) =>
      _settings.set({'emergencyFund': value}, SetOptions(merge: true));

  @override
  void dispose() {
    _assetsSub?.cancel();
    _settingsSub?.cancel();
    super.dispose();
  }
}
