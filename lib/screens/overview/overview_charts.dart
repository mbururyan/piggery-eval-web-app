import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/visit_template.dart';
import '../../core/models/farmer.dart';
import '../../core/services/analytics.dart';
import '../../core/services/projections.dart';
import '../../core/utils/formatters.dart';
import '../../data/overview_charts_data.dart';
import '../../data/practices_data.dart';
import '../../data/visit_answers.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../utils/open_tab.dart';

/// The Overview's chart blocks (step 4b: Activity and Quality). Each is a
/// white card; the page arranges them in rows.
///
/// fl_chart (Ryan, 27 Nov) for the bar, line and donut charts: hover
/// tooltips with exact numbers. Plain sideways bars are drawn with boxes
/// (fl_chart has no simple horizontal bar list), with a tooltip each.
///
/// Colours: brand red for counts (visits are neither good nor bad);
/// green / amber / orange only where something IS good or bad (scores,
/// ratings, outcomes); grey for blanks (Ryan: blanks stay grey).

// ───────────────────────────── shared bits ───────────────────────────────

// Chart colours (27 Nov, Ryan: one solid colour per chart, from navy,
// gold, FCL red and dark green): Visits by EO red, Pigs by county dark
// green, and the rest shared out below. The status colours (green /
// amber / orange = good / fair / poor) are only used where an answer is
// judged; this dark green is deliberately darker than "good" green.
const chartNavy = Color(0xFF2F4870);
const chartGold = Color(0xFFB8901F);
const chartRed = AppColors.red;
const chartDarkGreen = Color(0xFF2E5E3A);

const _goodLight = Color(0xFF5FA777);
const _amberBar = AppColors.amber;
const _blankGrey = Color(0xFFC9C3BC);

/// A titled white card.
class ChartCard extends StatelessWidget {
  const ChartCard({super.key, required this.title, required this.child, this.subtitle, this.tag, this.fill = false});

  /// The content takes all the card's height when the card is given one
  /// (CardRow(height: …)): rows spread out, donuts sit in the middle.
  final bool fill;

  final String title;
  final String? subtitle;

  /// A small pill on the right ("Last 8 weeks").
  final String? tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) => _card(fill && c.hasBoundedHeight));
  }

  Widget _card(bool stretch) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.cardTitle.copyWith(fontSize: 17)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    ],
                  ],
                ),
              ),
              if (tag != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: AppColors.inputBorder),
                  ),
                  child: Text(tag!, style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          // Expanded only with a height to fill: in a stacked (narrow)
          // layout there's no height, and Expanded would throw.
          if (stretch)
            Expanded(child: child)
          else
            child,
        ],
      ),
    );
  }
}

/// "No visits in this period", in place of an empty chart.
class _Empty extends StatelessWidget {
  const _Empty([this.text = 'Nothing to show for this period']);
  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 120,
        child: Center(child: Text(text, style: const TextStyle(fontSize: 13.5, color: AppColors.muted))),
      );
}

const _noTitles = AxisTitles(sideTitles: SideTitles(showTitles: false));

/// The number printed on top of every bar (Ryan, 27 Nov: data labels,
/// e.g. "10"). fl_chart's way: each bar's tooltip is shown all the time,
/// on a transparent background. That turns hover off for these charts,
/// which is fine: the label IS the number. Zeros get no label.
BarTouchData _valueLabels(List<num> values, {String suffix = '', bool showZero = false}) => BarTouchData(
      enabled: false,
      touchTooltipData: BarTouchTooltipData(
        getTooltipColor: (_) => Colors.transparent,
        tooltipPadding: EdgeInsets.zero,
        tooltipMargin: 3,
        getTooltipItem: (group, groupIndex, rod, rodIndex) {
          final v = values[group.x];
          return v == 0 && !showZero
              ? null
              : BarTooltipItem('$v$suffix', const TextStyle(fontFamily: kMono, fontSize: 11.5, color: AppColors.inkSoft));
        },
      ),
    );

/// A dotted target line with its number at the right end, the Power BI
/// way Ryan marks targets.
HorizontalLine _targetLine(int target) => HorizontalLine(
      y: target.toDouble(),
      color: AppColors.ink,
      strokeWidth: 1.4,
      dashArray: const [5, 4],
      label: HorizontalLineLabel(
        show: true,
        alignment: Alignment.topRight,
        padding: const EdgeInsets.only(bottom: 2),
        style: const TextStyle(fontFamily: kMono, fontSize: 11, color: AppColors.ink, fontWeight: FontWeight.w500),
        labelResolver: (_) => 'Target $target',
      ),
    );

double _top(Iterable<num> xs) {
  final m = xs.fold<num>(0, (a, b) => b > a ? b : a);
  // Headroom over the tallest bar for its label; never 0 (fl_chart can't
  // draw a 0-high chart).
  return m == 0 ? 1 : (m * 1.2).ceilToDouble();
}

// ───────────────────────────── Activity ──────────────────────────────────

/// Visits per week: red bars, the weeks inside the selected period
/// darker, the count on each bar. (27 Nov, Ryan: no score line, no axes;
/// the labels carry the numbers.)
class TrendChart extends StatelessWidget {
  const TrendChart(this.weeks, {super.key, this.target});

  final List<WeekBar> weeks;

  /// The team's weekly target (25 a week × EOs shown), drawn as a dotted
  /// line, as in Ryan's Power BI charts. Null: no line.
  final int? target;

  @override
  Widget build(BuildContext context) {
    final counts = [for (final w in weeks) w.visits];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 200,
          child: BarChart(BarChartData(
            alignment: BarChartAlignment.spaceAround,
            minY: 0,
            // Tall enough for the target line too, even in a slow week.
            maxY: _top([...counts, ?target]),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            extraLinesData: target == null ? null : ExtraLinesData(horizontalLines: [_targetLine(target!)]),
            titlesData: FlTitlesData(
              topTitles: _noTitles,
              leftTitles: _noTitles,
              rightTitles: _noTitles,
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  getTitlesWidget: (v, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text('${weeks[v.toInt()].isoWeek}',
                        style: const TextStyle(fontFamily: kMono, fontSize: 11, color: AppColors.muted)),
                  ),
                ),
              ),
            ),
            barTouchData: _valueLabels(counts),
            barGroups: [
              for (final (i, w) in weeks.indexed)
                BarChartGroupData(
                  x: i,
                  showingTooltipIndicators: const [0],
                  barRods: [
                    BarChartRodData(
                      toY: w.visits.toDouble(),
                      width: 26,
                      color: w.inPeriod ? chartGold : chartNavy,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    ),
                  ],
                ),
            ],
          )),
        ),
        const SizedBox(height: 4),
        const Text('Week number', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: AppColors.faint)),
        const SizedBox(height: 8),
        _Keys([
          (chartGold, 'In the selected period'),
          (chartNavy, 'Other weeks'),
          if (target != null) (AppColors.ink, 'Target (dotted)'),
        ]),
      ],
    );
  }
}

/// Visits in the period by the EO who made them (27 Nov: replaced "by
/// weekday"), most first, against their target. EOs with none still get
/// a row: a zero is what a manager needs to see.
class VisitsByEo extends StatelessWidget {
  const VisitsByEo(this.rows, {super.key, this.target});

  final List<EoRow> rows;

  /// Each EO's target for the period (25 a week, per 7 days): a dotted
  /// tick on every bar and "18 / 25" as the number.
  final int? target;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _Empty('No EOs to show');
    final top = rows.map((r) => r.visits).fold<int>(0, (a, b) => b > a ? b : a);
    return Column(
      children: [
        for (final r in rows)
          CountBar(
            label: r.name,
            value: r.visits,
            max: top,
            labelWidth: 130,
            colour: chartRed,
            target: target,
          ),
      ],
    );
  }
}

/// One sideways bar for a COUNT: label, a bar scaled to [max], the
/// number. (Scores use _HBar, on a fixed 0–100 track.)
class CountBar extends StatelessWidget {
  const CountBar({
    super.key,
    required this.label,
    required this.value,
    required this.max,
    this.labelWidth = 44,
    this.note,
    this.colour = chartNavy,
    this.target,
  });

  final Color colour;

  /// A dotted tick across the bar at this value, and "18 / 25" as the
  /// number (Visits by EO). The scale stretches to fit it.
  final int? target;

  final String label;
  final int value;
  final int max;
  final double labelWidth;

  /// Grey text at the far right ("121 farms").
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(label,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: AppColors.inkSoft)),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final t = target;
              Widget barOf(double w) => Container(
                    width: w,
                    height: 18,
                    decoration: BoxDecoration(
                      color: colour,
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                    ),
                  );
              if (t == null) {
                // The number sits just past the end of its bar (room kept
                // for up to "12,345").
                final w = max == 0 ? 0.0 : (c.maxWidth - 60) * value / max;
                return Row(children: [
                  barOf(w),
                  const SizedBox(width: 6),
                  Text(fmtInt(value), style: const TextStyle(fontFamily: kMono, fontSize: 12, color: AppColors.inkSoft)),
                ]);
              }
              // With a target: "18 / 25" in its own column on the right,
              // so the dotted tick never crosses the number (it did when
              // the bar was short of the target).
              const numW = 76.0;
              final room = c.maxWidth - numW - 8;
              final scale = t > max ? t : max;
              final w = scale == 0 ? 0.0 : room * value / scale;
              return Row(children: [
                SizedBox(
                  width: room,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Align(alignment: Alignment.centerLeft, child: barOf(w)),
                    if (scale > 0)
                      Positioned(
                        left: room * t / scale - 1,
                        top: -4,
                        bottom: -4,
                        child: const CustomPaint(size: Size(2, 0), painter: _DashedTick()),
                      ),
                  ]),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: numW,
                  child: Text('${fmtInt(value)} / ${fmtInt(t)}',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: kMono,
                        fontSize: 12,
                        // Short of target: still ink, not orange. A low
                        // count is a gap to follow up, like a blank.
                        color: value >= t ? AppColors.ink : AppColors.inkSoft,
                        fontWeight: value >= t ? FontWeight.w600 : FontWeight.w400,
                      )),
                ),
              ]);
            }),
          ),
          if (note != null)
            SizedBox(
              width: 70,
              child: Text(note!,
                  textAlign: TextAlign.right, style: const TextStyle(fontSize: 11.5, color: AppColors.faint)),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────────── donuts ────────────────────────────────────

/// A ring with a number in the middle and a key beside it (count and
/// share per slice).
class DonutChart extends StatelessWidget {
  const DonutChart({super.key, required this.slices, required this.centre, required this.centreLabel});

  final List<(String label, int value, Color colour)> slices;
  final String centre;
  final String centreLabel;

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<int>(0, (a, s) => a + s.$2);
    if (total == 0) return const _Empty();

    // Side by side when there's room; ring above its key in a narrow card
    // (27 Nov: "Excellent" and "Part-filled" wrapped beside the ring).
    return LayoutBuilder(builder: (context, c) {
      final ring = _ring();
      final key = _key(total);
      if (c.maxWidth < 340) {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [ring, const SizedBox(height: 12), key],
        );
      }
      return Row(children: [ring, const SizedBox(width: 16), Expanded(child: key)]);
    });
  }

  Widget _ring() => SizedBox(
          width: 132,
          height: 132,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(PieChartData(
                startDegreeOffset: -90,
                sectionsSpace: 2,
                centerSpaceRadius: 44,
                pieTouchData: PieTouchData(enabled: false),
                sections: [
                  for (final (_, v, c) in slices)
                    if (v > 0) PieChartSectionData(value: v.toDouble(), color: c, radius: 20, showTitle: false),
                ],
              )),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(centre, style: const TextStyle(fontFamily: kMono, fontSize: 19, fontWeight: FontWeight.w500)),
                  Text(centreLabel, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                ],
              ),
            ],
          ),
        );

  Widget _key(int total) => Column(
            children: [
              for (final (label, v, c) in slices)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13)),
                      ),
                      Text('$v', style: const TextStyle(fontFamily: kMono, fontSize: 13)),
                      SizedBox(
                        width: 44,
                        child: Text('${(100 * v / total).round()}%',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 12, color: AppColors.faint)),
                      ),
                    ],
                  ),
                ),
            ],
          );
}

/// The donut for rating bands.
DonutChart ratingsDonut(Map<Rating, int> r) {
  final n = r.values.fold<int>(0, (a, b) => a + b);
  return DonutChart(
    centre: '$n',
    centreLabel: n == 1 ? 'scored visit' : 'scored visits',
    slices: [
      ('Excellent', r[Rating.excellent]!, AppColors.green),
      ('Good', r[Rating.good]!, _goodLight),
      ('Fair', r[Rating.fair]!, _amberBar),
      ('Poor', r[Rating.poor]!, AppColors.alert),
    ],
  );
}

/// The donut for how fully sections were filled. Skipped is GREY, not
/// orange: a blank is a gap to chase, not a bad farm.
DonutChart fillDonut(Map<SectionFill, int> f) {
  final n = f.values.fold<int>(0, (a, b) => a + b);
  return DonutChart(
    centre: '$n',
    centreLabel: 'sections',
    slices: [
      ('Filled', f[SectionFill.filled]!, AppColors.green),
      ('Part-filled', f[SectionFill.partFilled]!, _amberBar),
      ('Skipped', f[SectionFill.skipped]!, _blankGrey),
    ],
  );
}

/// The donut for last visit's recommendations as reviewed.
DonutChart followUpDonut(Map<String, int> f) {
  final n = f.values.fold<int>(0, (a, b) => a + b);
  return DonutChart(
    centre: '$n',
    centreLabel: 'reviewed',
    slices: [
      ('Done', f['done']!, AppColors.green),
      ('Partly', f['partly']!, _amberBar),
      ('Not done', f['not_done']!, AppColors.alert),
    ],
  );
}

// ───────────────────────────── sideways bars ─────────────────────────────

/// One row: label, a bar on a 0–100 track, the value, an optional note.
class _HBar extends StatelessWidget {
  const _HBar({required this.label, required this.pct, required this.colour, this.note, this.tip});

  final String label;
  final int pct;
  final Color colour;
  final String? note;
  final String? tip;

  @override
  Widget build(BuildContext context) {
    // Sized to the card (27 Nov: a fixed 190 px label overflowed a
    // third-width card): the label gets about a third, the note only
    // when there's room for it.
    final row = LayoutBuilder(builder: (context, c) {
      final labelW = (c.maxWidth * 0.36).clamp(90.0, 200.0);
      final showNote = note != null && c.maxWidth >= 440;
      return _row(labelW, showNote);
    });
    return tip == null ? row : Tooltip(message: tip!, child: row);
  }

  Widget _row(double labelW, bool showNote) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: labelW,
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Stack(children: [
                Container(height: 10, color: AppColors.page),
                FractionallySizedBox(
                  widthFactor: (pct / 100).clamp(0, 1).toDouble(),
                  child: Container(height: 10, color: colour),
                ),
              ]),
            ),
          ),
          SizedBox(
            width: 48,
            child: Text('$pct%',
                textAlign: TextAlign.right,
                style: TextStyle(fontFamily: kMono, fontSize: 12.5, color: colour)),
          ),
          if (showNote)
            SizedBox(
              width: 74,
              child: Text(note!,
                  textAlign: TextAlign.right, style: const TextStyle(fontSize: 11.5, color: AppColors.faint)),
            ),
        ],
      ),
    );
  }
}

/// Section scores, weakest first, coloured by the score's own band.
class SectionScores extends StatelessWidget {
  const SectionScores(this.sections, {super.key});

  final List<(VisitSection, Score)> sections;

  @override
  Widget build(BuildContext context) {
    if (sections.isEmpty) return const _Empty('No scored answers in this period');
    // Spread over the card's height when it has one (the Overall row);
    // packed at the top when it doesn't.
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        for (final (s, sc) in sections)
          _HBar(
            label: s.label,
            pct: sc.pct!,
            colour: switch (sc.tone) {
              Tone.good => AppColors.green,
              Tone.warn => AppColors.amberText,
              Tone.bad => AppColors.alert,
            },
            note: '${sc.good}/${sc.of}',
            tip: '${s.label}: ${sc.good} good answers out of ${sc.of}',
          ),
      ],
    );
  }
}

/// The questions most often answered badly. Orange from 50 %, amber from
/// 25 %, else green: here a LONG bar is the bad news.
class WeakQuestions extends StatelessWidget {
  const WeakQuestions(this.rows, {super.key});

  final List<WeakRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _Empty('No question answered badly 3+ times in this period');
    return Column(
      children: [
        for (final q in rows)
          _HBar(
            label: q.label,
            pct: q.pct,
            colour: q.pct >= 50 ? AppColors.alert : (q.pct >= 25 ? AppColors.amberText : AppColors.green),
            note: '${q.bad} of ${q.answered}',
            tip: '${q.section.label}: ${q.bad} of ${q.answered} answers weren\'t the good one',
          ),
      ],
    );
  }
}

// ───────────────────────────── Herd (4c) ─────────────────────────────────

/// Sows, gilts and boars as numbers, then the 8 age bands as bars (Ryan,
/// 27 Nov: all 8, the exact shape the projections read).
class HerdByAge extends StatelessWidget {
  const HerdByAge({super.key, required this.bands, required this.stock});

  final List<int> bands;
  final List<int> stock;

  @override
  Widget build(BuildContext context) {
    final growing = bands.fold<int>(0, (a, b) => a + b);
    final breeding = stock.fold<int>(0, (a, b) => a + b);
    if (growing + breeding == 0) return const _Empty('No herd counts in this period');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          for (final (i, (_, label)) in PopulationTemplate.stock.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: _Stat('${stock[i]}', label)),
          ],
          const SizedBox(width: 10),
          Expanded(child: _Stat('$growing', 'Growing pigs')),
        ]),
        const SizedBox(height: 16),
        SizedBox(
          height: 190,
          child: BarChart(BarChartData(
            alignment: BarChartAlignment.spaceAround,
            minY: 0,
            maxY: _top(bands),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: _noTitles,
              rightTitles: _noTitles,
              leftTitles: _noTitles,
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  getTitlesWidget: (v, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text(PopulationTemplate.bands[v.toInt()].$2,
                        style: const TextStyle(fontFamily: kMono, fontSize: 11, color: AppColors.muted)),
                  ),
                ),
              ),
            ),
            barTouchData: _valueLabels(bands),
            barGroups: [
              for (final (i, n) in bands.indexed)
                BarChartGroupData(x: i, showingTooltipIndicators: const [0], barRods: [
                  BarChartRodData(
                    toY: n.toDouble(),
                    width: 28,
                    color: chartNavy,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ]),
            ],
          )),
        ),
        const SizedBox(height: 4),
        const Text('Age in months', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: AppColors.faint)),
      ],
    );
  }
}

/// A number over a small label, on a grey tile.
class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: const TextStyle(fontFamily: kMono, fontSize: 18, fontWeight: FontWeight.w500)),
          Text(label.toUpperCase(), style: AppText.eyebrow.copyWith(fontSize: 10)),
        ]),
      );
}

/// Pigs reaching market age (7 months) this month and the next two: the
/// phone's projection rule, from each farm's latest count, any date
/// (a herd doesn't belong to a period). Full detail on Projections.
class NearingMarket extends StatelessWidget {
  const NearingMarket(this.p, {super.key});

  final Projections p;

  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final months = p.months.take(3).toList();
    if (p.countedFarms == 0) return const _Empty('No farm has an age-band count yet');
    String name(int i) => i == 0 ? 'This month' : _mon[months[i].month.month - 1];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 214,
          child: BarChart(BarChartData(
            alignment: BarChartAlignment.spaceAround,
            minY: 0,
            maxY: _top(months.map((m) => m.pigs)),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: _noTitles,
              rightTitles: _noTitles,
              leftTitles: _noTitles,
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  getTitlesWidget: (v, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text(name(v.toInt()), style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                  ),
                ),
              ),
            ),
            barTouchData: _valueLabels([for (final m in months) m.pigs]),
            barGroups: [
              for (final (i, m) in months.indexed)
                BarChartGroupData(x: i, showingTooltipIndicators: const [0], barRods: [
                  BarChartRodData(
                    toY: m.pigs.toDouble(),
                    width: 40,
                    color: chartGold,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                  ),
                ]),
            ],
          )),
        ),
        const SizedBox(height: 6),
        Text(
          'From ${p.countedFarms} farms\' latest counts'
          '${p.staleFarms > 0 ? ' (${p.staleFarms} counted over the due limit ago)' : ''}. '
          'Litters born since aren\'t in it.',
          style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.4),
        ),
      ],
    );
  }
}

/// Farms by herd size (the size groups live in OverviewCharts.sizeBands).
DonutChart sizesDonut(List<int> sizes, List<(String, int)> bands) {
  // Light to dark red (Ryan, 27 Nov): small farms pale, big farms dark.
  // "No pigs" stays grey: it's an absence, not a size.
  const colours = [_blankGrey, Color(0xFFF7CBD3), Color(0xFFE88A9B), AppColors.red, Color(0xFF7A0A1C)];
  final n = sizes.fold<int>(0, (a, b) => a + b);
  return DonutChart(
    centre: '$n',
    centreLabel: 'farms',
    slices: [for (final (i, (label, _)) in bands.indexed) (label, sizes[i], colours[i])],
  );
}

/// Main breed per farm: the five commonest, the rest together.
DonutChart breedsDonut(List<(String, int)> breeds) {
  // Distinct colours: breeds aren't an order.
  const colours = [chartRed, chartNavy, chartGold, chartDarkGreen, Color(0xFF9A948D)];
  final top = breeds.take(4).toList();
  final rest = breeds.skip(4).fold<int>(0, (a, b) => a + b.$2);
  final n = breeds.fold<int>(0, (a, b) => a + b.$2);
  return DonutChart(
    centre: '$n',
    centreLabel: 'farms',
    slices: [
      for (final (i, (label, v)) in top.indexed) (label, v, colours[i]),
      if (rest > 0) ('Other breeds', rest, colours[4]),
    ],
  );
}

// ───────────────────────────── Population ────────────────────────────────

/// Pigs or sows per county / sub-county / EO, biggest first, each with
/// how many farms it adds up ("312 pigs" means 3 farms or 30).
class HerdBars extends StatelessWidget {
  const HerdBars(this.rows, {super.key, required this.bySows, this.take, this.colour = chartNavy});

  final List<AreaHerd> rows;
  final bool bySows;

  /// Each Population card has its own (county dark green, sub-county
  /// gold, EO red).
  final Color colour;

  /// Show only the first N, and say how many more there are.
  final int? take;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _Empty('No herd counts yet');
    final shown = take == null ? rows : rows.take(take!).toList();
    int v(AreaHerd r) => bySows ? r.sows : r.pigs;
    final top = v(shown.first);
    final more = rows.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in shown)
          CountBar(
            label: r.name,
            value: v(r),
            max: top,
            labelWidth: 118,
            colour: colour,
            note: '${fmtInt(r.farms)} ${r.farms == 1 ? 'farm' : 'farms'}',
          ),
        if (more > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('and $more more', style: const TextStyle(fontSize: 12, color: AppColors.faint)),
          ),
      ],
    );
  }
}

/// The biggest farms by their latest count, any date. A row opens the
/// farmer's page; Ctrl/Cmd-click or middle-click opens it in a new tab,
/// as in the Farmers list.
class TopFarms extends StatelessWidget {
  const TopFarms(this.rows, {super.key, required this.bySows});

  final List<(Farmer, int)> rows;
  final bool bySows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _Empty('No herd counts yet');
    const head = TextStyle(fontFamily: kMono, fontSize: 10.5, letterSpacing: 1.2, color: AppColors.muted);

    Widget cell(Widget child, {int flex = 1, bool right = false}) =>
        Expanded(flex: flex, child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            const SizedBox(width: 34, child: Text('#', style: head)),
            cell(const Text('FARMER', style: head), flex: 4),
            cell(const Text('PF', style: head), flex: 2),
            cell(const Text('SUB-COUNTY', style: head), flex: 3),
            cell(const Text('EO', style: head), flex: 3),
            cell(Text(bySows ? 'SOWS' : 'PIGS', style: head), flex: 2, right: true),
            cell(const Text('LAST COUNTED', style: head), flex: 2, right: true),
          ]),
        ),
        const Divider(height: 1),
        for (final (i, (f, n)) in rows.indexed)
          _TopFarmRow(
            path: '/farmers/${f.id}',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(children: [
                SizedBox(
                  width: 34,
                  child: Text('${i + 1}', style: const TextStyle(fontFamily: kMono, fontSize: 12.5, color: AppColors.faint)),
                ),
                cell(
                  Text(f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  flex: 4,
                ),
                cell(
                  Text(f.pfNumber ?? 'NA',
                      style: TextStyle(
                        fontFamily: kMono,
                        fontSize: 12.5,
                        color: f.pfNumber == null ? AppColors.alert : AppColors.ink,
                      )),
                  flex: 2,
                ),
                cell(
                  Text(f.location.subcounty.isEmpty ? '—' : f.location.subcounty,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  flex: 3,
                ),
                cell(
                  Text(f.assignedEoName.isEmpty ? 'Unassigned' : f.assignedEoName,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  flex: 3,
                ),
                cell(
                  Text(fmtInt(n), style: const TextStyle(fontFamily: kMono, fontSize: 13.5, fontWeight: FontWeight.w500)),
                  flex: 2,
                  right: true,
                ),
                cell(
                  Text(Formatters.date(f.summary?.lastVisitDate),
                      style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                  flex: 2,
                  right: true,
                ),
              ]),
            ),
          ),
      ],
    );
  }
}

/// Click opens the farmer here; Ctrl/Cmd-click or the middle button opens
/// a new tab (the lists' rule).
class _TopFarmRow extends StatelessWidget {
  const _TopFarmRow({required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kMiddleMouseButton) openInNewTab(path);
      },
      child: InkWell(
        onTap: () {
          final newTab = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
          newTab ? openInNewTab(path) : context.go(path);
        },
        child: DecoratedBox(
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
          child: child,
        ),
      ),
    );
  }
}

// ───────────────────────────── feeds & breeding stock ─────────────────────

/// Feeds used (27 Nov): the share of farms on FCL feeds, other commercial
/// feeds and swill, from each farm's latest answer in the period. Bars,
/// not a donut: one farm can use more than one, so they don't add to 100.
class FeedsUsed extends StatelessWidget {
  const FeedsUsed(this.feeds, {super.key});

  final SectionMix feeds;

  @override
  Widget build(BuildContext context) {
    final fcl = feeds.question('fcl_feeds');
    final commercial = feeds.question('commercial');
    // Swill's GOOD answer is No, so the farms using swill are its "poor".
    final swill = feeds.question('swill');
    if (fcl.farms + commercial.farms + swill.farms == 0) {
      return const _Empty('No feeds answers in this period');
    }

    // (name, farms using it, farms asked, colour). Swill in orange: it's
    // the African swine fever risk.
    final bars = [
      ('FCL feeds', fcl.good, fcl.farms, AppColors.red),
      ('Commercial', commercial.good, commercial.farms, _feedGreen),
      ('Swill', swill.poor, swill.farms, AppColors.alert),
    ];
    final pcts = [for (final (_, yes, of, _) in bars) of == 0 ? 0 : (100 * yes / of).round()];

    final chart = BarChart(BarChartData(
      alignment: BarChartAlignment.spaceAround,
      minY: 0,
      // A fixed 0–100 % scale (plus room for the labels), so a bar's
      // height means the same thing every period.
      maxY: 118,
      gridData: const FlGridData(show: false),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: _noTitles,
        leftTitles: _noTitles,
        rightTitles: _noTitles,
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            // Two lines of text plus fl_chart's gap: 40 overflowed by 2 px.
            reservedSize: 48,
            getTitlesWidget: (v, meta) {
              final (name, yes, of, _) = bars[v.toInt()];
              return SideTitleWidget(
                meta: meta,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(name, style: const TextStyle(fontSize: 12.5, height: 1.2, color: AppColors.ink)),
                  Text(of == 0 ? 'not asked' : '$yes of $of farms',
                      style: const TextStyle(fontSize: 11, height: 1.2, color: AppColors.faint)),
                ]),
              );
            },
          ),
        ),
      ),
      // "0%" shown here: no farm on swill is news worth printing.
      barTouchData: _valueLabels(pcts, suffix: '%', showZero: true),
      barGroups: [
        for (final (i, (_, _, _, colour)) in bars.indexed)
          BarChartGroupData(
            x: i,
            showingTooltipIndicators: const [0],
            barRods: [
              BarChartRodData(
                toY: pcts[i].toDouble(),
                width: 46,
                color: colour,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                // The grey track up to 100 %: how far each feed is from
                // "every farm".
                backDrawRodData: BackgroundBarChartRodData(show: true, toY: 100, color: AppColors.page),
              ),
            ],
          ),
      ],
    ));

    // Fills the card in the balanced row; a fixed height when stacked.
    return LayoutBuilder(
      builder: (context, c) => SizedBox(height: c.hasBoundedHeight ? c.maxHeight : 220, child: chart),
    );
  }
}

// Commercial feeds (Ryan, 27 Nov: green, apart from FCL's red).
const _feedGreen = AppColors.green;

/// One Yes / No practice as a donut, % Yes in the middle (27 Nov:
/// "Breeds from FCL" and "Uses AI", a card each). [noColour]: orange for a
/// scored question (No is a failing), amber for one that isn't scored
/// (No is just "not doing it", the phone's rule).
class YesNoDonut extends StatelessWidget {
  const YesNoDonut({super.key, required this.yes, required this.no, required this.centreLabel, required this.noColour});

  final int yes;
  final int no;
  final String centreLabel;
  final Color noColour;

  @override
  Widget build(BuildContext context) {
    if (yes + no == 0) return const _Empty('Not answered in this period');
    return DonutChart(
      centre: '${(100 * yes / (yes + no)).round()}%',
      centreLabel: centreLabel,
      slices: [('Yes', yes, AppColors.green), ('No', no, noColour)],
    );
  }
}

/// Breeds from FCL. Not scored since 30 Nov (phone rule), so No is
/// amber. "No" = every farm that didn't say Yes (fair or poor), so the
/// donut stays right whichever way the rule goes next time.
YesNoDonut fclSourceDonut(SectionMix breeding) {
  final q = breeding.question('source_fcl');
  return YesNoDonut(yes: q.good, no: q.farms - q.good, centreLabel: 'from FCL', noColour: _amberBar);
}

/// Uses AI: not scored, so No is amber.
YesNoDonut aiDonut(SectionMix breeding) {
  final q = breeding.question('uses_ai');
  return YesNoDonut(yes: q.good, no: q.farms - q.good, centreLabel: 'use AI', noColour: _amberBar);
}

/// A vertical dotted line (the target tick on a sideways bar).
class _DashedTick extends CustomPainter {
  const _DashedTick();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = AppColors.ink
      ..strokeWidth = 2;
    for (var y = 0.0; y < size.height; y += 6) {
      canvas.drawLine(Offset(1, y), Offset(1, (y + 3).clamp(0, size.height)), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A small colour key under a chart.
class _Keys extends StatelessWidget {
  const _Keys(this.keys);
  final List<(Color, String)> keys;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          for (final (c, t) in keys)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 6),
              Text(t, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
        ],
      );
}