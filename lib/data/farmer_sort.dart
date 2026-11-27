import '../core/models/farmer.dart';

/// The Farmers page's "Sort by" choices.
///
/// The first five follow the phone's FarmerSort (lib/models/farmer_sort.dart)
/// rule for rule, so a list sorted on the web reads like the EO's list on
/// the phone. "Pig population" is web-only. This is the web's OWN file,
/// not a copy in lib/core, because of that extra option.
enum FarmerSort {
  newest('Newest registered'),
  az('A–Z by name'),
  longestSinceVisit('Longest since last visit'),
  mostVisited('Most visited'),
  pigPopulation('Pig population'),
  sowPopulation('Sow population');

  const FarmerSort(this.label);
  final String label;

  /// Which way the table header's arrow points for this order: up for
  /// A–Z and oldest-visit-first, down for "biggest / newest first".
  bool get ascending => this == az || this == longestSinceVisit;

  /// Sorts [list] in place. Every order falls back to A–Z on ties (as on
  /// the phone): otherwise everyone imported at the same moment, or
  /// everyone never visited, would shuffle on every rebuild.
  void apply(List<Farmer> list) {
    int byName(Farmer a, Farmer b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());

    // Newest / biggest first, and a missing value goes LAST: "no count yet"
    // is not "zero pigs".
    int desc<T extends Comparable<Object>>(T? x, T? y) {
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    }

    final int Function(Farmer, Farmer) primary = switch (this) {
      // A farmer saved a moment ago has no server time yet (null): they ARE
      // the newest, so null sorts first here, unlike the counts below.
      newest => (a, b) {
          final x = a.registeredAt, y = b.registeredAt;
          if (x == null && y == null) return 0;
          if (x == null) return -1;
          if (y == null) return 1;
          return y.compareTo(x);
        },
      az => (a, b) => 0, // the A–Z tie-break does all the work
      // Never visited = longest of all, so null first; then the oldest
      // last-visit date.
      longestSinceVisit => (a, b) {
          final x = a.summary?.lastVisitDate, y = b.summary?.lastVisitDate;
          if (x == null && y == null) return 0;
          if (x == null) return -1;
          if (y == null) return 1;
          return x.compareTo(y);
        },
      mostVisited => (a, b) =>
          (b.summary?.visitCount ?? 0).compareTo(a.summary?.visitCount ?? 0),
      pigPopulation => (a, b) => desc(a.summary?.totalPigs, b.summary?.totalPigs),
      sowPopulation => (a, b) => desc(a.summary?.sows, b.summary?.sows),
    };

    list.sort((a, b) {
      final p = primary(a, b);
      return p != 0 ? p : byName(a, b);
    });
  }
}