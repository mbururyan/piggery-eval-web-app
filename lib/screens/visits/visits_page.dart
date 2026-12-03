import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/visit_template.dart';
import '../../core/models/visit.dart';
import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/duplicate_visits.dart';
import '../../data/filters.dart';
import '../../data/visit_facts.dart';
import '../../export/download.dart';
import '../../export/visits_export.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/app_table.dart';
import '../../widgets/date_chip.dart';
import '../../widgets/list_page.dart';
import '../../widgets/score_text.dart';

/// Every counting visit (submitted or legacy) in the chosen dates, in the
/// shared list layout: search, dates, Filters, Export.
///
/// Read-only. Opening a visit and correcting it come in step 10.
class VisitsPage extends StatefulWidget {
  const VisitsPage({super.key});

  @override
  State<VisitsPage> createState() => _VisitsPageState();
}

class _VisitsPageState extends State<VisitsPage> {
  final _search = TextEditingController();
  String _query = '';
  bool _exporting = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Filters (EO who did the visit, the county/sub-county copied onto it),
  /// then search on farmer, PF or EO. Dates were applied when loading.
  /// Shared by the table and the export so the file matches the screen.
  List<Visit> _rows() {
    final q = _query.trim().toLowerCase();
    return DataStore.instance.visits.where(Filters.instance.visit).where((v) {
      if (q.isEmpty) return true;
      return v.farmerName.toLowerCase().contains(q) ||
          (v.pfNumber?.toLowerCase().contains(q) ?? false) ||
          v.eoName.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _export() async {
    final rows = _rows();
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing to export: no visits match these dates and filters.')),
      );
      return;
    }
    setState(() => _exporting = true);
    // Let the spinner show before building the file holds the browser.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      final now = DateTime.now();
      final bytes = buildVisitsWorkbook(
        rows,
        now: now,
        exportedBy: Session.instance.user?.fullName ?? 'unknown',
        filters: Filters.instance.describe(DataStore.instance.eoName, withDates: true),
        search: _query,
      );
      downloadBytes(bytes, exportFileName('Visits', now));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported ${fmtInt(rows.length)} visits to Excel.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't build the Excel file: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = DataStore.instance;

    return ListenableBuilder(
      listenable: Listenable.merge([store, Filters.instance]),
      builder: (context, _) {
        final ready = !store.visitsLoading && store.visitsError == null;
        final rows = ready ? _rows() : const <Visit>[];

        return ListPage(
          searchController: _search,
          searchHint: 'Search farmer, PF or EO',
          onSearchChanged: (v) => setState(() => _query = v),
          dates: const DateChip(),
          onExport: ready ? _export : null,
          exporting: _exporting,
          counts: ready ? _counts(rows) : const [],
          body: _body(store, rows),
        );
      },
    );
  }

  List<CountItem> _counts(List<Visit> rows) {
    final farms = rows.map((v) => v.farmerId).toSet().length;
    // Legacy visits have no score: left OUT of the average, not counted
    // as 0 (handoff §7).
    final scores = rows.map((v) => v.scorePct).whereType<int>().toList();
    final avg = scores.isEmpty ? null : (scores.reduce((a, b) => a + b) / scores.length).round();
    final legacy = rows.where((v) => v.isLegacy).length;
    return [
      CountItem(fmtInt(rows.length), rows.length == 1 ? 'visit' : 'visits'),
      CountItem(fmtInt(farms), farms == 1 ? 'farm' : 'farms'),
      CountItem(avg == null ? '—' : '$avg%', 'average score', color: ScoreText.colorFor(avg)),
      if (legacy > 0) CountItem(fmtInt(legacy), 'legacy (no score)'),
    ];
  }

  Widget _body(DataStore store, List<Visit> rows) {
    if (store.visitsLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (store.visitsError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          // SelectableText: a missing-index error holds a long link that
          // has to be copied into the browser.
          child: SelectableText(
            "Couldn't load visits: ${store.visitsError}",
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.alert, fontSize: 14),
          ),
        ),
      );
    }
    final table = AppTable<Visit>(
      columns: _columns(isAdmin: Session.instance.isAdmin),
      rows: rows,
      // Newest visit first. This table sorts by itself: click any header
      // with an arrow (blanks always go last).
      initialSort: 0,
      initialAscending: false,
      // A click opens the row's page (Back returns here as you left it);
      // Ctrl+click or middle-click opens it in a new browser tab.
      rowLink: (v) => '/visits/${v.id}',
      onRowTap: (v) => context.go('/visits/${v.id}'),
      emptyText: _query.isEmpty
          ? 'No visits in ${Filters.instance.dateLabel.toLowerCase()} for these filters.'
          : 'No visits match "$_query".',
    );
    if (!Session.instance.isAdmin) return table;
    // Admins: told about duplicate visits here, where counts are read.
    return ListenableBuilder(
      listenable: DuplicateWatch.instance,
      builder: (context, _) {
        final n = DuplicateWatch.instance.openCount;
        if (n == 0) return table;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            margin: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
            decoration: BoxDecoration(
              color: AppColors.amberTint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.amberBorder),
            ),
            child: Row(children: [
              const Icon(Icons.content_copy_outlined, size: 18, color: AppColors.amberText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$n ${n == 1 ? 'farm was' : 'farms were'} visited more than once in a week by the same EO '
                  '(last ${DuplicateWatch.weeks} weeks). Extra visits inflate the counts.',
                  style: const TextStyle(fontSize: 13.5, color: AppColors.amberText),
                ),
              ),
              TextButton(onPressed: () => context.go('/data-quality/duplicates'), child: const Text('Review')),
            ]),
          ),
          Expanded(child: table),
        ]);
      },
    );
  }

  List<TableColumn<Visit>> _columns({required bool isAdmin}) {
    String lower(String? s) => (s ?? '').trim().toLowerCase();
    const muted = TextStyle(color: AppColors.faint);

    return [
      TableColumn(
        label: 'Visit date',
        width: 120,
        sortKey: (v) => v.visitDate,
        cell: (v) => Text(Formatters.date(v.visitDate)),
      ),
      TableColumn(
        label: 'Farmer',
        width: 230,
        grow: true,
        sortKey: (v) => lower(v.farmerName),
        cell: (v) => Text(v.farmerName, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      TableColumn(
        label: 'PF No.',
        width: 110,
        sortKey: (v) => v.pfNumber == null ? null : lower(v.pfNumber),
        cell: (v) => v.pfNumber == null
            ? const Text('NA', style: TextStyle(fontFamily: kMono, color: AppColors.alert))
            : Text(v.pfNumber!, style: const TextStyle(fontFamily: kMono)),
      ),
      TableColumn(
        label: 'County',
        width: 130,
        sortKey: (v) => lower(v.county).isEmpty ? null : lower(v.county),
        cell: (v) => Text((v.county ?? '').isEmpty ? '—' : v.county!),
      ),
      TableColumn(
        label: 'Sub-county',
        width: 140,
        sortKey: (v) => lower(v.subcounty).isEmpty ? null : lower(v.subcounty),
        cell: (v) => Text((v.subcounty ?? '').isEmpty ? '—' : v.subcounty!),
      ),
      if (isAdmin)
        TableColumn(
          label: 'EO',
          width: 160,
          sortKey: (v) => lower(v.eoName),
          cell: (v) => Text(v.eoName),
        ),
      TableColumn(
        label: 'Visit score (%)',
        width: 130,
        numeric: true,
        sortKey: (v) => v.scorePct,
        cell: (v) => ScoreText(v.scorePct),
      ),
      TableColumn(
        label: 'Rating',
        width: 108,
        sortKey: (v) => v.scorePct, // ranks the same way as the score
        cell: (v) {
          final r = Rating.of(v.scorePct);
          return Text(r?.label ?? '—', style: TextStyle(color: ScoreText.colorFor(v.scorePct)));
        },
      ),
      TableColumn(
        // "11/14": good answers out of answered, as the phone shows it, so
        // a 3-question visit can't pass for a full one.
        label: 'Answers',
        width: 100,
        numeric: true,
        sortKey: (v) => v.isLegacy ? null : v.score.of,
        cell: (v) => v.isLegacy || v.score.of == 0
            ? const Text('—', style: muted)
            : Text('${v.score.good}/${v.score.of}'),
      ),
      TableColumn(
        label: 'Total pigs',
        width: 110,
        numeric: true,
        sortKey: (v) => v.totalPigs,
        cell: (v) => Text(v.totalPigs == null ? '—' : fmtInt(v.totalPigs!)),
      ),
      TableColumn(
        label: 'Sows',
        width: 80,
        numeric: true,
        sortKey: (v) => v.count('sows'),
        cell: (v) => Text(v.count('sows') == null ? '—' : fmtInt(v.count('sows')!)),
      ),
      TableColumn(
        label: 'Recs',
        width: 80,
        numeric: true,
        sortKey: (v) => v.recommendations.length,
        cell: (v) => Text('${v.recommendations.length}'),
      ),
      TableColumn(
        label: 'Source',
        width: 100,
        sortKey: (v) => v.sourceLabel,
        cell: (v) => Text(v.sourceLabel, style: muted),
      ),
      TableColumn(
        label: 'Submitted',
        width: 120,
        sortKey: (v) => v.submittedAt,
        cell: (v) => v.submittedAt == null
            ? const Text('—', style: muted)
            : Text(Formatters.date(v.submittedAt)),
      ),
      TableColumn(
        // Edited after submitting (allowed for 7 days on the phone): worth
        // seeing, e.g. a herd count changed days later.
        label: 'Edited',
        width: 100,
        numeric: true,
        sortKey: (v) => v.editCount == 0 ? null : v.editCount,
        cell: (v) => v.editCount == 0
            ? const Text('—', style: muted)
            : Text('×${v.editCount}', style: const TextStyle(color: AppColors.amberText)),
      ),
    ];
  }
}