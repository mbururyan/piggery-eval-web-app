// Data quality lists (3 Dec): PF tabs don't overlap; missing details.
//
// Run: flutter test test/data_quality_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:piggery_web/core/models/farmer.dart';
import 'package:piggery_web/data/data_quality.dart';

Farmer farmer(String id,
        {String? pf, String? reported, List<String> needs = const [], String county = 'Kiambu', String mobile = '0700000000', String? idNo}) =>
    Farmer(
      id: id,
      status: pf == null ? 'pending_pf' : 'active',
      name: id,
      mobile: mobile,
      pfNumber: pf,
      pfReported: reported,
      idNumber: idNo,
      needsUpdate: needs,
      location: FarmerLocation(county: county, subcounty: county.isEmpty ? '' : 'Ruiru'),
      assignedEoUid: 'eo1',
      assignedEoName: 'Mary',
      source: 'app',
      createdBy: 'eo1',
    );

void main() {
  final farmers = [
    farmer('ok', pf: 'PF10001', idNo: '123456'),
    farmer('clash', needs: ['pf']), // the function also flags 'pf' on a clash
    farmer('wrong', needs: ['pf']),
    farmer('waiting'),
    farmer('checking', reported: 'PF20002'),
    farmer('noloc', pf: 'PF10003', county: '', mobile: ''),
  ];
  final q = DataQuality.compute(farmers, {'clash': (pf: 'PF10001', heldBy: 'ok')});

  test('PF tabs: each farmer in exactly one', () {
    expect(q.clashes.map((f) => f.id), ['clash']);
    expect(q.wrongFormat.map((f) => f.id), ['wrong']);
    expect(q.waiting.map((f) => f.id).toSet(), {'waiting', 'checking'});
    expect(q.pfCount, 4);
  });

  test('missing details', () {
    expect(q.noLocation.map((f) => f.id), ['noloc']);
    expect(q.noPhone.map((f) => f.id), ['noloc']);
    expect(q.noId.length, 5); // everyone but "ok"
    expect(q.missingCount, 5); // each farmer once, email left out
    expect(q.neverVisited.length, 6); // no summaries at all
  });
}