import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';

/// Kenya's county and sub-county shapes for the Herd map (27 Nov).
///
/// From OCHA's Kenya subnational boundaries on HDX (2019, 47 counties and
/// 290 sub-counties), simplified to about 3,000 and 15,000 points so the
/// page loads fast: assets/geo/kenya_counties.json (48 KB) and
/// kenya_subcounties.json (245 KB). Bundled with the app: nothing is
/// fetched from a map service.
///
/// Points are kept as Offset(longitude, latitude); the page projects them.

/// One county or sub-county.
class MapRegion {
  MapRegion(this.name, this.county, this.rings)
      : bounds = rings.expand((r) => r).fold<Rect?>(
              null,
              (b, p) => b == null ? Rect.fromPoints(p, p) : b.expandToInclude(Rect.fromPoints(p, p)),
            ) ??
            Rect.zero;

  /// As on the map file ("Kiambu", "Ruiru").
  final String name;

  /// For a sub-county, its county; null for a county.
  final String? county;

  /// Outlines, (longitude, latitude). A county on the coast can have
  /// several (islands).
  final List<List<Offset>> rings;

  /// Longitude × latitude box, for a quick "could it be here?" before the
  /// exact test, and for zooming.
  final Rect bounds;

  /// Is this (longitude, latitude) inside? The usual ray-casting test:
  /// count how many edges a line going right from the point crosses.
  bool contains(Offset p) {
    if (!bounds.contains(p)) return false;
    var inside = false;
    for (final ring in rings) {
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        final a = ring[i], b = ring[j];
        if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
          inside = !inside;
        }
      }
    }
    return inside;
  }
}

class KenyaMap {
  KenyaMap._(this.counties, this.subcounties);

  final List<MapRegion> counties;
  final List<MapRegion> subcounties;

  static KenyaMap? _cache;

  /// Read once per session (about 300 KB), then kept.
  static Future<KenyaMap> load() async {
    if (_cache != null) return _cache!;
    List<MapRegion> read(String json, {required bool sub}) => [
          for (final f in (jsonDecode(json)['features'] as List).cast<Map<String, dynamic>>())
            MapRegion(
              f['name'] as String,
              sub ? f['county'] as String : null,
              [
                for (final ring in f['rings'] as List)
                  [for (final p in ring as List) Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())],
              ],
            ),
        ];
    final c = await rootBundle.loadString('assets/geo/kenya_counties.json');
    final s = await rootBundle.loadString('assets/geo/kenya_subcounties.json');
    return _cache = KenyaMap._(read(c, sub: false), read(s, sub: true));
  }

  late final Map<String, MapRegion> _countyByKey = {for (final c in counties) placeKey(c.name): c};
  late final Map<String, MapRegion> _subByKey = {
    for (final s in subcounties) '${placeKey(s.county!)}|${placeKey(s.name)}': s,
  };

  /// The county shape for a name as stored on a farmer, or null.
  MapRegion? county(String name) => _countyByKey[placeKey(name)];

  /// The sub-county shape for a farmer's county + sub-county, or null.
  MapRegion? subcounty(String county, String name) {
    final c = placeKey(county);
    final s = placeKey(name);
    return _subByKey['$c|${_aliases[s] ?? s}'];
  }

  /// Sub-counties of one county, for the zoomed map.
  List<MapRegion> subcountiesOf(MapRegion county) => [
        for (final s in subcounties)
          if (s.county == county.name) s,
      ];

  /// Names compared without case, spaces, dashes or apostrophes:
  /// "Murang'a" = "Muranga", "Elgeyo-Marakwet" = "Elgeyo Marakwet".
  static String placeKey(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z]'), '');

  /// The phone's sub-county list (constants/kenya_locations.dart) against
  /// the map file's names, checked 27 Nov: 273 of 283 match as they are;
  /// these differ in spelling or are older names. Keyed by placeKey.
  /// Mwingi Central (Kitui) has no shape on this map: those farms show as
  /// "not on the map" rather than being dropped.
  static final Map<String, String> _aliases = {
    placeKey('Mbeere North'): placeKey('Siakago'),
    placeKey('Mbeere South'): placeKey('Gachoka'),
    placeKey('Garissa Township'): placeKey('Dujis'),
    placeKey('Homa Bay Town'): placeKey('Homa Bay'),
    placeKey('Bureti'): placeKey('Buret'),
    placeKey('Central Imenti'): placeKey('Cental Imenti'), // the map file's typo
    placeKey('Mukurweini'): placeKey('Mukurweni'),
    placeKey('Dagoretti North'): placeKey('Dagoretti'),
    placeKey('Dagoretti South'): placeKey('Dagoretti'),
    placeKey("Chuka/Igambang'ombe"): placeKey('Nithi'),
  };
}