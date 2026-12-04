import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/visit_template.dart';
import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../data/overview_data.dart';
import '../../data/overview_period.dart';
import '../../data/production_data.dart';
import '../../export/download.dart';
import '../../export/production_export.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/analytics_layout.dart';
import '../overview/overview_charts.dart';

/// Production KPIs (4 Dec): the production figures EOs record on each
/// visit, against their targets, for the shared period and filters.
///
///  • a scorecard: each figure's average across farms, its target, the
///    share of farms meeting it, the change since the period before;
///  • one figure in detail (chips): how farms spread, the last 6 months
///    against the target, by EO, and the best 20 / furthest 20 farms;
///  • the department's herd by age (all 8 bands, each farm's latest count,
///    any date: Ryan asked for them here, 30 Nov);
///  • every target ranked by the share of farms meeting it.
///
/// Same visits as the Overview (OverviewData), so opening it costs no reads.
class ProductionPage extends StatefulWidget {
  const ProductionPage({super.key});

  @override
  State<ProductionPage> createState() => _ProductionPageState();
}

/// The 8 figures with a target (tiles, ranking); Sales to FCL joins in the
/// detail chips.
final _targeted = ProductionTemplate.kpis.where((k) => k.hasTarget).toList();

class _ProductionPageState extends State<ProductionPage> {
  Kpi _kpi = ProductionTemplate.kpis.first;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([OverviewPeriod.instance, OverviewData.instance, Filters.instance, DataStore.instance]),
      builder: (context, _) {
        final now = DateTime.now();
        final data = OverviewData.instance;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 40),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PeriodBar(now: now),
            if (data.error != null)
              Padding(padding: const EdgeInsets.only(top: 12), child: ErrorBox(data.error!))
            else if (data.loading)
              const Padding(padding: EdgeInsets.symmetric(vertical: 60), child: Center(child: CircularProgressIndicator()))
            else
              ..._body(now),
          ]),
        );
      },
    );
  }

  List<Widget> _body(DateTime now) {
    final period = OverviewPeriod.instance;
    final range = period.range(now);
    final stats = ProductionStats.compute(
      visits: OverviewData.instance.visits.where(Filters.instance.visit).toList(),
      range: range,
      previous: period.previous(now),
      trendStart: period.trendStart(now),
    );
    final k = _kpi;
    final (best, worst) = stats.bestAndWorst(k);

    return [
      SectionHeading(
        'Against target',
        note: "each farm's latest figures in the period · ${fmtInt(stats.farms.length)} farms · "
            'change = vs ${OverviewPeriod.span(period.previous(now))}',
        trailing: Session.instance.isAdmin
            ? OutlinedButton.icon(
                onPressed: stats.farms.isEmpty ? null : () => _export(stats, now),
                icon: const Icon(Icons.file_download_outlined, size: 18),
                label: const Text('Export Excel'),
              )
            : null,
      ),
      if (stats.farms.isEmpty)
        const _Empty()
      else ...[
        _Scorecard(stats),
        SectionHeading('One figure in detail', note: k.unit),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final x in ProductionTemplate.kpis)
            ChoiceChip(
              label: Text(x.short),
              selected: x.id == k.id,
              showCheckmark: false,
              onSelected: (_) => setState(() => _kpi = x),
            ),
        ]),
        const SizedBox(height: 14),
        CardRow([
          (1, ChartCard(
            title: 'How farms spread',
            subtitle: k.hasTarget
                ? 'farms per value · green meets the target (${_targetText(k, stats.typicalTarget(k))})'
                : 'farms per value',
            fill: true,
            child: _Spread(stats, k),
          )),
          (1, ChartCard(
            title: 'Month by month',
            subtitle: k.hasTarget ? 'average · last 6 months · dashed line = target' : 'average · last 6 months',
            fill: true,
            child: _MonthLine(stats, k),
          )),
        ], height: 330),
        const SizedBox(height: 16),
        CardRow([
          (1, ChartCard(title: 'By EO', subtitle: 'who made each farm\'s latest visit', child: _ByEo(stats, k))),
          (1, ChartCard(
            title: 'Herd by age, department',
            subtitle: "each farm's latest count, any date",
            child: const _HerdByAge(),
          )),
        ]),
        const SizedBox(height: 16),
        CardRow([
          (1, ChartCard(
            title: k.hasTarget ? 'Best ${best.length} meeting the target' : 'Top ${best.length}',
            subtitle: k.hasTarget ? '${k.short} ${_meetWord(k)} ${_n(stats.typicalTarget(k))} ${k.unit}' : 'highest ${k.short}',
            child: _FarmTable(best, k, good: true),
          )),
          (1, ChartCard(
            title: k.hasTarget ? '${worst.length} furthest from the target' : 'Bottom ${worst.length}',
            subtitle: k.hasTarget ? 'missing it, furthest first' : 'lowest ${k.short}',
            child: _FarmTable(worst, k, good: false),
          )),
        ]),
        const SizedBox(height: 16),
        ChartCard(title: 'Share of farms meeting each target', subtitle: 'weakest last', child: _Ranking(stats)),
      ],
    ];
  }

  void _export(ProductionStats stats, DateTime now) {
    final p = OverviewPeriod.instance;
    final bytes = buildProductionWorkbook(
      farms: stats.farms,
      period: p.rangeText(now),
      filters: Filters.instance.describe(DataStore.instance.eoName),
      now: now,
      exportedBy: Session.instance.user?.fullName ?? 'unknown',
    );
    downloadBytes(bytes, exportFileName('Production-KPIs', now));
  }
}

String _n(num? v, {bool decimals = true}) {
  if (v == null) return '—';
  if (!decimals || v == v.roundToDouble()) return fmtInt(v.round());
  return v.toStringAsFixed(1);
}

/// "≥" or "≤", for "Finish weight ≥ 105 kg".
String _meetWord(Kpi k) => k.higherIsBetter ? '≥' : '≤';

String _targetText(Kpi k, num? t) => t == null ? 'no target' : '${k.higherIsBetter ? '' : '≤ '}${_n(t)}';

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.line),
        ),
        child: const Text(
          'No production figures recorded in this period. Try a longer period, or check the filters.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
}

// ───────────────────────────── scorecard ─────────────────────────────────

/// One row per figure (Ryan's pick 3 of 5, 4 Dec): average, target, share
/// of farms meeting it (cell coloured green 70%+, amber 40%+, orange
/// below), farms, and the change in the average since the period before,
/// green when it moved the right way (down is good for mortality and ages).
class _Scorecard extends StatelessWidget {
  const _Scorecard(this.stats);
  final ProductionStats stats;

  static (Color, Color) _shade(int? pct) => pct == null
      ? (AppColors.muted, AppColors.white)
      : pct >= 70
          ? (AppColors.green, AppColors.greenTint)
          : pct >= 40
              ? (AppColors.amberText, AppColors.amberTint)
              : (AppColors.alert, AppColors.alertTint);

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontFamily: kMono, fontSize: 11, letterSpacing: 1.1, color: AppColors.muted);
    const mono = TextStyle(fontFamily: kMono, fontSize: 13.5);
    Widget cell(Widget child, {int flex = 2, bool right = true, Color? bg}) => Expanded(
          flex: flex,
          child: Container(
            color: bg,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            alignment: right ? Alignment.centerRight : Alignment.centerLeft,
            child: child,
          ),
        );
    BoxDecoration line() => const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line)));

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(children: [
        Container(
          color: AppColors.page,
          child: Row(children: [
            cell(const Text('FIGURE', style: head), flex: 4, right: false),
            cell(const Text('AVERAGE', style: head)),
            cell(const Text('TARGET', style: head)),
            cell(const Text('MEET TARGET', style: head)),
            cell(const Text('FARMS', style: head)),
            cell(const Text('CHANGE', style: head)),
          ]),
        ),
        for (final k in _targeted)
          Builder(builder: (context) {
            final now = stats.figure(k);
            final prev = stats.previousFigure(k).average;
            final avg = now.average;
            final change = avg == null || prev == null ? null : avg - prev;
            final better = change == null || change.abs() < 0.05 ? null : (change > 0) == k.higherIsBetter;
            final (fg, bg) = _shade(now.meetPct);
            return Container(
              decoration: line(),
              child: Row(children: [
                cell(Text(k.label, style: const TextStyle(fontSize: 13.5)), flex: 4, right: false),
                cell(Text.rich(TextSpan(children: [
                  TextSpan(text: _n(avg), style: mono.copyWith(fontWeight: FontWeight.w600)),
                  TextSpan(text: ' ${k.unit}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ]))),
                cell(Text(_targetText(k, stats.typicalTarget(k)), style: mono.copyWith(color: AppColors.muted))),
                cell(
                  Text(now.meetPct == null ? '—' : '${now.meetPct}%',
                      style: mono.copyWith(color: fg, fontWeight: FontWeight.w700)),
                  bg: bg,
                ),
                cell(Text(fmtInt(now.farms), style: mono)),
                cell(Text(
                  change == null ? '—' : '${change >= 0 ? '+' : '−'}${_n(change.abs())}',
                  style: mono.copyWith(
                    color: better == null ? AppColors.muted : (better ? AppColors.green : AppColors.alert),
                  ),
                )),
              ]),
            );
          }),
      ]),
    );
  }
}

// ───────────────────────────── one figure ────────────────────────────────

/// Farms per value band, drawn with boxes: green bars meet the target,
/// gold bars don't (a bar straddling the target counts as not meeting).
class _Spread extends StatelessWidget {
  const _Spread(this.stats, this.k);
  final ProductionStats stats;
  final Kpi k;

  @override
  Widget build(BuildContext context) {
    final bins = stats.spread(k);
    final target = stats.typicalTarget(k);
    final top = bins.fold<int>(0, (m, b) => b.farms > m ? b.farms : m);
    if (top == 0) return const Center(child: Text('No figures', style: TextStyle(color: AppColors.muted)));
    // 240 high when stacked; inside the card's fixed height the Expanded
    // around it wins and the bars use all of it.
    return SizedBox(height: 240, child: LayoutBuilder(builder: (context, c) {
      final barMax = (c.maxHeight - 40).clamp(10, double.infinity).toDouble();
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final b in bins)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(b.farms == 0 ? '' : '${b.farms}',
                    style: const TextStyle(fontFamily: kMono, fontSize: 11.5, color: AppColors.inkSoft)),
                const SizedBox(height: 3),
                Container(
                  height: b.farms == 0 ? 2 : (b.farms / top * barMax).clamp(3, barMax).toDouble(),
                  decoration: BoxDecoration(
                    color: b.farms == 0
                        ? AppColors.line
                        : (binMeets(k, b, target) ? chartDarkGreen : chartGold),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ),
                const SizedBox(height: 5),
                Text(b.label, maxLines: 1, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              ]),
            ),
          ),
      ]);
    }));
  }
}

/// The figure's average per month (this period and the one before), with
/// the usual target as a dashed line, like Ryan's Power BI target lines.
class _MonthLine extends StatelessWidget {
  const _MonthLine(this.stats, this.k);
  final ProductionStats stats;
  final Kpi k;

  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final months = stats.byMonth(k);
    // A month with no figures is a gap, not a zero: the line breaks there.
    final spots = [
      for (final (i, m) in months.indexed)
        m.figure.average == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), m.figure.average!),
    ];
    final real = spots.where((s) => !s.isNull()).toList();
    final target = stats.typicalTarget(k)?.toDouble();
    final ys = [...real.map((s) => s.y), if (target != null) target];
    if (ys.isEmpty) {
      return const SizedBox(height: 240, child: Center(child: Text('No figures in the last 6 months', style: TextStyle(color: AppColors.muted))));
    }
    final lo = ys.reduce((a, b) => a < b ? a : b);
    final hi = ys.reduce((a, b) => a > b ? a : b);
    final pad = ((hi - lo) * 0.25).clamp(1, double.infinity).toDouble();

    final bar = LineChartBarData(
      spots: spots,
      color: chartNavy,
      barWidth: 2.5,
      dotData: const FlDotData(show: true),
    );

    // A height for the stacked (narrow) layout; inside the card's fixed
    // height the Expanded around it wins.
    return SizedBox(
      height: 240,
      child: LineChart(LineChartData(
        minX: -0.4,
        maxX: months.length - 0.6,
        minY: (lo - pad).clamp(0, double.infinity).toDouble(),
        maxY: hi + pad,
        gridData: const FlGridData(show: true, drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        // Every point labelled with its value, always (Ryan's data
        // labels): the "tooltips" are shown permanently, not on hover.
        showingTooltipIndicators: [
          for (final (i, sp) in spots.indexed)
            if (!sp.isNull()) ShowingTooltipIndicators([LineBarSpot(bar, 0, spots[i])]),
        ],
        lineTouchData: LineTouchData(
          enabled: false,
          handleBuiltInTouches: false,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => Colors.transparent,
            tooltipPadding: EdgeInsets.zero,
            tooltipMargin: 6,
            getTooltipItems: (touched) => [
              for (final t in touched)
                LineTooltipItem(_n(t.y), const TextStyle(fontFamily: kMono, fontSize: 11.5, color: AppColors.ink)),
            ],
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              // No labels at the very top and bottom: those are the
              // padded edges, which printed odd values (106.3, 97.5)
              // squashed against the round ones.
              minIncluded: false,
              maxIncluded: false,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                child: Text(_n(v), style: const TextStyle(fontSize: 11, color: AppColors.muted)),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              reservedSize: 28,
              getTitlesWidget: (v, meta) {
                final i = v.round();
                if (i < 0 || i >= months.length || (v - i).abs() > 0.01) return const SizedBox.shrink();
                return SideTitleWidget(
                  meta: meta,
                  child: Text(_mon[months[i].month.month - 1], style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                );
              },
            ),
          ),
        ),
        extraLinesData: ExtraLinesData(horizontalLines: [
          if (target != null)
            HorizontalLine(
              y: target,
              color: AppColors.red,
              strokeWidth: 1.5,
              dashArray: [6, 5],
              label: HorizontalLineLabel(
                show: true,
                alignment: Alignment.topRight,
                style: const TextStyle(fontSize: 11, color: AppColors.red),
                labelResolver: (_) => 'target ${_targetText(k, target)}',
              ),
            ),
        ]),
        lineBarsData: [bar],
      )),
    );
  }
}

class _ByEo extends StatelessWidget {
  const _ByEo(this.stats, this.k);
  final ProductionStats stats;
  final Kpi k;

  @override
  Widget build(BuildContext context) {
    final rows = stats.byEo(k);
    if (rows.isEmpty) return const Text('No figures', style: TextStyle(color: AppColors.muted));
    const head = TextStyle(fontFamily: kMono, fontSize: 11, letterSpacing: 1.1, color: AppColors.muted);
    const figs = TextStyle(fontFamily: kMono, fontSize: 13);
    Widget cell(String t, {TextStyle style = figs, bool right = true, int flex = 2}) => Expanded(
          flex: flex,
          child: Text(t, textAlign: right ? TextAlign.right : TextAlign.left, style: style),
        );
    return Column(children: [
      Row(children: [
        cell('EO', style: head, right: false, flex: 4),
        cell('FARMS', style: head),
        cell('AVERAGE', style: head),
        cell(k.hasTarget ? 'MEET TARGET' : 'TOTAL', style: head, flex: 3),
      ]),
      const Divider(height: 14),
      for (final e in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            cell(e.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600), right: false, flex: 4),
            cell(fmtInt(e.figure.farms)),
            cell(_n(e.figure.average)),
            cell(k.hasTarget
                ? (e.figure.meetPct == null ? '—' : '${e.figure.meetPct}%')
                : _n(e.figure.total, decimals: false), flex: 3),
          ]),
        ),
    ]);
  }
}

/// All 8 age bands across the department, from each farm's latest count
/// (the farmer summary, any date), with sows / gilts / boars underneath.
/// Same filters as the rest of the page (EO, county, sub-county).
class _HerdByAge extends StatelessWidget {
  const _HerdByAge();

  @override
  Widget build(BuildContext context) {
    final bands = {for (final (key, _) in PopulationTemplate.bands) key: 0};
    var sows = 0, gilts = 0, boars = 0, farms = 0;
    for (final f in DataStore.instance.farmers.where(Filters.instance.farmer)) {
      final s = f.summary;
      if (s == null || s.bands.isEmpty) continue;
      farms++;
      for (final e in s.bands.entries) {
        if (bands.containsKey(e.key)) bands[e.key] = bands[e.key]! + e.value;
      }
      sows += s.sows ?? 0;
      gilts += s.gilts ?? 0;
      boars += s.boars ?? 0;
    }
    final top = bands.values.fold<int>(0, (m, v) => v > m ? v : m);
    final growing = bands.values.fold<int>(0, (a, b) => a + b);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (key, label) in PopulationTemplate.bands)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            SizedBox(width: 60, child: Text('$label mo', style: const TextStyle(fontSize: 12.5, color: AppColors.muted))),
            Expanded(
              child: Container(
                height: 18,
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(4)),
                child: top == 0 || bands[key] == 0
                    ? null
                    : FractionallySizedBox(
                        widthFactor: bands[key]! / top,
                        heightFactor: 1,
                        child: Container(
                          decoration: BoxDecoration(color: AppColors.redDark, borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
              ),
            ),
            SizedBox(
              width: 70,
              child: Text(fmtInt(bands[key]!),
                  textAlign: TextAlign.right, style: const TextStyle(fontFamily: kMono, fontSize: 12.5)),
            ),
          ]),
        ),
      const SizedBox(height: 10),
      Text(
        '${fmtInt(growing)} growing · ${fmtInt(sows)} sows · ${fmtInt(gilts)} gilts · ${fmtInt(boars)} boars · '
        'from ${fmtInt(farms)} farms',
        style: const TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
      ),
    ]);
  }
}

/// Every target, by the share of farms meeting it, best first.
class _Ranking extends StatelessWidget {
  const _Ranking(this.stats);
  final ProductionStats stats;

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final k in _targeted)
        if (stats.figure(k).meetPct != null) (k, stats.figure(k)),
    ]..sort((a, b) => b.$2.meetPct!.compareTo(a.$2.meetPct!));
    return Column(children: [
      for (final (k, f) in rows)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 190, child: Text(k.label, style: const TextStyle(fontSize: 13, color: AppColors.inkSoft))),
            Expanded(
              child: Container(
                height: 16,
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(4)),
                child: FractionallySizedBox(
                  widthFactor: (f.meetPct! / 100).clamp(0.005, 1.0),
                  heightFactor: 1,
                  child: Container(
                    decoration: BoxDecoration(color: chartDarkGreen, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 150,
              child: Text('${f.meetPct}% of ${fmtInt(f.judged)}',
                  textAlign: TextAlign.right, style: const TextStyle(fontFamily: kMono, fontSize: 12.5)),
            ),
          ]),
        ),
    ]);
  }
}

/// Top or bottom farms for one figure (no PF column: Ryan, 4 Dec). Names
/// open the farmer's page; EO = who looks after the farm NOW
/// (assigned_eo), which may differ from who recorded the figure; FV date =
/// the farm visit the figure came from.
class _FarmTable extends StatelessWidget {
  const _FarmTable(this.farms, this.k, {required this.good});
  final List<FarmProduction> farms;
  final Kpi k;
  final bool good;

  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    if (farms.isEmpty) {
      return Text(good ? 'No farm meets this target in the period.' : 'Every farm meets this target.',
          style: const TextStyle(color: AppColors.muted));
    }
    const head = TextStyle(fontFamily: kMono, fontSize: 10.5, letterSpacing: 1.1, color: AppColors.muted);
    final store = DataStore.instance;
    Widget cell(Widget child, {int flex = 2, bool right = false}) => Expanded(
          flex: flex,
          child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child),
        );
    return Column(children: [
      Row(children: [
        const SizedBox(width: 28, child: Text('#', style: head)),
        cell(const Text('FARMER', style: head), flex: 6),
        cell(Text(k.short.toUpperCase(), style: head, maxLines: 2, textAlign: TextAlign.right), flex: 3, right: true),
        const SizedBox(width: 14),
        cell(const Text('EO', style: head), flex: 4),
        cell(const Text('FV DATE', style: head), flex: 2, right: true),
      ]),
      const Divider(height: 12),
      for (final (i, f) in farms.indexed)
        Builder(builder: (context) {
          final farmer = store.farmerById(f.farmerId);
          final eo = farmer == null
              ? f.visit.eoName
              : (farmer.assignedEoUid.isEmpty ? 'Unassigned' : farmer.assignedEoName);
          final d = f.visit.visitDate;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(
                width: 28,
                child: Text('${i + 1}', style: const TextStyle(fontFamily: kMono, fontSize: 12, color: AppColors.faint)),
              ),
              cell(
                InkWell(
                  onTap: () => context.go('/farmers/${f.farmerId}'),
                  child: Text(
                    farmer?.name ?? f.visit.farmerName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.red,
                      decoration: TextDecoration.underline,
                      decorationColor: AppColors.redBorder,
                    ),
                  ),
                ),
                flex: 6,
              ),
              cell(
                // One line: the number, then the unit small.
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: _n(f.value(k))),
                    TextSpan(
                      text: ' ${k.unit}',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w400, color: AppColors.muted),
                    ),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: kMono,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: !k.hasTarget ? AppColors.ink : (good ? AppColors.green : AppColors.alert),
                    )),
                flex: 3,
                right: true,
              ),
              const SizedBox(width: 14),
              cell(
                Text(eo,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: eo == 'Unassigned' ? AppColors.faint : AppColors.ink)),
                flex: 4,
              ),
              cell(Text('${d.day} ${_mon[d.month - 1]}', style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                  flex: 2, right: true),
            ]),
          );
        }),
    ]);
  }
}