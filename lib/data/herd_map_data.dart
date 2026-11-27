import '../core/models/farmer.dart';
import '../core/models/visit.dart';
import 'kenya_map.dart';

/// The Herd map's numbers (27 Nov): each farm's LATEST count, any date
/// (the phone's herd-by-area rule), placed on its county and sub-county
/// as recorded on the farmer now. Pure; the page passes the farmers.

/// What the shading shows.
enum MapMeasure {
  pigs('Pigs'),
  sows('Sows'),
  farms('Farms'),
  perFarm('Pigs per farm'),

  /// Visits in the shared analytics period (27 Nov), placed by the county
  /// and sub-county recorded ON the visit.
  visits('Visits');

  const MapMeasure(this.label);
  final String label;
}

/// One area's totals.
class AreaFigures {
  int pigs = 0;
  int sows = 0;

  /// Farms with a count.
  int farms = 0;

  /// Counting visits in the period, placed where the visit says it was.
  int visits = 0;

  /// An average over one or two farms swings wildly (one big farm makes a
  /// county look huge), so "pigs per farm" needs at least this many.
  static const minFarmsForAverage = 3;

  /// The number to shade by, or null for "no figure" (grey).
  double? value(MapMeasure m) => switch (m) {
        MapMeasure.pigs => farms == 0 ? null : pigs.toDouble(),
        MapMeasure.sows => farms == 0 ? null : sows.toDouble(),
        MapMeasure.farms => farms == 0 ? null : farms.toDouble(),
        MapMeasure.perFarm => farms < minFarmsForAverage ? null : pigs / farms,
        MapMeasure.visits => visits == 0 ? null : visits.toDouble(),
      };
}

/// Where one counted farm sits on the map.
class PlacedFarm {
  PlacedFarm(this.farmer, this.county, this.subcounty);
  final Farmer farmer;
  final MapRegion? county;
  final MapRegion? subcounty;

  int get pigs => farmer.summary?.totalPigs ?? 0;
  int get sows => farmer.summary?.sows ?? 0;
}

/// One farm's visits in an area, for "Most visited farms".
class VisitedFarm {
  VisitedFarm(this.farmerId, this.name);
  final String farmerId;
  final String name;
  int visits = 0;
  DateTime? last;
}

class HerdMapData {
  HerdMapData._(this.byCounty, this.bySubcounty, this.placed, this.offMap, this.total, this._visits, this.offMapVisits);

  final Map<MapRegion, AreaFigures> byCounty;
  final Map<MapRegion, AreaFigures> bySubcounty;
  final List<PlacedFarm> placed;

  /// Counted farms whose county isn't on the map (blank or unrecognised):
  /// kept visible as a count, never silently dropped.
  final List<Farmer> offMap;

  /// Every counted farm, on the map or not (and every visit).
  final AreaFigures total;

  /// Visits with where they landed, for the most-visited list.
  final List<(Visit, MapRegion, MapRegion?)> _visits;

  /// Visits whose county isn't on the map (blank or unrecognised).
  final int offMapVisits;

  /// [visits]: counting visits in the period, already narrowed by EO.
  static HerdMapData build(KenyaMap map, List<Farmer> farmers, {List<Visit> visits = const []}) {
    final byCounty = <MapRegion, AreaFigures>{};
    final bySub = <MapRegion, AreaFigures>{};
    final placed = <PlacedFarm>[];
    final offMap = <Farmer>[];
    final total = AreaFigures();

    void add(AreaFigures a, Farmer f) {
      a.pigs += f.summary!.totalPigs!;
      a.sows += f.summary?.sows ?? 0;
      a.farms++;
    }

    for (final f in farmers) {
      if (f.summary?.totalPigs == null) continue; // never counted
      add(total, f);
      final c = map.county(f.location.county);
      if (c == null) {
        offMap.add(f);
        continue;
      }
      add(byCounty.putIfAbsent(c, AreaFigures.new), f);
      final s = map.subcounty(c.name, f.location.subcounty);
      if (s != null) add(bySub.putIfAbsent(s, AreaFigures.new), f);
      placed.add(PlacedFarm(f, c, s));
    }

    final placedVisits = <(Visit, MapRegion, MapRegion?)>[];
    var offMapVisits = 0;
    for (final v in visits) {
      total.visits++;
      final c = map.county(v.county ?? '');
      if (c == null) {
        offMapVisits++;
        continue;
      }
      byCounty.putIfAbsent(c, AreaFigures.new).visits++;
      final s = map.subcounty(c.name, v.subcounty ?? '');
      if (s != null) bySub.putIfAbsent(s, AreaFigures.new).visits++;
      placedVisits.add((v, c, s));
    }
    return HerdMapData._(byCounty, bySub, placed, offMap, total, placedVisits, offMapVisits);
  }

  /// Farms visited most in a county (and sub-county) in the period, then
  /// most recent first.
  List<VisitedFarm> mostVisited({required MapRegion county, MapRegion? subcounty, int take = 30}) {
    final byFarm = <String, VisitedFarm>{};
    for (final (v, c, s) in _visits) {
      if (c != county || (subcounty != null && s != subcounty)) continue;
      final f = byFarm.putIfAbsent(v.farmerId, () => VisitedFarm(v.farmerId, v.farmerName));
      f.visits++;
      if (f.last == null || v.visitDate.isAfter(f.last!)) f.last = v.visitDate;
    }
    final rows = byFarm.values.toList()
      ..sort((a, b) {
        final c = b.visits.compareTo(a.visits);
        return c != 0 ? c : b.last!.compareTo(a.last!);
      });
    return rows.take(take).toList();
  }

  /// Biggest farms in a county (and sub-county), by sows or pigs. Pigs
  /// for "Farms" and "Pigs per farm" too: a farm has no per-farm figure.
  List<PlacedFarm> topFarms({required MapRegion county, MapRegion? subcounty, required bool bySows, int take = 30}) {
    final rows = [
      for (final p in placed)
        if (p.county == county && (subcounty == null || p.subcounty == subcounty)) p,
    ]..sort((a, b) => bySows ? b.sows.compareTo(a.sows) : b.pigs.compareTo(a.pigs));
    return rows.take(take).toList();
  }

  /// Farms in a county with no recognised sub-county (blank, or a name
  /// not on the map), for a note under the zoomed map.
  int unplacedIn(MapRegion county) => placed.where((p) => p.county == county && p.subcounty == null).length;
}