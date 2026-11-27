import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A bordered chip that opens a list (RE's "Last 30 days ▾" button): the
/// Sort by menu, and the fields inside the Filters panel.
class MenuChip extends StatelessWidget {
  const MenuChip({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.active,
    required this.options,
    required this.onSelected,
    this.expand = false,
  });

  final String tooltip;
  final IconData icon;
  final String label;

  /// Something is set: drawn with a darker border so it stands out.
  final bool active;

  /// (value, text) pairs. Values must not be null: Flutter treats a null
  /// popup result as "dismissed", so "All …" choices use a marker value.
  final List<(String value, String text)> options;
  final ValueChanged<String> onSelected;

  /// Fill the available width (the Filters panel) instead of hugging the
  /// label (toolbars).
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: tooltip,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      constraints: const BoxConstraints(minWidth: 220, maxHeight: 420),
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final (value, label) in options)
          PopupMenuItem<String>(
            value: value,
            height: 40,
            child: Text(label, style: const TextStyle(fontSize: 14)),
          ),
      ],
      child: ChipFace(icon: icon, label: label, active: active, expand: expand),
    );
  }
}

/// What a chip LOOKS like, with no behaviour: an icon, a label and ▾ in a
/// bordered box. MenuChip wraps it in a popup list; the date chip wraps it
/// in its calendar dropdown. One look, two behaviours.
class ChipFace extends StatelessWidget {
  const ChipFace({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    this.expand = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final text = Text(label,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14.5, color: AppColors.ink));

    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? AppColors.ink : AppColors.inputBorder,
          width: active ? 1.2 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: active ? AppColors.ink : AppColors.muted),
          const SizedBox(width: 8),
          if (expand)
            Expanded(child: text)
          else
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: text),
          const SizedBox(width: 6),
          const Icon(Icons.expand_more, size: 18, color: AppColors.muted),
        ],
      ),
    );
  }
}