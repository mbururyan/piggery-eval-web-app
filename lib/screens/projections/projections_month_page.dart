import 'package:flutter/material.dart';

import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../data/projection_data.dart';
import '../../export/download.dart';
import '../../export/projections_export.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/app_table.dart';
import 'projection_widgets.dart';

/// Projections → By month (4 Dec). The count-age chart (click a bar to
/// pick the month), the coverage line, then every farm with pigs ready
/// that month, biggest first. A farmer opens their path.
///
/// No month tiles (Ryan, 4 Dec: the chart already carries the numbers).
/// The table shows every farm for the month in one scrolling list: it only
/// draws the rows on screen, so 600+ farms cost nothing to show.
class ProjectionsMonthPage extends StatefulWidget {
  const ProjectionsMonthPage({super.key, this.initialMonth = 0});

  /// From ?m= (a bar clicked on the hub). 0 = this month.
  final int initialMonth;

  @override
  State<ProjectionsMonthPage> createState() => _ProjectionsMonthPageState();
}

class _ProjectionsMonthPageState extends State<ProjectionsMonthPage> {
  late int _month = widget.initialMonth.clamp(0, 4);
  bool _dueOnly = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _export(ProjectionData data) {
    final now = DateTime.now();
    final bytes = buildProjectionsWorkbook(
      data: data,
      filters: Filters.instance.describe(DataStore.instance.eoName),
      now: now,
      exportedBy: Session.instance.user?.fullName ?? 'unknown',
    );
    downloadBytes(bytes, exportFileName('Projections', now));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: projectionsListenable,
      builder: (context, _) {
        if (DataStore.instance.farmersLoading) return const Center(child: CircularProgressIndicator());
        final data = projectionsNow();
        final m = _month;
        final month = data.months[m];
        final all = data.farmsIn(m);
        final q = _search.text.trim();
        final rows = [
          for (final f in all)
            if ((!_dueOnly || f.isDue) && (q.isEmpty || f.farmer.matches(q))) f,
        ];
        final first = data.months.first, last = data.months.last;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 12, 28, 40),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ProjHeader(
              title: 'By month',
              subtitle: 'Pigs reaching 7 months, ${monShort(first)} ${first.year} – ${monShort(last)} ${last.year}',
              actions: [
                // EOs can't export (27 Nov).
                if (Session.instance.isAdmin)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                    onPressed: data.total == 0 ? null : () => _export(data),
                    icon: const Icon(Icons.file_download_outlined, size: 18),
                    label: const Text('Export workbook'),
                  ),
              ],
            ),
            ProjCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MonthBars(data, height: 210, selected: m, onSelect: (i) => setState(() => _month = i)),
                const SizedBox(height: 6),
                const Text(
                  'Later months always look lower: piglets born after a farm\'s last visit aren\'t in any count yet.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
                CoverageLine(data),
              ]),
            ),
            const SizedBox(height: 14),
            ProjCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        'Ready in ${monLong(month)} · ${fmtInt(data.totals[m])} pigs · ${fmtInt(all.length)} farms',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                      ),
                      const Text('Biggest first · click a farmer to see how their pigs fall across the months',
                          style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    ]),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: [
                        for (var i = 0; i < data.months.length; i++)
                          ButtonSegment(value: i, label: Text(monShort(data.months[i]))),
                      ],
                      selected: {m},
                      onSelectionChanged: (s) => setState(() => _month = s.first),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(
                    width: 280,
                    child: TextField(
                      controller: _search,
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search, size: 18),
                        hintText: 'Farmer, PF, phone or ID',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  FilterChip(
                    label: Text('Due for a visit only · ${fmtInt(all.where((f) => f.isDue).length)}'),
                    selected: _dueOnly,
                    showCheckmark: false,
                    onSelected: (v) => setState(() => _dueOnly = v),
                  ),
                  if (rows.length != all.length)
                    Text('${fmtInt(rows.length)} of ${fmtInt(all.length)} farms',
                        style: const TextStyle(color: AppColors.muted)),
                ]),
                const SizedBox(height: 12),
                // A fixed height: the table scrolls inside with its header
                // pinned, instead of making the page miles long.
                SizedBox(
                  height: 640,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: AppTable<ProjFarm>(
                      // A new month is a new list: start its sort fresh.
                      key: ValueKey(m),
                      rows: rows,
                      initialSort: 7,
                      initialAscending: false,
                      emptyText: 'No farms with pigs ready this month for these filters.',
                      onRowTap: (f) => showFarmPathDialog(context, data, f),
                      columns: _columns(data, m),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  List<TableColumn<ProjFarm>> _columns(ProjectionData data, int m) {
    const muted = TextStyle(color: AppColors.faint);
    const mono = TextStyle(fontFamily: kMono);
    return [
      TableColumn(
        label: 'Farmer',
        width: 220,
        grow: true,
        sortKey: (f) => f.farmer.name.toLowerCase(),
        cell: (f) => Text(
          f.farmer.name,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.underline,
            decorationColor: AppColors.faint,
          ),
        ),
      ),
      TableColumn(
        label: 'Location',
        width: 190,
        sortKey: (f) => f.farmer.location.isEmpty ? null : f.farmer.location.short.toLowerCase(),
        cell: (f) => f.farmer.location.isEmpty ? const Text('No location', style: muted) : Text(f.farmer.location.short),
      ),
      TableColumn(
        label: 'Phone',
        width: 124,
        sortKey: (f) => f.farmer.mobile.isEmpty ? null : f.farmer.mobile,
        cell: (f) => f.farmer.mobile.isEmpty ? const Text('—', style: muted) : Text(f.farmer.mobile, style: mono),
      ),
      TableColumn(
        label: 'EO',
        width: 150,
        sortKey: (f) => f.farmer.assignedEoUid.isEmpty ? null : f.farmer.assignedEoName.toLowerCase(),
        cell: (f) => f.farmer.assignedEoUid.isEmpty ? const Text('Unassigned', style: muted) : Text(f.farmer.assignedEoName),
      ),
      TableColumn(
        label: 'Last counted',
        width: 160,
        sortKey: (f) => f.countedOn,
        cell: (f) => Row(children: [
          Text(Formatters.date(f.countedOn)),
          // "due" not "stale" (Ryan, 4 Dec); short so the column stays narrow.
          if (f.isDue) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: 'Counted ${data.dueMonths}+ months ago · due for a visit',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.amberTint,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.amberBorder),
                ),
                child: const Text('due', style: TextStyle(fontSize: 11, color: AppColors.amberText)),
              ),
            ),
          ],
        ]),
      ),
      TableColumn(
        label: 'Age band then',
        width: 104,
        sortKey: (f) => data.bandIn(f, m),
        cell: (f) {
          final b = data.bandIn(f, m);
          final l = ProjectionData.bandLabel(b);
          return Text(b == 7 ? l : '$l mo', style: const TextStyle(color: AppColors.muted));
        },
      ),
      TableColumn(
        label: 'Sows',
        width: 70,
        numeric: true,
        sortKey: (f) => f.farmer.summary?.sows,
        cell: (f) => Text(f.farmer.summary?.sows?.toString() ?? '—', style: mono),
      ),
      TableColumn(
        label: 'Pigs ready',
        width: 92,
        numeric: true,
        sortKey: (f) => f.perMonth[m],
        cell: (f) => Text(fmtInt(f.perMonth[m]), style: mono.copyWith(fontWeight: FontWeight.w700)),
      ),
    ];
  }
}