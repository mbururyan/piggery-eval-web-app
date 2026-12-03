import 'package:flutter/material.dart';

import '../../core/models/farmer.dart';
import '../../data/data_store.dart';
import '../../data/farmer_delete.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';

/// Delete a farmer (admins). With visits, the admin chooses: merge them
/// into the real farmer, or delete everything. Returns a line for the
/// snack bar when done, or null when cancelled.
Future<String?> showFarmerDeleteDialog(BuildContext context, Farmer farmer) => showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FarmerDeleteDialog(farmer),
    );

enum _Way { merge, everything }

class _FarmerDeleteDialog extends StatefulWidget {
  const _FarmerDeleteDialog(this.f);
  final Farmer f;

  @override
  State<_FarmerDeleteDialog> createState() => _FarmerDeleteDialogState();
}

class _FarmerDeleteDialogState extends State<_FarmerDeleteDialog> {
  late final Future<int> _count = FarmerDelete.visitCount(widget.f.id);
  final _search = TextEditingController();
  _Way _way = _Way.merge;
  Farmer? _into;
  bool _sure = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Likely "real" farmers: same phone, same ID, or the same name. Shown
  /// first, so merging a duplicate is usually one click.
  List<Farmer> get _likely {
    final f = widget.f;
    final name = f.name.trim().toLowerCase();
    return [
      for (final x in DataStore.instance.farmers)
        if (x.id != f.id &&
            ((f.mobile.isNotEmpty && x.mobile == f.mobile) ||
                (f.idNumber != null && x.idNumber == f.idNumber) ||
                x.name.trim().toLowerCase() == name))
          x,
    ].take(5).toList();
  }

  List<Farmer> get _found {
    final q = _search.text.trim();
    if (q.length < 2) return const [];
    return [
      for (final x in DataStore.instance.farmers)
        if (x.id != widget.f.id && x.matches(q)) x,
    ].take(8).toList();
  }

  Future<void> _go(int visits) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final f = widget.f;
    try {
      if (visits == 0 || _way == _Way.everything) {
        await FarmerDelete.deleteEverything(f);
        if (mounted) {
          Navigator.pop(
              context,
              visits == 0
                  ? 'Deleted ${f.name}.'
                  : 'Deleted ${f.name} and ${fmtInt(visits)} ${visits == 1 ? 'visit' : 'visits'}.');
        }
      } else {
        final into = _into!;
        await FarmerDelete.mergeInto(f, into, by: Session.instance.user?.fullName ?? 'an admin');
        if (mounted) {
          Navigator.pop(context,
              'Moved ${fmtInt(visits)} ${visits == 1 ? 'visit' : 'visits'} to ${into.name} and deleted ${f.name}.');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e'.contains('permission-denied')
            ? "Couldn't delete: the database rules don't allow it yet (rules v7 not published)."
            : "Couldn't finish: $e. Nothing is lost: run it again to complete it.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _farmerTile(Farmer x) {
    final picked = _into?.id == x.id;
    return InkWell(
      onTap: () => setState(() => _into = x),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: picked ? AppColors.greenTint : AppColors.page,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: picked ? AppColors.green : AppColors.line),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(x.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              Text(
                [
                  x.pfNumber ?? 'no PF',
                  if (x.mobile.isNotEmpty) x.mobile,
                  if (!x.location.isEmpty) x.location.short,
                  '${x.summary?.visitCount ?? 0} visits',
                  x.assignedEoName,
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ]),
          ),
          if (picked) const Icon(Icons.check_circle, color: AppColors.green, size: 20),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    return FutureBuilder<int>(
      future: _count,
      builder: (context, snap) {
        if (!snap.hasData && !snap.hasError) {
          return const AlertDialog(content: SizedBox(height: 80, child: Center(child: CircularProgressIndicator())));
        }
        if (snap.hasError) {
          return AlertDialog(
            content: Text("Couldn't count their visits: ${snap.error}"),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
          );
        }
        final n = snap.data!;
        final likely = _likely;
        final found = _found;

        final canGo = !_busy &&
            (n == 0 || (_way == _Way.merge ? _into != null : _sure));
        final label = n == 0
            ? 'Delete farmer'
            : (_way == _Way.merge ? 'Merge and delete' : 'Delete everything');

        return AlertDialog(
          title: Text('Delete ${f.name}?'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                  [
                    f.pfNumber ?? 'No PF',
                    if (f.mobile.isNotEmpty) f.mobile,
                    if (!f.location.isEmpty) f.location.short,
                    'with ${f.assignedEoName}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 13, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                if (n == 0)
                  Text(
                    'No visits on record. The farmer is deleted for good'
                    '${f.pfNumber != null ? ' and ${f.pfNumber} becomes free for another farmer' : ''}.',
                    style: const TextStyle(height: 1.45),
                  )
                else ...[
                  Text('${fmtInt(n)} ${n == 1 ? 'visit points' : 'visits point'} at this farmer. What should happen to them?',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  RadioGroup<_Way>(
                    groupValue: _way,
                    onChanged: (w) => setState(() => _way = w ?? _way),
                    child: const Column(children: [
                      RadioListTile(
                        value: _Way.merge,
                        contentPadding: EdgeInsets.zero,
                        title: Text('Merge into the real farmer'),
                        subtitle: Text('For a duplicate: the visits move across, nothing is lost.'),
                      ),
                      RadioListTile(
                        value: _Way.everything,
                        contentPadding: EdgeInsets.zero,
                        title: Text('Delete the farmer and all their visits'),
                        subtitle: Text('For test farms. Gone for good.'),
                      ),
                    ]),
                  ),
                  if (_way == _Way.merge) ...[
                    if (likely.isNotEmpty) ...[
                      const Text('Looks like the same farmer', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                      const SizedBox(height: 6),
                      for (final x in likely) _farmerTile(x),
                      const SizedBox(height: 6),
                    ],
                    TextField(
                      controller: _search,
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search, size: 18),
                        hintText: 'Or search name, PF, phone or ID',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 8),
                    for (final x in found)
                      if (!likely.any((l) => l.id == x.id)) _farmerTile(x),
                    if (_into != null && f.pfNumber != null && _into!.pfNumber == null)
                      Text('${f.pfNumber} moves to ${_into!.name} too (they have no PF).',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.inkSoft)),
                  ] else
                    CheckboxListTile(
                      value: _sure,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: (v) => setState(() => _sure = v ?? false),
                      title: Text("I understand ${fmtInt(n)} ${n == 1 ? 'visit is' : 'visits are'} deleted too, for good."),
                    ),
                ],
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.alertTint,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.alertBorder),
                    ),
                    child: Text(_error!, style: const TextStyle(color: AppColors.alert, fontSize: 13)),
                  ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: n > 0 && _way == _Way.merge ? AppColors.green : AppColors.alert,
              ),
              onPressed: canGo ? () => _go(n) : null,
              child: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(label),
            ),
          ],
        );
      },
    );
  }
}