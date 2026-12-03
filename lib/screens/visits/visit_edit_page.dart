import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/visit_template.dart';
import '../../core/models/visit.dart';
import '../../core/utils/formatters.dart';
import '../../data/visit_edit.dart';
import '../../data/visit_facts.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/score_text.dart';
import '../shell/top_bar.dart';

/// Admins: correct a visit (step 10, 3 Dec). Every answer the phone
/// collects, laid out by section like the visit page, with the score
/// worked out live with the phone's own rules (the copied template), and
/// saved with the new score in the same write.
///
/// Opened from the visit page's "Edit visit": /visits/<id>/edit, or
/// /farmers/<fid>/visits/<id>/edit. Loads the visit ONCE (not live): a
/// form that changed under the admin's cursor would lose their work.
class VisitEditPage extends StatefulWidget {
  const VisitEditPage({super.key, required this.visitId, this.fromFarmerId});

  final String visitId;
  final String? fromFarmerId;

  @override
  State<VisitEditPage> createState() => _VisitEditPageState();
}

class _VisitEditPageState extends State<VisitEditPage> {
  late final Future<Visit?> _load = FirebaseFirestore.instance
      .collection('visits')
      .doc(widget.visitId)
      .get()
      .then((d) => d.exists ? Visit.fromDoc(d) : null);

  String get _visitPath => widget.fromFarmerId != null
      ? '/farmers/${widget.fromFarmerId}/visits/${widget.visitId}'
      : '/visits/${widget.visitId}';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Visit?>(
      future: _load,
      builder: (context, snap) {
        Widget bare(Widget body) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DetailTopBar(title: 'Edit visit', fallback: _visitPath),
              Expanded(child: body),
            ]);
        if (snap.hasError) {
          return bare(Center(child: Text("Couldn't load this visit: ${snap.error}", style: const TextStyle(color: AppColors.alert))));
        }
        if (snap.connectionState != ConnectionState.done) return bare(const Center(child: CircularProgressIndicator()));
        final v = snap.data;
        if (v == null) return bare(const Center(child: Text('This visit no longer exists.')));
        return _Editor(visit: v, visitPath: _visitPath);
      },
    );
  }
}

class _Editor extends StatefulWidget {
  const _Editor({required this.visit, required this.visitPath});
  final Visit visit;
  final String visitPath;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  Visit get v => widget.visit;

  late DateTime _date = v.visitDate;

  /// Each section's answers being edited: a copy of what's stored.
  late final Map<VisitSection, Map<String, dynamic>> _answers = {
    for (final s in _editable) s: Map<String, dynamic>.of(v.section(s) ?? const {}),
  };

  /// Text boxes (numbers and remarks), by "section.key".
  final _text = <String, TextEditingController>{};

  late final List<TextEditingController> _recs = [
    for (var i = 0; i < 5; i++)
      TextEditingController(text: i < v.recommendations.length ? v.recommendations[i] : ''),
  ];

  bool _saving = false;
  String? _error;

  /// Legacy visits only ever had a herd count: no sections to show.
  List<VisitSection> get _editable => v.isLegacy
      ? const [VisitSection.population]
      : [for (final s in VisitSection.values) if (s != VisitSection.closeOut) s];

  @override
  void dispose() {
    for (final c in [..._text.values, ..._recs]) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrl(VisitSection s, String key) => _text.putIfAbsent('${s.key}.$key', () {
        final val = _answers[s]![key];
        return TextEditingController(text: val == null ? '' : (val is num && val == val.roundToDouble() ? '${val.round()}' : '$val'));
      });

  /// A number box's text into the answers: blank or unreadable = absent
  /// (the phone's rule: a blank figure is skipped, not zero).
  void _setNumber(VisitSection s, String key, String text, {bool decimals = false, num? max}) {
    final t = text.trim();
    final n = t.isEmpty ? null : (decimals ? double.tryParse(t) : int.tryParse(t));
    setState(() {
      if (n == null || n < 0 || (max != null && n > max)) {
        _answers[s]!.remove(key);
      } else {
        _answers[s]![key] = n;
      }
    });
  }

  void _setRemark(VisitSection s, String text) => setState(() => _answers[s]!['remark'] = text);

  /// Tap the chosen answer again to clear it (the phone's undo).
  void _setChoice(VisitSection s, String key, Object value) => setState(() {
        if (_answers[s]![key] == value) {
          _answers[s]!.remove(key);
        } else {
          _answers[s]![key] = value;
        }
      });

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await VisitEdits.save(
        before: v,
        visitDate: _date,
        sections: _answers,
        recommendations: [for (final c in _recs) c.text],
        by: Session.instance.user?.fullName ?? 'an admin',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Visit saved.')));
      context.canPop() ? context.pop() : context.go(widget.visitPath);
    } catch (e) {
      if (mounted) setState(() => _error = "Couldn't save: $e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final after = VisitEdits.preview(v, _answers);
    final before = v.score;
    final now = after.score;
    final scored = !v.isDraft && !v.isLegacy;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DetailTopBar(
        title: 'Edit visit · ${v.farmerName}',
        subtitle: [Formatters.date(v.visitDate), if (v.eoName.isNotEmpty) v.eoName].join(' · '),
        fallback: widget.visitPath,
        backTooltip: 'Back without saving',
        actions: [
          OutlinedButton(
            onPressed: _saving ? null : () => context.canPop() ? context.pop() : context.go(widget.visitPath),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.green, minimumSize: const Size(96, 42)),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Save changes'),
          ),
        ],
      ),
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 1000;
          final cards = [
            if (!v.isLegacy) ...[
              _production(),
              _checklist(VisitTemplates.biosecurity),
              _checklist(VisitTemplates.herdHealth),
              _checklist(VisitTemplates.records),
              _checklist(VisitTemplates.feeds),
              _breeding(),
              _checklist(VisitTemplates.housing),
              _recommendations(),
            ],
          ];
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 18, 28, 40),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _ScoreStrip(before: before, now: now, scored: scored, draft: v.isDraft),
              if (_error != null) ...[const SizedBox(height: 12), _ErrorBox(_error!)],
              const SizedBox(height: 16),
              _Card(
                title: 'Visit',
                child: Row(children: [
                  const Text('Visit date', style: TextStyle(fontSize: 14, color: AppColors.inkSoft)),
                  const SizedBox(width: 16),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) setState(() => _date = picked);
                    },
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(Formatters.date(_date)),
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(
                      'Farmer and EO can\'t change: the visit stays theirs.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.muted.withValues(alpha: 0.9)),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              _population(),
              for (var i = 0; i < cards.length; i += wide ? 2 : 1) ...[
                const SizedBox(height: 16),
                if (wide)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: cards[i]),
                    const SizedBox(width: 16),
                    Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox()),
                  ])
                else
                  cards[i],
              ],
            ]),
          );
        }),
      ),
    ]);
  }

  // ───────────────────────────── sections ────────────────────────────────

  Widget _population() {
    const s = VisitSection.population;
    Widget box((String, String) b) => SizedBox(
          width: 110,
          child: _NumberBox(
            label: b.$2,
            suffix: PopulationTemplate.bands.contains(b) ? 'mo' : null,
            controller: _ctrl(s, b.$1),
            onChanged: (t) => _setNumber(s, b.$1, t),
          ),
        );
    return _Card(
      title: 'Population',
      trailing: Text('${_totalPigs(s)} pigs', style: const TextStyle(fontFamily: kMono, fontSize: 14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const _Label('Growing pigs by age (months)'),
        Wrap(spacing: 10, runSpacing: 10, children: [for (final b in PopulationTemplate.bands) box(b)]),
        const SizedBox(height: 14),
        const _Label('Breeding stock'),
        Wrap(spacing: 10, runSpacing: 10, children: [for (final b in PopulationTemplate.stock) box(b)]),
        _remark(s),
      ]),
    );
  }

  /// Total pigs as typed now: bands + stock.
  int _totalPigs(VisitSection s) => PopulationTemplate.allKeys.fold<int>(0, (n, k) => n + ((_answers[s]![k] as num?)?.toInt() ?? 0));

  Widget _production() {
    const s = VisitSection.production;
    return _Card(
      title: 'Production',
      trailing: _SectionScore(ProductionTemplate.score(_answers[s], v.targets)),
      child: Column(children: [
        for (final k in ProductionTemplate.kpis)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(k.label, style: const TextStyle(fontSize: 13.5, color: AppColors.inkSoft)),
                  // The visit's OWN targets (copied when it started), so a
                  // correction is judged by the targets of its day.
                  if (k.hasTarget && v.targets[k.id] != null)
                    Text(
                      'target ${k.higherIsBetter ? '' : '≤ '}${_num(v.targets[k.id]!)} ${k.unit}',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.faint),
                    ),
                ]),
              ),
              SizedBox(
                width: 140,
                child: _NumberBox(
                  label: k.unit,
                  decimals: k.decimals,
                  controller: _ctrl(s, k.id),
                  onChanged: (t) => _setNumber(s, k.id, t, decimals: k.decimals, max: k.max),
                ),
              ),
            ]),
          ),
        _remark(s),
      ]),
    );
  }

  Widget _checklist(ChecklistTemplate t) {
    final s = t.section;
    final a = _answers[s]!;
    return _Card(
      title: s.label,
      trailing: _SectionScore(t.score(a)),
      child: Column(children: [
        for (final r in t.rows)
          _ChoiceRow(
            label: r.label,
            note: [if (r.hint != null) r.hint!, if (!r.scored) 'not scored'].join(' · '),
            options: t.optionsFor(r),
            value: a[r.id],
            onPick: (val) => _setChoice(s, r.id, val),
          ),
        _remark(s),
      ]),
    );
  }

  Widget _breeding() {
    const s = VisitSection.breeding;
    final a = _answers[s]!;
    final breed = a['breed'] as String?;
    return _Card(
      title: 'Breeding',
      trailing: _SectionScore(BreedingTemplate.score(a)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: BreedingTemplate.breeds.contains(breed) ? breed : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Breed', isDense: true),
              items: [
                for (final b in BreedingTemplate.breeds) DropdownMenuItem(value: b, child: Text(b)),
              ],
              onChanged: (b) => setState(() {
                if (b == null) return;
                a['breed'] = b;
                // Only meaningful with "Other" (the phone clears it too).
                if (b != 'Other') a.remove('breed_other');
              }),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 150,
            child: _NumberBox(
              label: 'Highest parity',
              controller: _ctrl(s, 'highest_parity'),
              onChanged: (t) => _setNumber(s, 'highest_parity', t),
            ),
          ),
        ]),
        if (breed == 'Other') ...[
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl(s, 'breed_other'),
            decoration: const InputDecoration(labelText: 'Which breed', isDense: true),
            onChanged: (t) => setState(() {
              if (t.trim().isEmpty) {
                a.remove('breed_other');
              } else {
                a['breed_other'] = t.trim();
              }
            }),
          ),
        ],
        const SizedBox(height: 6),
        for (final (id, label, isScored) in BreedingTemplate.yesNoRows)
          _ChoiceRow(
            label: label,
            note: isScored ? '' : 'not scored',
            options: [
              const AnswerOption(true, 'Yes', Tone.good),
              AnswerOption(false, 'No', isScored ? Tone.bad : Tone.warn),
            ],
            value: a[id],
            onPick: (val) => _setChoice(s, id, val),
          ),
        _remark(s),
      ]),
    );
  }

  Widget _recommendations() => _Card(
        title: 'Recommendations',
        child: Column(children: [
          for (final (i, c) in _recs.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextField(
                controller: c,
                maxLines: null,
                decoration: InputDecoration(labelText: '${i + 1}.', isDense: true),
              ),
            ),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('Up to 5. Empty boxes are left out.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        ]),
      );

  Widget _remark(VisitSection s) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: _ctrl(s, 'remark'),
          maxLines: null,
          decoration: const InputDecoration(labelText: 'Remark', isDense: true),
          onChanged: (t) => _setRemark(s, t),
        ),
      );

  static String _num(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';
}

// ───────────────────────────── bits ──────────────────────────────────────

/// "63%" in the score's colour (the visit page's bands).
Widget _pct(int? pct, {double size = 14, bool bold = false}) => Text(
      pct == null ? '—' : '$pct%',
      style: TextStyle(
        fontFamily: kMono,
        fontSize: size,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        color: ScoreText.colorFor(pct),
      ),
    );

/// "Score 63% (22/35) → 66% (23/35)", or why there's no score.
class _ScoreStrip extends StatelessWidget {
  const _ScoreStrip({required this.before, required this.now, required this.scored, required this.draft});
  final Score before;
  final Score now;
  final bool scored;
  final bool draft;

  @override
  Widget build(BuildContext context) {
    final same = before.good == now.good && before.of == now.of;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: !scored
          ? Text(
              draft
                  ? 'A draft: scored when the EO submits it, as on the phone.'
                  : 'An old-app visit: only the herd count was captured, so it has no score.',
              style: const TextStyle(fontSize: 14, color: AppColors.inkSoft),
            )
          : Row(children: [
              Text('VISIT SCORE', style: AppText.eyebrow.copyWith(fontSize: 10.5)),
              const SizedBox(width: 16),
              _pct(before.pct, size: 20),
              Text('  ($before)', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              if (!same) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Icon(Icons.arrow_forward, size: 18, color: AppColors.muted),
                ),
                _pct(now.pct, size: 20, bold: true),
                Text('  ($now)', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              ],
              const Spacer(),
              Text(
                same ? 'Unchanged so far' : 'Saved with the new score',
                style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
              ),
            ]),
    );
  }
}

class _SectionScore extends StatelessWidget {
  const _SectionScore(this.s);
  final Score s;

  @override
  Widget build(BuildContext context) => s.of == 0
      ? const Text('—', style: TextStyle(color: AppColors.faint))
      : _pct(s.pct, size: 14, bold: true);
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(title, style: AppText.cardTitle)),
            if (trailing != null) trailing!,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
      );
}

class _NumberBox extends StatelessWidget {
  const _NumberBox({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.decimals = false,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool decimals;
  final String? suffix;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(decimal: decimals),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(decimals ? r'[0-9.]' : r'[0-9]')),
          LengthLimitingTextInputFormatter(6),
        ],
        style: const TextStyle(fontFamily: kMono, fontSize: 14),
        decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true),
        onChanged: onChanged,
      );
}

/// A question with its answers as chips, coloured like the visit page.
/// Tap the chosen one again to clear it (leave the question blank).
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.options,
    required this.value,
    required this.onPick,
    this.note = '',
  });

  final String label;
  final String note;
  final List<AnswerOption> options;
  final Object? value;
  final ValueChanged<Object> onPick;

  static Color _fg(Tone t) => switch (t) {
        Tone.good => AppColors.green,
        Tone.warn => AppColors.amberText,
        Tone.bad => AppColors.alert,
      };
  static Color _bg(Tone t) => switch (t) {
        Tone.good => AppColors.greenTint,
        Tone.warn => AppColors.amberTint,
        Tone.bad => AppColors.alertTint,
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 13.5, color: AppColors.inkSoft)),
            if (note.isNotEmpty) Text(note, style: const TextStyle(fontSize: 11.5, color: AppColors.faint)),
          ]),
        ),
        Wrap(spacing: 6, children: [
          for (final o in options)
            ChoiceChip(
              label: Text(o.label),
              selected: value == o.value,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              selectedColor: _bg(o.tone),
              labelStyle: TextStyle(
                fontSize: 13,
                fontWeight: value == o.value ? FontWeight.w600 : FontWeight.w400,
                color: value == o.value ? _fg(o.tone) : AppColors.inkSoft,
              ),
              side: BorderSide(color: value == o.value ? _fg(o.tone).withValues(alpha: 0.5) : AppColors.inputBorder),
              onSelected: (_) => onPick(o.value),
            ),
        ]),
        // A blank question says so, in grey, like the visit page.
        SizedBox(
          width: 48,
          child: value == null
              ? const Text('Blank', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: AppColors.faint))
              : null,
        ),
      ]),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.alertTint,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.alertBorder),
        ),
        child: Text(text, style: const TextStyle(color: AppColors.alert, fontSize: 13)),
      );
}