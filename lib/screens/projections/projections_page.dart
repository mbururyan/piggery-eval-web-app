import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/data_store.dart';
import '../../data/projection_data.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/filters_panel.dart';
import 'projection_widgets.dart';

/// Projections (4 Dec): a hub like Data quality. One big card with the
/// five months, then three smaller cards, each opening its own screen:
///
///   By month               → /projections/month
///   By EO                  → /projections/eo
///   By location            → /projections/location
///   Projected vs delivered → greyed out until slaughter data (step 13)
///
/// The rule is the phone's (a pig in band N is ready 7 − N months after
/// the farm's latest count; this month + 4), from the copied
/// core/services/projections.dart.
class ProjectionsPage extends StatelessWidget {
  const ProjectionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: projectionsListenable,
      builder: (context, _) {
        if (DataStore.instance.farmersLoading) return const Center(child: CircularProgressIndicator());
        final data = projectionsNow();
        final first = data.months.first, last = data.months.last;
        final eos = data.breakdown((f) => f.assignedEoUid, (f) => f.assignedEoUid.isEmpty ? 'Unassigned' : f.assignedEoName);
        final counties = data.breakdown((f) => f.location.county, (f) => f.location.county.isEmpty ? 'No location' : f.location.county);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 18, 28, 40),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Text(
                  'Pigs reaching 7 months · from each farm\'s latest count · '
                  '${monShort(first)} ${first.year} – ${monShort(last)} ${last.year}',
                  style: const TextStyle(fontSize: 13.5, color: AppColors.muted),
                ),
              ),
              const FiltersButton(),
            ]),
            const SizedBox(height: 14),
            ProjCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('By month', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                      Text('This month and the next four · click a month for its farms',
                          style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    ]),
                  ),
                  _TotalBubble(data.total),
                  const SizedBox(width: 10),
                  OpenButton(onTap: () => context.go('/projections/month')),
                ]),
                const SizedBox(height: 14),
                // A bar opens By month on that month.
                MonthBars(data, height: 190, onSelect: (i) => context.go('/projections/month?m=$i')),
                CoverageLine(data),
              ]),
            ),
            const SizedBox(height: 14),
            LayoutBuilder(builder: (context, c) {
              final across = c.maxWidth >= 900 ? 3 : 1;
              const gap = 14.0;
              final w = (c.maxWidth - gap * (across - 1)) / across - 0.5;
              return Wrap(spacing: gap, runSpacing: gap, children: [
                SizedBox(
                  width: w,
                  height: 220,
                  child: _SmallCard(
                    title: 'By EO',
                    note: '${monLong(first)}, top 4',
                    open: () => context.go('/projections/eo'),
                    child: _Mini(eos, 0),
                  ),
                ),
                SizedBox(
                  width: w,
                  height: 220,
                  child: _SmallCard(
                    title: 'By location',
                    note: '${monLong(first)}, top 4 counties',
                    open: () => context.go('/projections/location'),
                    child: _Mini(counties, 0),
                  ),
                ),
                SizedBox(
                  width: w,
                  height: 220,
                  child: const _SmallCard(
                    title: 'Projected vs delivered',
                    note: 'What we projected against pigs actually delivered (PF matched)',
                    open: null,
                    child: _Locked(),
                  ),
                ),
              ]);
            }),
          ]),
        );
      },
    );
  }
}

class _TotalBubble extends StatelessWidget {
  const _TotalBubble(this.total);

  final int total;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: AppColors.red, borderRadius: BorderRadius.circular(20)),
        child: Text('${fmtInt(total)} pigs',
            style: const TextStyle(fontFamily: kMono, fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.white)),
      );
}

class _SmallCard extends StatelessWidget {
  const _SmallCard({required this.title, required this.note, required this.open, required this.child});

  final String title;
  final String note;

  /// Null = not available yet: the button shows a grey "Soon".
  final VoidCallback? open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ProjCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
          open == null
              ? OpenButton(onTap: () {}, label: 'Soon', enabled: false)
              : OpenButton(onTap: open!),
        ]),
        const SizedBox(height: 2),
        Text(note, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        const SizedBox(height: 12),
        Expanded(child: child),
      ]),
    );
  }
}

/// The top 4 rows for one month as small bars: a preview of the screen.
class _Mini extends StatelessWidget {
  const _Mini(this.rows, this.month);

  final List<ProjRow> rows;
  final int month;

  @override
  Widget build(BuildContext context) {
    final top4 = [...rows]..sort((a, b) => b.perMonth[month].compareTo(a.perMonth[month]));
    final shown = top4.take(4).where((r) => r.perMonth[month] > 0).toList();
    if (shown.isEmpty) {
      return const Text('No pigs projected this month for these filters.',
          style: TextStyle(fontSize: 12.5, color: AppColors.muted));
    }
    final max = shown.first.perMonth[month];
    return Column(children: [
      for (final r in shown)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(
              width: 120,
              child: Text(r.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
            ),
            Expanded(
              child: Container(
                height: 10,
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(3)),
                child: FractionallySizedBox(
                  widthFactor: r.perMonth[month] / max,
                  heightFactor: 1,
                  child: Container(
                    decoration: BoxDecoration(color: AppColors.redDark, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 58,
              child: Text(fmtInt(r.perMonth[month]),
                  textAlign: TextAlign.right, style: const TextStyle(fontFamily: kMono, fontSize: 12.5)),
            ),
          ]),
        ),
    ]);
  }
}

class _Locked extends StatelessWidget {
  const _Locked();

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topLeft,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(10)),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_outline, size: 16, color: AppColors.muted),
            SizedBox(width: 8),
            Flexible(
              child: Text('Opens once slaughter data is uploaded (step 13)',
                  style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
            ),
          ]),
        ),
      );
}