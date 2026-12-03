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
import 'assign_dialog.dart';

/// The chosen "Sort by", kept for the session (outside the page's state)
/// so leaving Farmers and coming back doesn't reset it. Newest registered
/// first, like the phone's My farmers list.
final _sort = ValueNotifier<FarmerSort>(FarmerSort.newest);

/// Every farmer (admins) or the EO's own farmers, with their latest visit
/// summary, in the shared list layout (B): search, Filters, Sort, Export.
///
/// Admins can assign farmers to an EO (or Unassigned) in bulk (3 Dec):
/// the "Assign to EO" button turns on tick boxes; nobody sees them
/// otherwise (Ryan). Editing farmers and assigning PFs come in steps 8 and 10.
class FarmersPage extends StatefulWidget {
  const FarmersPage({super.key});

  @override
  State<FarmersPage> createState() => _FarmersPageState();
}

class _FarmersPageState extends State<FarmersPage> {
  final _search = TextEditingController();
  String _query = '';
  bool _exporting = false;

  /// Ticked farmers, by id. Kept while filters change; only the ones still
  /// on screen count (and get moved), so a filter can't hide a selection.
  final _selected = <String>{};

  /// A column sort from a header click, by column label (the tick-box
  /// column shifts the indexes). Null = the "Sort by" choice applies.
  /// Headers that match a "Sort by" option use it (the phone's order);
  /// clicking one again, and any other header, sorts by that column.
  String? _colSort;
  bool _colAsc = true;

  /// Tick boxes on: switched on by the "Assign to EO" button, off again by
  /// Cancel or after a move.
  bool _picking = false;

  void _stopPicking() => setState(() {
        _picking = false;
        _selected.clear();
      });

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
    final col = _colSort == null
        ? null
        : _columns(isAdmin: true).where((c) => c.label == _colSort).firstOrNull;
    final key = col?.sortKey;
    if (key == null) {
      _sort.value.apply(rows);
      return rows;
    }
    rows.sort((a, b) {
      final ka = key(a), kb = key(b);
      // Blanks at the bottom both ways, then A–Z by name on ties.
      final c = ka == null && kb == null
          ? 0
          : ka == null
              ? 1
              : kb == null
                  ? -1
                  : (_colAsc ? ka.compareTo(kb) : kb.compareTo(ka));
      return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return rows;
  }

  /// "PF No. ↑": what the Sort chip and the export say while a column
  /// sort is on.
  String get _sortLabel => _colSort == null ? _sort.value.label : '$_colSort ${_colAsc ? '↑' : '↓'}';

  void _tapHeader(TableColumn<Farmer> c) {
    final option = _headerSort[c.label];
    setState(() {
      if (option != null && !(_colSort == null && _sort.value == option)) {
        // First click: the phone's order for this column.
        _colSort = null;
        _sort.value = option;
      } else if (option != null) {
        // Clicked again: the same column, the other way round.
        _colSort = c.label;
        _colAsc = !option.ascending;
      } else if (_colSort == c.label) {
        _colAsc = !_colAsc;
      } else {
        _colSort = c.label;
        _colAsc = !c.numeric; // numbers biggest-first, text A–Z
      }
    });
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
        sortedBy: _sortLabel,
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
            label: _sortLabel,
            active: false, // a sort is always set: no "filter on" border
            options: [for (final s in FarmerSort.values) (s.name, s.label)],
            onSelected: (v) => setState(() {
              _colSort = null;
              _sort.value = FarmerSort.values.byName(v);
            }),
          ),
          actions: [
            if (Session.instance.isAdmin && ready)
              SizedBox(
                height: 42,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: _picking ? AppColors.redTint : AppColors.white,
                    foregroundColor: _picking ? AppColors.redDark : AppColors.inkSoft,
                    side: BorderSide(color: _picking ? AppColors.redBorder : AppColors.inputBorder),
                  ),
                  onPressed: () => _picking ? _stopPicking() : setState(() => _picking = true),
                  icon: const Icon(Icons.person_pin_outlined, size: 19),
                  label: Text(_picking ? 'Cancel assigning' : 'Assign to EO', style: const TextStyle(fontSize: 15)),
                ),
              ),
          ],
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
    final isAdmin = Session.instance.isAdmin;
    final picking = isAdmin && _picking;
    final columns = _columns(isAdmin: isAdmin, picking: picking);
    final ticked = [for (final f in rows) if (_selected.contains(f.id)) f];
    final table = AppTable<Farmer>(
      columns: columns,
      rows: rows,
      // The page sorts (with the phone's rules and A–Z tie-breaks); the
      // table just shows the arrow and passes header clicks back.
      sortedColumn: _colSort != null
          ? columns.indexWhere((c) => c.label == _colSort)
          : columns.indexWhere((c) => _headerSort[c.label] == _sort.value),
      sortAscending: _colSort != null ? _colAsc : _sort.value.ascending,
      onHeaderTap: (i) => _tapHeader(columns[i]),
      // A click opens the row's page (Back returns here as you left it);
      // Ctrl+click or middle-click opens it in a new browser tab.
      rowLink: (f) => '/farmers/${f.id}',
      onRowTap: (f) => context.go('/farmers/${f.id}'),
      emptyText: _query.isEmpty ? 'No farmers match these filters.' : 'No farmers match "$_query".',
    );
    if (!picking) return table;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SelectionBar(
          ticked: ticked.length,
          shown: rows.length,
          onSelectAll: () => setState(() => _selected.addAll(rows.map((f) => f.id))),
          onClear: () => setState(_selected.clear),
          onAssign: ticked.isEmpty
              ? null
              : () async {
                  final done = await showAssignDialog(context, ticked);
                  if (done == null || !mounted) return;
                  _stopPicking();
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
                },
        ),
        Expanded(child: table),
      ],
    );
  }

  /// Which column header picks which "Sort by" option first: those orders
  /// have the phone's meaning (never-visited first, blanks last, A–Z on
  /// ties). Every other header sorts by its own column (3 Dec).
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
  List<TableColumn<Farmer>> _columns({required bool isAdmin, bool picking = false}) {
    const muted = TextStyle(color: AppColors.faint);

    return [
      // Only while assigning: a tick box per row. Ticking doesn't open the
      // farmer (the box takes the click, not the row).
      if (picking)
        TableColumn(
          label: '',
          width: 52,
          cell: (f) => Checkbox(
            value: _selected.contains(f.id),
            visualDensity: VisualDensity.compact,
            onChanged: (on) => setState(() {
              if (on == true) {
                _selected.add(f.id);
              } else {
                _selected.remove(f.id);
              }
            }),
          ),
        ),
      TableColumn(
        label: 'Farmer',
        sortKey: (f) => f.name.toLowerCase(),
        width: 240,
        grow: true,
        cell: (f) => Text(f.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      TableColumn(
        label: 'PF No.',
        sortKey: (f) => f.pfNumber,
        width: 110,
        // "NA" in orange, as in the phone's projections export: missing a
        // PF is a problem the office has to fix.
        cell: (f) => f.pfNumber == null
            ? const Text('NA', style: TextStyle(fontFamily: kMono, color: AppColors.alert))
            : Text(f.pfNumber!, style: const TextStyle(fontFamily: kMono)),
      ),
      TableColumn(
        label: 'ID No.',
        sortKey: (f) => f.idNumber,
        width: 120,
        cell: (f) => f.idNumber == null
            ? const Text('—', style: muted)
            : Text(f.idNumber!, style: const TextStyle(fontFamily: kMono)),
      ),
      TableColumn(
        label: 'Phone',
        sortKey: (f) => f.mobile.isEmpty ? null : f.mobile,
        width: 130,
        cell: (f) => f.mobile.isEmpty
            ? const Text('—', style: muted)
            // Stored form, no spaces (0722123456): what people search and
            // paste into WhatsApp, and what the Excel export holds.
            : Text(f.mobile, style: const TextStyle(fontFamily: kMono)),
      ),
      TableColumn(
        label: 'Email',
        sortKey: (f) => f.email?.toLowerCase(),
        width: 210,
        cell: (f) => f.email == null ? const Text('—', style: muted) : Text(f.email!),
      ),
      TableColumn(
        label: 'County',
        sortKey: (f) => f.location.county.isEmpty ? null : f.location.county.toLowerCase(),
        width: 130,
        cell: (f) => f.location.county.isEmpty
            ? const Text('No location', style: TextStyle(color: AppColors.alert))
            : Text(f.location.county),
      ),
      TableColumn(
        label: 'Sub-county',
        sortKey: (f) => f.location.subcounty.isEmpty ? null : f.location.subcounty.toLowerCase(),
        width: 140,
        cell: (f) => Text(f.location.subcounty.isEmpty ? '—' : f.location.subcounty),
      ),
      TableColumn(
        label: 'Ward',
        sortKey: (f) => f.location.ward?.toLowerCase(),
        width: 120,
        cell: (f) => Text(f.location.ward ?? '—'),
      ),
      // EOs only ever see their own farmers, so the column would say their
      // own name 1,000 times.
      if (isAdmin)
        TableColumn(
          label: 'EO',
        sortKey: (f) => f.assignedEoUid.isEmpty ? null : f.assignedEoName.toLowerCase(),
          width: 160,
          // Unassigned in grey: not a person.
          cell: (f) => f.assignedEoUid.isEmpty
              ? const Text('Unassigned', style: muted)
              : Text(f.assignedEoName),
        ),
      TableColumn(
        label: 'Last visit',
        sortKey: (f) => f.summary?.lastVisitDate,
        width: 120,
        cell: (f) => f.summary?.lastVisitDate == null
            ? const Text('Never', style: muted)
            : Text(Formatters.date(f.summary!.lastVisitDate)),
      ),
      TableColumn(
        label: 'Visits',
        sortKey: (f) => f.summary?.visitCount ?? 0,
        width: 96,
        numeric: true,
        cell: (f) => Text(fmtInt(f.summary?.visitCount ?? 0)),
      ),
      TableColumn(
        label: 'Farm score (%)',
        sortKey: (f) => f.summary?.scorePct,
        width: 130,
        numeric: true,
        cell: (f) => ScoreText(f.summary?.scorePct),
      ),
      TableColumn(
        label: 'Sows',
        sortKey: (f) => f.summary?.sows,
        width: 80,
        numeric: true,
        cell: (f) => Text(f.summary?.sows == null ? '—' : fmtInt(f.summary!.sows!)),
      ),
      TableColumn(
        label: 'Total population',
        sortKey: (f) => f.summary?.totalPigs,
        width: 150,
        numeric: true,
        cell: (f) => Text(f.summary?.totalPigs == null ? '—' : fmtInt(f.summary!.totalPigs!)),
      ),
      TableColumn(
        label: 'Registered',
        sortKey: (f) => f.registeredAt,
        width: 132,
        cell: (f) => Text(Formatters.date(f.registeredAt)),
      ),
      TableColumn(
        label: 'Source',
        sortKey: (f) => f.source,
        width: 100,
        cell: (f) => Text(f.source == 'seed' ? 'Imported' : 'App', style: muted),
      ),
    ];
  }
}

/// "12 selected · Select all 3,490 shown · Clear          [Move to EO…]"
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.ticked,
    required this.shown,
    required this.onSelectAll,
    required this.onClear,
    required this.onAssign,
  });

  final int ticked;
  final int shown;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;
  final VoidCallback? onAssign;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
      decoration: BoxDecoration(
        color: AppColors.redTint,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.redBorder),
      ),
      child: Row(children: [
        Text(
          ticked == 0 ? 'Tick the farmers to move' : '${fmtInt(ticked)} selected',
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        const SizedBox(width: 14),
        if (ticked < shown)
          TextButton(onPressed: onSelectAll, child: Text('Select all ${fmtInt(shown)} shown')),
        if (ticked > 0) TextButton(onPressed: onClear, child: const Text('Clear')),
        const Spacer(),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.green),
          onPressed: onAssign,
          icon: const Icon(Icons.person_pin_outlined, size: 18),
          label: const Text('Move to EO…'),
        ),
      ]),
    );
  }
}