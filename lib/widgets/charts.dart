import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/asset_record.dart';
import '../utils/format.dart';
import 'common.dart';

/// 由下往上堆疊的順序：最上緣就是總資產。
const stackOrder = [
  AssetCategory.cash,
  AssetCategory.bond,
  AssetCategory.usStock,
  AssetCategory.twStock,
];

const _totalLineColor = Color(0xFF312E81);

/// 堆疊面積趨勢圖。records 需依日期由舊到新排序。
class StackedTrendChart extends StatelessWidget {
  final List<AssetRecord> records;
  const StackedTrendChart({super.key, required this.records});

  static double _niceStep(double raw) {
    if (raw <= 0) return 1;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    for (final m in [1, 2, 2.5, 5, 10]) {
      if (raw <= m * mag) return m * mag;
    }
    return 10 * mag;
  }

  @override
  Widget build(BuildContext context) {
    final n = records.length;
    // bars[0] 是 0 的基準線，bars[i] 是前 i 類的累計
    final cumulative = List.generate(stackOrder.length + 1, (_) => <FlSpot>[]);
    var maxTotal = 0.0;
    for (var x = 0; x < n; x++) {
      final r = records[x];
      var sum = 0.0;
      cumulative[0].add(FlSpot(x.toDouble(), 0));
      for (var i = 0; i < stackOrder.length; i++) {
        sum += r.pvOf(stackOrder[i]);
        cumulative[i + 1].add(FlSpot(x.toDouble(), sum));
      }
      maxTotal = math.max(maxTotal, sum);
    }
    final step = _niceStep(maxTotal / 4);
    final maxY = maxTotal <= 0 ? 1.0 : (maxTotal / step).ceil() * step + step * 0.25;

    final multiYear = n > 1 && records.first.date.substring(0, 4) != records.last.date.substring(0, 4);
    final labelEvery = math.max(1, (n / 6).ceil());
    final showDots = n <= 12;

    LineChartBarData bar(List<FlSpot> spots, {required bool isTop, bool isBase = false}) {
      return LineChartBarData(
        spots: spots,
        isCurved: true,
        curveSmoothness: 0.25,
        preventCurveOverShooting: true,
        color: isBase
            ? Colors.transparent
            : (isTop ? _totalLineColor : Colors.white.withValues(alpha: 0.9)),
        barWidth: isBase ? 0 : (isTop ? 3 : 1.2),
        isStrokeCapRound: true,
        dotData: FlDotData(
          show: isTop && showDots,
          getDotPainter: (spot, pct, bar, i) => FlDotCirclePainter(
            radius: 3.5,
            color: Colors.white,
            strokeWidth: 2,
            strokeColor: _totalLineColor,
          ),
        ),
      );
    }

    final bars = [
      for (var i = 0; i < cumulative.length; i++)
        bar(cumulative[i], isTop: i == cumulative.length - 1, isBase: i == 0),
    ];

    return LineChart(
      LineChartData(
        minX: n == 1 ? -0.5 : 0,
        maxX: n == 1 ? 0.5 : (n - 1).toDouble(),
        minY: 0,
        maxY: maxY,
        lineBarsData: bars,
        betweenBarsData: [
          for (var i = 0; i < stackOrder.length; i++)
            BetweenBarsData(
              fromIndex: i,
              toIndex: i + 1,
              color: AppColors.category(stackOrder[i]).withValues(alpha: 0.75),
            ),
        ],
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: step,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: Color(0xFFE2E8F0), strokeWidth: 1, dashArray: [4, 4]),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              interval: step,
              getTitlesWidget: (value, meta) {
                if (value > maxTotal + step * 0.1 && value != 0) return const SizedBox();
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    value == 0 ? '0' : formatWan(value, decimals: value >= 1e6 ? 0 : 1),
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final i = value.round();
                if (value != i || i < 0 || i >= n) return const SizedBox();
                // 從最後一筆往回每隔 labelEvery 筆標一次，確保最新日期一定有標
                if ((n - 1 - i) % labelEvery != 0) return const SizedBox();
                final d = records[i].date;
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    multiYear ? d.substring(2, 7) : d.substring(5),
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          getTouchedSpotIndicator: (barData, indexes) => indexes
              .map((_) => barData.color == _totalLineColor
                  ? TouchedSpotIndicatorData(
                      const FlLine(color: Color(0xFF94A3B8), strokeWidth: 1, dashArray: [3, 3]),
                      FlDotData(
                        getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                          radius: 5,
                          color: Colors.white,
                          strokeWidth: 3,
                          strokeColor: _totalLineColor,
                        ),
                      ),
                    )
                  : null)
              .toList(),
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => const Color(0xFF1E293B),
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            maxContentWidth: 220,
            getTooltipItems: (spots) {
              return spots.map((s) {
                if (s.barIndex != bars.length - 1) return null;
                final r = records[s.x.round()];
                return LineTooltipItem(
                  '${r.date}\n',
                  const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
                  textAlign: TextAlign.left,
                  children: [
                    TextSpan(
                      text: '總資產  ${formatAmount(r.totalPv, maxDecimals: 0)}\n',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    for (final c in stackOrder.reversed)
                      TextSpan(
                        text: '● ${c.label}  ${formatAmount(r.pvOf(c), maxDecimals: 0)}'
                            '${c == stackOrder.first ? '' : '\n'}',
                        style: TextStyle(color: AppColors.category(c), fontSize: 12),
                      ),
                  ],
                );
              }).toList();
            },
          ),
        ),
      ),
    );
  }
}

/// 資產配置甜甜圈圖，中間顯示總資產。
class AllocationDonut extends StatelessWidget {
  final AssetRecord record;
  final double size;
  const AllocationDonut({super.key, required this.record, this.size = 190});

  @override
  Widget build(BuildContext context) {
    final total = record.totalPv;
    final sections = [
      for (final c in AssetCategory.values)
        if (record.pvOf(c) > 0)
          PieChartSectionData(
            value: record.pvOf(c),
            color: AppColors.category(c),
            radius: 26,
            showTitle: false,
          ),
    ];
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sections: sections.isEmpty
                  ? [PieChartSectionData(value: 1, color: AppColors.border, radius: 26, showTitle: false)]
                  : sections,
              centerSpaceRadius: size / 2 - 30,
              sectionsSpace: 2,
              startDegreeOffset: -90,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('總資產', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
              Text(
                formatWan(total),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
