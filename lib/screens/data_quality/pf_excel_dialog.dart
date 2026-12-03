import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel_plus/excel_plus.dart' show Data, Excel;
import 'package:flutter/material.dart';

import '../../core/models/farmer.dart';
import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/farmer_edit.dart';
import '../../export/download.dart';
import '../../export/upload.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';

/// "Give PFs from Excel" (3 Dec). Three steps in one dialog:
///  1. download the list of farmers without a PF (name, phone, ID, place,
///     EO, an empty PF column) and fill in the PFs;
///  2. choose the filled file: a DRY RUN shows what would happen to each
///     row, nothing saved yet;
///  3. "Give N PFs": each one saved with the same lock as a single Give.
///
/// Rows are matched to a farmer WITHOUT a PF by phone, then ID number,
/// then exact name; a row that matches two farmers is refused rather than
/// guessed. Returns a line for the snack bar, or null if cancelled.
Future<String?> showPfExcelDialog(BuildContext context, List<Farmer> noPf) => showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PfExcelDialog(noPf),
    );

enum _Result { give, taken, badFormat, notFound, twoFarmers, pfTwice, farmerTwice }

class _Row {
  _Row(this.row, this.pf, this.typed, this.farmer, this.result, {this.holder});
  final int row; // the Excel row number, as the person sees it
  final String pf;
  final String typed; // what identified the farmer, for "not found"
  final Farmer? farmer;
  _Result result;
  final String? holder;
}

class _PfExcelDialog extends StatefulWidget {
  const _PfExcelDialog(this.noPf);
  final List<Farmer> noPf;

  @override
  State<_PfExcelDialog> createState() => _PfExcelDialogState();
}

class _PfExcelDialogState extends State<_PfExcelDialog> {
  List<_Row>? _rows;
  String? _file;
  bool _busy = false;
  int _done = 0;
  String? _error;

  // ── step 1: the list to fill in ─────────────────────────────────────────

  void _downloadList() {
    final now = DateTime.now();
    final bytes = buildWorkbook(
      sheets: [
        XSheet(
          name: 'Farmers without a PF',
          columns: const [
            ('Farmer name', 28),
            ('Phone', 14),
            ('ID number', 14),
            ('County', 14),
            ('Sub-county', 16),
            ('EO', 20),
            ('PF', 12),
          ],
          rows: [
            for (final f in widget.noPf)
              [
                XCell.text(f.name),
                XCell.text(f.mobile),
                XCell.text(f.idNumber),
                XCell.text(f.location.county),
                XCell.text(f.location.subcounty),
                XCell.text(f.assignedEoUid.isEmpty ? 'Unassigned' : f.assignedEoName),
                XCell.empty,
              ],
          ],
        ),
      ],
      notes: XNotes(name: 'About', lines: [
        ('Farmers without a PF: Piggery Evaluator', XStyles.title),
        ('Exported ${exportStamp(now)}', XStyles.muted),
        ('', null),
        ('Type each PF in the PF column ("PF" + 5 digits, e.g. PF10432). Leave it empty to skip a farmer.', null),
        ('Keep the Phone, ID number and Farmer name columns: the web app finds each farmer by them.', null),
        ('Then: Data quality → PF review → Give PFs from Excel → Choose the filled file.', null),
      ]),
    );
    downloadBytes(bytes, exportFileName('Farmers-without-PF', now));
  }

  // ── step 2: read the file, dry run ──────────────────────────────────────

  static String _cell(Data? d) {
    final v = d?.value;
    if (v == null) return '';
    var t = v.toString().trim();
    // A phone typed as a number comes back as 722111222.0.
    if (RegExp(r'^\d+\.0$').hasMatch(t)) t = t.substring(0, t.length - 2);
    return t;
  }

  Future<void> _choose() async {
    setState(() {
      _error = null;
      _rows = null;
    });
    final picked = await pickFile();
    if (picked == null) return;
    setState(() {
      _busy = true;
      _file = picked.name;
    });
    try {
      final sheet = Excel.decodeBytes(picked.bytes).tables.values.first;
      final rows = sheet.rows;
      if (rows.isEmpty) throw const FormatException('The first sheet is empty.');
      final head = [for (final c in rows.first) _cell(c).toLowerCase()];
      int col(bool Function(String) test) => head.indexWhere(test);
      final pfCol = col((h) => h == 'pf' || h.startsWith('pf'));
      final phoneCol = col((h) => h.contains('phone') || h.contains('mobile'));
      final idCol = col((h) => h.startsWith('id'));
      final nameCol = col((h) => h.contains('name') || h == 'farmer');
      if (pfCol < 0) throw const FormatException('No "PF" column in row 1.');
      if (phoneCol < 0 && idCol < 0 && nameCol < 0) {
        throw const FormatException('Row 1 needs a Phone, ID number or Farmer name column to find the farmers.');
      }

      // Lookups over the farmers WITHOUT a PF only.
      final byPhone = <String, List<Farmer>>{}, byId = <String, List<Farmer>>{}, byName = <String, List<Farmer>>{};
      for (final f in widget.noPf) {
        if (f.mobile.isNotEmpty) (byPhone[f.mobile] ??= []).add(f);
        if (f.idNumber != null) (byId[f.idNumber!] ??= []).add(f);
        (byName[f.name.trim().toLowerCase()] ??= []).add(f);
      }
      String at(List<Data?> r, int c) => c < 0 || c >= r.length ? '' : _cell(r[c]);

      final out = <_Row>[];
      for (var i = 1; i < rows.length; i++) {
        final r = rows[i];
        final typedPf = at(r, pfCol);
        if (typedPf.isEmpty) continue; // no PF typed: skipped on purpose
        final pf = FarmerEdits.normalizePf(typedPf)!;
        final phone = Formatters.normalizePhone(at(r, phoneCol));
        final id = at(r, idCol);
        final name = at(r, nameCol);
        // Phone, then ID, then name: the first that names exactly one farmer.
        List<Farmer>? hits;
        for (final h in [byPhone[phone], byId[id], byName[name.toLowerCase()]]) {
          if (h != null && h.isNotEmpty) {
            hits = h;
            break;
          }
        }
        final typed = [name, phone, id].where((s) => s.isNotEmpty).join(' · ');
        final result = !FarmerEdits.isValidPf(pf)
            ? _Result.badFormat
            : hits == null
                ? _Result.notFound
                : hits.length > 1
                    ? _Result.twoFarmers
                    : _Result.give;
        out.add(_Row(i + 1, pf, typed, hits?.length == 1 ? hits!.first : null, result));
      }

      // The same PF or the same farmer twice in the file: neither row goes.
      final pfSeen = <String, int>{}, farmerSeen = <String, int>{};
      for (final r in out.where((r) => r.result == _Result.give)) {
        pfSeen[r.pf] = (pfSeen[r.pf] ?? 0) + 1;
        farmerSeen[r.farmer!.id] = (farmerSeen[r.farmer!.id] ?? 0) + 1;
      }
      for (final r in out.where((r) => r.result == _Result.give)) {
        if (pfSeen[r.pf]! > 1) r.result = _Result.pfTwice;
        if (farmerSeen[r.farmer!.id]! > 1) r.result = _Result.farmerTwice;
      }

      // Who holds each PF now: from the server, one read per PF.
      final checked = <_Row>[];
      final locks = FirebaseFirestore.instance.collection('pf_numbers');
      final toCheck = out.where((r) => r.result == _Result.give).toList();
      final snaps = await Future.wait(toCheck.map((r) => locks.doc(r.pf).get(const GetOptions(source: Source.server))));
      for (final (i, r) in toCheck.indexed) {
        if (snaps[i].exists) {
          final owner = snaps[i].data()?['farmer_id'] as String?;
          checked.add(_Row(r.row, r.pf, r.typed, r.farmer, _Result.taken,
              holder: DataStore.instance.farmerById(owner ?? '')?.name ?? 'another farmer'));
        } else {
          checked.add(r);
        }
      }
      setState(() => _rows = [
            for (final r in out)
              if (r.result != _Result.give) r,
            ...checked,
          ]..sort((a, b) => a.row.compareTo(b.row)));
    } catch (e) {
      setState(() => _error = "Couldn't read $_file: ${e is FormatException ? e.message : e}");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── step 3: give them ───────────────────────────────────────────────────

  Future<void> _give() async {
    final go = _rows!.where((r) => r.result == _Result.give).toList();
    final by = Session.instance.user?.fullName ?? 'an admin';
    setState(() {
      _busy = true;
      _done = 0;
    });
    final failed = <String>[];
    for (final r in go) {
      try {
        await FarmerEdits.givePf(r.farmer!, r.pf, by: by);
      } catch (_) {
        failed.add('${r.pf} (row ${r.row})');
      }
      if (mounted) setState(() => _done++);
    }
    if (!mounted) return;
    final given = go.length - failed.length;
    Navigator.pop(
      context,
      failed.isEmpty
          ? 'Gave ${fmtInt(given)} PFs.'
          : 'Gave ${fmtInt(given)} PFs. Not given (taken just now?): ${failed.join(', ')}.',
    );
  }

  // ── the dialog ──────────────────────────────────────────────────────────

  static (String, Color) _say(_Row r) => switch (r.result) {
        _Result.give => ('Will be given', AppColors.green),
        _Result.taken => ('Taken by ${r.holder}', AppColors.alert),
        _Result.badFormat => ('Not PF + 5 digits', AppColors.amberText),
        _Result.notFound => ('No farmer without a PF matches', AppColors.amberText),
        _Result.twoFarmers => ('Matches two farmers: use the phone', AppColors.amberText),
        _Result.pfTwice => ('This PF is in the file twice', AppColors.alert),
        _Result.farmerTwice => ('This farmer is in the file twice', AppColors.alert),
      };

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final ok = rows?.where((r) => r.result == _Result.give).length ?? 0;
    return AlertDialog(
      title: const Text('Give PFs from Excel'),
      content: SizedBox(
        width: 720,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Text('1.', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Expanded(child: Text('Download the ${fmtInt(widget.noPf.length)} farmers without a PF and fill in the PF column.')),
            TextButton.icon(
              onPressed: _busy ? null : _downloadList,
              icon: const Icon(Icons.download, size: 16),
              label: const Text('Download list'),
            ),
          ]),
          Row(children: [
            const Text('2.', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            Expanded(child: Text(_file == null ? 'Choose the filled file. Nothing is saved yet.' : 'Checked: $_file')),
            OutlinedButton.icon(
              onPressed: _busy ? null : _choose,
              icon: const Icon(Icons.upload_file, size: 16),
              label: Text(_file == null ? 'Choose file' : 'Choose again'),
            ),
          ]),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error!, style: const TextStyle(color: AppColors.alert)),
            ),
          if (_busy && rows == null) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
          if (rows != null) ...[
            const SizedBox(height: 12),
            Text(
              rows.isEmpty
                  ? 'No row had a PF typed in.'
                  : '${fmtInt(ok)} of ${fmtInt(rows.length)} rows can be given. The rest are shown with why.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: Container(
                decoration: BoxDecoration(border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(8)),
                   child: SingleChildScrollView(child: Column(children: [
                  for (final r in rows)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
                      child: Row(children: [
                        SizedBox(width: 50, child: Text('${r.row}', style: const TextStyle(fontFamily: kMono, color: AppColors.faint))),
                        Expanded(
                          child: Text(r.farmer?.name ?? r.typed,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: r.farmer == null ? AppColors.muted : AppColors.ink)),
                        ),
                        SizedBox(width: 90, child: Text(r.pf, style: const TextStyle(fontFamily: kMono))),
                        SizedBox(
                          width: 250,
                          child: Text(_say(r).$1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _say(r).$2, fontWeight: FontWeight.w600, fontSize: 13)),
                        ),
                      ]),
                    ),
                ])),
              ),
            ),
          ],
          if (_busy && rows != null) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: ok == 0 ? null : _done / ok, color: AppColors.green),
            Text('${fmtInt(_done)} of ${fmtInt(ok)}', style: const TextStyle(fontFamily: kMono, fontSize: 12)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.green),
          onPressed: _busy || ok == 0 ? null : _give,
          child: Text(ok == 0 ? 'Give PFs' : 'Give ${fmtInt(ok)} ${ok == 1 ? 'PF' : 'PFs'}'),
        ),
      ],
    );
  }
}