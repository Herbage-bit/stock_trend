import 'package:flutter/material.dart';

import '../models/asset_record.dart';
import '../state/asset_state.dart';
import '../utils/format.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'record_page.dart';

/// 首頁儀表板：重點數字、趨勢、配置、歷史紀錄。
class HomePage extends StatefulWidget {
  final AssetState assetState;

  const HomePage({super.key, required this.assetState});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _recentCount = 6;
  bool _showAllRecords = false;

  AssetState get _state => widget.assetState;

  void _openRecord([String? date]) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RecordPage(assetState: _state, initialDate: date),
      ),
    );
  }

  Future<void> _openBackfill() async {
    final message = await showDialog<String>(
      context: context,
      builder: (_) => _BackfillDialog(state: _state),
    );
    if (message != null && mounted) {
      showAppSnackBar(context, message, error: message.contains('失敗'));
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _state,
      builder: (context, _) {
        // 只看有實際數值的紀錄（舊版可能留有全 0 的空紀錄）
        final records = _state.records.where((r) => !r.isEmpty).toList();
        final todaySaved = _state.hasRecord(todayKey());

        return Scaffold(
          floatingActionButton: _state.isLoaded
              ? FloatingActionButton.extended(
                  onPressed: () => _openRecord(),
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  icon: Icon(todaySaved ? Icons.edit_rounded : Icons.add_rounded),
                  label: Text(
                    todaySaved ? '更新今日資產' : '記錄今日資產',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                )
              : null,
          body: AppBackground(
            child: SafeArea(
              child: _buildBody(records),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(List<AssetRecord> records) {
    if (!_state.isLoaded) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_state.loadError != null && records.isEmpty) {
      return _Message(
        icon: Icons.cloud_off_rounded,
        title: '無法讀取資料',
        body: _state.loadError!,
      );
    }
    if (records.isEmpty) {
      return _Message(
        icon: Icons.insights_rounded,
        title: '還沒有任何紀錄',
        body: '按右下角「記錄今日資產」，填入各帳戶的現值與成本，這裡就會出現你的資產總覽。',
      );
    }

    final latest = records.first;
    final previous = records.length > 1 ? records[1] : null;
    final chron = records.reversed.toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
      child: MaxWidth(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth > 760;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(latestDate: latest.date),
                const SizedBox(height: 20),
                if (_state.recordsNeedingFix.isNotEmpty) ...[
                  _FixBanner(
                    state: _state,
                    onOpen: _openRecord,
                    onFixAll: _openBackfill,
                  ),
                  const SizedBox(height: 16),
                ],
                _buildKpis(latest, previous, wide),
                const SizedBox(height: 16),
                _TrendCard(records: chron),
                const SizedBox(height: 16),
                _AllocationCard(record: latest, wide: wide),
                const SizedBox(height: 16),
                _buildHistory(records),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildKpis(AssetRecord latest, AssetRecord? previous, bool wide) {
    final diff = previous == null ? null : latest.totalPv - previous.totalPv;
    final diffRate = (previous != null && previous.totalPv > 0)
        ? diff! / previous.totalPv * 100
        : null;
    final investable = latest.totalCash - _state.emergencyFund;

    final total = _KpiCard(
      icon: Icons.account_balance_wallet_rounded,
      color: AppColors.primary,
      title: '總資產',
      value: 'NT\$ ${formatAmount(latest.totalPv, maxDecimals: 0)}',
      footer: diff == null
          ? const ['第一筆紀錄', '']
          : [
              '${diff >= 0 ? '▲' : '▼'} ${formatSignedAmount(diff)}'
                  '${diffRate != null ? '（${formatPercent(diffRate)}）' : ''}',
              '較上次 ${previous!.date}',
            ],
      footerColor: diff == null ? null : AppColors.pnl(diff),
    );

    final pnl = _KpiCard(
      icon: Icons.trending_up_rounded,
      color: AppColors.pnl(latest.totalPnl),
      title: '投資損益',
      value: formatSignedAmount(latest.totalPnl),
      valueColor: AppColors.pnl(latest.totalPnl),
      footer: latest.returnRate == null
          ? const ['尚未填入成本', '']
          : [
              '報酬率 ${formatPercent(latest.returnRate!)}',
              '投入成本 ${formatWan(latest.investedCost)}',
            ],
    );

    final cash = _KpiCard(
      icon: Icons.savings_rounded,
      color: AppColors.category(AssetCategory.cash),
      title: '還可投入',
      value: formatAmount(investable, maxDecimals: 0),
      valueColor: AppColors.pnl(investable),
      onTap: _editEmergencyFund,
      footer: [
        '現金 ${formatWan(latest.totalCash)}',
        '− 預備金 ${formatWan(_state.emergencyFund)}',
      ],
      trailing: const Icon(Icons.tune_rounded, size: 16, color: AppColors.textSubtle),
    );

    // 每張卡片的說明固定兩行，高度自然一致
    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: total),
          const SizedBox(width: 16),
          Expanded(flex: 3, child: pnl),
          const SizedBox(width: 16),
          Expanded(flex: 3, child: cash),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        total,
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: pnl),
            const SizedBox(width: 12),
            Expanded(child: cash),
          ],
        ),
      ],
    );
  }

  Widget _buildHistory(List<AssetRecord> records) {
    final shown = _showAllRecords ? records : records.take(_recentCount).toList();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: CardHeader(
              icon: Icons.history_rounded,
              color: AppColors.primary,
              title: '歷史紀錄',
              subtitle: '點一下可查看或修改',
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < shown.length; i++)
            _HistoryTile(
              record: shown[i],
              previous: i + 1 < records.length ? records[i + 1] : null,
              onTap: () => _openRecord(shown[i].date),
            ),
          if (records.length > _recentCount)
            TextButton(
              onPressed: () => setState(() => _showAllRecords = !_showAllRecords),
              child: Text(_showAllRecords ? '收合' : '顯示全部（${records.length} 筆）'),
            ),
        ],
      ),
    );
  }
}

// ── 子元件 ────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final String latestDate;
  const _Header({required this.latestDate});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.show_chart_rounded, size: 32, color: AppColors.text),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '我的資產',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  color: AppColors.text,
                ),
              ),
              Text(
                '最新紀錄：$latestDate',
                style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final Color? valueColor;
  /// 固定兩行的說明文字
  final List<String> footer;
  final Color? footerColor;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _KpiCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.footer,
    this.footerColor,
    this.valueColor,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: valueColor ?? AppColors.text,
              ),
            ),
          ),
          const SizedBox(height: 4),
          for (final line in footer)
            Text(
              line.isEmpty ? ' ' : line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: footerColor == null ? FontWeight.normal : FontWeight.w600,
                color: footerColor ?? AppColors.textMuted,
              ),
            ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend(this.color, this.label);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
      ],
    );
  }
}

class _TrendCard extends StatelessWidget {
  final List<AssetRecord> records; // 舊 → 新
  const _TrendCard({required this.records});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(
            icon: Icons.stacked_line_chart_rounded,
            color: AppColors.primary,
            title: '資產趨勢',
            subtitle: '各類資產堆疊，最上緣即為總資產；點圖表看明細',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final c in stackOrder.reversed) _Legend(AppColors.category(c), c.label),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(height: 260, child: StackedTrendChart(records: records)),
        ],
      ),
    );
  }
}

class _AllocationCard extends StatelessWidget {
  final AssetRecord record;
  final bool wide;
  const _AllocationCard({required this.record, required this.wide});

  @override
  Widget build(BuildContext context) {
    final total = record.totalPv;
    final rows = Column(
      children: [
        for (final c in AssetCategory.values)
          _AllocationRow(
            category: c,
            pv: record.pvOf(c),
            share: total > 0 ? record.pvOf(c) / total * 100 : 0,
            pnl: c == AssetCategory.cash ? null : record.pnlOf(c),
            cost: record.costOf(c),
            note: c == AssetCategory.usStock && record.usStockPv != 0
                ? 'US\$ ${formatAmount(record.usStockPv, maxDecimals: 0)} × '
                    '${formatAmount(record.usdRate, maxDecimals: 4)}'
                    '${record.usdRateEstimated ? '（估計匯率）' : ''}'
                : null,
          ),
      ],
    );
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(
            icon: Icons.donut_large_rounded,
            color: AppColors.primary,
            title: '資產配置與損益',
            subtitle: '${record.date} 的現值',
          ),
          const SizedBox(height: 16),
          if (wide)
            Row(
              children: [
                const SizedBox(width: 8),
                AllocationDonut(record: record),
                const SizedBox(width: 32),
                Expanded(child: rows),
              ],
            )
          else ...[
            Center(child: AllocationDonut(record: record, size: 170)),
            const SizedBox(height: 12),
            rows,
          ],
        ],
      ),
    );
  }
}

class _AllocationRow extends StatelessWidget {
  final AssetCategory category;
  final double pv, share, cost;
  final double? pnl;

  /// 額外說明（例如美股的原幣金額與匯率）。
  final String? note;

  const _AllocationRow({
    required this.category,
    required this.pv,
    required this.share,
    required this.cost,
    this.pnl,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final color = AppColors.category(category);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(width: 8),
              Text(category.label,
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.text)),
              const SizedBox(width: 8),
              Text(formatPercent(share, signed: false),
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const Spacer(),
              Text(
                'NT\$ ${formatAmount(pv, maxDecimals: 0)}',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (share / 100).clamp(0, 1),
              minHeight: 6,
              color: color,
              backgroundColor: color.withValues(alpha: 0.12),
            ),
          ),
          if (pnl != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '成本 ${formatAmount(cost, maxDecimals: 0)}'
                    '${note != null ? '\n$note' : ''}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
                PnlBadge(
                  pnl: pnl!,
                  rate: cost > 0 ? pnl! / cost * 100 : null,
                  compact: true,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final AssetRecord record;
  final AssetRecord? previous;
  final VoidCallback onTap;

  const _HistoryTile({required this.record, required this.previous, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final diff = previous == null ? null : record.totalPv - previous!.totalPv;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onTap: onTap,
      title: Text(record.date, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        '損益 ${formatSignedAmount(record.totalPnl)}',
        style: TextStyle(fontSize: 12, color: AppColors.pnl(record.totalPnl)),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'NT\$ ${formatAmount(record.totalPv, maxDecimals: 0)}',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.text),
              ),
              if (diff != null)
                Text(
                  formatSignedAmount(diff),
                  style: TextStyle(fontSize: 12, color: AppColors.pnl(diff)),
                ),
            ],
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textSubtle),
        ],
      ),
    );
  }
}

/// 有紀錄缺匯率或缺美股成本時的提醒。
class _FixBanner extends StatelessWidget {
  final AssetState state;
  final ValueChanged<String> onOpen;
  final VoidCallback onFixAll;
  const _FixBanner({required this.state, required this.onOpen, required this.onFixAll});

  @override
  Widget build(BuildContext context) {
    const textColor = Color(0xFF92400E);
    final noRate = state.recordsWithEstimatedRate.map((r) => r.date).toSet();
    final noCost = state.recordsMissingUsCost.map((r) => r.date).toSet();
    final problems = [
      if (noRate.isNotEmpty) '${noRate.length} 筆沒有存美元匯率（目前用估計值）',
      if (noCost.isNotEmpty) '${noCost.length} 筆美股成本是 0（損益會被高估）',
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.build_circle_outlined, color: Color(0xFFB45309), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '有舊紀錄需要補資料',
                  style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.icon(
                onPressed: onFixAll,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                label: const Text('一鍵補齊'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final p in problems)
            Text('• $p', style: const TextStyle(color: textColor, fontSize: 12, height: 1.5)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              for (final r in state.recordsNeedingFix)
                ActionChip(
                  label: Text(r.date),
                  avatar: Icon(
                    noRate.contains(r.date)
                        ? Icons.currency_exchange_rounded
                        : Icons.money_off_rounded,
                    size: 14,
                    color: textColor,
                  ),
                  labelStyle: const TextStyle(fontSize: 12, color: textColor),
                  backgroundColor: Colors.white,
                  side: BorderSide(color: AppColors.warning.withValues(alpha: 0.4)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onOpen(r.date),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 一次補齊舊紀錄：自動抓各日期的歷史匯率、填入美股成本。
class _BackfillDialog extends StatefulWidget {
  final AssetState state;
  const _BackfillDialog({required this.state});

  @override
  State<_BackfillDialog> createState() => _BackfillDialogState();
}

class _BackfillDialogState extends State<_BackfillDialog> {
  late final List<AssetRecord> _noRate = widget.state.recordsWithEstimatedRate;
  late final List<AssetRecord> _noCost = widget.state.recordsMissingUsCost;
  late bool _fillRates = _noRate.isNotEmpty;
  late bool _fillCost = _noCost.isNotEmpty;
  final _costController = TextEditingController();
  bool _running = false;
  String? _progress;

  @override
  void initState() {
    super.initState();
    // 預設帶入最近一筆有填的美股成本
    final known = widget.state.records.where((r) => r.usStockCost > 0);
    if (known.isNotEmpty) _costController.text = formatAmount(known.first.usStockCost);
  }

  @override
  void dispose() {
    _costController.dispose();
    super.dispose();
  }

  double? get _cost {
    final v = parseAmount(_costController.text);
    return v != null && v > 0 ? v : null;
  }

  bool get _canRun => !_running && (_fillRates || (_fillCost && _cost != null));

  Future<void> _run() async {
    setState(() => _running = true);
    final state = widget.state;
    final cost = _fillCost ? _cost : null;
    final targets = state.recordsNeedingFix;
    final rateFailed = <String>[];
    final writeFailed = <String>[];
    var updated = 0;

    for (var i = 0; i < targets.length; i++) {
      final r = targets[i];
      if (mounted) setState(() => _progress = '處理中 ${i + 1}/${targets.length}：${r.date}');
      final fields = <String, Object>{};
      if (_fillRates && r.usdRateEstimated) {
        final rate = await state.rates.usdTwd(r.date);
        if (rate != null) {
          fields['usdTwdRate'] = rate;
        } else {
          rateFailed.add(r.date);
        }
      }
      if (cost != null && r.usStockPv > 0 && r.usStockCost == 0) {
        fields['usStockCost'] = cost;
      }
      if (fields.isEmpty) continue;
      try {
        await state.patchRecord(r.date, fields).timeout(const Duration(seconds: 15));
        updated++;
      } catch (e) {
        writeFailed.add(r.date);
      }
    }

    if (!mounted) return;
    final parts = ['已更新 $updated 筆紀錄'];
    if (rateFailed.isNotEmpty) parts.add('抓不到匯率：${rateFailed.join('、')}');
    if (writeFailed.isNotEmpty) parts.add('儲存失敗：${writeFailed.join('、')}');
    Navigator.pop(context, parts.join('；'));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('一鍵補齊舊紀錄'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_noRate.isNotEmpty)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _fillRates,
                onChanged: _running ? null : (v) => setState(() => _fillRates = v ?? false),
                title: Text('自動抓取 ${_noRate.length} 筆紀錄當天的美元匯率'),
                subtitle: const Text('使用各日期的歷史匯率'),
              ),
            if (_noCost.isNotEmpty) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _fillCost,
                onChanged: _running ? null : (v) => setState(() => _fillCost = v ?? false),
                title: Text('美股成本是 0 的 ${_noCost.length} 筆，填入投入成本'),
                subtitle: const Text('只會改成本是 0 的紀錄，已填的不會動'),
              ),
              if (_fillCost)
                TextField(
                  controller: _costController,
                  enabled: !_running,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [ThousandsInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: '美股投入成本',
                    prefixText: 'US\$ ',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
            ],
            if (_progress != null) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(_progress!, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _running ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _canRun ? _run : null, child: const Text('補齊並儲存')),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _Message({required this.icon, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56, color: AppColors.primary.withValues(alpha: 0.6)),
              const SizedBox(height: 16),
              Text(title,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.text)),
              const SizedBox(height: 8),
              Text(body,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textMuted, height: 1.5)),
            ],
          ),
        ),
      ),
    );
  }
}
