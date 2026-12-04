import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/visit_template.dart';
import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../data/overview_data.dart';
import '../../data/projection_data.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/detail_bits.dart';
import '../../widgets/filters_panel.dart';

/// Pieces shared by the Projections hub and its screens (4 Dec wireframe).

/// The projections for the farmers the filters leave in (EO, county,
/// sub-county; dates don't apply: it's always each farm's latest count).
/// Worked out in the browser from the farmers already loaded, so opening
/// any Projections screen costs no reads.
ProjectionData projectionsNow() => ProjectionData.compute(
      DataStore.instance.farmers.where(Filters.instance.farmer).toList(),
      now: DateTime.now(),
      dueMonths: OverviewData.instance.dueMonths,
    );

/// What the Projections screens rebuild on.
Listenable get projectionsListenable =>
    Listenable.merge([DataStore.instance, Filters.instance, OverviewData.instance]);

const _mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _monthLong = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String monShort(DateTime m) => _mon[m.month - 1];
String monLong(DateTime m) => _monthLong[m.month - 1];

/// The three count-age shades, darkest = most recent. Same order as
/// [CountAge].
const ageColours = [AppColors.redDark, Color(0xFFD9737F), Color(0xFFF1D3D8)];

String ageLabel(CountAge a, int dueMonths) => switch (a) {
      CountAge.recent => 'counted this month or last',
      // Follows the Settings limit, so the legend never contradicts it.
      CountAge.earlier => dueMonths > 3 ? 'counted 2–${dueMonths - 1} months ago' : 'counted earlier',
      CountAge.due => 'counted $dueMonths+ months ago · due for a visit',
    };

/// Header of a Projections screen: "← Projections", the screen's title,
/// then Filters and the screen's own buttons on the right. The shell's top
/// bar above still says "Projections" and the filter scope line.
class ProjHeader extends StatelessWidget {
  const ProjHeader({super.key, required this.title, required this.subtitle, this.actions = const []});

  final String title;
  final String subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const BackLink(label: 'Projections', fallback: '/projections'),
      const SizedBox(height: 4),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
            Text(subtitle, style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
          ]),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const FiltersButton(),
            for (final a in actions) ...[const SizedBox(width: 10), a],
          ]),
        ],
      ),
      const SizedBox(height: 16),
    ]);
  }
}

/// White card used across the screens.
class ProjCard extends StatelessWidget {
  const ProjCard({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(22, 18, 22, 18)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: child,
      );
}

/// Outlined red "Open →": the hub cards' call to press (4 Dec). Fills red
/// on hover so it reads as a button, not a label.
class OpenButton extends StatefulWidget {
  const OpenButton({super.key, required this.onTap, this.label = 'Open', this.enabled = true});

  final VoidCallback onTap;
  final String label;
  final bool enabled;

  @override
  State<OpenButton> createState() => _OpenButtonState();
}

class _OpenButtonState extends State<OpenButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.enabled;
    final fill = on && _hover;
    return MouseRegion(
      cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: on ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: fill ? AppColors.red : AppColors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? AppColors.red : AppColors.inputBorder, width: 1.5),
          ),
          child: Text(
            on ? '${widget.label} →' : widget.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: fill ? AppColors.white : (on ? AppColors.red : AppColors.faint),
            ),
          ),
        ),
      ),
    );
  }
}

/// The five months as stacked bars, each split by how old the counts are
/// (idea 3). Plain boxes rather than fl_chart: the bars need to be
/// clickable and carry their total on top, which boxes do in a few lines.
class MonthBars extends StatelessWidget {
  const MonthBars(this.data, {super.key, this.selected, this.onSelect, this.height = 200});

  final ProjectionData data;

  /// Highlighted month; the others fade. Null = none (the hub).
  final int? selected;
  final ValueChanged<int>? onSelect;
  final double height;

  @override
  Widget build(BuildContext context) {
    final totals = data.totals;
    final top = totals.fold<int>(1, (m, v) => v > m ? v : m);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: height + 26,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < totals.length; i++)
            Expanded(
              child: MouseRegion(
                cursor: onSelect == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onSelect == null ? null : () => onSelect!(i),
                  child: Opacity(
                    opacity: selected == null || selected == i ? 1 : 0.35,
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Text(fmtInt(totals[i]),
                          style: const TextStyle(fontFamily: kMono, fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      FractionallySizedBox(
                        widthFactor: 0.62,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                            border: selected == i ? Border.all(color: AppColors.red, width: 1.5) : null,
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            // Oldest counts on top, newest at the base, as
                            // in the wireframe: the solid part is the part
                            // to trust most.
                            for (final a in CountAge.values.reversed)
                              Container(
                                height: data.byAge[a.index][i] / top * height,
                                color: ageColours[a.index],
                              ),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
      const Divider(height: 1, color: AppColors.line),
      const SizedBox(height: 6),
      Row(children: [
        for (var i = 0; i < totals.length; i++)
          Expanded(
            child: Text(
              i == 0 ? '${monShort(data.months[i])} · this month' : monShort(data.months[i]),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.inkSoft,
                fontWeight: selected == i ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 18, runSpacing: 6, children: [
        for (final a in CountAge.values)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(color: ageColours[a.index], borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 6),
            Text(ageLabel(a, data.dueMonths), style: const TextStyle(fontSize: 12, color: AppColors.inkSoft)),
          ]),
      ]),
    ]);
  }
}

/// Which farms the projection can see (idea 7): counted, of them due for
/// a visit, and the ones it can't see at all, so "not counted" is never
/// read as "no pigs".
class CoverageLine extends StatelessWidget {
  const CoverageLine(this.data, {super.key});

  final ProjectionData data;

  @override
  Widget build(BuildContext context) {
    final fresh = data.counted - data.dueFarms;
    const mono = TextStyle(fontFamily: kMono, fontWeight: FontWeight.w600, color: AppColors.ink);
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.only(top: 12),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF0ECE7)))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text.rich(
          TextSpan(style: const TextStyle(fontSize: 13, color: AppColors.muted), children: [
            TextSpan(text: fmtInt(data.counted), style: mono),
            const TextSpan(text: ' farms counted', style: TextStyle(color: AppColors.ink)),
            const TextSpan(text: ' · of them '),
            TextSpan(text: fmtInt(data.dueFarms), style: mono.copyWith(color: AppColors.amberText)),
            TextSpan(text: ' counted ${data.dueMonths}+ months ago (due for a visit)'),
          ]),
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            height: 10,
            child: Row(children: [
              if (fresh > 0) Expanded(flex: fresh, child: Container(color: AppColors.redDark)),
              if (data.dueFarms > 0) Expanded(flex: data.dueFarms, child: Container(color: AppColors.amberBorder)),
              if (data.uncounted > 0) Expanded(flex: data.uncounted, child: Container(color: AppColors.line)),
            ]),
          ),
        ),
        const SizedBox(height: 7),
        Text.rich(
          TextSpan(style: const TextStyle(fontSize: 12.5, color: AppColors.muted), children: [
            TextSpan(text: fmtInt(data.uncounted), style: mono),
            const TextSpan(
                text: ' farms not in projections — never visited, or their last visit has no age bands. '
                    'Not counted doesn\'t mean no pigs.'),
          ]),
        ),
      ]),
    );
  }
}

/// The By EO / By location table (4 Dec): no cell fills, roomy, light
/// column lines, like a tidy Excel sheet. The NUMBERS carry the colour,
/// by quarter of the biggest month cell in the table.
class PlainProjTable extends StatelessWidget {
  const PlainProjTable({
    super.key,
    required this.data,
    required this.rows,
    required this.label,
    required this.all,
    this.onOpen,
  });

  final ProjectionData data;
  final List<ProjRow> rows;
  final String label;

  /// The bottom line: every group, not just the rows shown (top 20).
  final ProjRow all;
  final ValueChanged<ProjRow>? onOpen;

  static const _soft = Color(0xFFD2555F);

  @override
  Widget build(BuildContext context) {
    final top = rows.fold<int>(1, (m, r) => r.perMonth.fold(m, (a, v) => v > a ? v : a));
    TextStyle numStyle(int v) {
      final q = v / top;
      if (v == 0 || q <= 0.25) return const TextStyle(fontFamily: kMono, color: AppColors.faint);
      if (q > 0.75) return const TextStyle(fontFamily: kMono, color: AppColors.redDark, fontWeight: FontWeight.w700);
      if (q > 0.5) return const TextStyle(fontFamily: kMono, color: _soft, fontWeight: FontWeight.w600);
      return const TextStyle(fontFamily: kMono, color: AppColors.ink);
    }

    const head = TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w600, color: AppColors.muted);
    const mono = TextStyle(fontFamily: kMono);
    Widget cell(Widget child, {bool right = true}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child),
        );

    final months = data.months;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 900),
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: {
              0: const FlexColumnWidth(2.2),
              for (var i = 1; i <= months.length; i++) i: const FlexColumnWidth(1),
              months.length + 1: const FlexColumnWidth(1.3),
              months.length + 2: const FlexColumnWidth(0.9),
              months.length + 3: const FlexColumnWidth(1.4),
            },
            border: const TableBorder(
              horizontalInside: BorderSide(color: Color(0xFFEFEBE6)),
              verticalInside: BorderSide(color: Color(0xFFF3F0EC)),
            ),
            children: [
              TableRow(
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFCFC8C0), width: 1.5))),
                children: [
                  cell(Text(label.toUpperCase(), style: head), right: false),
                  for (final m in months) cell(Text(monShort(m).toUpperCase(), style: head)),
                  cell(const Text('5-MONTH TOTAL', style: head)),
                  cell(const Text('FARMS', style: head)),
                  cell(const Tooltip(
                    message: 'Share of the pigs that come from farms due for a visit',
                    child: Text('FROM OLDER COUNTS', style: head),
                  )),
                ],
              ),
              for (final r in rows)
                TableRow(children: [
                  cell(
                    onOpen == null
                        ? Text(r.label)
                        : InkWell(
                            onTap: () => onOpen!(r),
                            child: Text(r.label,
                                style: const TextStyle(decoration: TextDecoration.underline, decorationColor: AppColors.faint)),
                          ),
                    right: false,
                  ),
                  for (final v in r.perMonth) cell(Text(fmtInt(v), style: numStyle(v))),
                  cell(Text(fmtInt(r.total), style: mono.copyWith(fontWeight: FontWeight.w700))),
                  cell(Text(fmtInt(r.farms), style: mono)),
                  cell(_SharePill(r.dueShare)),
                ]),
              TableRow(
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.ink, width: 1.5))),
                children: [
                  cell(Text(all.label, style: const TextStyle(fontWeight: FontWeight.w700)), right: false),
                  for (final v in all.perMonth) cell(Text(fmtInt(v), style: mono.copyWith(fontWeight: FontWeight.w700))),
                  cell(Text(fmtInt(all.total), style: mono.copyWith(fontWeight: FontWeight.w700))),
                  cell(Text(fmtInt(all.farms), style: mono.copyWith(fontWeight: FontWeight.w700))),
                  cell(_SharePill(all.dueShare)),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 16, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final (s, t) in [
          (numStyle(top), 'top quarter'),
          (numStyle((top * 0.6).round()), 'upper'),
          (numStyle((top * 0.4).round()), 'lower'),
          (numStyle(0), 'bottom quarter'),
        ])
          Text.rich(TextSpan(children: [
            TextSpan(text: '0,000 ', style: s.copyWith(fontSize: 12)),
            TextSpan(text: t, style: const TextStyle(fontSize: 12, color: AppColors.inkSoft)),
          ])),
        const Text('· shades compare the month cells across the table',
            style: TextStyle(fontSize: 12, color: AppColors.muted)),
      ]),
    ]);
  }
}

/// "18%": amber from 25 %, the rows whose numbers lean most on farms due
/// for a visit.
class _SharePill extends StatelessWidget {
  const _SharePill(this.pct);

  final int pct;

  @override
  Widget build(BuildContext context) {
    final warn = pct >= 25;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: warn ? AppColors.amberTint : AppColors.page,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: warn ? AppColors.amberBorder : AppColors.line),
      ),
      child: Text('$pct%', style: TextStyle(fontSize: 11.5, color: warn ? AppColors.amberText : AppColors.inkSoft)),
    );
  }
}

/// One farm's path (idea 10): its latest count band by band, and the
/// month each band lands in. Opened from any farmer on the Projections
/// screens.
Future<void> showFarmPathDialog(BuildContext context, ProjectionData data, ProjFarm pf) {
  final f = pf.farmer;
  final s = f.summary!;
  final bands = PopulationTemplate.bands;
  final counts = [for (final (key, _) in bands) s.bands[key] ?? 0];
  final growing = counts.fold(0, (a, b) => a + b);
  var after = 0;
  for (var n = 0; n < bands.length; n++) {
    if (data.slotOf(pf, n) == data.months.length) after += counts[n];
  }
  final first = data.months.first, last = data.months.last;

  String readyText(int n) {
    final m = data.readyMonth(pf, n);
    final name = m.year == DateTime.now().year ? monLong(m) : '${monLong(m)} ${m.year}';
    return switch (data.slotOf(pf, n)) {
      -1 => '$name — before this page',
      final i when i == data.months.length => '$name — after this page',
      _ => name,
    };
  }

  Widget pill(String t, {bool red = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: red ? AppColors.redTint : AppColors.page,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: red ? AppColors.redBorder : AppColors.line),
        ),
        child: Text(t, style: TextStyle(fontSize: 12, color: red ? AppColors.redDark : AppColors.inkSoft)),
      );

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.white,
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 12, 0),
      title: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              [
                if (!f.location.isEmpty) f.location.short,
                'counted ${Formatters.date(s.lastVisitDate)}${s.lastEoName == null ? '' : ' by ${s.lastEoName}'}',
              ].join(' · '),
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ]),
        ),
        IconButton(onPressed: () => Navigator.of(ctx).pop(), icon: const Icon(Icons.close, size: 20)),
      ]),
      content: SizedBox(
        width: 560,
        // Column in a scroll view, not a ListView: AlertDialog measures its
        // content, and a ListView can't be measured (the error we hit in
        // the PF dialog).
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 8, runSpacing: 6, children: [
              pill('${fmtInt(growing)} growing pigs'),
              pill('${fmtInt(pf.total)} in ${monShort(first)}–${monShort(last)}', red: true),
              pill('${fmtInt(after)} after ${monLong(last)}'),
              if (pf.isDue) pill('due for a visit'),
            ]),
            const SizedBox(height: 12),
            Table(
              columnWidths: const {0: FlexColumnWidth(1.2), 1: FlexColumnWidth(0.8), 2: FlexColumnWidth(2.4)},
              border: const TableBorder(horizontalInside: BorderSide(color: Color(0xFFF0ECE7))),
              children: [
                TableRow(
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
                  children: [
                    _dlgCell(Text('BAND ON ${Formatters.date(s.lastVisitDate).toUpperCase()}', style: _dlgHead)),
                    _dlgCell(const Text('PIGS', style: _dlgHead), right: true),
                    _dlgCell(const Text('READY IN', style: _dlgHead)),
                  ],
                ),
                // Oldest band first: the order the months run in.
                for (var n = bands.length - 1; n >= 0; n--)
                  TableRow(children: [
                    _dlgCell(Text('${bands[n].$2} mo')),
                    _dlgCell(
                      Text('${counts[n]}',
                          style: TextStyle(fontFamily: kMono, color: counts[n] == 0 ? AppColors.faint : AppColors.ink)),
                      right: true,
                    ),
                    _dlgCell(Text(
                      readyText(n),
                      style: TextStyle(
                        fontWeight: (data.slotOf(pf, n) >= 0 && data.slotOf(pf, n) < data.months.length && counts[n] > 0)
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: (data.slotOf(pf, n) < 0 || data.slotOf(pf, n) == data.months.length)
                            ? AppColors.muted
                            : AppColors.ink,
                      ),
                    )),
                  ]),
              ],
            ),
          ]),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () {
            Navigator.of(ctx).pop();
            context.go('/farmers/${f.id}');
          },
          child: const Text('Open farmer page →'),
        ),
      ],
    ),
  );
}

const _dlgHead = TextStyle(fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w600, color: AppColors.muted);

Widget _dlgCell(Widget child, {bool right = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Align(alignment: right ? Alignment.centerRight : Alignment.centerLeft, child: child),
    );