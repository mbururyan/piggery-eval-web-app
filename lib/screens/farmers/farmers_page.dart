import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/farmer.dart';
import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/farmer_sort.dart';
import '../../data/filters.dart';
import '../../export/download.dart';
import '../../export/farmers_export.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/app_table.dart';
import '../../widgets/list_page.dart';
import '../../widgets/menu_chip.dart';
import '../../widgets/score_text.dart';


/// The chosen "Sort by", kept for the session (outside the page's state)
/// so leaving Farmers and coming back doesn't reset it. Newest registered
/// first, like the phone's My farmers list.
final _sort = ValueNotifier<FarmerSort>(FarmerSort.newest);

/// Every farmer (admins) or the EO's own farmers, with their latest visit
/// summary, in the shared list layout (B): search, Filters, Sort, Export.
///
/// Read-only. Editing farmers and assigning PFs come in steps 8 and 10.
class FarmersPage extends StatefulWidget {
  const FarmersPage({super.key});

  @override
  State<FarmersPage> createState() => _FarmersPageState();
}

class _FarmersPageState extends State<FarmersPage> {
  final _search = TextEditingController();
  String _query = '';
  bool _exporting = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Filters, then search (name, PF, phone or ID: the copied
  /// Farmer.matches, so it behaves like the phone's search), then the
  /// chosen order. The table AND the export both use this, so the file
  /// always holds exactly what's on screen.
  List<Farmer> _rows() {
    final rows = DataStore.instance.farmers
        .where(Filters.instance.farmer)
        .where((f) => f.matches(_query))
        .toList();
    _sort.value.apply(rows);
    return rows;
  }

  Future<void> _export() async {
    if (_rows().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing to export: no farmers match these filters.')),
      );
      return;
    }
    setState(() => _exporting = true);
    // Let the button show its spinner before the (synchronous) build of
    // the file holds the browser for a moment.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      final now = DateTime.now();
      final rows = _rows();
      final bytes = buildFarmersWorkbook(
        rows,
        now: now,
        exportedBy: Session.instance.user?.fullName ?? 'unknown',
        filters: Filters.instance.describe(DataStore.instance.eoName),
        search: _query,
        sortedBy: _sort.value.label,
      );
      downloadBytes(bytes, exportFileName('Farmers', now));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported ${fmtInt(rows.length)} farmers to Excel.')),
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
      listenable: Listenable.merge([store, Filters.instance, _sort]),
      builder: (context, _) {
        final ready = !store.farmersLoading && store.farmersError == null;
        final rows = ready ? _rows() : const <Farmer>[];

        return ListPage(
          searchController: _search,
          searchHint: 'Search name, PF, phone or ID',
          onSearchChanged: (v) => setState(() => _query = v),
          sort: MenuChip(
            tooltip: 'Sort by',
            icon: Icons.sort,
            label: _sort.value.label,
            active: false, // a sort is always set: no "filter on" border
            options: [for (final s in FarmerSort.values) (s.name, s.label)],
            onSelected: (v) => _sort.value = FarmerSort.values.byName(v),
          ),
          // Admins only: ListPage hides it for EOs regardless.
          onExport: ready ? _export : null,
          exporting: _exporting,
          counts: ready ? _counts(rows) : const [],
          body: _body(store, rows),
        );
      },
    );
  }

  List<CountItem> _counts(List<Farmer> rows) {
    final pending = rows.where((f) => f.isPendingPf).length;
    final never = rows.where((f) => f.summary?.lastVisitDate == null).length;
    final pigs = rows.fold<int>(0, (n, f) => n + (f.summary?.totalPigs ?? 0));
    return [
      CountItem(fmtInt(rows.length), rows.length == 1 ? 'farmer' : 'farmers'),
      // Amber only when there's something for the office to act on.
      CountItem(fmtInt(pending), 'pending PF', color: pending > 0 ? AppColors.amberText : null),
      CountItem(fmtInt(never), 'never visited'),
      CountItem(fmtInt(pigs), 'pigs at last count'),
    ];
  }

  Widget _body(DataStore store, List<Farmer> rows) {
    if (store.farmersLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (store.farmersError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            "Couldn't load farmers: ${store.farmersError}",
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.alert, fontSize: 14),
          ),
        ),
      );
    }
    final columns = _columns(isAdmin: Session.instance.isAdmin);
    return AppTable<Farmer>(
      columns: columns,
      rows: rows,
      // The page sorts (with the phone's rules and A–Z tie-breaks); the
      // table just shows the arrow and passes header clicks back.
      sortedColumn: columns.indexWhere((c) => _headerSort[c.label] == _sort.value),
      sortAscending: _sort.value.ascending,
      onHeaderTap: (i) {
        final option = _headerSort[columns[i].label];
        if (option != null) _sort.value = option;
      },
      rowLink: (f) => '/farmers/${f.id}',
      onRowTap: (f) => context.go('/farmers/${f.id}'),
      emptyText: _query.isEmpty ? 'No farmers match these filters.' : 'No farmers match "$_query".',
      
    );
  }

  /// Which column header picks which "Sort by" option. Only these headers
  /// are clickable: every order has the phone's meaning (never-visited
  /// first, blanks last, A–Z on ties), which a plain column sort can't give.
  static const _headerSort = {
    'Farmer': FarmerSort.az,
    'Last visit': FarmerSort.longestSinceVisit,
    'Visits': FarmerSort.mostVisited,
    'Sows': FarmerSort.sowPopulation,
    'Total population': FarmerSort.pigPopulation,
    'Registered': FarmerSort.newest,
  };

  /// Same column names as the phone's Excel exports and this page's own
  /// export, so the table, the web file and the phone file all read alike.
  List<TableColumn<Farmer>> _columns({required bool isAdmin}) {
    const muted = TextStyle(color: AppColors.faint);

    return [
      TableColumn(
        label: 'Farmer',
        sortable: true,
        width: 240,
        grow: true,
        cell: (f) => Text(f.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      TableColumn(
        label: 'PF No.',
        width: 110,
        // "NA" in orange, as in the phone's projections export: missing a
        // PF is a problem the office has to fix.
        cell: (f) => f.pfNumber == null
            ? const Text('NA', style: TextStyle(fontFamily: kMono, color: AppColors.alert))
            : Text(f.pfNumber!, style: const TextStyle(fontFamily: kMono)),
      ),
      TableColumn(
        label: 'ID No.',
        width: 120,
        cell: (f) => f.idNumber == null
            ? const Text('—', style: muted)
            : Text(f.idNumber!, style: const TextStyle(fontFamily: kMono)),
      ),
      TableColumn(
        label: 'Phone',
        width: 130,
        cell: (f) => f.mobile.isEmpty
            ? const Text('—', style: muted)
            // Stored form, no spaces (0722123456): what people search and
            // paste into WhatsApp, and what the Excel export holds.
            : Text(f.mobile, style: const TextStyle(fontFamily: kMono)),
      ),
      TableColumn(
        label: 'Email',
        width: 210,
        cell: (f) => f.email == null ? const Text('—', style: muted) : Text(f.email!),
      ),
      TableColumn(
        label: 'County',
        width: 130,
        cell: (f) => f.location.county.isEmpty
            ? const Text('No location', style: TextStyle(color: AppColors.alert))
            : Text(f.location.county),
      ),
      TableColumn(
        label: 'Sub-county',
        width: 140,
        cell: (f) => Text(f.location.subcounty.isEmpty ? '—' : f.location.subcounty),
      ),
      TableColumn(
        label: 'Ward',
        width: 120,
        cell: (f) => Text(f.location.ward ?? '—'),
      ),
      // EOs only ever see their own farmers, so the column would say their
      // own name 1,000 times.
      if (isAdmin)
        TableColumn(
          label: 'EO',
          width: 160,
          cell: (f) => Text(f.assignedEoName),
        ),
      TableColumn(
        label: 'Last visit',
        sortable: true,
        width: 130,
        cell: (f) => f.summary?.lastVisitDate == null
            ? const Text('Never', style: muted)
            : Text(Formatters.date(f.summary!.lastVisitDate)),
      ),
      TableColumn(
        label: 'Visits',
        sortable: true,
        width: 96,
        numeric: true,
        cell: (f) => Text(fmtInt(f.summary?.visitCount ?? 0)),
      ),
      TableColumn(
        label: 'Farm score (%)',
        width: 130,
        numeric: true,
        cell: (f) => ScoreText(f.summary?.scorePct),
      ),
      TableColumn(
        label: 'Sows',
        sortable: true,
        width: 80,
        numeric: true,
        cell: (f) => Text(f.summary?.sows == null ? '—' : fmtInt(f.summary!.sows!)),
      ),
      TableColumn(
        label: 'Total population',
        sortable: true,
        width: 150,
        numeric: true,
        cell: (f) => Text(f.summary?.totalPigs == null ? '—' : fmtInt(f.summary!.totalPigs!)),
      ),
      TableColumn(
        label: 'Registered',
        sortable: true,
        width: 132,
        cell: (f) => Text(Formatters.date(f.registeredAt)),
      ),
      TableColumn(
        label: 'Source',
        width: 100,
        cell: (f) => Text(f.source == 'seed' ? 'Imported' : 'App', style: muted),
      ),
    ];
  }
}