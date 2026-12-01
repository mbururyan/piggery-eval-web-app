import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/visit_template.dart';
import '../../core/utils/formatters.dart';
import '../../data/overview_data.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/analytics_layout.dart';

/// Settings (step 11, 1 Dec; admins only): the figures the office tunes.
///
///  • settings/visits.weekly_target: visits per EO per week (Overview, EO
///    performance). The web's own setting; the phone doesn't read it.
///  • settings/visits.due_after_months: when a farm is "due" (phone's due
///    list and every "due" count here).
///  • settings/targets: the 8 production targets. The phone copies them
///    onto each new visit at start, so changing them never re-judges
///    visits already made.
///
/// Who changed what: `<key>_updated_at` / `_updated_by` next to each value
/// in settings/visits, and `updated_at` / `updated_by` in settings/targets.
/// Safe to add: the phone reads only the keys it knows (visit_service.dart
/// walks defaultTargets; due_visits.dart reads due_after_months).
///
/// Loaded once when the page opens (two reads), not live: a value changing
/// under an admin's cursor while they type would be worse than a stale
/// "last changed" line.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static final _settings = FirebaseFirestore.instance.collection('settings');

  late final Future<(Map<String, dynamic>, Map<String, dynamic>)> _load = _read();

  Future<(Map<String, dynamic>, Map<String, dynamic>)> _read() async {
    final docs = await Future.wait([_settings.doc('visits').get(), _settings.doc('targets').get()]);
    return (docs[0].data() ?? <String, dynamic>{}, docs[1].data() ?? <String, dynamic>{});
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(28),
            child: ErrorBox("Couldn't load the settings: ${snap.error}"),
          );
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final (visits, targets) = snap.data!;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 4, 28, 40),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeading('Visits', note: 'used by the phone app and every page here'),
                LayoutBuilder(builder: (context, c) {
                  final cards = [
                    _NumberCard(
                      field: 'weekly_target',
                      title: 'Weekly visit target per EO',
                      unit: 'visits a week (Mon–Sun)',
                      help: "The dotted target lines on Overview and EO performance. A period's "
                          'target is this × its days ÷ 7.',
                      doc: visits,
                      fallback: 25,
                      min: 1,
                      max: 100,
                    ),
                    _NumberCard(
                      field: 'due_after_months',
                      title: 'Due for a visit after',
                      unit: 'months since the last visit',
                      help: "The phone's due list and the \"due\" counts here. Phones pick up a "
                          'change the next time they start.',
                      doc: visits,
                      fallback: 4,
                      min: 1,
                      max: 24,
                    ),
                  ];
                  if (c.maxWidth < 760) {
                    return Column(children: [cards[0], const SizedBox(height: 14), cards[1]]);
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: 14),
                      Expanded(child: cards[1]),
                    ],
                  );
                }),
                const SectionHeading(
                  'Production targets',
                  note: 'new visits copy these when they start · visits already made keep theirs',
                ),
                _TargetsCard(doc: targets),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ───────────────────────────── shared bits ───────────────────────────────

/// "Last changed 27 Nov 2026 by Ryan Mburu", or "Never changed (default 4)".
String _lastChanged(Object? at, Object? by, {String? never}) {
  if (at is! Timestamp) return never ?? 'Never changed from the app';
  final who = (by is String && by.trim().isNotEmpty) ? ' by ${by.trim()}' : '';
  return 'Last changed ${Formatters.date(at.toDate())}$who';
}

String get _me => Session.instance.user?.fullName ?? 'an admin';

/// Discard + Save, with the "last changed" line on the left. Save stays
/// grey until something changed, and shows a spinner while it writes.
class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.note,
    required this.dirty,
    required this.saving,
    required this.onDiscard,
    required this.onSave,
    this.saveLabel = 'Save',
  });

  final String note;
  final bool dirty;
  final bool saving;
  final VoidCallback onDiscard;
  final VoidCallback onSave;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(
        child: Text(note, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.faint)),
      ),
      const SizedBox(width: 10),
      OutlinedButton(onPressed: dirty && !saving ? onDiscard : null, child: const Text('Discard')),
      const SizedBox(width: 8),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: AppColors.green),
        onPressed: dirty && !saving ? onSave : null,
        child: saving
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(saveLabel),
      ),
    ]);
  }
}

BoxDecoration get _cardBox => BoxDecoration(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.line),
    );

void _toast(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text),
    backgroundColor: error ? AppColors.alert : null,
  ));
}

// ───────────────────────────── one number (settings/visits) ──────────────

class _NumberCard extends StatefulWidget {
  const _NumberCard({
    required this.field,
    required this.title,
    required this.unit,
    required this.help,
    required this.doc,
    required this.fallback,
    required this.min,
    required this.max,
  });

  final String field;
  final String title;
  final String unit;
  final String help;
  final Map<String, dynamic> doc;

  /// The value the apps use when the field is missing (they agree on it).
  final int fallback;
  final int min;
  final int max;

  @override
  State<_NumberCard> createState() => _NumberCardState();
}

class _NumberCardState extends State<_NumberCard> {
  late int _saved = _current();
  late final _ctrl = TextEditingController(text: '$_saved');
  late String _note = _lastChanged(
    widget.doc['${widget.field}_updated_at'],
    widget.doc['${widget.field}_updated_by'],
    never: 'Never changed (default ${widget.fallback})',
  );
  bool _saving = false;
  String? _error;

  /// The same reading the apps do: missing or under 1 → the default.
  int _current() {
    final v = (widget.doc[widget.field] as num?)?.toInt();
    return (v == null || v < 1) ? widget.fallback : v;
  }

  bool get _dirty => _ctrl.text.trim() != '$_saved';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String? _check(String text) {
    final v = int.tryParse(text.trim());
    if (v == null) return 'Enter a whole number';
    if (v < widget.min || v > widget.max) return 'Between ${widget.min} and ${widget.max}';
    return null;
  }

  Future<void> _save() async {
    final error = _check(_ctrl.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final v = int.parse(_ctrl.text.trim());
    setState(() => _saving = true);
    try {
      // merge: the other card's field (same document) is left alone.
      await FirebaseFirestore.instance.collection('settings').doc('visits').set({
        widget.field: v,
        '${widget.field}_updated_at': FieldValue.serverTimestamp(),
        '${widget.field}_updated_by': _me,
      }, SetOptions(merge: true));
      // Overview and EO performance read this once at sign-in: refresh
      // them now so the target lines move without a reload.
      await OverviewData.instance.loadSettings();
      if (!mounted) return;
      setState(() {
        _saved = v;
        _note = 'Last changed ${Formatters.date(DateTime.now())} by $_me';
      });
      _toast(context, 'Saved: ${widget.title.toLowerCase()} is now $v.');
    } catch (e) {
      if (mounted) _toast(context, "Couldn't save: $e", error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      decoration: _cardBox,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title.toUpperCase(), style: AppText.eyebrow.copyWith(fontSize: 10.5)),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 96,
              child: TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                style: const TextStyle(fontFamily: kMono, fontSize: 22),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  errorText: _error,
                  errorMaxLines: 2,
                ),
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _dirty ? _save() : null,
              ),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(widget.unit, style: const TextStyle(fontSize: 14, color: AppColors.inkSoft)),
            ),
          ]),
          const SizedBox(height: 8),
          Text(widget.help, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4)),
          const SizedBox(height: 12),
          _SaveBar(
            note: _note,
            dirty: _dirty,
            saving: _saving,
            onDiscard: () => setState(() {
              _ctrl.text = '$_saved';
              _error = null;
            }),
            onSave: _save,
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── production targets ────────────────────────

class _TargetsCard extends StatefulWidget {
  const _TargetsCard({required this.doc});

  final Map<String, dynamic> doc;

  @override
  State<_TargetsCard> createState() => _TargetsCardState();
}

class _TargetsCardState extends State<_TargetsCard> {
  /// The 8 figures with a target, in the phone's order. Sales to FCL has
  /// none, so it isn't listed.
  static final _kpis = ProductionTemplate.kpis.where((k) => k.hasTarget).toList();

  /// What the apps use now: the stored value, or the paper form's number
  /// when the key is missing (the phone's own fallback).
  late Map<String, num> _saved = {
    for (final k in _kpis)
      k.id: widget.doc[k.id] is num ? widget.doc[k.id] as num : defaultTargets[k.id]!,
  };
  late final _ctrls = {for (final k in _kpis) k.id: TextEditingController(text: _show(_saved[k.id]!))};
  final _errors = <String, String>{};
  late String _note = _lastChanged(widget.doc['updated_at'], widget.doc['updated_by']);
  bool _saving = false;

  /// 13 not 13.0; 2.5 stays 2.5.
  static String _show(num v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  List<String> get _changed => [
        for (final k in _kpis)
          if (num.tryParse(_ctrls[k.id]!.text.trim()) != _saved[k.id]) k.id,
      ];

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The same limits the phone's Production screen accepts.
  String? _check(Kpi k, String text) {
    final t = text.trim();
    if (t.isEmpty) return 'Needed';
    final v = k.decimals ? double.tryParse(t) : int.tryParse(t);
    if (v == null) return k.decimals ? 'A number' : 'A whole number';
    if (v < 0) return 'Not below 0';
    // A "higher is better" target of 0 would pass every farm.
    if (k.higherIsBetter && v == 0) return 'Above 0';
    final max = k.max ?? 1000;
    if (v > max) return 'At most ${_show(max)}';
    return null;
  }

  Future<void> _save() async {
    _errors.clear();
    final values = <String, num>{};
    for (final k in _kpis) {
      final text = _ctrls[k.id]!.text;
      final e = _check(k, text);
      if (e != null) {
        _errors[k.id] = e;
      } else {
        values[k.id] = num.parse(text.trim());
      }
    }
    if (_errors.isNotEmpty) {
      setState(() {}); // show the messages under the boxes
      return;
    }

    setState(() => _saving = true);
    try {
      // All 8 every time (merge, so nothing else in the document is
      // touched): the stored document always matches what's on screen.
      await FirebaseFirestore.instance.collection('settings').doc('targets').set({
        ...values,
        'updated_at': FieldValue.serverTimestamp(),
        'updated_by': _me,
      }, SetOptions(merge: true));
      if (!mounted) return;
      final n = _changed.length;
      setState(() {
        _saved = values;
        _note = 'Last changed ${Formatters.date(DateTime.now())} by $_me';
      });
      _toast(context, 'Saved $n target${n == 1 ? '' : 's'}. New visits use them from now on.');
    } catch (e) {
      if (mounted) _toast(context, "Couldn't save: $e", error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final changed = _changed;
    const head = TextStyle(fontFamily: kMono, fontSize: 11, letterSpacing: 1.2, color: AppColors.muted);

    Widget row(Kpi k) {
      final ctrl = _ctrls[k.id]!;
      final form = defaultTargets[k.id]!;
      final isChanged = changed.contains(k.id);
      final differsFromForm = num.tryParse(ctrl.text.trim()) != form;
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(k.label, style: const TextStyle(fontSize: 14)),
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(k.unit, style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(k.higherIsBetter ? 'Higher is better' : 'Lower is better',
                  style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
            ),
          ),
          SizedBox(
            width: 150,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 90,
                child: TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.numberWithOptions(decimal: k.decimals),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(k.decimals ? r'[0-9.]' : r'[0-9]')),
                    LengthLimitingTextInputFormatter(6),
                  ],
                  style: const TextStyle(fontFamily: kMono, fontSize: 14),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    // Amber while changed and not saved yet.
                    fillColor: isChanged ? AppColors.amberTint : null,
                    enabledBorder: isChanged
                        ? OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(color: AppColors.amberBorder),
                          )
                        : null,
                    errorText: _errors[k.id],
                  ),
                  onChanged: (_) => setState(() => _errors.remove(k.id)),
                ),
              ),
              if (isChanged)
                const Padding(
                  padding: EdgeInsets.only(left: 8, top: 10),
                  child: Text('changed', style: TextStyle(fontSize: 11, color: AppColors.amberText)),
                ),
            ]),
          ),
          SizedBox(
            width: 90,
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(_show(form), style: const TextStyle(fontFamily: kMono, fontSize: 13.5, color: AppColors.muted)),
            ),
          ),
          SizedBox(
            width: 130,
            child: differsFromForm
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() {
                        ctrl.text = _show(form);
                        _errors.remove(k.id);
                      }),
                      child: const Text('Use form value'),
                    ),
                  )
                : null,
          ),
        ]),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
      decoration: _cardBox,
      // The columns need about 760px; narrower, the table scrolls sideways
      // instead of squashing the inputs.
      child: LayoutBuilder(builder: (context, c) {
        final table = Column(children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: const [
              Expanded(flex: 5, child: Text('FIGURE', style: head)),
              Expanded(flex: 2, child: Text('UNIT', style: head)),
              Expanded(flex: 3, child: Text('BETTER WHEN', style: head)),
              SizedBox(width: 150, child: Text('TARGET', style: head)),
              SizedBox(width: 90, child: Text('PAPER FORM', style: head)),
              SizedBox(width: 130),
            ]),
          ),
          for (final k in _kpis) row(k),
        ]);
        return Column(children: [
          c.maxWidth >= 760
              ? table
              : SingleChildScrollView(scrollDirection: Axis.horizontal, child: SizedBox(width: 760, child: table)),
          const SizedBox(height: 12),
          _SaveBar(
            note: changed.isEmpty ? _note : '$_note · ${changed.length} unsaved change${changed.length == 1 ? '' : 's'}',
            dirty: changed.isNotEmpty,
            saving: _saving,
            saveLabel: 'Save targets',
            onDiscard: () => setState(() {
              for (final k in _kpis) {
                _ctrls[k.id]!.text = _show(_saved[k.id]!);
              }
              _errors.clear();
            }),
            onSave: _save,
          ),
        ]);
      }),
    );
  }
}