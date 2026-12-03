import '../core/models/farmer.dart';

/// The Data quality lists (3 Dec), worked out from the farmers already
/// loaded: no extra reads. Pure, so it can be tested.
///
/// PF review's three tabs don't overlap:
///  • clashes: the Cloud Function found the PF an EO reported already
///    held by another farmer (pf_clash), so it took nothing;
///  • wrong format: flagged 'pf' with no clash: the reported PF wasn't
///    "PF" + 5 digits (the function drops the bad value, so only the flag
///    is left);
///  • waiting: every other farmer with no PF, including one whose PF is
///    still being checked (pf_reported).
class DataQuality {
  DataQuality._(
    this.clashes,
    this.wrongFormat,
    this.waiting,
    this.noLocation,
    this.noId,
    this.noPhone,
    this.noEmail,
    this.neverVisited,
  );

  final List<Farmer> clashes;
  final List<Farmer> wrongFormat;
  final List<Farmer> waiting;
  final List<Farmer> noLocation;
  final List<Farmer> noId;
  final List<Farmer> noPhone;
  final List<Farmer> noEmail;
  final List<Farmer> neverVisited;

  int get pfCount => clashes.length + wrongFormat.length + waiting.length;

  /// The card's bubble: every farmer missing something (each counted
  /// once). Email isn't in it: most farmers have none and few need one.
  int get missingCount => {
        for (final f in [...noLocation, ...noId, ...noPhone]) f.id,
      }.length;

  static DataQuality compute(List<Farmer> farmers, Map<String, Object?> clashIds) {
    final clashes = <Farmer>[];
    final wrong = <Farmer>[];
    final waiting = <Farmer>[];
    final noLocation = <Farmer>[], noId = <Farmer>[], noPhone = <Farmer>[], noEmail = <Farmer>[];
    final never = <Farmer>[];

    for (final f in farmers) {
      if (f.pfNumber == null) {
        if (clashIds.containsKey(f.id)) {
          clashes.add(f);
        } else if (f.needsUpdate.contains('pf') && f.pfReported == null) {
          wrong.add(f);
        } else {
          waiting.add(f);
        }
      }
      if (f.location.county.trim().isEmpty || f.location.subcounty.trim().isEmpty) noLocation.add(f);
      if ((f.idNumber ?? '').trim().isEmpty) noId.add(f);
      if (f.mobile.trim().isEmpty) noPhone.add(f);
      if ((f.email ?? '').trim().isEmpty) noEmail.add(f);
      if (f.summary?.lastVisitDate == null) never.add(f);
    }

    int byName(Farmer a, Farmer b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
    // Newest first for the PF queue: the farmers registered this week are
    // the ones an EO is waiting on.
    int newest(Farmer a, Farmer b) =>
        (b.registeredAt ?? DateTime(2000)).compareTo(a.registeredAt ?? DateTime(2000));
    return DataQuality._(
      clashes..sort(newest),
      wrong..sort(newest),
      waiting..sort(newest),
      noLocation..sort(byName),
      noId..sort(byName),
      noPhone..sort(byName),
      noEmail..sort(byName),
      never..sort(byName),
    );
  }
}