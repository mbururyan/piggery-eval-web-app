import 'package:flutter/material.dart';

import '../../core/constants/visit_template.dart';
import '../../core/models/farmer.dart';
import '../../core/services/analytics.dart';
import '../../core/services/projections.dart';
import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../data/overview_charts_data.dart';
import '../../data/overview_data.dart';
import '../../data/overview_period.dart';
import '../../data/overview_stats.dart';
import '../../data/practices_data.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/analytics_layout.dart';
import '../../widgets/score_text.dart';
import 'overview_charts.dart';

/// The landing page: the department's numbers for a period (step 4).
///
/// Sections: four headline numbers, Activity, Population, Herd: "how
/// much". "How well" (ratings, section scores, practices, weak questions)
/// moved to the Farm practices page on 27 Nov (Ryan: declutter), and
/// production vs targets goes on Production KPIs.
///
/// Period: the phone's pills (Week / Month / Quarter / Year, each a
/// dropdown of past periods) plus a Custom calendar (Ryan, 27 Nov). EO /
/// county / sub-county come from the shared Filters, like every page.
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        OverviewPeriod.instance,
        OverviewData.instance,
        DataStore.instance,
        Filters.instance,
      ]),
      builder: (context, _) {
        final now = DateTime.now();
        final data = OverviewData.instance;
        final store = DataStore.instance;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PeriodBar(now: now),
              const SizedBox(height: 16),
              if (data.error != null)
                ErrorBox(data.error!)
              else if (store.farmersError != null)
                ErrorBox(store.farmersError!)
              else if (data.loading || store.farmersLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _Headline(_stats(now), now: now),
                ..._charts(now),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Narrows everything by the shared filters, then works out the numbers.
  OverviewStats _stats(DateTime now) {
    final f = Filters.instance;
    final all = DataStore.instance.farmers;
    final period = OverviewPeriod.instance;
    final range = period.range(now);

    return OverviewStats.compute(
      visits: OverviewData.instance.visits.where(f.visit).toList(),
      // New farmers belong to the EO who REGISTERED them (the phone's
      // rule), not whoever they're assigned to now.
      registered: all.where((x) => _registeredMatch(f, x)).toList(),
      farmers: all.where(f.farmer).toList(),
      farmerById: {for (final x in all) x.id: x},
      range: range,
      previous: period.previous(now),
      now: now,
      dueMonths: OverviewData.instance.dueMonths,
    );
  }

  /// The chart blocks, in rows of cards (two-thirds + one-third, or
  /// three equal), stacked on a narrow window. The period bar, headings
  /// and rows are shared with Farm practices (widgets/analytics_layout).
  List<Widget> _charts(DateTime now) {
    final c = OverviewCharts.compute(
      visits: OverviewData.instance.visits.where(Filters.instance.visit).toList(),
      range: OverviewPeriod.instance.range(now),
    );
    return [
      const SectionHeading('Activity'),
      CardRow([
        (2, ChartCard(
          title: 'Visits per week',
          tag: 'Last ${c.weeks.length} weeks',
          // Targets only with the Filters panel's "Show targets" on.
          child: TrendChart(c.weeks, target: Filters.instance.showTargets ? _teamWeeklyTarget() : null),
        )),
        (1, ChartCard(
          title: 'Visits by EO',
          // Each EO's target for the period, e.g. "18 / 25" for a week.
          child: VisitsByEo(
            _visitsByEo(now),
            target: Filters.instance.showTargets
                ? OverviewData.instance.targetFor(OverviewPeriod.instance.range(now))
                : null,
          ),
        )),
      ]),
      ValueListenableBuilder<bool>(
        valueListenable: _popBySows,
        builder: (context, bySows, _) => _population(bySows),
      ),
      const SectionHeading('Herd'),
      CardRow([
        (2, ChartCard(
          title: 'Herd by age',
          subtitle: "Each farm's latest count in the period · ${c.herdFarms} "
              "${c.herdFarms == 1 ? 'farm' : 'farms'}",
          child: HerdByAge(bands: c.bands, stock: c.stock),
        )),
        (1, ChartCard(
          title: 'Pigs nearing market',
          subtitle: 'Reaching 7 months · full detail on Projections',
          tag: 'Any date',
          // Not the period: a herd is a herd whenever it was counted.
          child: NearingMarket(Projections.compute(
            DataStore.instance.farmers.where(Filters.instance.farmer).toList(),
            now: now,
            staleMonths: OverviewData.instance.dueMonths,
          )),
        )),
      ]),
      const SizedBox(height: 16),
      CardRow([
        (1, ChartCard(
          title: 'Farm sizes',
          subtitle: 'Farms by pigs on their latest count in the period',
          child: sizesDonut(c.sizes, OverviewCharts.sizeBands),
        )),
        (1, ChartCard(
          title: 'Breeds kept',
          subtitle: 'Main breed on each farm, latest visit that recorded one',
          child: breedsDonut(c.breeds),
        )),
      ]),
      const SizedBox(height: 16),
      _feedsAndBreeding(now),
    ];
  }

  /// The team's target for one week: the weekly target × the active EOs
  /// in view (one EO picked in the filters = just theirs). Null with no
  /// EOs, so no line is drawn.
  int? _teamWeeklyTarget() {
    final f = Filters.instance;
    final n = DataStore.instance.eos.where((e) => e.active && (f.eoUid == null || e.uid == f.eoUid)).length;
    return n == 0 ? null : n * OverviewData.instance.weeklyTarget;
  }

  /// Visits per EO in the period (27 Nov: replaced "by weekday"): the
  /// phone's byEo rule. Every ACTIVE EO gets a row, visits or not; with
  /// one EO picked in the filters, just that one. Someone else who made
  /// visits (an admin, a deactivated EO) still shows, by the visit's name.
  List<EoRow> _visitsByEo(DateTime now) {
    final f = Filters.instance;
    final eos = [
      for (final e in DataStore.instance.eos)
        if (e.active && (f.eoUid == null || e.uid == f.eoUid)) (e.uid, e.name),
    ];
    return EoStats.byEo(
      OverviewData.instance.visits.where(f.visit).toList(),
      OverviewPeriod.instance.range(now),
      eos: eos,
    );
  }

  /// Feeds used, breeds from FCL and uses AI (Ryan, 27 Nov), from each
  /// farm's latest answer in the period: the Farm practices page's numbers.
  Widget _feedsAndBreeding(DateTime now) {
    final mix = practiceMix(
      OverviewData.instance.visits.where(Filters.instance.visit).toList(),
      OverviewPeriod.instance.range(now),
    );
    SectionMix of(VisitSection s) => mix.firstWhere((m) => m.section == s);
    final breeding = of(VisitSection.breeding);
    // Three cards, one height (Ryan, 27 Nov).
    return CardRow(height: 320, [
      (1, ChartCard(
        title: 'Feeds used',
        subtitle: 'Share of farms · a farm can use more than one',
        fill: true,
        child: FeedsUsed(of(VisitSection.feeds)),
      )),
      (1, ChartCard(
        title: 'Breeds from FCL',
        subtitle: 'Farms sourcing breeding stock from FCL',
        fill: true,
        child: fclSourceDonut(breeding),
      )),
      (1, ChartCard(
        title: 'Uses AI',
        subtitle: 'Farms using artificial insemination',
        fill: true,
        child: aiDonut(breeding),
      )),
    ]);
  }

  /// Population (Ryan, 27 Nov): pigs or sows by county, sub-county and
  /// EO, and the top 20 farms. From each farm's LATEST count, any date
  /// (the phone's herd-by-area and top-farms rule): a county nobody
  /// visited this month still has its pigs. Narrowed by the filters, by
  /// where the farm is and whose it is NOW.
  Widget _population(bool bySows) {
    final farmers = DataStore.instance.farmers.where(Filters.instance.farmer).toList();
    final unit = bySows ? 'Sows' : 'Pigs';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          'Population',
          note: "each farm's latest count, any date",
          trailing: _Switch(bySows: bySows, notifier: _popBySows, large: true),
        ),
        CardRow([
          (1, ChartCard(
            title: '$unit by county',
            child: HerdBars(
              sortHerd(EoStats.herdByArea(farmers, bySubcounty: false), bySows: bySows),
              bySows: bySows,
              take: 10,
              colour: chartDarkGreen,
            ),
          )),
          (1, ChartCard(
            title: '$unit by sub-county',
            tag: 'Top 10',
            child: HerdBars(
              sortHerd(EoStats.herdByArea(farmers, bySubcounty: true), bySows: bySows),
              bySows: bySows,
              take: 10,
              colour: chartGold,
            ),
          )),
          (1, ChartCard(
            title: '$unit by EO',
            subtitle: 'Farms they look after now',
            child: HerdBars(herdByEo(farmers, bySows: bySows), bySows: bySows, colour: chartRed),
          )),
        ]),
        const SizedBox(height: 16),
        ChartCard(
          title: 'Top 20 farms by ${unit.toLowerCase()}',
          subtitle: 'Click a farm to open it · Ctrl+click for a new tab',
          child: TopFarms(EoStats.topFarms(farmers, bySows: bySows, take: 20), bySows: bySows),
        ),
      ],
    );
  }

  static bool _registeredMatch(Filters f, Farmer x) {
    bool same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();
    return (f.eoUid == null || x.createdBy == f.eoUid) &&
        (f.county == null || same(x.location.county, f.county!)) &&
        (f.subcounty == null || same(x.location.subcounty, f.subcounty!));
  }
}

// ───────────────────────────── headline numbers ──────────────────────────

/// Pigs or sows on the herd tile. Kept for the session (a top-level
/// notifier), so it stays as left when you come back to the page.
final _herdBySows = ValueNotifier<bool>(false);

/// Pigs or sows for the whole Population section (its own switch, so the
/// tile and the section can differ).
final _popBySows = ValueNotifier<bool>(false);

/// Four numbers (Ryan, 27 Nov): reach (farms visited, new farmers), herd
/// size (pigs or sows per farm) and quality (average visit score). Each
/// compared with the same stretch of the period before. The engine works
/// out more (visits, PF on file, due, drafts…): those belong on the EO
/// performance and Data quality pages.
class _Headline extends StatelessWidget {
  const _Headline(this.s, {required this.now});

  final OverviewStats s;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final prev = OverviewPeriod.instance.previousName(now);
    final rating = Rating.of(s.avgScore);

    return ValueListenableBuilder<bool>(
      valueListenable: _herdBySows,
      builder: (context, bySows, _) {
        final avg = bySows ? s.avgSows : s.avgPigs;
        final before = bySows ? s.previousAvgSows : s.previousAvgPigs;

        final tiles = <Widget>[
          _Tile(
            'FARMS VISITED',
            fmtInt(s.farmsVisited),
            caption: '${fmtInt(s.visits)} ${s.visits == 1 ? 'visit' : 'visits'} · '
                '${fmtInt(s.previousFarmsVisited)} farms $prev',
            change: _change(s.farmsChangePct, '%'),
          ),
          _Tile(
            'NEW FARMERS',
            fmtInt(s.newFarmers),
            caption: 'registered in the field · ${fmtInt(s.previousNewFarmers)} $prev',
            change: _change(s.newFarmersChangePct, '%'),
          ),
          _Tile(
            // Short, so it fits beside the switch: the caption says it's an
            // average ("latest count on 121 farms").
            bySows ? 'SOWS / FARM' : 'PIGS / FARM',
            avg == null ? '—' : fmtInt(avg),
            caption: s.pigFarms == 0
                ? 'no herd counts'
                : 'latest count on ${s.pigFarms} ${s.pigFarms == 1 ? 'farm' : 'farms'}'
                    '${before == null ? '' : ' · $before $prev'}',
            change: avg == null ? null : _change(OverviewStats.changePct(avg, before), '%'),
            action: _Switch(bySows: bySows, notifier: _herdBySows),
          ),
          _Tile(
            'AVG VISIT SCORE',
            s.avgScore == null ? '—' : '${s.avgScore}%',
            colour: ScoreText.colorFor(s.avgScore),
            caption: s.avgScore == null
                ? 'no scored visits'
                : '${rating!.label}${s.previousAvgScore == null ? '' : ' · ${s.previousAvgScore}% $prev'}',
            change: _change(s.scoreChangePts, ' pts'),
          ),
        ];

        return LayoutBuilder(builder: (context, c) {
          // Four across; two by two on a narrow window.
          final cols = c.maxWidth >= 860 ? 4 : 2;
          const gap = 14.0;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (final t in tiles) SizedBox(width: w, child: t)],
          );
        });
      },
    );
  }

  /// "▲ 20%" green or "▼ 12%" orange; null when there's nothing to
  /// compare with. Flat is "0%", in grey.
  static Widget? _change(int? v, String unit) {
    if (v == null) return null;
    final (arrow, colour) = v > 0
        ? ('▲ ', AppColors.green)
        : v < 0
            ? ('▼ ', AppColors.alert)
            : ('', AppColors.muted);
    return Text('$arrow${v.abs()}$unit',
        style: TextStyle(fontFamily: kMono, fontSize: 12.5, color: colour));
  }
}

/// "Pigs | Sows": in the corner of the herd tile, and beside the
/// Population heading. Each drives its own [notifier].
class _Switch extends StatelessWidget {
  const _Switch({required this.bySows, required this.notifier, this.large = false});
  final bool bySows;
  final ValueNotifier<bool> notifier;

  /// The section's switch is a size up from the tile's.
  final bool large;

  @override
  Widget build(BuildContext context) {
    Widget seg(String label, bool on, bool value) => InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: () => notifier.value = value,
          child: Container(
            // Wider than tall, so each half reads as a pill, not a dot.
            padding: EdgeInsets.symmetric(horizontal: large ? 16 : 13, vertical: large ? 5 : 3),
            decoration: BoxDecoration(
              color: on ? AppColors.ink : null,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(label,
                style: TextStyle(
                  fontSize: large ? 13 : 12,
                  height: 1.2,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  color: on ? AppColors.white : AppColors.inkSoft,
                )),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.inputBorder),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg('Pigs', !bySows, false),
        seg('Sows', bySows, true),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.caption, this.colour = AppColors.ink, this.change, this.action});

  final String label;
  final String value;
  final String? caption;
  final Color colour;
  final Widget? change;

  /// Something at the right end of the number's row (the Pigs | Sows
  /// switch). Not beside the label: there it cut "PIGS / FARM" short.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.eyebrow.copyWith(fontSize: 10.5)),
          const SizedBox(height: 8),
          SizedBox(
            // Fixed, so the four numbers line up whether or not a tile has
            // the switch.
            height: 36,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Number and arrow take the free space, so the switch is
                // pinned to the right edge (a Spacer beside a Flexible
                // would split the space and leave it short).
                Expanded(
                  child: Row(children: [
                    Flexible(
                      child: Text(value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: kMono, fontSize: 26, fontWeight: FontWeight.w500, color: colour)),
                    ),
                    if (change != null) ...[const SizedBox(width: 8), change!],
                  ]),
                ),
                if (action != null) action!,
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(caption ?? ' ',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        ],
      ),
    );
  }
}