import 'package:flutter/foundation.dart';

import '../core/models/farmer.dart';

/// The filter bar's choices, shared by every page.
///
/// Kept in memory (decided 27 Nov): they carry across pages while you
/// work and reset on reload or sign-out. Every value null = no filter.
///
/// Step 3b adds the date range; that only affects visits.
///
/// Set from the Filters panel (widgets/filters_panel.dart).
class Filters extends ChangeNotifier {
  Filters._();
  static final instance = Filters._();

  /// One EO's uid, or null for everyone. Admins only (EOs only ever see
  /// their own data anyway).
  String? eoUid;

  /// A county as shown in the list. "" means "No location".
  String? county;

  /// A sub-county as shown in the list.
  String? subcounty;

  bool get isActive => eoUid != null || county != null || subcounty != null;

  /// How many filters are set: the number on the Filters button.
  int get activeCount => [eoUid, county, subcounty].where((v) => v != null).length;

  /// "EO: Dennis Ngetich · County: Kiambu · Sub-county: all", for the
  /// About sheet of an export, so a file says what it was filtered to.
  String describe(String? Function(String uid) eoName) => [
        'EO: ${eoUid == null ? 'all' : (eoName(eoUid!) ?? eoUid)}',
        'County: ${county == null ? 'all' : (county!.isEmpty ? 'no location' : county)}',
        'Sub-county: ${subcounty ?? 'all'}',
      ].join(' · ');

  void setEo(String? uid) {
    eoUid = uid;
    notifyListeners();
  }

  /// Changing county clears the sub-county: "Ruiru" under "Nakuru" would
  /// silently match nothing.
  void setCounty(String? value) {
    county = value;
    subcounty = null;
    notifyListeners();
  }

  void setSubcounty(String? value) {
    subcounty = value;
    notifyListeners();
  }

  void clear() {
    if (!isActive) return;
    eoUid = null;
    county = null;
    subcounty = null;
    notifyListeners();
  }

  /// Does this farmer pass the filters? Uses the farmer's CURRENT assigned
  /// EO and location (where the farm is today). Visits will use the copies
  /// saved on each visit instead, so history doesn't move.
  bool farmer(Farmer f) =>
      (eoUid == null || f.assignedEoUid == eoUid) &&
      (county == null || _same(f.location.county, county!)) &&
      (subcounty == null || _same(f.location.subcounty, subcounty!));

  /// Locations are typed by people: ignore case and stray spaces.
  static bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();
}