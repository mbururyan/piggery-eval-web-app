import 'package:flutter/material.dart';

import '../core/services/analytics.dart';
import '../data/filters.dart';
import '../data/overview_period.dart';
import '../theme/app_theme.dart';
import 'date_chip.dart';
import 'filters_panel.dart';

/// Pieces shared by the analytics pages (Overview, Farm practices, and the
/// ones to come): the period bar, section headings, rows of cards and the
/// error box. Moved out of overview_page.dart on 27 Nov so every analytics
/// page looks and behaves the same, and shares ONE period: pick October on
/// the Overview and Farm practices shows October too.

// ───────────────────────────── layout ────────────────────────────────────

/// "ACTIVITY": a small spaced-out heading between groups of cards.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.note, this.trailing});
  final String text;

  /// Grey words after the heading ("latest count per farm, any date").
  final String? note;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 26, 0, 10),
        child: Row(children: [
          Text(text.toUpperCase(), style: AppText.eyebrow.copyWith(fontSize: 11, color: AppColors.faint)),
          const SizedBox(width: 10),
          // Expanded (not Flexible + Spacer, which split the free space and
          // left the switch short of the right edge).
          Expanded(
            child: note == null
                ? const SizedBox()
                : Text(note!, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Cards side by side, widths by flex (2 + 1 = two-thirds and a third),
/// top-aligned. NOT IntrinsicHeight: charts measure themselves while
/// drawing, which IntrinsicHeight can't handle (the farmer-page crash).
/// One per line below 900 px.
class CardRow extends StatelessWidget {
  const CardRow(this.cards, {super.key, this.height});
  final List<(int flex, Widget card)> cards;

  /// Every card this tall, side by side (27 Nov: the Overall row looked
  /// uneven). A fixed height, not IntrinsicHeight, which can't measure
  /// charts. Ignored when the cards stack on a narrow window. Pair with
  /// ChartCard(fill: true) so the card's content uses the height.
  final double? height;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 900) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (_, card)) in cards.indexed) ...[if (i > 0) const SizedBox(height: 16), card],
          ],
        );
      }
      final row = Row(
        crossAxisAlignment: height == null ? CrossAxisAlignment.start : CrossAxisAlignment.stretch,
        children: [
          for (final (i, (flex, card)) in cards.indexed) ...[
            if (i > 0) const SizedBox(width: 16),
            Expanded(flex: flex, child: card),
          ],
        ],
      );
      return height == null ? row : SizedBox(height: height, child: row);
    });
  }
}

// ───────────────────────────── period bar ────────────────────────────────

/// [Week ▾] [This month ▾] [Quarter ▾] [Year ▾] [📅 Custom]  1–27 Nov 2026 ·
/// compared with 1–27 Oct 2026  ……  [Filters]
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key, required this.now, this.compact = false});

  final DateTime now;

  /// Pills and dates only: no "compared with", no Filters button (the
  /// Herd map has its own Filters button and no comparison).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = OverviewPeriod.instance;
    return Wrap(
      spacing: 8,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final kind in PeriodKind.values) _PeriodPill(kind: kind, now: now),
        const _CustomPill(),
        Padding(
          padding: const EdgeInsets.only(left: 8, right: 16),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                text: p.rangeText(now),
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
              if (!compact) TextSpan(text: ' · ${p.comparedText(now)}'),
            ]),
            style: const TextStyle(fontSize: 13.5, color: AppColors.muted),
          ),
        ),
        if (!compact) const FiltersButton(),
      ],
    );
  }
}

/// One kind of period: dark when it's the one in use, showing which one
/// ("This month", "October", "Q3"); a dropdown of that kind's periods,
/// newest first, each with its dates (as on the phone's bottom sheet).
class _PeriodPill extends StatelessWidget {
  const _PeriodPill({required this.kind, required this.now});

  final PeriodKind kind;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final current = OverviewPeriod.instance.period;
    final selected = current?.kind == kind;

    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      style: _menuStyle(maxHeight: 420),
      menuChildren: [
        for (final o in Period.options(kind, now))
          MenuItemButton(
            onPressed: () => OverviewPeriod.instance.setPeriod(o),
            child: SizedBox(
              width: 240,
              child: Row(
                children: [
                  Expanded(
                    child: Text(o.label(now),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: o == current ? FontWeight.w600 : FontWeight.w400,
                        )),
                  ),
                  Text(EoStats.rangeText(o, now),
                      style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
            ),
          ),
      ],
      builder: (context, controller, _) => _Pill(
        label: selected ? current!.label(now) : kind.label,
        selected: selected,
        trailing: Icons.arrow_drop_down,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// The calendar button: the Visits page's calendar, without its quick
/// picks (the pills are the quick picks here).
class _CustomPill extends StatefulWidget {
  const _CustomPill();

  @override
  State<_CustomPill> createState() => _CustomPillState();
}

class _CustomPillState extends State<_CustomPill> {
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    final p = OverviewPeriod.instance;
    final now = DateTime.now();
    final r = p.range(now);
    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(0, 6),
      style: _menuStyle(),
      menuChildren: [
        DateRangePanel(
          onDone: _menu.close,
          // Opens on whatever is showing, pill or custom.
          initial: DayRange(r.start, r.end),
          onApply: p.setCustom,
        ),
      ],
      builder: (context, controller, _) => _Pill(
        label: 'Custom',
        icon: Icons.calendar_today_outlined,
        selected: p.isCustom,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

MenuStyle _menuStyle({double? maxHeight}) => MenuStyle(
      backgroundColor: const WidgetStatePropertyAll(AppColors.white),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: const WidgetStatePropertyAll(10),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
      // 52 weeks is a long list: cap it and let it scroll.
      maximumSize: maxHeight == null ? null : WidgetStatePropertyAll(Size(320, maxHeight)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.line),
      )),
    );

/// The phone's pill: dark filled when in use, white with a border when
/// not. Ink, not red: red is the brand, and these are just choices.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap, this.icon, this.trailing});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.white : AppColors.ink;
    return Material(
      color: selected ? AppColors.ink : AppColors.white,
      shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.ink : AppColors.inputBorder)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(icon == null ? 14 : 12, 8, trailing == null ? 14 : 8, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 6)],
              Text(label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: fg,
                  )),
              if (trailing != null) Icon(trailing, size: 18, color: selected ? AppColors.white : AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class ErrorBox extends StatelessWidget {
  const ErrorBox(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.alertTint,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.alertBorder),
        ),
        // Selectable: a missing-index error carries a link to copy.
        child: SelectableText(text, style: const TextStyle(fontSize: 14, color: AppColors.alert)),
      );
}