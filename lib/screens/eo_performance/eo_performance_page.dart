import 'package:flutter/material.dart';

import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/eo_performance.dart';
import '../../data/filters.dart';
import '../../data/overview_data.dart';
import '../../data/overview_period.dart';
import '../../export/download.dart';
import '../../export/eo_kpi_export.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/analytics_layout.dart';
import '../../widgets/app_table.dart';
import '../../widgets/score_text.dart';

/// EO performance (step 5, 1 Dec; admins only). For the selected period
/// (the shared one): a row per EO against the weekly target, how fully
/// they fill visits, and the farmers they look after (due, never visited,
/// and an Unassigned row); then a grid of the last 8 weeks against the
/// target; and the monthly EO KPI report as Excel, one tab per EO.
///
/// Same visits as the Overview (OverviewData), so opening this page costs
/// no extra reads. The KPI report reads its year once, on the button.
class EoPerformancePage extends StatelessWidget {
  const EoPerformancePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([OverviewPeriod.instance, OverviewData.instance, DataStore.instance, Filters.instance]),
      builder: (context, _) {
        final now = DateTime.now();
        final data = OverviewData.instance;
        final store = DataStore.instance;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: PeriodBar(now: now)),
                const SizedBox(width: 12),
                const _KpiButton(),
              ]),
              if (data.error != null)
                Padding(padding: const EdgeInsets.only(top: 12), child: ErrorBox(data.error!))
              else if (data.loading || store.farmersLoading)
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
    final f = Filters.instance;
    final store = DataStore.instance;
    final range = OverviewPeriod.instance.range(now);

    // Location filters narrow everything; the EO filter narrows the rows.
    bool place(String county, String sub) {
      bool same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();
      return (f.county == null || same(county, f.county!)) && (f.subcounty == null || same(sub, f.subcounty!));
    }

    final eos = [
      for (final e in store.eos)
        if (e.active && (f.eoUid == null || e.uid == f.eoUid)) (e.uid, e.name),
    ];
    final perf = EoPerformance.compute(
      eos: eos,
      visits: [
        for (final v in OverviewData.instance.visits)
          if (place(v.county ?? '', v.subcounty ?? '') && f.eoVisit(v)) v,
      ],
      farmers: [
        for (final x in store.farmers)
          if (place(x.location.county, x.location.subcounty) && f.eoFarmer(x)) x,
      ],
      range: range,
      now: now,
      dueMonths: OverviewData.instance.dueMonths,
      weeklyTarget: OverviewData.instance.weeklyTarget,
      // An EO picked in the filters: just them, no Unassigned row.
      // "Unassigned" picked: only that row.
      includeUnassigned: f.eoUid == null || f.isUnassigned,
    );

    return [
      SectionHeading(
        'This period',
        note: 'target ${OverviewData.instance.weeklyTarget} visits a week (Mon–Sun) · '
            '${fmtInt(perf.rows.isEmpty ? 0 : perf.rows.first.target)} for this period',
      ),
      _PerfTable(perf.rows, dueMonths: OverviewData.instance.dueMonths),
      SectionHeading(
        'Weekly visits heat map',
        note: 'Hit = weeks at ${OverviewData.instance.weeklyTarget}+ visits · the current week is still running',
      ),
      _WeekGrid(perf),
    ];
  }
}

// ───────────────────────────── the table ─────────────────────────────────

class _PerfTable extends StatelessWidget {
  const _PerfTable(this.rows, {required this.dueMonths});
  final List<EoPerfRow> rows;
  final int dueMonths;

  @override
  Widget build(BuildContext context) {
    const dash = Text('—', style: TextStyle(color: AppColors.faint));
    Widget n(int? v, {Color? colour, bool bold = false}) => v == null
        ? dash
        : Text(fmtInt(v),
            style: TextStyle(
              fontFamily: kMono,
              fontSize: 13,
              color: colour ?? AppColors.ink,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            ));

    final columns = <TableColumn<EoPerfRow>>[
      TableColumn(
        label: 'EO',
        width: 190,
        grow: true,
        sortable: true,
        sortKey: (r) => r.name,
        cell: (r) => Text(r.name,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13.5,
              color: r.isUnassigned ? AppColors.muted : AppColors.ink,
            )),
      ),
      TableColumn(
        label: 'Visits',
        width: 96,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.visits,
        cell: (r) => r.isUnassigned ? dash : n(r.visits, bold: true),
      ),
      TableColumn(
        label: 'Target',
        width: 96,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.target,
        cell: (r) => r.isUnassigned ? dash : n(r.target, colour: AppColors.muted),
      ),
      TableColumn(
        label: '% of target',
        width: 104,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.targetPct ?? -1,
        // Green when the target is hit. Under target stays ink: a gap to
        // follow up, not a red flag (the Overview's rule).
        cell: (r) => r.isUnassigned
            ? dash
            : Text(r.targetPct == null ? '—' : '${r.targetPct}%',
                style: TextStyle(
                  fontFamily: kMono,
                  fontSize: 13,
                  fontWeight: (r.targetPct ?? 0) >= 100 ? FontWeight.w600 : FontWeight.w400,
                  color: (r.targetPct ?? 0) >= 100 ? AppColors.green : AppColors.ink,
                )),
      ),
      TableColumn(
        label: 'Farms visited',
        width: 112,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.farmsVisited.length,
        cell: (r) => r.isUnassigned ? dash : n(r.farmsVisited.length),
      ),
      TableColumn(
        label: 'New farmers',
        width: 104,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.newFarmers,
        cell: (r) => r.isUnassigned ? dash : n(r.newFarmers),
      ),
      TableColumn(
        label: 'Avg score',
        width: 92,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.avgScore ?? -1,
        cell: (r) => r.avgScore == null
            ? dash
            : Text('${r.avgScore}%',
                style: TextStyle(fontFamily: kMono, fontSize: 13, color: ScoreText.colorFor(r.avgScore))),
      ),
      TableColumn(
        label: 'Answered',
        width: 112,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.answeredPct ?? -1,
        cell: (r) => r.answeredPerVisit == null
            ? dash
            : Tooltip(
                message: 'On an average visit (${r.answeredPct}% of questions, '
                    '${r.appVisits} app ${r.appVisits == 1 ? 'visit' : 'visits'})',
                child: Text(r.answeredPerVisit!, style: const TextStyle(fontFamily: kMono, fontSize: 13)),
              ),
      ),
      TableColumn(
        label: 'Farmers',
        width: 104,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.farmers,
        cell: (r) => n(r.farmers),
      ),
      TableColumn(
        label: 'Due ($dueMonths+ mo)',
        width: 104,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.due,
        cell: (r) => n(r.due, colour: r.due > 0 ? AppColors.alert : null),
      ),
      TableColumn(
        label: 'Never visited',
        width: 112,
        numeric: true,
        sortable: true,
        sortKey: (r) => r.never,
        cell: (r) => n(r.never, colour: AppColors.muted),
      ),
    ];

    return Container(
      // The table scrolls inside itself, so it gets a height: every row
      // shows (there are about ten), plus room for the sideways scrollbar.
      height: AppTable.headerHeight + AppTable.rowHeight * (rows.isEmpty ? 3 : rows.length) + 16,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: AppTable<EoPerfRow>(
        columns: columns,
        rows: rows,
        emptyText: 'No EOs for these filters.',
      ),
    );
  }
}

// ───────────────────────────── the weekly grid ───────────────────────────

/// EOs down, the last 8 weeks across, each cell a week's visits.
///
/// Three fixed bands, agreed on the wireframe: amber 0–10, grey 11–17,
/// light green 18+. They are plain numbers rather than a share of the
/// weekly target on purpose — Ryan picked the numbers; if the target in
/// Settings ever moves far from 25, revisit [_band].
class _WeekGrid extends StatelessWidget {
  const _WeekGrid(this.perf);
  final EoPerformance perf;

  static const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  // Softer than AppColors.amberTint: the low band is a nudge, not an alarm,
  // and sits next to the grey without shouting.
  static const _bands = <({int from, String label, Color fill, Color border, Color text, FontWeight weight})>[
    (from: 0, label: '0–10', fill: Color(0xFFFEF9F0), border: Color(0xFFF3DDB5), text: Color(0xFFA06A1E), weight: FontWeight.w500),
    (from: 11, label: '11–17', fill: AppColors.page, border: AppColors.line, text: AppColors.inkSoft, weight: FontWeight.w400),
    (from: 18, label: '18+', fill: AppColors.greenTint, border: Color(0xFFC9E4D1), text: Color(0xFF2E7D46), weight: FontWeight.w500),
  ];

  /// Index into [_bands]: the last band whose `from` the value reaches.
  static int _band(int v) {
    var i = 0;
    for (var b = 0; b < _bands.length; b++) {
      if (v >= _bands[b].from) i = b;
    }
    return i;
  }

  @override
  Widget build(BuildContext context) {
    final rows = perf.rows.where((r) => !r.isUnassigned).toList();
    final t = perf.weeklyTarget;
    const nameW = 190.0;

    Widget cell(int v) {
      final b = _bands[_band(v)];
      return Container(
        height: 34,
        margin: const EdgeInsets.all(2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: b.fill,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: b.border),
        ),
        child: Text(
          // A dash reads as "nothing happened" faster than a 0 does in a
          // grid of numbers; the amber fill still flags the week.
          v == 0 ? '–' : '$v',
          style: TextStyle(fontFamily: kMono, fontSize: 13, fontWeight: b.weight, color: b.text),
        ),
      );
    }

    final legend = Wrap(spacing: 18, runSpacing: 6, children: [
      for (final b in _bands)
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(
              color: b.fill,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: b.border),
            ),
          ),
          const SizedBox(width: 6),
          Text(b.from == 0 ? '${b.label} (0 shows as –)' : b.label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: b.text)),
        ]),
    ]);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: rows.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(20),
              child: Text('No EOs for these filters.', style: TextStyle(color: AppColors.muted)),
            )
          : Column(children: [
              Row(children: [
                const SizedBox(width: nameW),
                for (final w in perf.weeks)
                  Expanded(
                    child: Column(children: [
                      Text('W${Formatters.isoWeek(w)}',
                          style: const TextStyle(fontFamily: kMono, fontSize: 11.5, color: AppColors.inkSoft)),
                      Text('${w.day} ${_mon[w.month - 1]}', style: const TextStyle(fontSize: 11, color: AppColors.faint)),
                    ]),
                  ),
                const SizedBox(width: 70, child: Text('Hit', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: AppColors.muted))),
              ]),
              const SizedBox(height: 6),
              for (final r in rows)
                Row(children: [
                  SizedBox(
                    width: nameW,
                    child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
                  ),
                  for (final v in r.weekVisits) Expanded(child: cell(v)),
                  // Weeks at or over target, of the 8.
                  SizedBox(
                    width: 70,
                    child: Text('${r.weekVisits.where((v) => v >= t).length} / ${r.weekVisits.length}',
                        textAlign: TextAlign.right, style: const TextStyle(fontFamily: kMono, fontSize: 12.5)),
                  ),
                ]),
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerLeft, child: legend),
            ]),
    );
  }
}

// ───────────────────────────── KPI report button ─────────────────────────

/// "Monthly KPI report ▾": this year or last year, as Excel.
class _KpiButton extends StatefulWidget {
  const _KpiButton();

  @override
  State<_KpiButton> createState() => _KpiButtonState();
}

class _KpiButtonState extends State<_KpiButton> {
  bool _busy = false;

  Future<void> _export(int year) async {
    setState(() => _busy = true);
    try {
      final store = DataStore.instance;
      final now = DateTime.now();
      final visits = await loadYearVisits(year);
      final bytes = buildEoKpiWorkbook(
        year: year,
        visits: visits,
        farmers: store.farmers,
        eos: [for (final e in store.eos) if (e.active) (e.uid, e.name)],
        weeklyTarget: OverviewData.instance.weeklyTarget,
        now: now,
        exportedBy: Session.instance.user?.fullName ?? 'unknown',
      );
      downloadBytes(bytes, exportFileName('EO-KPI-report-$year', now));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Couldn't build the report: $e")));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    return MenuAnchor(
      menuChildren: [
        for (final y in [year, year - 1])
          MenuItemButton(onPressed: () => _export(y), child: Text('$y (one tab per EO)')),
      ],
      builder: (context, controller, _) => FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: AppColors.green, minimumSize: const Size(96, 42)),
        onPressed: _busy ? null : () => controller.isOpen ? controller.close() : controller.open(),
        icon: _busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.download, size: 18),
        label: Text(_busy ? 'Building…' : 'Monthly KPI report'),
      ),
    );
  }
}