import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/farmer.dart';
import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../export/download.dart';
import '../../export/farmer_list_export.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/app_table.dart';
import '../../widgets/menu_chip.dart';
import '../farmers/farmer_edit_dialog.dart';

/// The farmer table shared by Missing details and Never visited: an EO
/// picker, a search box, "Export for EOs" (one sheet per EO) and a table
/// whose ✎ Fix opens the Edit farmer form. A row click opens the farmer.
class DqFarmerTable extends StatefulWidget {
  const DqFarmerTable({
    super.key,
    required this.farmers,
    required this.title,
    required this.ask,
    this.eoUid,
    this.onEoChanged,
    this.leading = const [],
  });

  final List<Farmer> farmers;

  /// For the file and its About sheet ("No location").
  final String title;

  /// The instruction printed for the EOs ("Fill in the county …").
  final String ask;

  /// Narrow to one EO ('' = Unassigned). Owned by the page so it survives
  /// switching tabs; null = all.
  final String? eoUid;
  final ValueChanged<String?>? onEoChanged;

  /// Chips before the search box (the page's tabs).
  final List<Widget> leading;

  @override
  State<DqFarmerTable> createState() => _DqFarmerTableState();
}

const _all = '__all__';
const _none = '__unassigned__';

class _DqFarmerTableState extends State<DqFarmerTable> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Farmer> get _rows {
    final eo = widget.eoUid;
    final q = _search.text.trim();
    return [
      for (final f in widget.farmers)
        if ((eo == null || f.assignedEoUid == eo) && (q.isEmpty || f.matches(q))) f,
    ];
  }

  void _export(List<Farmer> rows) {
    final now = DateTime.now();
    final bytes = buildFarmerListWorkbook(
      title: widget.title,
      ask: widget.ask,
      farmers: rows,
      now: now,
      exportedBy: Session.instance.user?.fullName ?? 'unknown',
    );
    downloadBytes(bytes, exportFileName(widget.title.replaceAll(' ', '-'), now));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final store = DataStore.instance;
    const muted = TextStyle(color: AppColors.faint);
    final eo = widget.eoUid;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 14, 28, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ...widget.leading,
          if (widget.leading.isNotEmpty) const SizedBox(width: 10),
          SizedBox(
            width: 260,
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search, size: 18), hintText: 'Name, PF, phone or ID'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (widget.onEoChanged != null)
            MenuChip(
              tooltip: 'EO',
              icon: Icons.person_outline,
              label: eo == null ? 'All EOs' : (eo.isEmpty ? 'Unassigned' : (store.eoName(eo) ?? 'EO')),
              active: eo != null,
              options: [
                (_all, 'All EOs'),
                (_none, 'Unassigned'),
                for (final e in store.eos) (e.uid, e.active ? e.name : '${e.name} (inactive)'),
              ],
              onSelected: (v) => widget.onEoChanged!(v == _all ? null : (v == _none ? '' : v)),
            ),
          Text('${fmtInt(rows.length)} farmers', style: const TextStyle(color: AppColors.muted)),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.green, minimumSize: const Size(0, 42)),
            onPressed: rows.isEmpty ? null : () => _export(rows),
            icon: const Icon(Icons.file_download_outlined, size: 18),
            label: const Text('Export for EOs'),
          ),
        ]),
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: AppTable<Farmer>(
              rows: rows,
              emptyText: 'Nobody here.',
              rowLink: (f) => '/farmers/${f.id}',
              onRowTap: (f) => context.go('/farmers/${f.id}'),
              columns: [
                TableColumn(
                  label: 'Farmer',
                  width: 220,
                  grow: true,
                  sortKey: (f) => f.name.toLowerCase(),
                  cell: (f) => Text(f.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                TableColumn(
                  label: 'PF No.',
                  width: 100,
                  sortKey: (f) => f.pfNumber,
                  cell: (f) => f.pfNumber == null
                      ? const Text('NA', style: TextStyle(fontFamily: kMono, color: AppColors.alert))
                      : Text(f.pfNumber!, style: const TextStyle(fontFamily: kMono)),
                ),
                TableColumn(
                  label: 'Phone',
                  width: 120,
                  sortKey: (f) => f.mobile.isEmpty ? null : f.mobile,
                  cell: (f) => f.mobile.isEmpty ? const Text('—', style: muted) : Text(f.mobile, style: const TextStyle(fontFamily: kMono)),
                ),
                TableColumn(
                  label: 'ID No.',
                  width: 110,
                  sortKey: (f) => f.idNumber,
                  cell: (f) => f.idNumber == null ? const Text('—', style: muted) : Text(f.idNumber!, style: const TextStyle(fontFamily: kMono)),
                ),
                TableColumn(
                  label: 'Location',
                  width: 170,
                  sortKey: (f) => f.location.isEmpty ? null : f.location.short.toLowerCase(),
                  cell: (f) => f.location.isEmpty
                      ? const Text('No location', style: TextStyle(color: AppColors.alert))
                      : Text(f.location.short),
                ),
                TableColumn(
                  label: 'EO',
                  width: 150,
                  sortKey: (f) => f.assignedEoUid.isEmpty ? null : f.assignedEoName.toLowerCase(),
                  cell: (f) => f.assignedEoUid.isEmpty ? const Text('Unassigned', style: muted) : Text(f.assignedEoName),
                ),
                TableColumn(
                  label: 'Previous EO',
                  width: 140,
                  sortKey: (f) => f.previousEoName?.toLowerCase(),
                  cell: (f) => Text(f.previousEoName ?? '—', style: f.previousEoName == null ? muted : const TextStyle(color: AppColors.muted)),
                ),
                TableColumn(
                  label: 'Last visit',
                  width: 112,
                  sortKey: (f) => f.summary?.lastVisitDate,
                  cell: (f) => f.summary?.lastVisitDate == null
                      ? const Text('Never', style: muted)
                      : Text(Formatters.date(f.summary!.lastVisitDate)),
                ),
                TableColumn(
                  label: '',
                  width: 100,
                  cell: (f) => TextButton.icon(
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: () => showFarmerEditDialog(context, f),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Fix'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}