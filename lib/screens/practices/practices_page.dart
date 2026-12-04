import 'package:flutter/material.dart';

import '../../data/filters.dart';
import '../../data/overview_charts_data.dart';
import '../../data/overview_data.dart';
import '../../data/overview_period.dart';
import '../../data/practices_data.dart';
import '../../theme/app_theme.dart';
import '../../widgets/analytics_layout.dart';
import '../overview/overview_charts.dart';

/// Farm practices (27 Nov, Ryan: "declutter the Overview"): how WELL the
/// farms are run, from the six practice sections (Biosecurity, Herd
/// health, Farm records, Feeds, Breeding, Housing). Replaces the planned
/// "Biosecurity & weak areas" page. Production figures vs targets are on
/// Production KPIs.
///
/// Same period bar and filters as the Overview, and the SAME period
/// (OverviewPeriod): pick October on one and the other shows October.
/// Same visits too (OverviewData), so moving between them costs no reads.
class PracticesPage extends StatelessWidget {
  const PracticesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([OverviewPeriod.instance, OverviewData.instance, Filters.instance]),
      builder: (context, _) {
        final now = DateTime.now();
        final data = OverviewData.instance;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PeriodBar(now: now),
              const SizedBox(height: 4),
              if (data.error != null)
                Padding(padding: const EdgeInsets.only(top: 12), child: ErrorBox(data.error!))
              else if (data.loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                ..._body(now),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _body(DateTime now) {
    final visits = OverviewData.instance.visits.where(Filters.instance.visit).toList();
    final range = OverviewPeriod.instance.range(now);
    final c = OverviewCharts.compute(visits: visits, range: range);
    final mix = practiceMix(visits, range);

    return [
      const SectionHeading('Overall'),
      // One height for all three (27 Nov: "balanced"): tall enough for a
      // donut with its key underneath in a third-width card.
      CardRow(height: 380, [
        (1, ChartCard(title: 'Visit ratings', fill: true, child: ratingsDonut(c.ratings))),
        (1, ChartCard(title: 'Section scores, weakest first', fill: true, child: SectionScores(c.sections))),
        (1, ChartCard(
          title: 'How fully visits were filled',
          subtitle: 'Every graded section of every app visit',
          fill: true,
          child: fillDonut(c.fill),
        )),
      ]),
      const SizedBox(height: 16),
      CardRow([
        (2, ChartCard(
          title: 'Weakest questions',
          subtitle: "Share of answers that weren't the good one (3+ answers to count)",
          tag: 'Top ${OverviewCharts.weakTake}',
          child: WeakQuestions(c.weak),
        )),
        (1, ChartCard(
          title: "Last visit's advice: did farmers act?",
          subtitle: 'Recommendations reviewed on the next visit',
          child: followUpDonut(c.followUp),
        )),
      ]),
      const SectionHeading(
        'By section',
        note: "each farm's latest answer in the period · green good, amber fair, orange not good",
      ),
      // Two to a row: six sections make three tidy rows.
      for (var i = 0; i < mix.length; i += 2) ...[
        if (i > 0) const SizedBox(height: 16),
        CardRow([
          (1, _SectionCard(mix[i])),
          if (i + 1 < mix.length) (1, _SectionCard(mix[i + 1])) else (1, const SizedBox()),
        ]),
      ],
    ];
  }
}

/// One practice section: its score, then every question with how the
/// farms answered it, as one bar split green / amber / orange.
class _SectionCard extends StatelessWidget {
  const _SectionCard(this.m);

  final SectionMix m;

  @override
  Widget build(BuildContext context) {
    final sc = m.score;
    return ChartCard(
      title: m.section.label,
      subtitle: m.farms == 0
          ? 'Not answered in this period'
          : '${m.farms} ${m.farms == 1 ? 'farm' : 'farms'} answered'
              '${sc == null ? '' : ' · section score ${sc.pct}% (${sc.good}/${sc.of})'}',
      child: m.farms == 0
          ? const SizedBox(height: 8)
          : _HeatTable(m.questions),
    );
  }
}

/// A section's questions as a heat table (Ryan's pick, 4 Dec): good / fair
/// / poor as columns, each cell tinted by its answer, so every number is
/// on show. A question that isn't scored shows its answers in grey across
/// the three columns ("Yes 3 · No 1"), never as good or poor.
class _HeatTable extends StatelessWidget {
  const _HeatTable(this.questions);
  final List<QuestionMix> questions;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontFamily: kMono, fontSize: 10.5, letterSpacing: 1.1, color: AppColors.muted);
    Widget cell(Widget child, {int flex = 2, bool centre = true, Color? bg}) => Expanded(
          flex: flex,
          child: Container(
            height: 32,
            color: bg,
            alignment: centre ? Alignment.center : Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: child,
          ),
        );
    Widget pct(int n, int of, Color fg, Color bg) => n == 0
        ? cell(Text('0%', style: TextStyle(fontFamily: kMono, fontSize: 12.5, color: AppColors.faint.withValues(alpha: 0.7))))
        : cell(
            Tooltip(
              message: '$n of $of ${of == 1 ? 'farm' : 'farms'}',
              child: Text('${(100 * n / of).round()}%',
                  style: TextStyle(fontFamily: kMono, fontSize: 12.5, fontWeight: FontWeight.w600, color: fg)),
            ),
            bg: bg,
          );

    return Column(children: [
      Row(children: [
        cell(const Text('QUESTION', style: head), flex: 5, centre: false),
        cell(const Text('GOOD', style: head)),
        cell(const Text('FAIR', style: head)),
        cell(const Text('POOR', style: head)),
        cell(const Text('FARMS', style: head)),
      ]),
      for (final q in questions)
        Container(
          margin: const EdgeInsets.only(top: 2),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
          child: Row(children: [
            cell(
              Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(q.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                if (!q.scored) const Text('not scored', style: TextStyle(fontSize: 10.5, color: AppColors.faint)),
              ]),
              flex: 5,
              centre: false,
            ),
            if (q.farms == 0)
              cell(const Text('not answered', style: TextStyle(fontSize: 12, color: AppColors.faint)), flex: 6)
            else if (!q.scored)
              // One grey cell across good / fair / poor: just the answers.
              cell(
                Text(
                  [for (final e in q.answers.entries) '${e.key} ${e.value}'].join(' · '),
                  style: const TextStyle(fontFamily: kMono, fontSize: 12.5, color: AppColors.inkSoft),
                ),
                flex: 6,
                bg: AppColors.page,
              )
            else ...[
              pct(q.good, q.farms, AppColors.green, AppColors.greenTint),
              pct(q.fair, q.farms, AppColors.amberText, AppColors.amberTint),
              pct(q.poor, q.farms, AppColors.alert, AppColors.alertTint),
            ],
            cell(Text('${q.farms}', style: const TextStyle(fontFamily: kMono, fontSize: 12.5, color: AppColors.muted))),
          ]),
        ),
    ]);
  }
}