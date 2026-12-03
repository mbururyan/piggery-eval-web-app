import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/visit_template.dart';
import '../../core/models/farmer.dart';
import '../../core/models/visit.dart';
import '../../core/services/pdf_report.dart';
import '../../core/utils/formatters.dart';
import '../../data/visit_answers.dart';
import '../../data/visit_edit.dart';
import '../../data/visit_facts.dart';
import '../../export/download.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/detail_bits.dart';
import '../../widgets/score_text.dart';
import '../shell/top_bar.dart';

/// One visit, as a dashboard (layout B, chosen 27 Nov):
///   facts on one line → a strip of headline numbers → the herd as a bar
///   chart → every section as a card, two to a row → last visit's
///   recommendations and this visit's.
///
/// Blanks are shown, not hidden (27 Nov: Ryan wants the page to "snitch"
/// on the EO). A skipped section keeps its place as a grey "Not filled in"
/// card; a half-filled one shows its blank questions as "Blank" rows. The
/// EO's name is in the facts line only (once is enough, 27 Nov). All
/// in grey: a blank is a gap to follow up, not a bad farm, so it never
/// borrows the orange that means "failing".
///
/// Read-only. Correcting a visit comes in step 10.
/// Opened as /visits/<id> or /farmers/<fid>/visits/<id>, so Back returns
/// to wherever you came from.
///
/// Header (1 Dec, Ryan's pick 3 of 5): the page draws its own top bar,
/// back arrow + farmer + "Visit · date · EO" + PDF, in place of the
/// shell's "Visits" bar, the back link and the page title.
class VisitDetailPage extends StatefulWidget {
  const VisitDetailPage({super.key, required this.visitId, this.fromFarmerId});

  final String visitId;

  /// Set when opened from a farmer's page: the back link says so.
  final String? fromFarmerId;

  @override
  State<VisitDetailPage> createState() => _VisitDetailPageState();
}

class _VisitDetailPageState extends State<VisitDetailPage> {
  // Made once, not per rebuild: a new stream on every build would re-read
  // the document each time.
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _visit =
      FirebaseFirestore.instance.collection('visits').doc(widget.visitId).snapshots();

  Stream<DocumentSnapshot<Map<String, dynamic>>>? _farmer;
  String? _farmerId;

  /// The farmer's live record, only for the phone number (a visit doesn't
  /// store it). One document read.
  Stream<DocumentSnapshot<Map<String, dynamic>>> _farmerFor(String id) {
    if (_farmerId != id) {
      _farmerId = id;
      _farmer = FirebaseFirestore.instance.collection('farmers').doc(id).snapshots();
    }
    return _farmer!;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: _visit,
      builder: (context, snap) {
        if (snap.hasError) return _message("Couldn't load this visit: ${snap.error}");
        if (!snap.hasData) return _bare(const Center(child: CircularProgressIndicator()));
        if (!snap.data!.exists) return _message('This visit no longer exists.');
        final v = Visit.fromDoc(snap.data!);

        return StreamBuilder(
          stream: _farmerFor(v.farmerId),
          builder: (context, fs) {
            final farmer = (fs.data?.exists ?? false) ? Farmer.fromDoc(fs.data!) : null;
            return _page(context, v, farmer);
          },
        );
      },
    );
  }

  /// Where Back goes when there's no history (a pasted link, a new tab).
  String get _fallback => widget.fromFarmerId != null ? '/farmers/${widget.fromFarmerId}' : '/visits';

  /// Loading and errors still get the top bar: the shell has left its own
  /// out, and Back must always be there.
  Widget _bare(Widget body) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DetailTopBar(title: 'Visit', fallback: _fallback),
          Expanded(child: body),
        ],
      );

  Widget _message(String text) => _bare(Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SelectableText(text, style: const TextStyle(color: AppColors.alert, fontSize: 14)),
        ),
      ));

  Widget _page(BuildContext context, Visit v, Farmer? farmer) {
    final farmerPath = '/farmers/${v.farmerId}';

    // The card grid, in the form's order. Last visit's review only if the
    // EO marked any outcome; recommendations always (required to submit).
    final reviewed = v.lastRecsReview.where((r) => r.outcome != null).toList();
    final cards = <Widget>[
      if (!v.isLegacy)
        for (final s in gradedSections) _SectionCard(v, s),
      if (!v.isLegacy && reviewed.isNotEmpty) _ReviewCard(reviewed),
      if (!v.isLegacy) _RecsCard(v),
    ];

    final eo = v.eoName.trim();
    final top = DetailTopBar(
      title: v.farmerName.isEmpty ? 'Visit' : v.farmerName,
      subtitle: ['Visit · ${Formatters.date(v.visitDate)}', if (eo.isNotEmpty) eo].join(' · '),
      fallback: _fallback,
      backTooltip: widget.fromFarmerId != null ? 'Back to ${v.farmerName}' : 'Back to Visits',
      badges: [
        if (v.isLegacy) const Pill('Legacy', fg: AppColors.muted, bg: AppColors.white),
        if (v.isDraft) const Pill('Draft: not submitted yet', fg: AppColors.amberText, bg: AppColors.amberTint),
      ],
      // Admins only: EOs can't pull anything out of the web app (Ryan,
      // step 3). Their PDFs come from the phone.
      actions: [
        if (Session.instance.isAdmin) ...[
          // Correct any answer; the score is worked out again on save.
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
            onPressed: () => context.go('${GoRouterState.of(context).uri.path}/edit'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit visit'),
          ),
          _DeleteButton(v, after: _fallback),
          _PdfButton(v, phone: farmer?.mobile),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Outside the scroll view, like the shell's bar: it stays put.
        top,
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 900;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 18, 28, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _FactsLine(v, farmer, farmerPath: farmerPath),
                  const SizedBox(height: 12),
                  _KpiStrip(v, wide: wide),
                  const SizedBox(height: 16),
                  _PopulationCard(v),
                  const SizedBox(height: 16),
                  if (v.isLegacy)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(12)),
                      child: const Text(
                        'Imported from the old app / paper: only the herd count was captured, '
                        'so there are no answers to show and no score.',
                        style: TextStyle(fontSize: 14, color: AppColors.inkSoft),
                      ),
                    )
                  else
                    _Pairs(cards, wide: wide),
                ],
              ),
            );
          }),
        ),
      ],
    );
  }
}

// ───────────────────────────── header ────────────────────────────────────

/// Deletes the visit for good (Ryan, 3 Dec: permanent, no copy kept),
/// after a confirmation that says what goes with it. The farmer's summary
/// (last visit, herd, score) is worked out again by onVisitWritten from
/// the visits that are left. Then back to where the visit was opened from.
class _DeleteButton extends StatefulWidget {
  const _DeleteButton(this.v, {required this.after});
  final Visit v;
  final String after;

  @override
  State<_DeleteButton> createState() => _DeleteButtonState();
}

class _DeleteButtonState extends State<_DeleteButton> {
  bool _busy = false;

  Future<void> _confirm() async {
    final v = widget.v;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this visit for good?'),
        content: SizedBox(
          width: 440,
          child: Text(
            '${v.farmerName} · ${Formatters.date(v.visitDate)} · ${v.eoName}\n\n'
            'Its answers, score, herd count and recommendations are deleted and '
            "can't be brought back. The farmer's last-visit details are worked out "
            'again from their other visits, and the EO\'s counts drop by one.',
            style: const TextStyle(height: 1.45),
          ),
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
    // Taken BEFORE deleting: the live page rebuilds without this button
    // the moment the visit is gone, so its context can't be used after.
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await VisitEdits.delete(v.id);
      messenger.showSnackBar(const SnackBar(content: Text('Visit deleted.')));
      router.canPop() ? router.pop() : router.go(widget.after);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$e'.contains('permission-denied')
              ? "Couldn't delete: the database rules don't allow it yet (rules v6 not deployed)."
              : "Couldn't delete: $e"),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Delete this visit for good',
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.alert,
            side: const BorderSide(color: AppColors.alertBorder),
            minimumSize: const Size(42, 42),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: _busy ? null : _confirm,
          child: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.delete_outline, size: 20),
        ),
      );
}

/// Downloads the farmer's report: the PHONE's own builder, copied byte for
/// byte into lib/core/services (tool/check_core_sync.dart watches it), so
/// the office gets exactly the PDF the farmer got. Only the last step
/// differs: the phone shares it, the browser downloads it.
class _PdfButton extends StatefulWidget {
  const _PdfButton(this.v, {this.phone});

  final Visit v;
  final String? phone;

  @override
  State<_PdfButton> createState() => _PdfButtonState();
}

class _PdfButtonState extends State<_PdfButton> {
  bool _busy = false;

  Future<void> _download() async {
    setState(() => _busy = true);
    try {
      // First click takes a second or two: the fonts and lockup load once,
      // then PdfReport keeps them for the rest of the session.
      final bytes = await PdfReport.build(widget.v, phone: widget.phone);
      downloadBytes(bytes, PdfReport.filenameFor(widget.v), mime: 'application/pdf');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Couldn't make the PDF: $e")));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A draft isn't finished, so there's no report yet (as on the phone).
    final draft = widget.v.isDraft;
    return Tooltip(
      message: draft ? 'Drafts have no report until the EO submits' : "The farmer's report, as sent from the phone",
      child: FilledButton.icon(
        onPressed: draft || _busy ? null : _download,
        style: FilledButton.styleFrom(backgroundColor: AppColors.green, minimumSize: const Size(96, 44)),
        icon: _busy
            ? const SizedBox(
                width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.download, size: 18),
        label: Text(_busy ? 'Making PDF…' : 'Download PDF'),
      ),
    );
  }
}

/// Date, farmer, location, PF, phone, evaluator (the phone's and PDF's
/// order), then what only the office cares about: source, submitted,
/// edits. One wrapping line instead of a card: it's context, not content.
/// The farmer and visit facts as a grid (Ryan's pick of 7, 1 Dec): small
/// capital labels over values, the tiles' style. Five to a row on a wide
/// screen, so the farmer's details fill the first row and the visit's the
/// second; fewer per row as the window narrows, never ragged.
class _FactsLine extends StatelessWidget {
  const _FactsLine(this.v, this.farmer, {required this.farmerPath});

  final Visit v;
  final Farmer? farmer;
  final String farmerPath;

  @override
  Widget build(BuildContext context) {
    // As recorded on the day (copied onto the visit), not where the
    // farmer is now.
    final county = (v.county ?? '').trim();
    final sub = (v.subcounty ?? '').trim();
    final phone = farmer?.mobile ?? '';
    const value = TextStyle(fontSize: 14, color: AppColors.ink);
    const mono = TextStyle(fontFamily: kMono, fontSize: 14, color: AppColors.ink);
    const none = Text('—', style: TextStyle(fontSize: 14, color: AppColors.faint));

    final facts = <(String, Widget)>[
      // Row 1: the farmer.
      (
        'Farmer',
        InkWell(
          onTap: () => context.go(farmerPath),
          child: Text(v.farmerName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.red,
                decoration: TextDecoration.underline,
                decorationColor: AppColors.redBorder,
              )),
        ),
      ),
      (
        'PF',
        v.pfNumber == null
            ? const Text('NA', style: TextStyle(fontFamily: kMono, fontSize: 14, color: AppColors.alert))
            : SelectableText(v.pfNumber!, style: mono),
      ),
      ('Phone', phone.isEmpty ? none : SelectableText(phone, style: mono)),
      ('County', county.isEmpty ? none : Text(county, style: value)),
      ('Sub-county', sub.isEmpty ? none : Text(sub, style: value)),
      // Row 2: the visit.
      ('Evaluator', v.eoName.isEmpty ? none : Text(v.eoName, style: value)),
      ('Visit date', Text(Formatters.date(v.visitDate), style: value)),
      ('Source', Text(v.isLegacy ? 'Legacy import' : 'Phone app', style: value)),
      ('Submitted', v.submittedAt == null ? none : Text(Formatters.date(v.submittedAt), style: value)),
      (
        'Edited after submit',
        Text(
          v.editCount == 0 ? 'No' : '${v.editCount} ${v.editCount == 1 ? 'time' : 'times'}',
          style: value.copyWith(color: v.editCount == 0 ? AppColors.ink : AppColors.amberText),
        ),
      ),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: LayoutBuilder(builder: (context, c) {
        // 5 / 3 / 2 to a row; each cell an equal share of the width.
        final perRow = c.maxWidth >= 820 ? 5 : (c.maxWidth >= 480 ? 3 : 2);
        const gap = 18.0;
        // Half a pixel spare: exact widths can round over and push the
        // last cell of a row onto the next line.
        final w = (c.maxWidth - gap * (perRow - 1)) / perRow - 0.5;
        return Wrap(
          spacing: gap,
          runSpacing: 14,
          children: [
            for (final (label, child) in facts)
              SizedBox(
                width: w,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.eyebrow.copyWith(fontSize: 10.5)),
                    const SizedBox(height: 4),
                    child,
                  ],
                ),
              ),
          ],
        );
      }),
    );
  }
}

// ───────────────────────────── headline numbers ──────────────────────────

class _KpiStrip extends StatelessWidget {
  const _KpiStrip(this.v, {required this.wide});

  final Visit v;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final tiles = v.isLegacy ? _legacyTiles() : _tiles();
    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, t) in tiles.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: t),
          ],
        ],
      );
    }
    // Narrow window: three to a row.
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth - 20) / 3;
      return Wrap(spacing: 10, runSpacing: 10, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
    });
  }

  List<Widget> _tiles() {
    final sc = v.score;
    final pct = v.scorePct;
    final rating = Rating.of(pct);
    final colour = ScoreText.colorFor(pct);

    // Counted on the seven graded sections (data/visit_answers.dart), the
    // same numbers the Excel export carries.
    final (answered, total) = v.questionCount;
    final blank = total - answered;
    final skipped = v.skippedSections.length;
    final filled = gradedSections.length - skipped;

    return [
      _Tile('VISIT SCORE', pct == null ? '—' : '$pct%', colour: colour, caption: sc.of == 0 ? null : '$sc good'),
      _Tile('RATING', rating?.label ?? '—', colour: colour),
      _Tile('ANSWERED', '$answered of $total', caption: blank == 0 ? 'none blank' : '$blank blank'),
      _Tile('SECTIONS FILLED', '$filled of ${gradedSections.length}',
          caption: skipped == 0 ? 'none skipped' : '$skipped skipped'),
      _Tile('TOTAL PIGS', '${v.totalPigs ?? '—'}', caption: v.sows == null ? null : '${v.sows} sows'),
      _Tile('RECOMMENDATIONS', '${v.recommendations.length}'),
    ];
  }

  List<Widget> _legacyTiles() => [
        const _Tile('VISIT SCORE', '—', colour: AppColors.faint),
        const _Tile('RATING', '—', colour: AppColors.faint),
        const _Tile('ANSWERED', '—', colour: AppColors.faint),
        const _Tile('SECTIONS FILLED', 'Herd only', colour: AppColors.faint),
        _Tile('TOTAL PIGS', '${v.totalPigs ?? '—'}', caption: v.sows == null ? null : '${v.sows} sows'),
        const _Tile('RECOMMENDATIONS', '—', colour: AppColors.faint),
      ];
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.colour = AppColors.ink, this.caption});

  final String label;
  final String value;
  final Color colour;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.eyebrow.copyWith(fontSize: 10.5)),
          const SizedBox(height: 6),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: kMono, fontSize: 22, fontWeight: FontWeight.w500, color: colour)),
          // Always a caption line (blank if none) so the tiles stay level.
          const SizedBox(height: 2),
          Text(caption ?? ' ', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }
}

// ───────────────────────────── population ────────────────────────────────

/// The "age ladder" (Ryan's pick of 10, 1 Dec): growing pigs as
/// horizontal bars, youngest at the top, light to dark red as they age;
/// sows, gilts and boars in a panel on the right.
class _PopulationCard extends StatelessWidget {
  const _PopulationCard(this.v);

  final Visit v;

  @override
  Widget build(BuildContext context) {
    final d = v.section(VisitSection.population) ?? const <String, dynamic>{};
    int n(String k) => (d[k] as num?)?.toInt() ?? 0;
    final remark = (d['remark'] as String?)?.trim() ?? '';
    final (blank, _) = v.blanksIn(VisitSection.population);

    return _TopCard(
      strip: AppColors.inputBorder,
      title: 'Population',
      trailing: Text('${v.totalPigs ?? 0} pigs', style: const TextStyle(fontFamily: kMono, fontSize: 15)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Only on drafts and odd old visits: submitted ones always
          // have a full Population (it's required).
          if (blank.isNotEmpty && !v.isLegacy)
            _BlankNote(v, blank, PopulationTemplate.allKeys.length, names: true),
          LayoutBuilder(builder: (context, c) {
            final ladder = _AgeLadder([for (final (key, label) in PopulationTemplate.bands) (label, n(key))]);
            final stock = [for (final (key, label) in PopulationTemplate.stock) _StockRow(label, n(key))];
            if (c.maxWidth < 700) {
              // Narrow: the stock side by side under the ladder.
              return Column(children: [
                ladder,
                const SizedBox(height: 14),
                Row(children: [
                  for (final (i, r) in stock.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: r),
                  ],
                ]),
              ]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: ladder),
                const SizedBox(width: 28),
                SizedBox(
                  width: 240,
                  child: Column(children: [
                    for (final (i, r) in stock.indexed) ...[
                      if (i > 0) const SizedBox(height: 8),
                      r,
                    ],
                  ]),
                ),
              ],
            );
          }),
          if (remark.isNotEmpty) _Remark(remark),
        ],
      ),
    );
  }
}

/// Eight horizontal bars drawn with boxes (no chart package needed).
/// Each bar is scaled to the biggest band on this visit, on a pale track
/// so a short bar still reads against the full width.
class _AgeLadder extends StatelessWidget {
  const _AgeLadder(this.bands);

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
class _StockRow extends StatelessWidget {
  const _StockRow(this.label, this.count);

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

// ───────────────────────────── section cards ─────────────────────────────

/// One section. Three looks:
///  • filled: strip and score in the score's colour, every answer;
///  • part-filled: every question in order, unanswered ones as grey
///    "Blank" rows, plus a grey note counting them and naming the EO;
///  • skipped: a slim grey card naming the EO who left it empty.
class _SectionCard extends StatelessWidget {
  const _SectionCard(this.v, this.s);

  final Visit v;
  final VisitSection s;

  @override
  Widget build(BuildContext context) {
    final (blank, total) = v.blanksIn(s);

    if (v.stateOf(s) == SectionState.notStarted) {
      return _TopCard(
        strip: AppColors.line,
        title: s.label,
        titleColour: AppColors.faint,
        background: AppColors.inputFill,
        trailing: const Text('—', style: TextStyle(fontFamily: kMono, fontSize: 15, color: AppColors.faint)),
        child: Text(
          v.isDraft ? 'Not filled in yet' : 'Not filled in',
          style: const TextStyle(fontSize: 13.5, color: AppColors.muted),
        ),
      );
    }

    final d = v.section(s) ?? const <String, dynamic>{};
    final sc = v.scoreOf(s);
    final scored = sc != null && sc.of > 0;
    // sc! is safe: `scored` already checked it isn't null (a bool held in
    // a variable doesn't let Dart see that by itself).
    final colour = scored ? toneColors(sc!.tone).$1 : AppColors.inputBorder;
    final remark = (d['remark'] as String?)?.trim() ?? '';

    return _TopCard(
      strip: colour,
      title: s.label,
      trailing: Text(scored ? '$sc' : '',
          style: TextStyle(fontFamily: kMono, fontSize: 15, fontWeight: FontWeight.w600, color: colour)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (blank.isNotEmpty) _BlankNote(v, blank, total),
          ...switch (s) {
            VisitSection.production => _production(d),
            VisitSection.breeding => _breeding(d),
            _ => _checklist(VisitTemplates.checklistFor(s)!, d),
          },
          if (remark.isNotEmpty) _Remark(remark),
        ],
      ),
    );
  }

  // EVERY question, in the form's order, blanks included as "Blank"
  // (27 Nov, Ryan): the office sees exactly where the EO stopped, and the
  // card reads like the paper form. Skipped sections stay slim instead.
  List<Widget> _checklist(ChecklistTemplate t, Map<String, dynamic> d) => [
        for (final r in t.rows)
          if (t.optionFor(r, d[r.id]) case final o?)
            _Answer(r.label, o.label, toneColors(o.tone).$1)
          else
            _Answer.blank(r.label),
      ];

  List<Widget> _production(Map<String, dynamic> d) => [
        for (final k in ProductionTemplate.kpis)
          if (d[k.id] is num)
            _Answer(
              k.label,
              '${fmtNum(d[k.id] as num)} ${k.unit}',
              // Met its target: green; missed: orange; no target: ink.
              switch (k.meets(d[k.id] as num?, v.targets[k.id])) {
                true => AppColors.green,
                false => AppColors.alert,
                null => AppColors.ink,
              },
              note: _targetNote(k),
            )
          else
            // The target still shows on a blank: it says what the EO
            // should have asked about.
            _Answer.blank(k.label, note: _targetNote(k)),
      ];

  /// "target 13" / "target ≤ 5": the visit's OWN target (copied when it
  /// started), not today's setting. Null for figures with no target.
  String? _targetNote(Kpi k) => !k.hasTarget || v.targets[k.id] == null
      ? null
      : 'target ${k.higherIsBetter ? '' : '≤ '}${fmtNum(v.targets[k.id]!)}';

  List<Widget> _breeding(Map<String, dynamic> d) {
    final breed = d['breed'] as String?;
    final other = (d['breed_other'] as String?)?.trim() ?? '';
    // Same test as visit_answers.dart: "Other" with no name typed is blank.
    final breedBlank = breed == null || breed.isEmpty || (breed == 'Other' && other.isEmpty);
    return [
      breedBlank
          ? _Answer.blank('Breed')
          : _Answer('Breed', breed == 'Other' ? other : breed, AppColors.ink),
      d['highest_parity'] is num
          ? _Answer('Highest parity', '${d['highest_parity']}', AppColors.ink)
          : _Answer.blank('Highest parity'),
      for (final (id, label, scored) in BreedingTemplate.yesNoRows)
        if (d[id] is bool)
          _Answer(
            label,
            d[id] == true ? 'Yes' : 'No',
            // An unscored practice (synchronisation, AI) answered No is
            // amber, not orange: it isn't a failing (phone's rule).
            d[id] == true ? AppColors.green : (scored ? AppColors.alert : AppColors.amberText),
          )
        else
          _Answer.blank(label),
    ];
  }
}

/// "2 of 5 answered · 3 left blank". Grey on purpose
/// (see the page comment). Section cards show the blank questions as rows,
/// so the note only counts them; Population has no rows, so there it
/// [names] them: "… : Sows, 0–1 months".
class _BlankNote extends StatelessWidget {
  const _BlankNote(this.v, this.blank, this.total, {this.names = false});

  final Visit v;
  final List<String> blank;
  final int total;
  final bool names;

  @override
  Widget build(BuildContext context) {
    final by = v.isDraft ? 'not filled in yet' : 'left blank';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(8)),
      child: Text.rich(
        TextSpan(
          style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4),
          children: [
            TextSpan(text: '${total - blank.length} of $total answered · ${blank.length} $by'),
            if (names) ...[
              const TextSpan(text: ': '),
              TextSpan(text: blank.join(', '), style: const TextStyle(color: AppColors.inkSoft)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Remark extends StatelessWidget {
  const _Remark(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(10)),
        child: Text('“$text”',
            style: const TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic, color: AppColors.inkSoft)),
      );
}

/// "Question ......... Answer" with the answer in its colour.
class _Answer extends StatelessWidget {
  const _Answer(this.label, this.answer, this.colour, {this.note}) : isBlank = false;

  /// An unanswered question: "Blank" in light grey, not bold, so it reads
  /// as empty rather than as an answer.
  const _Answer.blank(this.label, {this.note})
      : answer = 'Blank',
        colour = AppColors.faint,
        isBlank = true;

  final String label;
  final String answer;
  final Color colour;
  final String? note;
  final bool isBlank;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      // The target sits under the question ("Average born alive /
      // target 13"), not between question and answer, so the answers line
      // up on the right whether a row has a target or not (Ryan, 1 Dec).
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 13.5, color: AppColors.inkSoft)),
                if (note != null) ...[
                  const SizedBox(height: 1),
                  Text(note!, style: const TextStyle(fontSize: 11.5, color: AppColors.faint)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(answer,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isBlank ? FontWeight.w400 : FontWeight.w600,
                color: colour,
              )),
        ],
      ),
    );
  }
}

// ───────────────────────────── recommendations ───────────────────────────

class _ReviewCard extends StatelessWidget {
  const _ReviewCard(this.reviewed);

  final List<RecReview> reviewed;

  static const _outcomes = {
    'done': ('Done', Tone.good),
    'partly': ('Partly', Tone.warn),
    'not_done': ('Not done', Tone.bad),
  };

  @override
  Widget build(BuildContext context) {
    return _TopCard(
      title: "Last visit's recommendations",
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in reviewed)
            if (_outcomes[r.outcome] case final o?) _Answer(r.text, o.$1, toneColors(o.$2).$1),
        ],
      ),
    );
  }
}

class _RecsCard extends StatelessWidget {
  const _RecsCard(this.v);

  final Visit v;

  @override
  Widget build(BuildContext context) {
    return _TopCard(
      title: 'Recommendations',
      child: v.recommendations.isEmpty
          ? Text(v.isDraft ? 'None yet' : 'None this visit',
              style: const TextStyle(fontSize: 14, color: AppColors.muted))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, r) in v.recommendations.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('${i + 1}. $r', style: const TextStyle(fontSize: 14, height: 1.4)),
                  ),
              ],
            ),
    );
  }
}

// ───────────────────────────── layout bits ───────────────────────────────

/// Cards two to a row, each row as tall as its own taller card and both
/// cards top-aligned: a skipped section's grey card stays short instead of
/// stretching to match a long neighbour. One column on a narrow window.
class _Pairs extends StatelessWidget {
  const _Pairs(this.cards, {required this.wide});

  final List<Widget> cards;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in cards.indexed) ...[if (i > 0) const SizedBox(height: 14), c],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards[i]),
              const SizedBox(width: 16),
              // An odd card out leaves the right half empty, not stretched.
              Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox()),
            ],
          ),
        ],
      ],
    );
  }
}

/// A white card with an optional coloured TOP edge (the layout-B look).
/// Local to this page: the farmer page's DetailCard keeps its left strip.
class _TopCard extends StatelessWidget {
  const _TopCard({
    required this.title,
    required this.child,
    this.trailing,
    this.strip,
    this.titleColour = AppColors.ink,
    this.background = AppColors.white,
  });

  final String title;
  final Widget child;
  final Widget? trailing;
  final Color? strip;
  final Color titleColour;
  final Color background;

  @override
  Widget build(BuildContext context) {
    // Same trick as DetailCard: a one-sided border can't carry a radius,
    // so the outer box rounds and clips, the inner one draws the strip.
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.line)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Container(
          decoration: BoxDecoration(
            color: background,
            border: strip == null ? null : Border(top: BorderSide(color: strip!, width: 4)),
          ),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(child: Text(title, style: AppText.cardTitle.copyWith(fontSize: 17, color: titleColour))),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: 10),
              child,
            ],
          ),
        ),
      ),
    );
  }
}