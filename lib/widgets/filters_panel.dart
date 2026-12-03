import 'package:flutter/material.dart';

import '../data/data_store.dart';
import '../data/filters.dart';
import '../services/session.dart';
import '../theme/app_theme.dart';
import 'menu_chip.dart';

/// The "Filters" button in a list page's toolbar. Shows how many filters
/// are set and opens [_FiltersPanel] from the right (layout B, 27 Nov).
class FiltersButton extends StatelessWidget {
  const FiltersButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Filters.instance,
      builder: (context, _) {
        final n = Filters.instance.activeCount;
        return Tooltip(
          message: 'Filter by EO, county or sub-county',
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showFiltersPanel(context),
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(12),
                // Darker border while any filter is on, like the chips,
                // so a filtered page never passes for the whole picture.
                border: Border.all(
                  color: n > 0 ? AppColors.ink : AppColors.inputBorder,
                  width: n > 0 ? 1.2 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.tune, size: 18, color: AppColors.ink),
                  const SizedBox(width: 8),
                  const Text('Filters', style: TextStyle(fontSize: 14.5, color: AppColors.ink)),
                  if (n > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.ink,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text('$n',
                          style: const TextStyle(
                              fontFamily: kMono, fontSize: 11.5, color: AppColors.white)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Slides the Filters panel in from the right, over the page. Changes
/// apply straight away (the table updates behind the panel); closing is
/// just the ✕, Done, Esc or a click outside.
Future<void> showFiltersPanel(BuildContext context) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close filters',
    // Light: the table should stay readable behind it, so you can watch
    // it change as you pick.
    barrierColor: const Color(0x1A1E1E1E),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, _) => const Align(
      alignment: Alignment.centerRight,
      child: _FiltersPanel(),
    ),
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero)
          .chain(CurveTween(curve: Curves.easeOutCubic))
          .animate(animation),
      child: child,
    ),
  );
}

class _FiltersPanel extends StatelessWidget {
  const _FiltersPanel();

  // Popup menus can't return null (Flutter reads null as "dismissed"), so
  // "All …" is this marker instead.
  static const _all = '\u0000all';

  static String _countyLabel(String c) => c.isEmpty ? 'No location' : c;

  @override
  Widget build(BuildContext context) {
    final f = Filters.instance;
    final store = DataStore.instance;
    final isAdmin = Session.instance.isAdmin;

    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        );

    return Material(
      color: AppColors.white,
      elevation: 12,
      shadowColor: const Color(0x331E1E1E),
      child: SizedBox(
        width: 340,
        height: double.infinity,
        child: ListenableBuilder(
          listenable: Listenable.merge([f, store]),
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 16, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(child: Text('Filters', style: AppText.cardTitle)),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close, color: AppColors.muted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const Text('Apply to every page until you reload or sign out.',
                    style: AppText.cardSubtitle),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(right: 8, top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // EOs only see their own data, so no EO choice.
                        if (isAdmin) ...[
                          label('EO'),
                          MenuChip(
                            expand: true,
                            tooltip: 'Filter by EO',
                            icon: Icons.person_outline,
                            label: f.eoUid == null ? 'All EOs' : (store.eoName(f.eoUid!) ?? 'EO'),
                            active: f.eoUid != null,
                            options: [
                              (_all, 'All EOs'),
                              (Filters.unassigned, 'Unassigned'),
                              for (final e in store.eos)
                                (e.uid, e.active ? e.name : '${e.name} (inactive)'),
                            ],
                            onSelected: (v) => f.setEo(v == _all ? null : v),
                          ),
                        ],
                        label('County'),
                        MenuChip(
                          expand: true,
                          tooltip: 'Filter by county',
                          icon: Icons.place_outlined,
                          label: f.county == null ? 'All counties' : _countyLabel(f.county!),
                          active: f.county != null,
                          options: [
                            (_all, 'All counties'),
                            for (final c in store.counties) (c, _countyLabel(c)),
                          ],
                          onSelected: (v) => f.setCounty(v == _all ? null : v),
                        ),
                        label('Sub-county'),
                        MenuChip(
                          expand: true,
                          tooltip: 'Filter by sub-county',
                          icon: Icons.map_outlined,
                          label: f.subcounty ?? 'All sub-counties',
                          active: f.subcounty != null,
                          options: [
                            (_all, 'All sub-counties'),
                            for (final s in store.subcountiesFor(f.county)) (s, s),
                          ],
                          onSelected: (v) => f.setSubcounty(v == _all ? null : v),
                        ),
                        const SizedBox(height: 18),
                        const Divider(height: 1),
                        const SizedBox(height: 6),
                        // Not a filter (Ryan, 27 Nov): shows the weekly
                        // targets on the Overview's visit charts.
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Show targets', style: TextStyle(fontSize: 14.5)),
                          subtitle: const Text('Dotted target lines on the visit charts',
                              style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                          value: f.showTargets,
                          activeThumbColor: AppColors.white,
                          activeTrackColor: AppColors.ink,
                          onChanged: f.setShowTargets,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      if (f.isActive)
                        TextButton(onPressed: f.clear, child: const Text('Clear filters')),
                      const Spacer(),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}