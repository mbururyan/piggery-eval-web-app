import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/filters.dart';
import '../../data/herd_map_data.dart';
import '../../data/kenya_map.dart';
import '../../data/overview_data.dart';
import '../../data/overview_period.dart';
import '../../export/download.dart';
import '../../export/xlsx.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../utils/open_tab.dart';
import '../../widgets/analytics_layout.dart';
import '../../widgets/filters_panel.dart';

/// Herd map (27 Nov): Kenya's counties shaded by the pigs on record,
/// light to dark red. Hover an area for its figures; click a county to
/// zoom into its sub-counties and list its top 30 farms; click a
/// sub-county to narrow the list. "← All of Kenya" goes back.
///
/// Each farm's latest count, any date (a herd doesn't belong to a month),
/// so there's no period here. The EO filter applies (farms they look after
/// now); county and sub-county are picked ON the map instead.
///
/// The map is drawn with a CustomPainter from two bundled files (see
/// data/kenya_map.dart): no map package, no tiles from the internet.
class HerdMapPage extends StatefulWidget {
  const HerdMapPage({super.key});

  @override
  State<HerdMapPage> createState() => _HerdMapPageState();
}

/// Kept for the session, like the other pages' choices.
MapMeasure _measure = MapMeasure.pigs;
bool _bySubcounty = false;

class _HerdMapPageState extends State<HerdMapPage> {
  late final Future<KenyaMap> _map = KenyaMap.load();

  MapRegion? _county; // zoomed into
  MapRegion? _sub; // narrowed to, inside [_county]

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<KenyaMap>(
      future: _map,
      builder: (context, snap) {
        if (snap.hasError) return _message("Couldn't load the map: ${snap.error}");
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        return ListenableBuilder(
          // The period and its visits too, for the Visits view.
          listenable: Listenable.merge([DataStore.instance, Filters.instance, OverviewPeriod.instance, OverviewData.instance]),
          builder: (context, _) => _page(snap.data!),
        );
      },
    );
  }

  Widget _message(String t) => Center(child: Text(t, style: const TextStyle(color: AppColors.alert)));

  Widget _page(KenyaMap map) {
    final store = DataStore.instance;
    if (store.farmersLoading) return const Center(child: CircularProgressIndicator());

    // EO only: the map itself is where you pick a county.
    final eo = Filters.instance.eoUid;
    final farmers = [for (final f in store.farmers) if (eo == null || f.assignedEoUid == eo) f];
    // Visits: the shared analytics period (Overview, Farm practices), by
    // the EO who made them.
    final now = DateTime.now();
    final range = OverviewPeriod.instance.range(now);
    final visits = [
      for (final v in OverviewData.instance.visits)
        if (range.contains(v.visitDate) && (eo == null || v.eoUid == eo)) v,
    ];
    final data = HerdMapData.build(map, farmers, visits: visits);
    final byVisits = _measure == MapMeasure.visits;

    // What's drawn: all counties, all sub-counties, or one county's.
    final regions = _county != null
        ? map.subcountiesOf(_county!)
        : (_bySubcounty ? map.subcounties : map.counties);
    final figures = _county != null || _bySubcounty ? data.bySubcounty : data.byCounty;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 16, 28, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _controls(),
          const SizedBox(height: 6),
          if (byVisits) ...[
            // Visits belong to a period: the same one as the Overview.
            const SizedBox(height: 4),
            PeriodBar(now: now, compact: true),
            const SizedBox(height: 4),
            const Text('Placed by the county and sub-county recorded on each visit · same period as the Overview',
                style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
          ] else
            Text(
              "Each farm's latest count, any date"
              '${eo == null ? '' : ' · ${store.eoName(eo) ?? 'one EO'}\'s farms'}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, c) {
            final mapCard = _MapCard(
              regions: regions,
              figures: figures,
              measure: _measure,
              zoomedTo: _county,
              selected: _sub,
              unplaced: _county == null ? 0 : data.unplacedIn(_county!),
              onBack: _county == null ? null : () => setState(() => _county = _sub = null),
              onTap: (r) => setState(() {
                if (_county == null && !_bySubcounty) {
                  _county = r;
                } else if (_county == null && _bySubcounty) {
                  // Sub-county view of all Kenya: zoom to its county, with
                  // the sub-county picked.
                  _county = map.county(r.county!);
                  _sub = r;
                } else {
                  _sub = _sub == r ? null : r; // click again to clear
                }
              }),
            );
            final panel = _county == null
                ? _NationalPanel(data: data, regions: regions, figures: figures, measure: _measure, bySub: _bySubcounty)
                : _CountyPanel(
                    data: data,
                    county: _county!,
                    sub: _sub,
                    measure: _measure,
                    bySows: _measure == MapMeasure.sows,
                    onClearSub: () => setState(() => _sub = null),
                  );
            if (c.maxWidth < 980) {
              return Column(children: [mapCard, const SizedBox(height: 16), panel]);
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: mapCard),
              const SizedBox(width: 16),
              SizedBox(width: 380, child: panel),
            ]);
          }),
        ],
      ),
    );
  }

  Widget _controls() {
    return Wrap(
      spacing: 8,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final m in MapMeasure.values)
          _Pill(m.label, selected: _measure == m, onTap: () => setState(() => _measure = m)),
        const SizedBox(width: 14),
        // Only meaningful for the whole country: a zoomed county always
        // shows its sub-counties.
        if (_county == null) ...[
          _Pill('Counties', selected: !_bySubcounty, onTap: () => setState(() => _bySubcounty = false)),
          _Pill('Sub-counties', selected: _bySubcounty, onTap: () => setState(() => _bySubcounty = true)),
          const SizedBox(width: 14),
        ],
        const FiltersButton(),
      ],
    );
  }
}

// ───────────────────────────── colour scale ──────────────────────────────

const _pale = Color(0xFFFCE4E8);
const _deep = Color(0xFF7A0A1C);
const _noData = Color(0xFFEDEAE5);

/// Light to dark red. A square-root scale: Kiambu alone holds a big share
/// of the herd, and on a straight scale every other county would look
/// equally pale.
Color _shade(double? v, double max) {
  if (v == null) return _noData;
  final t = max <= 0 ? 0.0 : math.sqrt((v / max).clamp(0.0, 1.0));
  return Color.lerp(_pale, _deep, 0.12 + 0.88 * t)!;
}

String _fmt(double v, MapMeasure m) => m == MapMeasure.perFarm ? v.round().toString() : fmtInt(v.round());

String _unit(MapMeasure m) => switch (m) {
      MapMeasure.pigs => 'pigs',
      MapMeasure.sows => 'sows',
      MapMeasure.farms => 'farms',
      MapMeasure.perFarm => 'pigs per farm',
      MapMeasure.visits => 'visits',
    };

// ───────────────────────────── the map ───────────────────────────────────

class _MapCard extends StatefulWidget {
  const _MapCard({
    required this.regions,
    required this.figures,
    required this.measure,
    required this.zoomedTo,
    required this.selected,
    required this.unplaced,
    required this.onTap,
    required this.onBack,
  });

  final List<MapRegion> regions;
  final Map<MapRegion, AreaFigures> figures;
  final MapMeasure measure;
  final MapRegion? zoomedTo;
  final MapRegion? selected;
  final int unplaced;
  final ValueChanged<MapRegion> onTap;
  final VoidCallback? onBack;

  @override
  State<_MapCard> createState() => _MapCardState();
}

class _MapCardState extends State<_MapCard> {
  MapRegion? _hover;
  Offset _pointer = Offset.zero;

  static const _height = 600.0;

  @override
  Widget build(BuildContext context) {
    final values = [for (final r in widget.regions) widget.figures[r]?.value(widget.measure)];
    final max = values.whereType<double>().fold<double>(0, (a, b) => b > a ? b : a);

    return Container(
      height: _height,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            if (widget.onBack != null) ...[
              TextButton.icon(
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('All of Kenya'),
              ),
              const SizedBox(width: 6),
              Text(widget.zoomedTo!.name, style: AppText.cardTitle.copyWith(fontSize: 17)),
            ] else
              Text('Kenya', style: AppText.cardTitle.copyWith(fontSize: 17)),
            const Spacer(),
            _Legend(max: max, measure: widget.measure),
          ]),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final proj = _Projection.fit(widget.regions, c.biggest);
              return MouseRegion(
                cursor: _hover != null ? SystemMouseCursors.click : MouseCursor.defer,
                onHover: (e) => setState(() {
                  _pointer = e.localPosition;
                  _hover = _hit(proj, e.localPosition);
                }),
                onExit: (_) => setState(() => _hover = null),
                child: GestureDetector(
                  onTapUp: (e) {
                    final r = _hit(proj, e.localPosition);
                    if (r != null) widget.onTap(r);
                  },
                  child: Stack(clipBehavior: Clip.none, children: [
                    CustomPaint(
                      size: c.biggest,
                      painter: _MapPainter(
                        regions: widget.regions,
                        proj: proj,
                        fill: (r) => _shade(widget.figures[r]?.value(widget.measure), max),
                        hover: _hover,
                        selected: widget.selected,
                      ),
                    ),
                    if (_hover != null) _hoverCard(c.biggest),
                  ]),
                ),
              );
            }),
          ),
          if (widget.unplaced > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${widget.unplaced} ${widget.unplaced == 1 ? 'farm' : 'farms'} in ${widget.zoomedTo!.name} '
                'have no sub-county on the map (blank or unrecognised); they still count in the county.',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
        ],
      ),
    );
  }

  MapRegion? _hit(_Projection proj, Offset local) {
    final p = proj.toLonLat(local);
    for (final r in widget.regions) {
      if (r.contains(p)) return r;
    }
    return null;
  }

  /// "Kiambu · 5,566 pigs · 640 sows · 121 farms", by the pointer, kept
  /// inside the card.
  Widget _hoverCard(Size area) {
    final r = _hover!;
    final f = widget.figures[r];
    final lines = <String>[
      if (f != null && f.visits > 0) '${fmtInt(f.visits)} ${f.visits == 1 ? 'visit' : 'visits'} in the period',
      if (f == null || f.farms == 0)
        'No farms with a count'
      else ...[
        '${fmtInt(f.pigs)} pigs · ${fmtInt(f.sows)} sows',
        '${fmtInt(f.farms)} ${f.farms == 1 ? 'farm' : 'farms'}'
            '${f.farms >= AreaFigures.minFarmsForAverage ? ' · ${(f.pigs / f.farms).round()} pigs per farm' : ''}',
        if (widget.measure == MapMeasure.perFarm && f.farms < AreaFigures.minFarmsForAverage)
          'Too few farms for an average',
      ],
    ];
    const w = 230.0;
    final left = (_pointer.dx + 14).clamp(0.0, math.max(0.0, area.width - w)).toDouble();
    final top = (_pointer.dy - 70).clamp(0.0, math.max(0.0, area.height - 80)).toDouble();
    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: Container(
          width: w,
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
          decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.county == null || widget.zoomedTo != null ? r.name : '${r.name}, ${r.county}',
                style: const TextStyle(color: AppColors.white, fontWeight: FontWeight.w600, fontSize: 13.5)),
            const SizedBox(height: 3),
            for (final l in lines)
              Text(l, style: const TextStyle(color: Color(0xFFE6E1DB), fontSize: 12.5, height: 1.35)),
            if (widget.zoomedTo == null && r.county == null)
              const Text('Click to see its farms', style: TextStyle(color: Color(0xFF9A948D), fontSize: 11.5)),
          ]),
        ),
      ),
    );
  }
}

/// Longitude/latitude ↔ screen. A plain equirectangular projection with
/// longitudes shrunk by cos(latitude), which is accurate enough for one
/// country near the equator, fitted to the box with a margin.
class _Projection {
  _Projection(this.origin, this.scale, this.offset, this.k);

  final Offset origin; // (minLon, maxLat)
  final double scale;
  final Offset offset;
  final double k;

  factory _Projection.fit(List<MapRegion> regions, Size size) {
    var b = regions.first.bounds;
    for (final r in regions.skip(1)) {
      b = b.expandToInclude(r.bounds);
    }
    final k = math.cos(b.center.dy * math.pi / 180);
    const pad = 12.0;
    final w = math.max(1.0, size.width - 2 * pad);
    final h = math.max(1.0, size.height - 2 * pad);
    final scale = math.min(w / (b.width * k), h / b.height);
    final drawn = Size(b.width * k * scale, b.height * scale);
    final offset = Offset(pad + (w - drawn.width) / 2, pad + (h - drawn.height) / 2);
    return _Projection(Offset(b.left, b.bottom), scale, offset, k);
  }

  // Rect's "bottom" is the larger y, i.e. the northernmost latitude here.
  Offset toScreen(Offset lonLat) =>
      Offset((lonLat.dx - origin.dx) * k * scale, (origin.dy - lonLat.dy) * scale) + offset;

  Offset toLonLat(Offset screen) {
    final p = screen - offset;
    return Offset(p.dx / (k * scale) + origin.dx, origin.dy - p.dy / scale);
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter({required this.regions, required this.proj, required this.fill, this.hover, this.selected});

  final List<MapRegion> regions;
  final _Projection proj;
  final Color Function(MapRegion) fill;
  final MapRegion? hover;
  final MapRegion? selected;

  Path _path(MapRegion r) {
    final path = Path();
    for (final ring in r.rings) {
      path.addPolygon([for (final p in ring) proj.toScreen(p)], true);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..color = AppColors.white
      ..strokeWidth = 0.8;
    for (final r in regions) {
      final path = _path(r);
      canvas.drawPath(path, Paint()..color = fill(r));
      canvas.drawPath(path, border);
    }
    // Outlines on top, so they aren't covered by a neighbour's fill.
    for (final (r, width) in [(selected, 2.4), (hover, 1.8)]) {
      if (r == null) continue;
      canvas.drawPath(
        _path(r),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = AppColors.ink
          ..strokeWidth = width,
      );
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => true;
}

class _Legend extends StatelessWidget {
  const _Legend({required this.max, required this.measure});
  final double max;
  final MapMeasure measure;

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 11.5, color: AppColors.muted);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const Text('0', style: small),
      const SizedBox(width: 6),
      Container(
        width: 140,
        height: 10,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          gradient: LinearGradient(colors: [_shade(0, 1), _shade(0.25, 1), _shade(1, 1)]),
        ),
      ),
      const SizedBox(width: 6),
      Text('${_fmt(max, measure)} ${_unit(measure)}', style: small),
      const SizedBox(width: 14),
      Container(width: 12, height: 12, decoration: BoxDecoration(color: _noData, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 6),
      Text(
          switch (measure) {
            MapMeasure.perFarm => 'Under 3 farms',
            MapMeasure.visits => 'No visits',
            _ => 'No farms',
          },
          style: small),
    ]);
  }
}

// ───────────────────────────── side panels ───────────────────────────────

class _NationalPanel extends StatelessWidget {
  const _NationalPanel({
    required this.data,
    required this.regions,
    required this.figures,
    required this.measure,
    required this.bySub,
  });

  final HerdMapData data;
  final List<MapRegion> regions;
  final Map<MapRegion, AreaFigures> figures;
  final MapMeasure measure;
  final bool bySub;

  @override
  Widget build(BuildContext context) {
    final t = data.total;
    final headline = switch (measure) {
      MapMeasure.pigs => ('PIGS ON RECORD', fmtInt(t.pigs)),
      MapMeasure.sows => ('SOWS ON RECORD', fmtInt(t.sows)),
      MapMeasure.farms => ('FARMS COUNTED', fmtInt(t.farms)),
      MapMeasure.perFarm => ('PIGS PER FARM', t.farms == 0 ? '—' : (t.pigs / t.farms).round().toString()),
      MapMeasure.visits => ('VISITS IN THE PERIOD', fmtInt(t.visits)),
    };
    final shaded = [
      for (final r in regions)
        if (figures[r]?.value(measure) case final v?) (r, v),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    // Areas with a figure for what's shown (farms, or visits).
    final withFarms = regions.where((r) => figures[r]?.value(measure) != null).length;
    final top = shaded.take(10).toList();
    final max = top.isEmpty ? 0.0 : top.first.$2;

    return _Panel(children: [
      Text(headline.$1, style: AppText.eyebrow.copyWith(fontSize: 10.5)),
      const SizedBox(height: 4),
      Text(headline.$2, style: const TextStyle(fontFamily: kMono, fontSize: 30, fontWeight: FontWeight.w500)),
      Text(
        'in $withFarms of ${regions.length} ${bySub ? 'sub-counties' : 'counties'}'
        '${measure == MapMeasure.visits ? '' : ' · ${fmtInt(t.farms)} farms'}',
        style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
      ),
      const SizedBox(height: 18),
      Text('Top ${bySub ? 'sub-counties' : 'counties'}', style: AppText.cardTitle.copyWith(fontSize: 16)),
      const SizedBox(height: 8),
      if (top.isEmpty)
        const Text('No farms with a count yet', style: TextStyle(fontSize: 13, color: AppColors.muted))
      else
        for (final (r, v) in top)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(
                width: 120,
                child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: Stack(children: [
                    Container(height: 10, color: AppColors.page),
                    FractionallySizedBox(
                      widthFactor: max == 0 ? 0 : v / max,
                      child: Container(height: 10, color: _shade(v, max)),
                    ),
                  ]),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(_fmt(v, measure),
                    textAlign: TextAlign.right, style: const TextStyle(fontFamily: kMono, fontSize: 12.5)),
              ),
            ]),
          ),
      const SizedBox(height: 14),
      const Text('Click a county on the map to see its farms.', style: TextStyle(fontSize: 12, color: AppColors.muted)),
      if (measure == MapMeasure.visits && data.offMapVisits > 0) ...[
        const SizedBox(height: 8),
        Text(
          '${data.offMapVisits} ${data.offMapVisits == 1 ? 'visit has' : 'visits have'} no county on the map '
          '(blank or unrecognised): in the total, not on the map.',
          style: const TextStyle(fontSize: 12, color: AppColors.amberText),
        ),
      ],
      if (measure != MapMeasure.visits && data.offMap.isNotEmpty) ...[
        const SizedBox(height: 8),
        Tooltip(
          message: [for (final f in data.offMap.take(15)) f.name].join('\n') +
              (data.offMap.length > 15 ? '\n…' : ''),
          child: Text(
            '${data.offMap.length} counted ${data.offMap.length == 1 ? 'farm has' : 'farms have'} '
            'no county on the map (blank or unrecognised): in the total, not on the map. Hover for names.',
            style: const TextStyle(fontSize: 12, color: AppColors.amberText),
          ),
        ),
      ],
    ]);
  }
}

class _CountyPanel extends StatelessWidget {
  const _CountyPanel({
    required this.data,
    required this.county,
    required this.sub,
    required this.measure,
    required this.bySows,
    required this.onClearSub,
  });

  final HerdMapData data;
  final MapRegion county;
  final MapRegion? sub;
  final MapMeasure measure;
  final bool bySows;
  final VoidCallback onClearSub;

  @override
  Widget build(BuildContext context) {
    final area = sub != null ? data.bySubcounty[sub] : data.byCounty[county];
    final where = sub == null ? county.name : '${sub!.name}, ${county.name}';
    if (measure == MapMeasure.visits) return _visitsPanel(area, where);
    final rows = data.topFarms(county: county, subcounty: sub, bySows: bySows);

    return _Panel(children: [
      Row(children: [
        Expanded(child: Text(where, style: AppText.cardTitle.copyWith(fontSize: 18))),
        if (sub != null)
          TextButton(onPressed: onClearSub, child: Text('All of ${county.name}')),
      ]),
      const SizedBox(height: 4),
      Text(
        area == null || area.farms == 0
            ? 'No farms with a count'
            : '${fmtInt(area.pigs)} pigs · ${fmtInt(area.sows)} sows · ${fmtInt(area.farms)} farms',
        style: const TextStyle(fontSize: 13, color: AppColors.muted),
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: Text('Top ${rows.length < 30 ? rows.length : 30} farms by ${bySows ? 'sows' : 'pigs'}',
              style: AppText.cardTitle.copyWith(fontSize: 16)),
        ),
        // Admins only: EOs can't pull anything out of the web app.
        if (Session.instance.isAdmin && rows.isNotEmpty)
          TextButton.icon(
            onPressed: () => _export(rows, where),
            icon: const Icon(Icons.download, size: 16, color: AppColors.green),
            label: const Text('Excel', style: TextStyle(color: AppColors.green)),
          ),
      ]),
      const SizedBox(height: 6),
      if (rows.isEmpty)
        const Text('No farms with a count here', style: TextStyle(fontSize: 13, color: AppColors.muted))
      else
        for (final (i, p) in rows.indexed) _FarmRow(rank: i + 1, p: p, bySows: bySows, showSub: sub == null),
    ]);
  }

  /// Visits mode: the most-visited farms in the period.
  Widget _visitsPanel(AreaFigures? area, String where) {
    final rows = data.mostVisited(county: county, subcounty: sub);
    final n = area?.visits ?? 0;
    return _Panel(children: [
      Row(children: [
        Expanded(child: Text(where, style: AppText.cardTitle.copyWith(fontSize: 18))),
        if (sub != null) TextButton(onPressed: onClearSub, child: Text('All of ${county.name}')),
      ]),
      const SizedBox(height: 4),
      Text('${fmtInt(n)} ${n == 1 ? 'visit' : 'visits'} in the period · ${rows.length} '
          '${rows.length == 1 ? 'farm' : 'farms'}${rows.length == 30 ? ' or more' : ''}',
          style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      const SizedBox(height: 14),
      Text('Most visited farms', style: AppText.cardTitle.copyWith(fontSize: 16)),
      const SizedBox(height: 6),
      if (rows.isEmpty)
        const Text('No visits here in this period', style: TextStyle(fontSize: 13, color: AppColors.muted))
      else
        for (final (i, f) in rows.indexed) _VisitedRow(rank: i + 1, f: f),
    ]);
  }

  void _export(List<PlacedFarm> rows, String where) {
    final now = DateTime.now();
    final bytes = buildWorkbook(
      sheets: [
        XSheet(
          name: 'Top farms',
          columns: const [
            ('#', 6),
            ('Farmer', 28),
            ('PF No.', 11),
            ('County', 14),
            ('Sub-county', 16),
            ('EO', 20),
            ('Pigs', 8),
            ('Sows', 8),
            ('Last counted', 13),
          ],
          rows: [
            for (final (i, p) in rows.indexed)
              [
                XCell.number(i + 1),
                XCell.text(p.farmer.name),
                XCell.textOrNa(p.farmer.pfNumber),
                XCell.text(p.farmer.location.county),
                XCell.text(p.farmer.location.subcounty),
                XCell.text(p.farmer.assignedEoName),
                XCell.number(p.pigs),
                XCell.number(p.sows),
                XCell.date(p.farmer.summary?.lastVisitDate),
              ],
          ],
        ),
      ],
      notes: XNotes(name: 'About', lines: [
        ('Herd map: top farms in $where', XStyles.title),
        ('Exported ${exportStamp(now)} by ${Session.instance.user?.fullName ?? 'unknown'}', XStyles.muted),
        ('', null),
        ('Ranked by ${bySows ? 'sows' : 'pigs'}, from each farm\'s latest count (any date).', null),
        ("This file holds farmers' personal data. Keep it inside FCL and delete "
            'copies you no longer need.', XStyles.flag),
      ]),
    );
    downloadBytes(bytes, exportFileName('Top-farms-${where.replaceAll(RegExp('[^A-Za-z]+'), '-')}', now));
  }
}

/// "1  Kamau Piggery · Kandara      420 pigs · 12 Nov". Click opens the
/// farmer; Ctrl/Cmd-click or middle-click a new tab.
class _FarmRow extends StatelessWidget {
  const _FarmRow({required this.rank, required this.p, required this.bySows, required this.showSub});

  final int rank;
  final PlacedFarm p;
  final bool bySows;
  final bool showSub;

  @override
  Widget build(BuildContext context) {
    final path = '/farmers/${p.farmer.id}';
    final sub = p.farmer.location.subcounty;
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kMiddleMouseButton) openInNewTab(path);
      },
      child: InkWell(
        onTap: () {
          final newTab = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
          newTab ? openInNewTab(path) : context.go(path);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
          child: Row(children: [
            SizedBox(
              width: 26,
              child: Text('$rank', style: const TextStyle(fontFamily: kMono, fontSize: 12, color: AppColors.faint)),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.farmer.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                Text(
                  [
                    if (showSub) sub.isEmpty ? 'no sub-county' : sub,
                    'counted ${Formatters.date(p.farmer.summary?.lastVisitDate)}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ]),
            ),
            Text('${fmtInt(bySows ? p.sows : p.pigs)} ${bySows ? 'sows' : 'pigs'}',
                style: const TextStyle(fontFamily: kMono, fontSize: 13, fontWeight: FontWeight.w500)),
          ]),
        ),
      ),
    );
  }
}

/// "1  Kamau Piggery · last 20 Nov      3 visits". Opens the farmer.
class _VisitedRow extends StatelessWidget {
  const _VisitedRow({required this.rank, required this.f});
  final int rank;
  final VisitedFarm f;

  @override
  Widget build(BuildContext context) {
    final path = '/farmers/${f.farmerId}';
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kMiddleMouseButton) openInNewTab(path);
      },
      child: InkWell(
        onTap: () {
          final newTab = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
          newTab ? openInNewTab(path) : context.go(path);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
          child: Row(children: [
            SizedBox(
              width: 26,
              child: Text('$rank', style: const TextStyle(fontFamily: kMono, fontSize: 12, color: AppColors.faint)),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                Text('last visit ${Formatters.date(f.last)}',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
              ]),
            ),
            Text('${f.visits} ${f.visits == 1 ? 'visit' : 'visits'}',
                style: const TextStyle(fontFamily: kMono, fontSize: 13, fontWeight: FontWeight.w500)),
          ]),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

/// The Overview's pill look: dark when chosen.
class _Pill extends StatelessWidget {
  const _Pill(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? AppColors.ink : AppColors.white,
        shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.ink : AppColors.inputBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? AppColors.white : AppColors.ink,
                )),
          ),
        ),
      );
}