import 'package:flutter/material.dart';

import '../services/session.dart';
import '../theme/app_theme.dart';
import 'filters_panel.dart';

/// One number in the counts strip: "287 FARMERS".
class CountItem {
  const CountItem(this.value, this.label, {this.color});
  final String value;
  final String label;

  /// Only for a number that needs action (amber "173 PENDING PF").
  final Color? color;
}

/// The shared frame of every list page (layout B, chosen 27 Nov):
///
///   [ Search ......... ] [Dates ▾] [Filters ①] [Sort ▾] [Export Excel]
///   ┌ 287 FARMERS · 173 PENDING PF …                              ┐
///   │ table                                                        │
///
/// One toolbar row and a thin counts strip, so the table gets the rest of
/// the screen. Farmers now; Visits, PF queue, Data quality and Users later.
class ListPage extends StatelessWidget {
  const ListPage({
    super.key,
    required this.searchController,
    required this.searchHint,
    required this.onSearchChanged,
    required this.body,
    this.dates,
    this.sort,
    this.counts = const [],
    this.onExport,
    this.exporting = false,
    this.showFilters = true,
    this.actions = const [],
  });

  /// Extra page buttons, between Sort and Export (Farmers' "Assign to EO").
  final List<Widget> actions;

  final TextEditingController searchController;
  final String searchHint;
  final ValueChanged<String> onSearchChanged;

  /// The table (or a loading / error message) under the counts strip.
  final Widget body;

  /// The date chip, on pages about visits. Null on Farmers: a farmer
  /// isn't "in" a month, their visits are.
  final Widget? dates;

  /// A "Sort by" chip, or null for pages without one.
  final Widget? sort;
  final List<CountItem> counts;

  /// Null = no Export button. Even when set, only admins see it (27 Nov:
  /// EOs can't pull anything out of the web app), checked again here so a
  /// page can't forget.
  final VoidCallback? onExport;
  final bool exporting;

  /// Pages that aren't about farmers or visits (Users) can hide Filters.
  final bool showFilters;

  @override
  Widget build(BuildContext context) {
    final canExport = onExport != null && Session.instance.isAdmin;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 16, 28, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _SearchField(controller: searchController, hint: searchHint, onChanged: onSearchChanged)),
              if (dates != null) ...[const SizedBox(width: 10), dates!],
              if (showFilters) ...[const SizedBox(width: 10), const FiltersButton()],
              if (sort != null) ...[const SizedBox(width: 10), sort!],
              for (final a in actions) ...[const SizedBox(width: 10), a],
              if (canExport) ...[
                const SizedBox(width: 10),
                _ExportButton(onPressed: onExport!, busy: exporting),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Container(
              // Clips the table to the card's rounded corners.
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (counts.isNotEmpty) _CountsStrip(items: counts),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.hint, required this.onChanged});

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // Rebuilds only the ✕ when the text changes.
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 14.5),
        decoration: InputDecoration(
          hintText: hint,
          fillColor: AppColors.white,
          // isDense + 12 px top/bottom makes it 42 tall, the same height
          // as the chips and buttons beside it.
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
      ),
    );
  }
}

/// Green: the colour people already know as "Excel". Not a status colour
/// here, and never red (brand).
class _ExportButton extends StatelessWidget {
  const _ExportButton({required this.onPressed, required this.busy});

  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: ElevatedButton.icon(
        onPressed: busy ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.green,
          disabledBackgroundColor: AppColors.green.withValues(alpha: 0.6),
          minimumSize: const Size(0, 42),
        ),
        icon: busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
              )
            : const Icon(Icons.file_download_outlined, size: 20),
        label: const Text('Export Excel', style: TextStyle(fontSize: 16)),
      ),
    );
  }
}

/// The thin strip across the top of the table card.
class _CountsStrip extends StatelessWidget {
  const _CountsStrip({required this.items});

  final List<CountItem> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(right: 22),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(item.value,
                      style: TextStyle(
                          fontFamily: kMono,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: item.color ?? AppColors.ink)),
                  const SizedBox(width: 6),
                  Text(item.label.toUpperCase(),
                      style: AppText.eyebrow.copyWith(fontSize: 11, letterSpacing: 1.4)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}