import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';

/// Small building blocks shared by the farmer and visit pages, in the RE
/// style: white bordered cards, muted labels, mono numbers.

/// "← Farmers" above a detail page's title. Goes back to whatever is
/// underneath in the app (the list with its search and scroll intact);
/// opened straight from a link in a new tab, it goes to [fallback].
class BackLink extends StatelessWidget {
  const BackLink({super.key, required this.label, required this.fallback});

  final String label;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.muted,
          padding: const EdgeInsets.symmetric(horizontal: 6),
        ),
        onPressed: () => context.canPop() ? context.pop() : context.go(fallback),
        icon: const Icon(Icons.arrow_back, size: 18),
        label: Text(label, style: const TextStyle(fontSize: 14)),
      ),
    );
  }
}

/// A small rounded label: a PF number, "PF blank", "Legacy"…
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.fg, required this.bg, this.mono = false});

  final String text;
  final Color fg;
  final Color bg;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: fg,
            fontFamily: mono ? kMono : null,
          )),
    );
  }
}

/// A white bordered card with an optional title row (and something on its
/// right, like a count).
class DetailCard extends StatelessWidget {
  const DetailCard({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.strip,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 18),
  });

  final String? title;
  final Widget? trailing;
  final Widget child;

  /// A coloured left edge (section score colour), like the phone's tiles.
  final Color? strip;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(child: Text(title!, style: AppText.cardTitle.copyWith(fontSize: 18))),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );

    // Clipped from outside with the strip as a left border inside: a
    // one-sided border can't carry a radius itself (Flutter asserts).
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.white,
            border: strip == null ? null : Border(left: BorderSide(color: strip!, width: 4)),
          ),
          child: body,
        ),
      ),
    );
  }
}

/// "Label ........ value", one line of a facts card.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.last = false, this.labelWidth = 120});

  final String label;
  final Widget value;
  final bool last;
  final double labelWidth;

  /// Shortcut for a plain text value ("—" when blank).
  InfoRow.text(this.label, String? text, {super.key, this.last = false, this.labelWidth = 120, Color? color})
      : value = Text((text == null || text.trim().isEmpty) ? '—' : text,
            style: TextStyle(fontSize: 14, color: color ?? AppColors.ink));

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(label, style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
          ),
          Expanded(child: value),
        ],
      ),
    );
  }
}

/// A big mono number over a small label, for herd counts.
class StatCell extends StatelessWidget {
  const StatCell(this.value, this.label, {super.key, this.color});

  final String value;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style: TextStyle(
                  fontFamily: kMono, fontSize: 20, fontWeight: FontWeight.w500, color: color ?? AppColors.ink)),
          const SizedBox(height: 2),
          Text(label.toUpperCase(), style: AppText.eyebrow.copyWith(fontSize: 10.5, letterSpacing: 1.4)),
        ],
      ),
    );
  }
}

/// The 8 age bands as a row of small cells: "0–1 · 12", label over count.
class BandGrid extends StatelessWidget {
  const BandGrid(this.cells, {super.key});

  final List<(String label, String value)> cells;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      // Eight across when there's room, four across otherwise.
      final perRow = c.maxWidth >= 520 ? 8 : 4;
      const gap = 6.0;
      final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (label, value) in cells)
            Container(
              width: w,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(8)),
              child: Column(
                children: [
                  Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                  Text(value,
                      style: const TextStyle(fontFamily: kMono, fontSize: 16, fontWeight: FontWeight.w500)),
                ],
              ),
            ),
        ],
      );
    });
  }
}

/// 12.0 → "12", 5.5 → "5.5": how the phone prints entered figures.
String fmtNum(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

// ───────────────────────────── herd bits ─────────────────────────────────

/// The visit page's population ladder, shared with the farmer page's
/// Latest herd so both read the same (moved here 4 Dec).
///
/// Eight horizontal bars drawn with boxes (no chart package needed).
/// Each bar is scaled to the biggest band on this visit, on a pale track
/// so a short bar still reads against the full width.
class AgeLadder extends StatelessWidget {
  const AgeLadder(this.bands, {super.key});

  final List<(String label, int count)> bands;

  @override
  Widget build(BuildContext context) {
    final top = bands.fold<int>(0, (m, b) => b.$2 > m ? b.$2 : m);
    return Column(
      children: [
        for (final (label, count) in bands)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(
                width: 64,
                child: Text('$label mo', style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
              ),
              Expanded(
                child: Container(
                  height: 20,
                  decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(4)),
                  alignment: Alignment.centerLeft,
                  // A zero leaves just the track: the slot reads as "0",
                  // not as missing (the number on the right says so too).
                  child: top == 0 || count == 0
                      ? null
                      : FractionallySizedBox(
                          widthFactor: count / top,
                          heightFactor: 1,
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.redDark,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                ),
              ),
              SizedBox(
                width: 52,
                child: Text(
                  '$count',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: kMono,
                    fontSize: 13,
                    color: count == 0 ? AppColors.faint : AppColors.ink,
                  ),
                ),
              ),
            ]),
          ),
      ],
    );
  }
}

/// One breeding-stock figure: label on the left, number on the right.
class StockRow extends StatelessWidget {
  const StockRow(this.label, this.count, {super.key});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        Expanded(
          child: Text(label.toUpperCase(), style: AppText.eyebrow.copyWith(fontSize: 11, letterSpacing: 1.4)),
        ),
        Text('$count', style: const TextStyle(fontFamily: kMono, fontSize: 20, fontWeight: FontWeight.w500)),
      ]),
    );
  }
}