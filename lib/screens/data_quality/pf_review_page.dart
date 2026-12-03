import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/farmer.dart';
import '../../core/utils/formatters.dart';
import '../../data/data_quality.dart';
import '../../data/data_store.dart';
import '../../data/farmer_edit.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/app_table.dart';
import '../farmers/farmer_delete_dialog.dart';
import '../shell/top_bar.dart';
import 'pf_excel_dialog.dart';

/// Data quality → PF review (admins, 3 Dec). Three tabs that don't overlap
/// (see DataQuality): clashes side by side, PFs the server refused as the
/// wrong format, and every farmer still waiting for a PF, each with a
/// "Give PF" box checked against every farmer as you type. Plus "Give PFs
/// from Excel" for a batch, with a dry run first.
///
/// Live: a PF given here (or by the Cloud Function, or on a phone) takes
/// the farmer off the list by itself.
class PfReviewPage extends StatefulWidget {
  const PfReviewPage({super.key});

  @override
  State<PfReviewPage> createState() => _PfReviewPageState();
}

enum _Tab { clashes, wrong, waiting }

class _PfReviewPageState extends State<PfReviewPage> {
  _Tab? _tab;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DataStore.instance,
      builder: (context, _) {
        final store = DataStore.instance;
        final q = DataQuality.compute(store.farmers, store.pfClashes);
        // Opens on the first tab with something in it.
        final tab = _tab ??
            (q.clashes.isNotEmpty ? _Tab.clashes : (q.wrongFormat.isNotEmpty ? _Tab.wrong : _Tab.waiting));

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DetailTopBar(
            title: 'PF review',
            subtitle: '${fmtInt(q.pfCount)} farmers without a PF',
            fallback: '/data-quality',
            backTooltip: 'Back to Data quality',
            actions: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                onPressed: () async {
                  final done = await showPfExcelDialog(context, [...q.wrongFormat, ...q.waiting, ...q.clashes]);
                  if (done != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
                  }
                },
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Give PFs from Excel'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 14, 28, 10),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final (t, label, n) in [
                (_Tab.clashes, 'Clashes', q.clashes.length),
                (_Tab.wrong, 'Wrong format', q.wrongFormat.length),
                (_Tab.waiting, 'Waiting for a PF', q.waiting.length),
              ])
                ChoiceChip(
                  label: Text('$label · ${fmtInt(n)}'),
                  selected: tab == t,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _tab = t),
                ),
              if (tab != _Tab.clashes) ...[
                const SizedBox(width: 10),
                SizedBox(
                  width: 280,
                  child: TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search, size: 18),
                      hintText: 'Name, phone or ID',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ]),
          ),
          Expanded(
            child: switch (tab) {
              _Tab.clashes => _Clashes(q.clashes),
              _Tab.wrong => _QueueTable(
                  _filter(q.wrongFormat),
                  note: "The EO's PF wasn't \"PF\" + 5 digits, so the server didn't use it. Give the right one.",
                ),
              _Tab.waiting => _QueueTable(
                  _filter(q.waiting),
                  note: 'Registered without a PF, or imported without one. Newest first.',
                ),
            },
          ),
        ]);
      },
    );
  }

  List<Farmer> _filter(List<Farmer> rows) {
    final t = _search.text.trim();
    return t.isEmpty ? rows : rows.where((f) => f.matches(t)).toList();
  }
}

// ───────────────────────────── clashes ───────────────────────────────────

class _Clashes extends StatelessWidget {
  const _Clashes(this.farmers);
  final List<Farmer> farmers;

  @override
  Widget build(BuildContext context) {
    if (farmers.isEmpty) {
      return const _Empty('No PF clashes. When an EO reports a PF another farmer holds, it shows here.');
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 32),
      children: [for (final f in farmers) _ClashCard(f)],
    );
  }
}

class _ClashCard extends StatefulWidget {
  const _ClashCard(this.reporter);
  final Farmer reporter;

  @override
  State<_ClashCard> createState() => _ClashCardState();
}

class _ClashCardState extends State<_ClashCard> {
  bool _busy = false;

  String get _me => Session.instance.user?.fullName ?? 'an admin';

  Future<void> _run(Future<void> Function() action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reporter;
    final clash = DataStore.instance.pfClashes[r.id]!;
    final holder = DataStore.instance.farmerById(clash.heldBy);
    final samePhone = holder != null && holder.mobile.isNotEmpty && holder.mobile == r.mobile;

    Widget side(Farmer? f, {required bool isHolder}) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(10)),
            child: f == null
                ? const Text('Held by a farmer who is no longer in the list.', style: TextStyle(color: AppColors.muted))
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      InkWell(
                        onTap: () => context.go('/farmers/${f.id}'),
                        child: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.red)),
                      ),
                      Text(
                        isHolder ? '${clash.pf} ✓ holds it' : 'reported ${clash.pf}',
                        style: TextStyle(
                          fontFamily: kMono,
                          fontSize: 12.5,
                          color: isHolder ? AppColors.green : AppColors.alert,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (f.mobile.isNotEmpty) f.mobile,
                        if (!f.location.isEmpty) f.location.short,
                        '${f.summary?.visitCount ?? 0} visits',
                        f.assignedEoName,
                        'registered ${Formatters.date(f.registeredAt)}',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                    ),
                  ]),
          ),
        );

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.alertBorder),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          side(holder, isHolder: true),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 18),
            child: Text('vs', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.alert)),
          ),
          side(r, isHolder: false),
        ]),
        const SizedBox(height: 12),
        if (_busy)
          const LinearProgressIndicator()
        else
          Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (holder != null)
              OutlinedButton(
                // The holder keeps it; the reporter goes back to waiting.
                onPressed: () => _run(() => FarmerEdits.dismissClash(r, by: _me),
                    '${holder.name} keeps ${clash.pf}. ${r.name} is waiting for a PF.'),
                child: Text('${holder.name.split(' ').first} keeps it'),
              ),
            if (holder != null)
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                onPressed: () => _run(() => FarmerEdits.movePf(holder, r, clash.pf, by: _me),
                    '${clash.pf} moved to ${r.name}. ${holder.name} is waiting for a PF.'),
                child: Text('Give it to ${r.name.split(' ').first}'),
              ),
            const Text('or', style: TextStyle(color: AppColors.muted)),
            SizedBox(width: 280, child: GivePfBox(r, compact: false)),
            // Same phone on both: most likely one farmer registered twice.
            if (samePhone)
              TextButton.icon(
                onPressed: () => showFarmerDeleteDialog(context, r),
                icon: const Icon(Icons.merge, size: 18),
                label: const Text('Same phone: merge?'),
              ),
          ]),
      ]),
    );
  }
}

// ───────────────────────────── queue tables ──────────────────────────────

class _QueueTable extends StatelessWidget {
  const _QueueTable(this.rows, {required this.note});
  final List<Farmer> rows;
  final String note;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: AppColors.faint);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(note, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: AppTable<Farmer>(
              rows: rows,
              emptyText: 'Nobody here.',
              columns: [
                TableColumn(
                  label: 'Farmer',
                  width: 220,
                  grow: true,
                  sortKey: (f) => f.name.toLowerCase(),
                  cell: (f) => InkWell(
                    onTap: () => context.go('/farmers/${f.id}'),
                    child: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
                TableColumn(
                  label: 'Phone',
                  width: 130,
                  sortKey: (f) => f.mobile,
                  cell: (f) => Text(f.mobile.isEmpty ? '—' : f.mobile, style: const TextStyle(fontFamily: kMono)),
                ),
                TableColumn(
                  label: 'ID No.',
                  width: 120,
                  sortKey: (f) => f.idNumber,
                  cell: (f) => f.idNumber == null
                      ? const Text('—', style: muted)
                      : Text(f.idNumber!, style: const TextStyle(fontFamily: kMono)),
                ),
                TableColumn(
                  label: 'Location',
                  width: 170,
                  sortKey: (f) => f.location.isEmpty ? null : f.location.short.toLowerCase(),
                  cell: (f) => f.location.isEmpty ? const Text('—', style: muted) : Text(f.location.short),
                ),
                TableColumn(
                  label: 'EO',
                  width: 150,
                  sortKey: (f) => f.assignedEoName.toLowerCase(),
                  cell: (f) => Text(f.assignedEoUid.isEmpty ? 'Unassigned' : f.assignedEoName,
                      style: f.assignedEoUid.isEmpty ? muted : null),
                ),
                TableColumn(
                  label: 'Registered',
                  width: 120,
                  sortKey: (f) => f.registeredAt,
                  cell: (f) => Text(Formatters.date(f.registeredAt)),
                ),
                TableColumn(
                  label: 'Give PF',
                  width: 270,
                  cell: (f) => GivePfBox(f, key: ValueKey(f.id)),
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 10, 28, 0),
        child: Align(
          alignment: Alignment.topLeft,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.greenTint,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.greenBorder),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.check_circle, color: AppColors.green),
              const SizedBox(width: 10),
              Flexible(child: Text(text, style: const TextStyle(color: AppColors.green))),
            ]),
          ),
        ),
      );
}

// ───────────────────────────── the Give PF box ───────────────────────────

/// Type a PF: checked against every farmer half a second after typing
/// stops ("✓ free" / "taken by …" / "PF + 5 digits"), then Give. Asks the
/// server, never the cache, and checks again on Give: the database
/// refuses a PF someone holds anyway.
class GivePfBox extends StatefulWidget {
  const GivePfBox(this.farmer, {super.key, this.compact = true});
  final Farmer farmer;

  /// In a 36-px table row: smaller box, no helper line.
  final bool compact;

  @override
  State<GivePfBox> createState() => _GivePfBoxState();
}

enum _Check { none, checking, free, taken, bad, error }

class _GivePfBoxState extends State<GivePfBox> {
  final _ctrl = TextEditingController();
  Timer? _wait;
  _Check _check = _Check.none;
  String? _takenBy;
  bool _busy = false;

  @override
  void dispose() {
    _wait?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  String? get _pf => FarmerEdits.normalizePf(_ctrl.text);

  void _changed(String _) {
    _wait?.cancel();
    final pf = _pf;
    if (pf == null) {
      setState(() => _check = _Check.none);
      return;
    }
    if (!FarmerEdits.isValidPf(pf)) {
      setState(() => _check = _Check.bad);
      return;
    }
    setState(() => _check = _Check.checking);
    _wait = Timer(const Duration(milliseconds: 500), () => _lookUp(pf));
  }

  Future<void> _lookUp(String pf) async {
    try {
      final holder = await FarmerEdits.pfHeldBy(pf, exceptFarmerId: widget.farmer.id);
      if (!mounted || _pf != pf) return; // typed on since
      setState(() {
        _takenBy = holder;
        _check = holder == null ? _Check.free : _Check.taken;
      });
    } catch (_) {
      if (mounted) setState(() => _check = _Check.error);
    }
  }

  Future<void> _give() async {
    final pf = _pf;
    if (pf == null || _check != _Check.free) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await FarmerEdits.givePf(widget.farmer, pf, by: Session.instance.user?.fullName ?? 'an admin');
      messenger.showSnackBar(SnackBar(content: Text('$pf given to ${widget.farmer.name}.')));
    } catch (e) {
      // Most likely taken in the second since the check.
      messenger.showSnackBar(SnackBar(content: Text("Couldn't give $pf: it may have just been taken. ($e)")));
      if (mounted) _changed(_ctrl.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (String text, Color colour) = switch (_check) {
      _Check.none => ('', AppColors.muted),
      _Check.checking => ('checking…', AppColors.muted),
      _Check.free => ('✓ free', AppColors.green),
      _Check.taken => ('taken: ${_takenBy ?? ''}', AppColors.alert),
      _Check.bad => ('PF + 5 digits', AppColors.amberText),
      _Check.error => ("couldn't check", AppColors.alert),
    };
    return Row(children: [
      SizedBox(
        width: 96,
        height: widget.compact ? 28 : 38,
        child: TextField(
          controller: _ctrl,
          style: const TextStyle(fontFamily: kMono, fontSize: 13),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[pPfF0-9 ]')),
            LengthLimitingTextInputFormatter(9),
          ],
          decoration: InputDecoration(
            isDense: true,
            hintText: 'PF_____',
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: widget.compact ? 6 : 10),
          ),
          onChanged: _changed,
          onSubmitted: (_) => _give(),
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colour, fontWeight: FontWeight.w600)),
      ),
      const SizedBox(width: 6),
      SizedBox(
        height: widget.compact ? 28 : 36,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.green,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            visualDensity: VisualDensity.compact,
          ),
          onPressed: _check == _Check.free && !_busy ? _give : null,
          child: _busy
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Text('Give'),
        ),
      ),
    ]);
  }
}