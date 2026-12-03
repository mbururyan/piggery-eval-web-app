import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/visit.dart';
import '../../core/utils/formatters.dart';
import '../../data/duplicate_visits.dart';
import '../../data/visit_answers.dart';
import '../../data/visit_edit.dart';
import '../../data/visit_facts.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/analytics_layout.dart';
import '../../widgets/score_text.dart';
import '../shell/top_bar.dart';

/// Data quality → Duplicate visits (admins, 3 Dec): the same EO visiting
/// the same farmer twice or more in one Mon–Sun week. The sidebar badge,
/// the Visits banner and the hub's card point here.
///
/// Each group shows its visits side by side (date, score, how much was
/// filled, pigs, recommendations) so the admin can see which one is the
/// real visit, delete the extra, or mark the group "Not a duplicate".
class DuplicateVisitsPage extends StatefulWidget {
  const DuplicateVisitsPage({super.key});

  @override
  State<DuplicateVisitsPage> createState() => _DuplicateVisitsPageState();
}

class _DuplicateVisitsPageState extends State<DuplicateVisitsPage> {
  bool _allTime = false;
  bool _showChecked = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DuplicateWatch.instance,
      builder: (context, _) {
        final w = DuplicateWatch.instance;
        final groups = _allTime ? (w.allTime ?? const <DupGroup>[]) : w.recent;
        final open = groups.where((g) => !g.checked).toList();
        final checked = groups.where((g) => g.checked).toList();

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DetailTopBar(
            title: 'Duplicate visits',
            subtitle: 'same EO · same farm · same week',
            fallback: '/data-quality',
            backTooltip: 'Back to Data quality',
          ),
          Expanded(child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 4, 28, 40),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SectionHeading(
                'Weeks to review',
                note: 'the same EO, the same farmer, twice or more in one week (Mon–Sun)',
                trailing: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Last ${DuplicateWatch.weeks} weeks')),
                    ButtonSegment(value: true, label: Text('All time')),
                  ],
                  selected: {_allTime},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) {
                    setState(() => _allTime = s.first);
                    // All time is read once, when first asked for.
                    if (s.first && w.allTime == null && !w.scanning) w.scanAllTime();
                  },
                ),
              ),
              if (w.error != null) ErrorBox(w.error!),
              if ((!_allTime && w.loading) || (_allTime && (w.scanning || w.allTime == null)))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Column(children: [
                    const CircularProgressIndicator(),
                    if (_allTime) ...[
                      const SizedBox(height: 12),
                      const Text('Reading every visit once (about 8,000)…', style: TextStyle(color: AppColors.muted)),
                    ],
                  ]),
                )
              else ...[
                if (_allTime)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: w.scanning ? null : w.scanAllTime,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Check all time again'),
                    ),
                  ),
                if (open.isEmpty)
                  _AllClear(allTime: _allTime)
                else
                  for (final g in open) _GroupCard(g, allTime: _allTime),
                if (checked.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _showChecked = !_showChecked),
                      icon: Icon(_showChecked ? Icons.expand_less : Icons.expand_more, size: 18),
                      label: Text('Checked, not duplicates · ${checked.length}'),
                    ),
                  ),
                  if (_showChecked)
                    for (final g in checked) _GroupCard(g, allTime: _allTime),
                ],
              ],
            ]),
          ),
        )),
        ]);
      },
    );
  }
}

class _AllClear extends StatelessWidget {
  const _AllClear({required this.allTime});
  final bool allTime;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.greenTint,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.greenBorder),
        ),
        child: Row(children: [
          const Icon(Icons.check_circle, color: AppColors.green),
          const SizedBox(width: 10),
          Text(
            allTime ? 'No duplicate visits on record.' : 'No duplicate visits in the last ${DuplicateWatch.weeks} weeks.',
            style: const TextStyle(color: AppColors.green, fontWeight: FontWeight.w600),
          ),
        ]),
      );
}

/// One farm-EO-week, its visits side by side.
class _GroupCard extends StatefulWidget {
  const _GroupCard(this.g, {required this.allTime});
  final DupGroup g;
  final bool allTime;

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  bool _busy = false;

  String get _me => Session.instance.user?.fullName ?? 'an admin';

  void _toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _check(bool checked) async {
    setState(() => _busy = true);
    try {
      await DuplicateVisits.setChecked(widget.g, checked, by: _me);
      if (widget.allTime) DuplicateWatch.instance.markAllTimeGroup(widget.g, checked);
      _toast(checked ? 'Marked as not a duplicate.' : 'Back on the list.');
    } catch (e) {
      _toast("Couldn't save: $e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Visit v) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this visit for good?'),
        content: Text(
          '${v.farmerName} · ${_day(v.visitDate)} · ${v.eoName}\n\n'
          "It can't be brought back. The farmer's last-visit details are worked out again from the visits left.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.alert),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete visit'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await VisitEdits.delete(v.id);
      DuplicateWatch.instance.forgetVisit(v.id);
      messenger.showSnackBar(const SnackBar(content: Text('Visit deleted.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text('$e'.contains('permission-denied')
            ? "Couldn't delete: the database rules don't allow it yet."
            : "Couldn't delete: $e"),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static String _day(DateTime d) => '${_days[d.weekday - 1]} ${Formatters.date(d)}';

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    final end = g.weekStart.add(const Duration(days: 6));
    const head = TextStyle(fontFamily: kMono, fontSize: 11, letterSpacing: 1.1, color: AppColors.muted);

    Widget cell(double w, Widget child, {bool right = false}) => SizedBox(
          width: w,
          child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child),
        );

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: g.checked ? AppColors.line : AppColors.amberBorder),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            color: g.checked ? AppColors.page : AppColors.amberTint,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: Row(children: [
            Expanded(
              child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 4, children: [
                InkWell(
                  onTap: () => context.go('/farmers/${g.farmerId}'),
                  child: Text(g.farmerName,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.red)),
                ),
                Text('· ${g.eoName}', style: const TextStyle(fontSize: 14)),
                Text(
                  '· Week ${Formatters.isoWeek(g.weekStart)} (${Formatters.date(g.weekStart)} – ${Formatters.date(end)})',
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
                Text('· ${g.visits.length} visits',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: g.checked ? AppColors.muted : AppColors.amberText,
                    )),
              ]),
            ),
            _busy
                ? const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : g.checked
                    ? TextButton(onPressed: () => _check(false), child: const Text('Undo: not checked'))
                    : OutlinedButton(onPressed: () => _check(true), child: const Text('Not a duplicate')),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
          child: Row(children: [
            cell(170, const Text('VISIT DATE', style: head)),
            cell(90, const Text('SCORE', style: head), right: true),
            cell(120, const Text('ANSWERED', style: head), right: true),
            cell(80, const Text('PIGS', style: head), right: true),
            const SizedBox(width: 16),
            const Expanded(child: Text('RECOMMENDATIONS', style: head)),
            const SizedBox(width: 190),
          ]),
        ),
        for (final v in g.visits)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
            child: Row(children: [
              cell(170, Text(_day(v.visitDate), style: const TextStyle(fontSize: 13.5))),
              cell(
                90,
                Text(v.scorePct == null ? '—' : '${v.scorePct}%',
                    style: TextStyle(fontFamily: kMono, fontSize: 13, color: ScoreText.colorFor(v.scorePct))),
                right: true,
              ),
              cell(
                120,
                Text(v.isLegacy ? 'old app' : '${v.questionCount.$1} of ${v.questionCount.$2}',
                    style: const TextStyle(fontFamily: kMono, fontSize: 13)),
                right: true,
              ),
              cell(80, Text(v.totalPigs?.toString() ?? '—', style: const TextStyle(fontFamily: kMono, fontSize: 13)),
                  right: true),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  v.recommendations.isEmpty ? '—' : v.recommendations.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: AppColors.inkSoft),
                ),
              ),
              SizedBox(
                width: 190,
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(onPressed: () => context.go('/visits/${v.id}'), child: const Text('Open')),
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.alert,
                      side: const BorderSide(color: AppColors.alertBorder),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _busy ? null : () => _delete(v),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: const Text('Delete'),
                  ),
                ]),
              ),
            ]),
          ),
        const SizedBox(height: 4),
      ]),
    );
  }
}