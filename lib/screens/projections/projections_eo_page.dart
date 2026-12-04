import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../data/projection_data.dart';
import '../../export/download.dart';
import '../../export/projections_export.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import 'projection_widgets.dart';

/// Projections → By EO (4 Dec): EOs down, months across, plain table with
/// coloured numbers. "From older counts" shows whose figures lean most on
/// farms due for a visit. Clicking an EO filters By month to their farms.
class ProjectionsEoPage extends StatelessWidget {
  const ProjectionsEoPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: projectionsListenable,
      builder: (context, _) {
        if (DataStore.instance.farmersLoading) return const Center(child: CircularProgressIndicator());
        final data = projectionsNow();
        final rows = eoRows(data);
        final first = data.months.first, last = data.months.last;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 12, 28, 40),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ProjHeader(
              title: 'By EO',
              subtitle: 'Pigs reaching 7 months by the farm\'s assigned EO, '
                  '${monShort(first)} ${first.year} – ${monShort(last)} ${last.year}',
              actions: [
                if (Session.instance.isAdmin)
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                    onPressed: rows.isEmpty ? null : () => _export(data, rows),
                    icon: const Icon(Icons.file_download_outlined, size: 18),
                    label: const Text('Export by EO'),
                  ),
              ],
            ),
            ProjCard(
              child: rows.isEmpty
                  ? const Text('No counted farms for these filters.', style: TextStyle(color: AppColors.muted))
                  : PlainProjTable(
                      data: data,
                      rows: rows,
                      label: 'EO',
                      all: allRow(data, 'All'),
                      onOpen: (r) {
                        // The app's own EO filter, so the top bar says
                        // whose farms By month is showing.
                        Filters.instance.setEo(r.key.isEmpty ? Filters.unassigned : r.key);
                        context.go('/projections/month');
                      },
                    ),
            ),
          ]),
        );
      },
    );
  }

  void _export(ProjectionData data, List<ProjRow> rows) {
    final now = DateTime.now();
    final bytes = buildProjectionsByEoWorkbook(
      data: data,
      rows: rows,
      filters: Filters.instance.describe(DataStore.instance.eoName),
      now: now,
      exportedBy: Session.instance.user?.fullName ?? 'unknown',
    );
    downloadBytes(bytes, exportFileName('Projections-by-EO', now));
  }
}

/// One row per EO ('' = Unassigned), biggest 5-month total first.
List<ProjRow> eoRows(ProjectionData data) => data.breakdown(
      (f) => f.assignedEoUid,
      (f) => f.assignedEoUid.isEmpty ? 'Unassigned' : f.assignedEoName,
    );

/// Every counted farm as one row: the tables' bottom line.
ProjRow allRow(ProjectionData data, String label) {
  final rows = data.breakdown((_) => '', (_) => label);
  return rows.isEmpty ? ProjRow('', label) : rows.first;
}