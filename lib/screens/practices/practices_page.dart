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
          : Column(children: [for (final q in m.questions) _MixRow(q)]),
    );
  }
}

/// "Foot bath   [████████▓▓░░]  62% good   100 farms". Hover for the
/// three counts.
class _MixRow extends StatelessWidget {
  const _MixRow(this.q);

  final QuestionMix q;

  @override
  Widget build(BuildContext context) {
    final n = q.farms;
    return Tooltip(
      message: n == 0
          ? '${q.label}: not answered'
          : '${q.label}: ${q.good} good · ${q.fair} fair · ${q.poor} not good ($n ${n == 1 ? 'farm' : 'farms'})',
      child: LayoutBuilder(builder: (context, c) {
        final labelW = (c.maxWidth * 0.38).clamp(100.0, 220.0);
        final wide = c.maxWidth >= 440;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            SizedBox(
              width: labelW,
              child: Text(q.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: SizedBox(
                  height: 12,
                  child: n == 0
                      // Grey track: nobody answered it (blanks stay grey).
                      ? Container(color: AppColors.page)
                      : Row(children: [
                          if (q.good > 0) Expanded(flex: q.good, child: Container(color: AppColors.green)),
                          if (q.fair > 0) Expanded(flex: q.fair, child: Container(color: AppColors.amber)),
                          if (q.poor > 0) Expanded(flex: q.poor, child: Container(color: AppColors.alert)),
                        ]),
                ),
              ),
            ),
            SizedBox(
              width: 76,
              child: Text(q.goodPct == null ? '—' : '${q.goodPct}% good',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontFamily: kMono, fontSize: 12, color: AppColors.inkSoft)),
            ),
            if (wide)
              SizedBox(
                width: 70,
                child: Text('$n ${n == 1 ? 'farm' : 'farms'}',
                    textAlign: TextAlign.right, style: const TextStyle(fontSize: 11.5, color: AppColors.faint)),
              ),
          ]),
        );
      }),
    );
  }
}