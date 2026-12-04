import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../theme/app_theme.dart';
import 'projection_widgets.dart';
import 'projections_eo_page.dart' show allRow;

/// Projections → By location (4 Dec): the same plain table by county or
/// sub-county, top 20 by 5-month total (Ryan, 4 Dec). The bottom line is
/// still every place, so it matches the By month total. Clicking a place
/// filters By month to it. No export here (not asked for; easy to add).
class ProjectionsLocationPage extends StatefulWidget {
  const ProjectionsLocationPage({super.key});

  @override
  State<ProjectionsLocationPage> createState() => _ProjectionsLocationPageState();
}

class _ProjectionsLocationPageState extends State<ProjectionsLocationPage> {
  bool _sub = false;

  static const _top = 20;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: projectionsListenable,
      builder: (context, _) {
        if (DataStore.instance.farmersLoading) return const Center(child: CircularProgressIndicator());
        final data = projectionsNow();
        // Sub-county keyed with its county: "Kiambaa" could exist in two
        // counties' spellings, and the label needs the county anyway.
        final rows = _sub
            ? data.breakdown(
                (f) => '${f.location.county}|${f.location.subcounty}',
                (f) => f.location.subcounty.isEmpty
                    ? (f.location.county.isEmpty ? 'No location' : '${f.location.county} · no sub-county')
                    : '${f.location.subcounty} · ${f.location.county}',
              )
            : data.breakdown(
                (f) => f.location.county,
                (f) => f.location.county.isEmpty ? 'No location' : f.location.county,
              );
        final shown = rows.take(_top).toList();
        final first = data.months.first, last = data.months.last;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 12, 28, 40),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ProjHeader(
              title: 'By location',
              subtitle: 'Pigs reaching 7 months by where the farm is, '
                  '${monShort(first)} ${first.year} – ${monShort(last)} ${last.year}',
            ),
            ProjCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('County')),
                      ButtonSegment(value: true, label: Text('Sub-county')),
                    ],
                    selected: {_sub},
                    onSelectionChanged: (s) => setState(() => _sub = s.first),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    rows.length > _top
                        ? 'Top $_top of ${rows.length} by 5-month total'
                        : '${rows.length} ${_sub ? 'sub-counties' : 'counties'}',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                  ),
                ]),
                const SizedBox(height: 14),
                if (shown.isEmpty)
                  const Text('No counted farms for these filters.', style: TextStyle(color: AppColors.muted))
                else
                  PlainProjTable(
                    data: data,
                    rows: shown,
                    label: _sub ? 'Sub-county' : 'County',
                    all: allRow(data, _sub ? 'All sub-counties' : 'All counties'),
                    onOpen: (r) {
                      final f = Filters.instance;
                      if (_sub) {
                        final parts = r.key.split('|');
                        f.setCounty(parts.first);
                        if (parts.length > 1 && parts[1].isNotEmpty) f.setSubcounty(parts[1]);
                      } else {
                        f.setCounty(r.key);
                      }
                      context.go('/projections/month');
                    },
                  ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}