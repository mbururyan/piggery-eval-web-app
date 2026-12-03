import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/data_quality.dart';
import '../../data/data_store.dart';
import '../../data/duplicate_visits.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';

/// Data quality (admins, 3 Dec): a hub of four cards, each with a bubble
/// counting what needs attention; a card opens its own screen.
///
///   Duplicate visits → /data-quality/duplicates
///   PF review        → /data-quality/pf
///   Missing details  → /data-quality/missing
///   Never visited    → /data-quality/never
///
/// Every count comes from data the app already holds (the farmers, and
/// the duplicate watch the sidebar badge uses): opening this costs no reads.
class DataQualityPage extends StatelessWidget {
  const DataQualityPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([DataStore.instance, DuplicateWatch.instance]),
      builder: (context, _) {
        final store = DataStore.instance;
        if (store.farmersLoading) return const Center(child: CircularProgressIndicator());
        final q = DataQuality.compute(store.farmers, store.pfClashes);
        final dup = DuplicateWatch.instance;
        final dupChecked = dup.recent.where((g) => g.checked).length;
        final unassignedNever = q.neverVisited.where((f) => f.assignedEoUid.isEmpty).length;

        final cards = [
          _HubCard(
            icon: Icons.content_copy_outlined,
            title: 'Duplicate visits',
            blurb: 'The same EO visiting the same farm twice or more in one week.',
            count: dup.loading ? null : dup.openCount,
            urgent: false,
            lines: [
              ('To review', dup.openCount),
              ('Checked, fine', dupChecked),
            ],
            footnote: 'last ${DuplicateWatch.weeks} weeks',
            path: '/data-quality/duplicates',
          ),
          _HubCard(
            icon: Icons.tag,
            title: 'PF review',
            blurb: 'Clashes, wrong formats, and farmers still waiting for a PF.',
            count: q.pfCount,
            // Orange: a farmer without a PF can't be paid or projected.
            urgent: true,
            lines: [
              ('Clashes', q.clashes.length),
              ('Wrong format', q.wrongFormat.length),
              ('Waiting for a PF', q.waiting.length),
            ],
            path: '/data-quality/pf',
          ),
          _HubCard(
            icon: Icons.edit_note,
            title: 'Missing details',
            blurb: 'Farmers with no location, ID number, phone or email.',
            count: q.missingCount,
            urgent: false,
            lines: [
              ('No location', q.noLocation.length),
              ('No ID number', q.noId.length),
              ('No phone', q.noPhone.length),
            ],
            path: '/data-quality/missing',
          ),
          _HubCard(
            icon: Icons.radio_button_unchecked,
            title: 'Never visited',
            blurb: 'Farmers with no visit on record, by the EO who looks after them.',
            count: q.neverVisited.length,
            urgent: false,
            lines: [
              ('With an EO', q.neverVisited.length - unassignedNever),
              ('Unassigned', unassignedNever),
            ],
            path: '/data-quality/never',
          ),
        ];

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 40),
          child: LayoutBuilder(builder: (context, c) {
            // 4 across on a wide screen, 2 on a laptop, 1 on a narrow window.
            final across = c.maxWidth >= 1100 ? 4 : (c.maxWidth >= 560 ? 2 : 1);
            const gap = 14.0;
            final w = (c.maxWidth - gap * (across - 1)) / across - 0.5;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [for (final card in cards) SizedBox(width: w, height: 270, child: card)],
            );
          }),
        );
      },
    );
  }
}

class _HubCard extends StatefulWidget {
  const _HubCard({
    required this.icon,
    required this.title,
    required this.blurb,
    required this.count,
    required this.urgent,
    required this.lines,
    required this.path,
    this.footnote,
  });

  final IconData icon;
  final String title;
  final String blurb;

  /// Null while still counting.
  final int? count;

  /// Orange bubble instead of amber.
  final bool urgent;
  final List<(String, int)> lines;
  final String path;
  final String? footnote;

  @override
  State<_HubCard> createState() => _HubCardState();
}

class _HubCardState extends State<_HubCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final n = widget.count;
    final clear = n == 0;
    final (fg, bg, border) = clear
        ? (AppColors.green, AppColors.greenTint, AppColors.greenBorder)
        : widget.urgent
            ? (AppColors.alert, AppColors.alertTint, AppColors.alertBorder)
            : (AppColors.amberText, AppColors.amberTint, AppColors.amberBorder);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => context.go(widget.path),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _hover ? AppColors.red : AppColors.line, width: _hover ? 1.5 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: AppColors.redTint, borderRadius: BorderRadius.circular(12)),
                child: Icon(widget.icon, color: AppColors.red, size: 22),
              ),
              const Spacer(),
              // The bubble: how many need attention, or ✓ when none.
              Container(
                constraints: const BoxConstraints(minWidth: 30),
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: border),
                ),
                child: n == null
                    ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5))
                    : clear
                        ? Icon(Icons.check, size: 16, color: fg)
                        : Text(fmtInt(n),
                            style: TextStyle(fontFamily: kMono, fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
              ),
            ]),
            const SizedBox(height: 12),
            Text(widget.title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(widget.blurb, style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.35)),
            const Spacer(),
            const Divider(height: 14),
            for (final (label, v) in widget.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Row(children: [
                  Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, color: AppColors.inkSoft))),
                  Text(fmtInt(v), style: const TextStyle(fontFamily: kMono, fontSize: 12.5)),
                ]),
              ),
            const SizedBox(height: 6),
            Row(children: [
              Text('Review →',
                  style: TextStyle(fontSize: 13, color: AppColors.red, fontWeight: _hover ? FontWeight.w600 : FontWeight.w400)),
              const Spacer(),
              if (widget.footnote != null)
                Text(widget.footnote!, style: const TextStyle(fontSize: 11.5, color: AppColors.faint)),
            ]),
          ]),
        ),
      ),
    );
  }
}