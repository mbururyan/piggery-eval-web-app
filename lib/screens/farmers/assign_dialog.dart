import 'package:flutter/material.dart';

import '../../core/models/farmer.dart';
import '../../data/data_store.dart';
import '../../data/farmer_assign.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';

/// "Assign to EO" for the ticked farmers. Returns a line for the snack
/// bar when something moved, or null when cancelled.
Future<String?> showAssignDialog(BuildContext context, List<Farmer> farmers) => showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AssignDialog(farmers),
    );

/// The "Unassigned" choice in the picker (never a real uid).
const _none = '__none__';

class _AssignDialog extends StatefulWidget {
  const _AssignDialog(this.farmers);
  final List<Farmer> farmers;

  @override
  State<_AssignDialog> createState() => _AssignDialogState();
}

class _AssignDialogState extends State<_AssignDialog> {
  String? _to; // an EO uid, _none, or null (not picked yet)
  bool _busy = false;
  int _done = 0;
  int _total = 0;
  String? _error;

  String get _toName =>
      _to == _none ? 'Unassigned' : (DataStore.instance.eoName(_to!) ?? 'that EO');

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final moved = await FarmerAssign.assign(
        widget.farmers,
        eoUid: _to == _none ? null : _to,
        eoName: _toName,
        by: Session.instance.user?.fullName ?? 'an admin',
        onProgress: (d, t) {
          if (mounted) {
            setState(() {
              _done = d;
              _total = t;
            });
          }
        },
      );
      if (!mounted) return;
      Navigator.pop(
        context,
        moved == 0
            ? 'Nothing to move: they were already with $_toName.'
            : 'Moved ${fmtInt(moved)} ${moved == 1 ? 'farmer' : 'farmers'} to $_toName.',
      );
    } on AssignError catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.farmers.length;

    // Who has them now, biggest group first: "Unassigned 3,200 · Mary 290".
    final now = <String, int>{};
    for (final f in widget.farmers) {
      final who = f.assignedEoUid.isEmpty ? 'Unassigned' : f.assignedEoName;
      now[who] = (now[who] ?? 0) + 1;
    }
    final groups = now.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    final target = _to == null ? null : (_to == _none ? '' : _to!);
    final already = target == null ? 0 : widget.farmers.where((f) => f.assignedEoUid == target).length;
    final moving = n - already;

    // Active EOs only: you don't hand farmers to someone who's left.
    final eos = DataStore.instance.eos.where((e) => e.active).toList();

    return AlertDialog(
      title: Text('Assign ${fmtInt(n)} ${n == 1 ? 'farmer' : 'farmers'}'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Now with', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
          const SizedBox(height: 4),
          Text(
            [
              for (final g in groups.take(4)) '${g.key} ${fmtInt(g.value)}',
              if (groups.length > 4) '+${groups.length - 4} more',
            ].join(' · '),
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _to,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Move them to', isDense: true),
            items: [
              for (final e in eos) DropdownMenuItem(value: e.uid, child: Text(e.name)),
              const DropdownMenuItem(
                value: _none,
                child: Text('Unassigned', style: TextStyle(color: AppColors.muted)),
              ),
            ],
            onChanged: _busy ? null : (v) => setState(() => _to = v),
          ),
          const SizedBox(height: 12),
          const Text(
            'Their visits stay with whoever made them. The new EO sees these farmers '
            'on the phone as soon as it is online.',
            style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4),
          ),
          if (already > 0) ...[
            const SizedBox(height: 8),
            Text(
              '${fmtInt(already)} already with $_toName ${already == 1 ? 'is' : 'are'} left as they are.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.amberText),
            ),
          ],
          if (_busy && _total > 0) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: _done / _total, color: AppColors.green, backgroundColor: AppColors.line),
            const SizedBox(height: 4),
            Text('${fmtInt(_done)} of ${fmtInt(_total)}', style: const TextStyle(fontFamily: kMono, fontSize: 12)),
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
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.green),
          onPressed: _busy || _to == null || moving == 0 ? null : _go,
          child: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(_to == null ? 'Pick an EO' : 'Move ${fmtInt(moving)} to $_toName'),
        ),
      ],
    );
  }
}