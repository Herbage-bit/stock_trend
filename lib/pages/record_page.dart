import 'dart:async';

import 'package:flutter/material.dart';

import '../models/asset_record.dart';
import '../state/asset_state.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/money_field.dart';

/// 登記某一天的資產。
class RecordPage extends StatefulWidget {
  final AssetState assetState;

  /// 要編輯的日期（yyyy/MM/dd），預設今天。
  final String? initialDate;

  const RecordPage({super.key, required this.assetState, this.initialDate});

  @override
  State<RecordPage> createState() => _RecordPageState();
}

enum _LeaveChoice { cancel, discard, save }

class _RecordPageState extends State<RecordPage> {
  AssetState get _state => widget.assetState;

  late String _date;

  /// 正在編輯的資料。
  late AssetRecord _record;

  /// 這一天已儲存在 Firestore 的版本；null 表示是尚未儲存的草稿。
  AssetRecord? _saved;

  /// 草稿是從哪一天的紀錄預填的。
  String? _prefilledFrom;

  /// 使用者是否動過任何欄位（決定離開時要不要提醒）。
  bool _edited = false;
  bool _saving = false;

  /// 匯率自動抓取狀態。
  bool _fetchingRate = false;
  bool _rateTouched = false;
  String? _rateNote;

  /// 美股「入金前」的投入成本；投入成本 = 這個基準 + 本次入金。
  double _usCostBase = 0;

  bool get _isSaved => _saved != null;
  bool get _canSave =>
      !_saving &&
      (!_isSaved || _saved!.usdRateEstimated || !_record.sameValuesAs(_saved!));

  /// 有沒有「離開就會不見」的內容。
  bool get _hasPendingChanges => _edited && _canSave;

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate ?? todayKey();
    _load();
    _state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _state.removeListener(_onStateChanged);
    super.dispose();
  }

  void _load() {
    final saved = _state.recordFor(_date);
    if (saved != null) {
      _saved = saved.copyWith();
      _record = saved.copyWith();
      _prefilledFrom = null;
    } else {
      final src = _state.prefillSourceFor(_date);
      _saved = null;
      _record = src?.copyWith(date: _date) ?? AssetRecord(date: _date);
      _prefilledFrom = src?.date;
      _record.usDeposit = 0; // 入金是每一期各自的，新日期從 0 開始
    }
    _usCostBase = _record.usStockCost - _record.usDeposit;
    _edited = false;
    _rateTouched = false;
    _rateNote = null;
    _fetchingRate = false;
    // 新日期、或舊紀錄沒存匯率：自動抓當天匯率
    if (_saved == null || _saved!.usdRateEstimated) _fetchRate();
  }

  Future<void> _fetchRate({bool manual = false}) async {
    final date = _date;
    if (manual) {
      setState(() => _fetchingRate = true);
    } else {
      _fetchingRate = true;
    }
    final rate = await _state.rates.usdTwd(date);
    if (!mounted || date != _date) return;
    setState(() {
      _fetchingRate = false;
      if (rate == null) {
        _rateNote = '抓不到 $date 的匯率，可以手動輸入';
        return;
      }
      if (!manual && _rateTouched) return; // 使用者已手動輸入，不覆蓋
      if (manual && rate != _record.usdRate) _edited = true;
      _record.usdRate = rate;
      _record.usdRateEstimated = false;
      _rateNote = '已自動帶入 $date 的匯率';
    });
  }

  void _onStateChanged() {
    if (!mounted) return;
    setState(() {
      // 使用者還沒改東西時，跟著雲端資料更新（例如資料晚一步載入）。
      if (!_edited && !_saving) _load();
    });
  }

  void _edit(VoidCallback fn) {
    setState(() {
      fn();
      _edited = true;
    });
  }

  // ── 動作 ────────────────────────────────────────────────

  Future<bool> _save() async {
    if (!_canSave) return true;
    setState(() => _saving = true);
    final toSave = _record.copyWith()..usdRateEstimated = false;
    try {
      await _state.saveRecord(toSave).timeout(const Duration(seconds: 15));
      if (!mounted) return true;
      setState(() {
        _saving = false;
        _saved = toSave.copyWith();
        _record.usdRateEstimated = false;
        _prefilledFrom = null;
        _edited = false;
      });
      showAppSnackBar(context, '已儲存 $_date 的資產紀錄');
      return true;
    } on TimeoutException {
      if (mounted) {
        setState(() => _saving = false);
        showAppSnackBar(context, '連線逾時，資料可能還沒同步到雲端，請確認網路後再按一次儲存', error: true);
      }
      return false;
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showAppSnackBar(context, '儲存失敗：$e', error: true);
      }
      return false;
    }
  }

  /// 有未儲存的修改時詢問使用者；回傳 true 表示可以繼續（切換或離開）。
  Future<bool> _confirmLeave() async {
    if (!_hasPendingChanges) return true;
    final choice = await showDialog<_LeaveChoice>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('有尚未儲存的修改'),
        content: Text('$_date 的修改還沒儲存，要先儲存嗎？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, _LeaveChoice.cancel),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, _LeaveChoice.discard),
            style: TextButton.styleFrom(foregroundColor: AppColors.loss),
            child: const Text('不儲存'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, _LeaveChoice.save),
            child: const Text('儲存'),
          ),
        ],
      ),
    );
    switch (choice) {
      case _LeaveChoice.save:
        return _save();
      case _LeaveChoice.discard:
        return true;
      case _LeaveChoice.cancel:
      case null:
        return false;
    }
  }

  Future<void> _switchDate(String date) async {
    if (date == _date) return;
    if (!await _confirmLeave()) return;
    if (!mounted) return;
    setState(() {
      _date = date;
      _load();
    });
  }

  Future<void> _pickDate() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (c) => _DateSheet(state: _state, current: _date),
    );
    if (selected != null) await _switchDate(selected);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('刪除紀錄'),
        content: Text('確定要刪除 $_date 的資產紀錄嗎？刪除後無法復原。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.loss),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _state.deleteRecord(_date);
      if (!mounted) return;
      showAppSnackBar(context, '已刪除 $_date 的紀錄');
      _edited = false;
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showAppSnackBar(context, '刪除失敗：$e', error: true);
    }
  }

  Future<void> _editEmergencyFund() async {
    final v = await showAmountDialog(
      context,
      title: '緊急預備金',
      initial: _state.emergencyFund,
      helper: '還可投入 = 總現金 − 緊急預備金',
    );
    if (v == null || !mounted) return;
    try {
      await _state.setEmergencyFund(v);
    } catch (e) {
      if (mounted) showAppSnackBar(context, '設定失敗：$e', error: true);
    }
  }

  // ── 畫面 ────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_hasPendingChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) {
          _edited = false;
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white.withValues(alpha: 0.85),
          surfaceTintColor: Colors.transparent,
          titleSpacing: 0,
          title: _buildDateButton(),
          actions: [
            if (_isSaved)
              IconButton(
                tooltip: '刪除這天的紀錄',
                icon: const Icon(Icons.delete_outline_rounded),
                color: AppColors.textMuted,
                onPressed: _delete,
              ),
            const SizedBox(width: 4),
          ],
        ),
        body: AppBackground(
          child: !_state.isLoaded
              ? const Center(child: CircularProgressIndicator())
              : _buildForm(),
        ),
        bottomNavigationBar: _state.isLoaded ? _buildSaveBar() : null,
      ),
    );
  }

  Widget _buildDateButton() {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _pickDate,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.calendar_month_rounded, color: AppColors.primary, size: 20),
            const SizedBox(width: 6),
            Text(
              _date,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 17,
                color: AppColors.text,
              ),
            ),
            const Icon(Icons.arrow_drop_down_rounded, color: AppColors.textMuted),
            const SizedBox(width: 4),
            if (_isSaved && !_canSave)
              const StatusChip(label: '已儲存', color: AppColors.gain, icon: Icons.check_circle_rounded)
            else if (_isSaved && _saved!.usdRateEstimated && _record.sameValuesAs(_saved!))
              const StatusChip(label: '匯率待確認', color: AppColors.warning, icon: Icons.currency_exchange_rounded)
            else if (_isSaved)
              const StatusChip(label: '已修改', color: AppColors.warning, icon: Icons.edit_rounded)
            else
              const StatusChip(label: '未儲存', color: AppColors.warning, icon: Icons.edit_note_rounded),
          ],
        ),
      ),
    );
  }

  Widget _buildForm() {
    final prev = _state.previousOf(_date);
    final r = _record;

    final sino = _AccountCard(
      title: '永豐帳戶',
      icon: Icons.account_balance,
      color: const Color(0xFFEF4444),
      holdings: [
        _Holding('股票', Icons.show_chart_rounded, r.sinoStockPv, r.sinoStockCost,
            prev?.sinoStockPv, prev?.sinoStockCost,
            (v) => _edit(() => r.sinoStockPv = v), (v) => _edit(() => r.sinoStockCost = v)),
        _Holding('債券', Icons.request_quote_rounded, r.sinoBondPv, r.sinoBondCost,
            prev?.sinoBondPv, prev?.sinoBondCost,
            (v) => _edit(() => r.sinoBondPv = v), (v) => _edit(() => r.sinoBondCost = v)),
      ],
    );
    final skis = _AccountCard(
      title: '新光帳戶',
      icon: Icons.account_balance_wallet,
      color: const Color(0xFF3B82F6),
      holdings: [
        _Holding('股票', Icons.show_chart_rounded, r.skisStockPv, r.skisStockCost,
            prev?.skisStockPv, prev?.skisStockCost,
            (v) => _edit(() => r.skisStockPv = v), (v) => _edit(() => r.skisStockCost = v)),
        _Holding('債券', Icons.request_quote_rounded, r.skisBondPv, r.skisBondCost,
            prev?.skisBondPv, prev?.skisBondCost,
            (v) => _edit(() => r.skisBondPv = v), (v) => _edit(() => r.skisBondCost = v)),
      ],
    );
    final us = _AccountCard(
      title: '美股帳戶',
      icon: Icons.public,
      color: AppColors.category(AssetCategory.usStock),
      header: MoneyField(
        label: '美元匯率（1 USD = ? TWD）',
        prefix: '',
        decimals: 4,
        value: r.usdRate,
        previous: prev?.usdRate,
        helper: _fetchingRate
            ? '正在抓取 $_date 的匯率…'
            : r.usdRateEstimated
                ? '這筆紀錄原本沒有存匯率，目前是估計值，請確認後儲存'
                : _rateNote,
        suffix: _fetchingRate
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : IconButton(
                tooltip: '自動抓取當天匯率',
                icon: const Icon(Icons.sync_rounded, size: 20),
                color: AppColors.primary,
                onPressed: () => _fetchRate(manual: true),
              ),
        onChanged: (v) => _edit(() {
          r.usdRate = v;
          r.usdRateEstimated = false;
          _rateTouched = true;
          _rateNote = null;
        }),
      ),
      holdings: [
        _Holding('股票', Icons.show_chart_rounded, r.usStockPv, r.usStockCost,
            prev?.usStockPv, prev?.usStockCost,
            (v) => _edit(() => r.usStockPv = v),
            (v) => _edit(() {
                  r.usStockCost = v;
                  _usCostBase = v - r.usDeposit;
                }),
            fx: r.usdRate, prefix: 'US\$ '),
      ],
      footer: MoneyField(
        label: '本次入金（自上一筆紀錄後新增）',
        prefix: 'US\$ ',
        value: r.usDeposit,
        helper: r.usDeposit == 0
            ? '有新入金時填這裡，投入成本會自動加上'
            : '投入成本 = ${formatAmount(_usCostBase)} + 入金 ${formatAmount(r.usDeposit)}'
                ' = ${formatAmount(r.usStockCost)}',
        onChanged: (v) => _edit(() {
          r.usDeposit = v;
          r.usStockCost = _usCostBase + v;
        }),
      ),
    );
    final cash = _CashCard(
      cash: r.totalCash,
      previous: prev?.totalCash,
      emergencyFund: _state.emergencyFund,
      onChanged: (v) => _edit(() => r.totalCash = v),
      onEditEmergencyFund: _editEmergencyFund,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
      child: MaxWidth(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth > 760;
            Widget pair(Widget a, Widget b) => wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: a),
                      const SizedBox(width: 16),
                      Expanded(child: b),
                    ],
                  )
                : Column(children: [a, const SizedBox(height: 16), b]);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isSaved) ...[
                  _DraftBanner(prefilledFrom: _prefilledFrom),
                  const SizedBox(height: 16),
                ],
                pair(sino, skis),
                const SizedBox(height: 16),
                pair(us, cash),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSaveBar() {
    final total = _record.totalPv;
    final prev = _state.previousOf(_date);
    final diff = prev == null ? null : total - prev.totalPv;
    final diffRate =
        (prev != null && prev.totalPv > 0) ? diff! / prev.totalPv * 100 : null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: MaxWidth(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('總資產',
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'NT\$ ${formatAmount(total, maxDecimals: 0)}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      if (diff != null)
                        Text(
                          '較 ${prev!.date.substring(5)}  ${formatSignedAmount(diff)}'
                          '${diffRate != null ? '（${formatPercent(diffRate)}）' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.pnl(diff),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _canSave || _saving
                    ? FilledButton.icon(
                        onPressed: _canSave ? _save : null,
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.save_rounded),
                        label: Text(_saving ? '儲存中…' : '儲存'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.save,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      )
                    : const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.cloud_done_rounded, color: AppColors.gain),
                            SizedBox(width: 6),
                            Text('已儲存',
                                style: TextStyle(
                                    color: AppColors.gain, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── 子元件 ────────────────────────────────────────────────

class _DraftBanner extends StatelessWidget {
  final String? prefilledFrom;
  const _DraftBanner({this.prefilledFrom});

  @override
  Widget build(BuildContext context) {
    final text = prefilledFrom == null
        ? '這是第一筆紀錄，請填入各帳戶目前的數值後按「儲存」。'
        : '這一天還沒有紀錄，已先帶入 $prefilledFrom 的數值。更新有變動的欄位後按「儲存」。';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: Color(0xFFB45309), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Color(0xFF92400E), fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _Holding {
  final String label;
  final IconData icon;
  final double pv, cost;
  final double? prevPv, prevCost;
  final ValueChanged<double> onPv, onCost;

  /// 換算成新台幣的匯率（台幣部位為 1）與輸入框前綴。
  final double fx;
  final String prefix;

  _Holding(this.label, this.icon, this.pv, this.cost, this.prevPv, this.prevCost,
      this.onPv, this.onCost, {this.fx = 1, this.prefix = 'NT\$ '});

  bool get isForeign => fx != 1 || prefix != 'NT\$ ';
  double get pvTwd => pv * fx;
  double get costTwd => cost * fx;

  /// 損益（新台幣）
  double get pnl => pvTwd - costTwd;
  double? get rate => costTwd > 0 ? pnl / costTwd * 100 : null;
}

class _AccountCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<_Holding> holdings;

  /// 放在項目上方的額外欄位（例如匯率）。
  final Widget? header;

  /// 放在項目下方的額外欄位（例如入金）。
  final Widget? footer;

  const _AccountCard({
    required this.title,
    this.header,
    this.footer,
    required this.icon,
    required this.color,
    required this.holdings,
  });

  @override
  Widget build(BuildContext context) {
    final pv = holdings.fold(0.0, (s, h) => s + h.pvTwd);
    final cost = holdings.fold(0.0, (s, h) => s + h.costTwd);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(
            icon: icon,
            color: color,
            title: title,
            subtitle: '小計 NT\$ ${formatAmount(pv, maxDecimals: 0)}',
            trailing: holdings.length > 1
                ? PnlBadge(pnl: pv - cost, rate: cost > 0 ? (pv - cost) / cost * 100 : null, compact: true)
                : null,
          ),
          if (header != null) ...[const SizedBox(height: 16), header!],
          for (var i = 0; i < holdings.length; i++) ...[
            if (i > 0) const Divider(height: 24, color: AppColors.border),
            if (i == 0) const SizedBox(height: 16),
            _HoldingRow(holding: holdings[i]),
          ],
          if (footer != null) ...[const SizedBox(height: 16), footer!],
        ],
      ),
    );
  }
}

class _HoldingRow extends StatelessWidget {
  final _Holding holding;
  const _HoldingRow({required this.holding});

  /// 外幣欄位下方的提示：換算後台幣，以及上次的原幣數值。
  static String _twdHint(double twd, double? prev, double current) {
    final base = '≈ NT\$ ${formatAmount(twd, maxDecimals: 0)}';
    return prev != null && prev != current ? '$base\n上次 ${formatAmount(prev)}' : base;
  }

  @override
  Widget build(BuildContext context) {
    final h = holding;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(h.icon, size: 18, color: AppColors.textMuted),
            const SizedBox(width: 6),
            Text(
              h.label,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Color(0xFF475569),
              ),
            ),
            const Spacer(),
            const Text('損益 ', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            PnlBadge(pnl: h.pnl, rate: h.rate, compact: true),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: MoneyField(
                label: '現值',
                value: h.pv,
                previous: h.prevPv,
                prefix: h.prefix,
                helper: h.isForeign ? _twdHint(h.pvTwd, h.prevPv, h.pv) : null,
                onChanged: h.onPv,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: MoneyField(
                label: '投入成本',
                value: h.cost,
                previous: h.prevCost,
                prefix: h.prefix,
                helper: h.isForeign ? _twdHint(h.costTwd, h.prevCost, h.cost) : null,
                onChanged: h.onCost,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CashCard extends StatelessWidget {
  final double cash;
  final double? previous;
  final double emergencyFund;
  final ValueChanged<double> onChanged;
  final VoidCallback onEditEmergencyFund;

  const _CashCard({
    required this.cash,
    required this.previous,
    required this.emergencyFund,
    required this.onChanged,
    required this.onEditEmergencyFund,
  });

  @override
  Widget build(BuildContext context) {
    final investable = cash - emergencyFund;
    final color = AppColors.pnl(investable);
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(
            icon: Icons.savings_rounded,
            color: AppColors.category(AssetCategory.cash),
            title: '現金',
            subtitle: '所有帳戶的現金合計',
          ),
          const SizedBox(height: 16),
          MoneyField(
            label: '總現金',
            value: cash,
            previous: previous,
            onChanged: onChanged,
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('還可投入',
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                      Text(
                        'NT\$ ${formatAmount(investable, maxDecimals: 0)}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                      Text(
                        '總現金 − 緊急預備金 ${formatWan(emergencyFund)}',
                        style: const TextStyle(fontSize: 11, color: AppColors.textSubtle),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: onEditEmergencyFund,
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('預備金'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 選日期：已儲存的日期清單＋日曆選其他日期。
class _DateSheet extends StatelessWidget {
  final AssetState state;
  final String current;

  const _DateSheet({required this.state, required this.current});

  @override
  Widget build(BuildContext context) {
    final today = todayKey();
    final maxHeight = MediaQuery.sizeOf(context).height * 0.7;

    Future<void> pickFromCalendar() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: parseDateKey(current) ?? DateTime.now(),
        firstDate: DateTime(2020),
        lastDate: DateTime.now().add(const Duration(days: 365)),
      );
      if (picked != null && context.mounted) Navigator.pop(context, dateKey(picked));
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('選擇日期',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ),
          if (!state.hasRecord(today) && current != today)
            ListTile(
              leading: const Icon(Icons.today_rounded, color: AppColors.primary),
              title: Text('今天（$today）'),
              subtitle: const Text('新增今天的紀錄'),
              onTap: () => Navigator.pop(context, today),
            ),
          ListTile(
            leading: const Icon(Icons.edit_calendar_rounded, color: AppColors.primary),
            title: const Text('從日曆選擇其他日期…'),
            onTap: pickFromCalendar,
          ),
          const Divider(height: 1),
          if (state.records.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Text('已儲存的紀錄',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final r in state.records)
                  ListTile(
                    selected: r.date == current,
                    selectedTileColor: AppColors.primary.withValues(alpha: 0.06),
                    leading: Icon(
                      r.date == current
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      size: 20,
                    ),
                    title: Text(r.date),
                    trailing: Text(
                      'NT\$ ${formatAmount(r.totalPv, maxDecimals: 0)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, color: AppColors.textMuted),
                    ),
                    onTap: () => Navigator.pop(context, r.date),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
