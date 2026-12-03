import 'package:flutter/material.dart';

import '../../core/constants/kenya_locations.dart';
import '../../core/models/farmer.dart';
import '../../core/utils/validators.dart';
import '../../data/data_store.dart';
import '../../data/farmer_edit.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';

/// Admins: edit a farmer's details, PF and EO in one form (step 10).
/// Returns true when saved.
Future<bool?> showFarmerEditDialog(BuildContext context, Farmer farmer) => showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FarmerEditDialog(farmer),
    );

const _unassigned = '__unassigned__';

class _FarmerEditDialog extends StatefulWidget {
  const _FarmerEditDialog(this.f);
  final Farmer f;

  @override
  State<_FarmerEditDialog> createState() => _FarmerEditDialogState();
}

class _FarmerEditDialogState extends State<_FarmerEditDialog> {
  late final _name = TextEditingController(text: widget.f.name);
  late final _mobile = TextEditingController(text: widget.f.mobile);
  late final _id = TextEditingController(text: widget.f.idNumber);
  late final _email = TextEditingController(text: widget.f.email);
  late final _ward = TextEditingController(text: widget.f.location.ward);
  late final _pf = TextEditingController(text: widget.f.pfNumber);

  // The phone's dropdowns: a stored county/sub-county that isn't in the
  // list (old spellings, the import's blanks) starts unpicked and is KEPT
  // as stored unless the admin picks a new one.
  late String? _county =
      KenyaLocations.counties.contains(widget.f.location.county) ? widget.f.location.county : null;
  late String? _sub = _county != null && KenyaLocations.subcountiesOf(_county).contains(widget.f.location.subcounty)
      ? widget.f.location.subcounty
      : null;
  late String _eo = widget.f.assignedEoUid.isEmpty ? _unassigned : widget.f.assignedEoUid;

  bool _busy = false;
  bool _tried = false;
  String? _error;

  /// Set after the first Save finds look-alikes: the second Save goes
  /// ahead ("Save anyway").
  List<String>? _lookalikes;

  @override
  void dispose() {
    for (final c in [_name, _mobile, _id, _email, _ward, _pf]) {
      c.dispose();
    }
    super.dispose();
  }

  FarmerLocation get _location {
    final old = widget.f.location;
    final countyKept = _county == null;
    return FarmerLocation(
      county: _county ?? old.county,
      // A new county always needs its own sub-county; with the county
      // untouched, an unpicked sub-county keeps what was stored.
      subcounty: _sub ?? (countyKept || _county == old.county ? old.subcounty : ''),
      ward: _ward.text,
    );
  }

  String? get _pfValue => FarmerEdits.normalizePf(_pf.text);

  Map<String, String?> get _errors {
    final pf = _pfValue;
    final f = widget.f;
    // Phone, email and ID are checked only when changed: an old farmer
    // with an odd stored value can still get a new EO or PF without the
    // admin having to fix everything else first.
    bool changed(TextEditingController c, String? was) => c.text.trim() != (was ?? '');
    return {
      'name': Validators.required(_name.text, 'Name'),
      'mobile': changed(_mobile, f.mobile) ? Validators.kenyanPhone(_mobile.text) : null,
      'email': changed(_email, f.email) ? Validators.optionalEmail(_email.text) : null,
      'id': !changed(_id, f.idNumber) || _id.text.trim().isEmpty || RegExp(r'^\d{5,10}$').hasMatch(_id.text.trim())
          ? null
          : '5–10 digits',
      // A newly picked county needs its own sub-county.
      'sub': _county != null && _county != f.location.county && _sub == null ? 'Pick a sub-county' : null,
      // PF numbers are "PF" + 5 digits (the seed's shape, and the lock's
      // key). Only checked when it changed, so an odd old PF can stay.
      'pf': pf == null || pf == widget.f.pfNumber || FarmerEdits.isValidPf(pf) ? null : 'PF + 5 digits, e.g. PF10432',
    };
  }

  Future<void> _save() async {
    setState(() {
      _tried = true;
      _error = null;
    });
    if (_errors.values.any((e) => e != null)) return;
    setState(() => _busy = true);
    final f = widget.f;
    try {
      final pf = _pfValue;
      if (pf != null && pf != f.pfNumber) {
        final holder = await FarmerEdits.pfHeldBy(pf, exceptFarmerId: f.id);
        if (holder != null) {
          setState(() => _error = '$pf already belongs to $holder. Change theirs first, on their page.');
          return;
        }
      }
      // Look-alikes only when phone or ID changed, and only once.
      final contactChanged = _mobile.text.trim() != f.mobile || _id.text.trim() != (f.idNumber ?? '');
      if (contactChanged && _lookalikes == null) {
        final hits = await FarmerEdits.lookalikes(mobile: _mobile.text, idNumber: _id.text, exceptFarmerId: f.id);
        if (hits.isNotEmpty) {
          setState(() => _lookalikes = hits);
          return;
        }
      }
      await FarmerEdits.save(
        existing: f,
        name: _name.text,
        mobile: _mobile.text,
        idNumber: _id.text,
        email: _email.text,
        location: _location,
        pf: pf,
        eoUid: _eo == _unassigned ? null : _eo,
        eoName: _eo == _unassigned ? 'Unassigned' : (DataStore.instance.eoName(_eo) ?? f.assignedEoName),
        by: Session.instance.user?.fullName ?? 'an admin',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = '$e'.contains('permission-denied')
            ? "Couldn't save: the PF may have just been taken by another farmer. Check it and try again."
            : "Couldn't save: $e");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.f;
    final e = _tried ? _errors : const <String, String?>{};
    final old = f.location;
    final eos = DataStore.instance.eos.where((x) => x.active || x.uid == f.assignedEoUid).toList();

    Widget field(String label, TextEditingController c, {String? error, String? helper, bool mono = false}) =>
        TextField(
          controller: c,
          style: TextStyle(fontFamily: mono ? kMono : null, fontSize: 14.5),
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            errorText: error,
            helperText: error == null ? helper : null,
            helperMaxLines: 2,
          ),
          onChanged: (_) => setState(() {
            _lookalikes = null; // a changed field is checked again
          }),
        );

    Widget pair(Widget a, Widget b) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: a),
            const SizedBox(width: 14),
            Expanded(child: b),
          ]),
        );

    final pfNow = _pfValue;
    final pfHelper = pfNow == f.pfNumber
        ? (f.pfReported != null ? 'EO reported ${f.pfReported}, being checked' : null)
        : (pfNow == null ? 'Clearing it makes them pending PF again' : 'Checked against every farmer on Save');

    return AlertDialog(
      title: Text('Edit ${f.name}'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 14, top: 4),
              child: field('Name', _name, error: e['name']),
            ),
            pair(field('Phone', _mobile, error: e['mobile'], mono: true), field('ID number', _id, error: e['id'], mono: true)),
            pair(field('Email', _email, error: e['email']), field('PF number', _pf, error: e['pf'], helper: pfHelper, mono: true)),
            pair(
              DropdownButtonFormField<String>(
                initialValue: _county,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'County',
                  isDense: true,
                  // Old or blank values: say what's stored, keep it unless changed.
                  helperText: _county == null
                      ? (old.county.isEmpty ? 'None on record' : 'Stored as "${old.county}": kept unless you pick')
                      : null,
                  helperMaxLines: 2,
                ),
                items: [for (final c in KenyaLocations.counties) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => setState(() {
                  _county = v;
                  _sub = null;
                }),
              ),
              DropdownButtonFormField<String>(
                // Key on the county: a new county must rebuild the list.
                key: ValueKey(_county),
                initialValue: _sub,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Sub-county',
                  isDense: true,
                  errorText: e['sub'],
                  helperText: _sub == null && _county == null && old.subcounty.isNotEmpty
                      ? 'Stored as "${old.subcounty}"'
                      : (_county != null && _sub == null ? 'Pick one for $_county' : null),
                ),
                items: [
                  for (final s in KenyaLocations.subcountiesOf(_county)) DropdownMenuItem(value: s, child: Text(s)),
                ],
                onChanged: _county == null ? null : (v) => setState(() => _sub = v),
              ),
            ),
            pair(
              field('Ward (optional)', _ward),
              DropdownButtonFormField<String>(
                initialValue: _eo,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Looked after by',
                  isDense: true,
                  helperText: 'Their visits stay with whoever made them',
                ),
                items: [
                  for (final x in eos)
                    DropdownMenuItem(value: x.uid, child: Text(x.active ? x.name : '${x.name} (inactive)')),
                  const DropdownMenuItem(
                    value: _unassigned,
                    child: Text('Unassigned', style: TextStyle(color: AppColors.muted)),
                  ),
                ],
                onChanged: (v) => setState(() => _eo = v ?? _eo),
              ),
            ),
            if (f.needsUpdate.isNotEmpty)
              Text(
                'Flagged as missing: ${f.needsUpdate.join(', ')}. Filling it in here clears the flag.',
                style: const TextStyle(fontSize: 12.5, color: AppColors.amberText),
              ),
            if (_lookalikes != null)
              _Note(
                colour: AppColors.amberText,
                bg: AppColors.amberTint,
                border: AppColors.amberBorder,
                text: 'Looks like: ${_lookalikes!.join(' · ')}. Relatives often share a phone. '
                    'Save anyway, or check them first.',
              ),
            if (_error != null)
              _Note(colour: AppColors.alert, bg: AppColors.alertTint, border: AppColors.alertBorder, text: _error!),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.green),
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(_lookalikes == null ? 'Save' : 'Save anyway'),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.colour, required this.bg, required this.border, required this.text});
  final Color colour;
  final Color bg;
  final Color border;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: border)),
        child: Text(text, style: TextStyle(color: colour, fontSize: 13)),
      );
}