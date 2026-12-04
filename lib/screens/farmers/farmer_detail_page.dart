import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/visit_template.dart';
import '../../core/models/farmer.dart';
import '../../core/models/visit.dart';
import '../../core/utils/formatters.dart';
import '../../data/visit_facts.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/app_table.dart';
import '../../widgets/detail_bits.dart';
import '../../widgets/score_text.dart';
import 'farmer_delete_dialog.dart';
import 'farmer_edit_dialog.dart';

/// One farmer: details, the latest herd, and every visit, newest first.
/// Laid out from the phone's farmer page, with the room a desk gives:
/// details and herd side by side, the full visit history below.
///
/// Live: an EO's edit or a new visit shows up without a reload. Reads one
/// farmer document and that farmer's visits, nothing else.
///
/// Admins: "Edit farmer" changes details, PF and EO; 🗑 deletes or merges
/// a duplicate / test farmer (step 10, 3 Dec).
class FarmerDetailPage extends StatefulWidget {
  const FarmerDetailPage({super.key, required this.farmerId});

  final String farmerId;

  @override
  State<FarmerDetailPage> createState() => _FarmerDetailPageState();
}

class _FarmerDetailPageState extends State<FarmerDetailPage> {
  late final _db = FirebaseFirestore.instance;
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _farmer =
      _db.collection('farmers').doc(widget.farmerId).snapshots();
  // All of this farmer's visits, any date: the history isn't tied to the
  // date chip. Single-field query, so no index needed.
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _visits =
      _db.collection('visits').where('farmer_id', isEqualTo: widget.farmerId).snapshots();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: _farmer,
      builder: (context, snap) {
        if (snap.hasError) return _message("Couldn't load this farmer: ${snap.error}");
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        if (!snap.data!.exists) return _message('This farmer no longer exists.');
        final f = Farmer.fromDoc(snap.data!);

        return StreamBuilder(
          stream: _visits,
          builder: (context, vs) {
            final visits = vs.hasData
                ? ([
                    for (final d in vs.data!.docs)
                      // The counting rule: submitted or legacy, never drafts.
                      if (d.data()['status'] == 'submitted' || d.data()['source'] == 'legacy')
                        Visit.fromDoc(d),
                  ]..sort((a, b) => b.visitDate.compareTo(a.visitDate)))
                : null;
            return _page(context, f, visits, vs.error);
          },
        );
      },
    );
  }

  Widget _message(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SelectableText(text, style: const TextStyle(color: AppColors.alert, fontSize: 14)),
        ),
      );

  Widget _page(BuildContext context, Farmer f, List<Visit>? visits, Object? visitsError) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 1000;
      final details = _Details(f);
      final herd = _LatestHerd(f);

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 12, 28, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const BackLink(label: 'Farmers', fallback: '/farmers'),
            const SizedBox(height: 4),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Text(f.name, style: AppText.pageTitle.copyWith(fontSize: 26)),
                    // The PF says where it stands, as on the phone: green when
                    // set, amber while one typed offline is being checked,
                    // orange when blank.
                    if (f.pfNumber != null)
                      Pill(f.pfNumber!, fg: AppColors.green, bg: AppColors.greenTint, mono: true)
                    else if (f.pfReported != null)
                      Pill('${f.pfReported} · being checked', fg: AppColors.amberText, bg: AppColors.amberTint)
                    else
                      const Pill('PF blank', fg: AppColors.alert, bg: AppColors.alertTint),
                  ],
                ),
              ),
              // Admins: name, contact, place, PF and EO in one form.
              if (Session.instance.isAdmin)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () async {
                    final saved = await showFarmerEditDialog(context, f);
                    if (saved == true && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved ${f.name}.')));
                    }
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit farmer'),
                ),
              // Admins: duplicates and test farms (3 Dec). Merging or
              // deleting their visits is chosen in the dialog.
              if (Session.instance.isAdmin) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Delete or merge this farmer',
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.alert,
                      side: const BorderSide(color: AppColors.alertBorder),
                      minimumSize: const Size(40, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: () async {
                      // Taken BEFORE the dialog: once the farmer is deleted
                      // this page's live view rebuilds without this button,
                      // so its context is gone by the time we get back.
                      final router = GoRouter.of(context);
                      final messenger = ScaffoldMessenger.of(context);
                      final done = await showFarmerDeleteDialog(context, f);
                      if (done == null) return;
                      messenger.showSnackBar(SnackBar(content: Text(done)));
                      router.go('/farmers'); // the farmer is gone: back to the list
                    },
                    child: const Icon(Icons.delete_outline, size: 20),
                  ),
                ),
              ],
            ]),
            if (f.needsUpdate.isNotEmpty) ...[
              const SizedBox(height: 14),
              _NeedsUpdate(f.needsUpdate),
            ],
            const SizedBox(height: 18),
            if (wide)
              // Top-aligned, no IntrinsicHeight: the herd card's grid uses
              // a LayoutBuilder, which can't be measured that way (it left
              // the page blank and unclickable, 30 Nov).
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 440, child: details),
                  const SizedBox(width: 20),
                  Expanded(child: herd),
                ],
              )
            else ...[
              details,
              const SizedBox(height: 16),
              herd,
            ],
            const SizedBox(height: 20),
            _History(farmerId: f.id, visits: visits, error: visitsError),
          ],
        ),
      );
    });
  }
}

/// The old app left some farmers incomplete; the phone prompts their EO.
class _NeedsUpdate extends StatelessWidget {
  const _NeedsUpdate(this.needs);

  final List<String> needs;

  static const _names = {'location': 'location', 'id': 'ID number', 'phone': 'phone number'};

  @override
  Widget build(BuildContext context) {
    final what = needs.map((n) => _names[n] ?? n).join(', ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.amberTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amberBorder),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 18, color: AppColors.amberText),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Missing: $what. The EO is asked to fill it in on the next visit.',
                style: const TextStyle(fontSize: 14, color: AppColors.amberText)),
          ),
        ],
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details(this.f);

  final Farmer f;

  @override
  Widget build(BuildContext context) {
    const mono = TextStyle(fontFamily: kMono, fontSize: 14);
    return DetailCard(
      title: 'Details',
      child: Column(
        children: [
          InfoRow(
            'Mobile',
            f.mobile.isEmpty
                ? const Text('—', style: TextStyle(fontSize: 14))
                // Selectable: copy it into WhatsApp or a dialler.
                : SelectableText(f.mobile, style: mono),
          ),
          InfoRow('PF number', Text(f.pfNumber ?? f.pfReported ?? 'Blank', style: mono)),
          InfoRow('ID number', f.idNumber == null ? const Text('—') : SelectableText(f.idNumber!, style: mono)),
          InfoRow.text('Email', f.email),
          InfoRow.text(
            'Location',
            f.location.isEmpty ? 'No location' : f.location.full,
            color: f.location.isEmpty ? AppColors.alert : null,
          ),
          InfoRow.text('Assigned EO', f.assignedEoName),
          if (f.previousEoName != null) InfoRow.text('Previous EO', f.previousEoName),
          InfoRow.text('Registered', Formatters.date(f.registeredAt)),
          InfoRow.text('Source', f.source == 'seed' ? 'Imported' : 'Registered in the app', last: true),
        ],
      ),
    );
  }
}

/// The herd at the latest visit, from the summary the Cloud Function
/// keeps: the same numbers Projections works from.
///
/// Layout from the 4 Dec wireframe (option 2): one header strip of total,
/// sows, gilts, boars and score, so the breeding stock is in view the
/// moment the page opens; the visit page's age ladder underneath.
class _LatestHerd extends StatelessWidget {
  const _LatestHerd(this.f);

  final Farmer f;

  @override
  Widget build(BuildContext context) {
    final s = f.summary;
    if (s == null || s.lastVisitDate == null) {
      return const DetailCard(
        title: 'Latest herd',
        child: Text('No visits yet. The herd appears here after the first one.',
            style: TextStyle(fontSize: 14, color: AppColors.muted)),
      );
    }
    String n(int? v) => v == null ? '—' : fmtInt(v);

    return DetailCard(
      title: 'Latest herd',
      trailing: Text(
        '${Formatters.date(s.lastVisitDate)}${s.lastEoName == null ? '' : ' · ${s.lastEoName}'}',
        style: const TextStyle(fontSize: 13, color: AppColors.muted),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HerdStrip([
            // Total gets a touch more room and a bigger number: it's the
            // headline, the other four are its breakdown.
            (n(s.totalPigs), 'Total pigs', null, 6),
            (n(s.sows), 'Sows', null, 5),
            (n(s.gilts), 'Gilts', null, 5),
            (n(s.boars), 'Boars', null, 5),
            // No score (old paper visit, draft): the dash goes faint so it
            // doesn't read like a real figure.
            (
              s.scorePct == null ? '—' : '${s.scorePct}%',
              'Last score',
              s.scorePct == null ? AppColors.faint : ScoreText.colorFor(s.scorePct),
              5,
            ),
          ]),
          const SizedBox(height: 18),
          Text('GROWING PIGS BY AGE', style: AppText.eyebrow.copyWith(fontSize: 11)),
          const SizedBox(height: 8),
          // Summaries written before 25 Nov have no bands until the
          // backfill runs: say so rather than draw eight empty tracks.
          if (s.bands.isEmpty)
            const Text('Age bands not in the summary yet (run the summary backfill).',
                style: TextStyle(fontSize: 13, color: AppColors.muted))
          else
            AgeLadder([for (final (key, label) in PopulationTemplate.bands) (label, s.bands[key] ?? 0)]),
        ],
      ),
    );
  }
}

/// Five stats in one bordered strip, split by hairlines.
///
/// IntrinsicHeight keeps every cell the same height, and FittedBox shrinks
/// a long number instead of wrapping it: the old boxes broke "1,914" over
/// two lines and ended up different heights.
class _HerdStrip extends StatelessWidget {
  const _HerdStrip(this.stats);

  /// (value, label, colour or null for ink, flex). The first is the headline.
  final List<(String value, String label, Color? color, int flex)> stats;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (value, label, color, flex)) in stats.indexed) ...[
              if (i > 0) const VerticalDivider(width: 1, thickness: 1, color: AppColors.line),
              Expanded(
                flex: flex,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          value,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamily: kMono,
                            fontSize: i == 0 ? 28 : 24,
                            fontWeight: FontWeight.w500,
                            color: color ?? AppColors.ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.eyebrow.copyWith(fontSize: 10.5, letterSpacing: 1.2),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Every visit to this farm, newest first, with a small score trend.
/// Clicking a row opens the visit (Ctrl+click: new tab).
class _History extends StatelessWidget {
  const _History({required this.farmerId, required this.visits, required this.error});

  final String farmerId;
  final List<Visit>? visits;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final list = visits;
    Widget body;
    if (error != null) {
      body = Text("Couldn't load the visits: $error", style: const TextStyle(color: AppColors.alert));
    } else if (list == null) {
      body = const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (list.isEmpty) {
      body = const Text('No visits on record.', style: TextStyle(fontSize: 14, color: AppColors.muted));
    } else {
      final isAdmin = Session.instance.isAdmin;
      String link(Visit v) => '/farmers/$farmerId/visits/${v.id}';
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ScoreTrend(list),
          const SizedBox(height: 14),
          // A fixed height for the table: it scrolls inside if a farm has
          // many visits, instead of making this page miles long.
          SizedBox(
            height: AppTable.headerHeight + AppTable.rowHeight * list.length.clamp(1, 10).toDouble() + 2,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AppTable<Visit>(
                rows: list,
                initialSort: 0,
                initialAscending: false,
                rowLink: link,
                onRowTap: (v) => context.go(link(v)),
                columns: [
                  TableColumn(
                    label: 'Visit date',
                    width: 120,
                    sortKey: (v) => v.visitDate,
                    cell: (v) => Text(Formatters.date(v.visitDate)),
                  ),
                  if (isAdmin)
                    TableColumn(label: 'EO', width: 160, grow: true, sortKey: (v) => v.eoName.toLowerCase(), cell: (v) => Text(v.eoName)),
                  TableColumn(
                    label: 'Visit score (%)',
                    width: 130,
                    numeric: true,
                    sortKey: (v) => v.scorePct,
                    cell: (v) => ScoreText(v.scorePct),
                  ),
                  TableColumn(
                    label: 'Rating',
                    width: 108,
                    sortKey: (v) => v.scorePct,
                    cell: (v) => Text(Rating.of(v.scorePct)?.label ?? '—',
                        style: TextStyle(color: ScoreText.colorFor(v.scorePct))),
                  ),
                  TableColumn(
                    label: 'Total pigs',
                    width: 110,
                    numeric: true,
                    sortKey: (v) => v.totalPigs,
                    cell: (v) => Text(v.totalPigs == null ? '—' : fmtInt(v.totalPigs!)),
                  ),
                  TableColumn(
                    label: 'Sows',
                    width: 80,
                    numeric: true,
                    sortKey: (v) => v.count('sows'),
                    cell: (v) => Text(v.count('sows') == null ? '—' : fmtInt(v.count('sows')!)),
                  ),
                  TableColumn(
                    label: 'Recs',
                    width: 80,
                    numeric: true,
                    sortKey: (v) => v.recommendations.length,
                    cell: (v) => Text('${v.recommendations.length}'),
                  ),
                  TableColumn(
                    label: 'Source',
                    width: 100,
                    grow: !isAdmin,
                    sortKey: (v) => v.sourceLabel,
                    cell: (v) => Text(v.sourceLabel, style: const TextStyle(color: AppColors.faint)),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return DetailCard(
      title: 'Visits',
      trailing: list == null
          ? null
          : Text('${list.length} on record', style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      child: body,
    );
  }
}

/// One bar per scored visit, oldest on the left, coloured by its rating
/// band, so "getting better or worse?" is a glance. Legacy visits (never
/// scored) are a grey stub, not a zero.
class _ScoreTrend extends StatelessWidget {
  const _ScoreTrend(this.visits);

  final List<Visit> visits;

  @override
  Widget build(BuildContext context) {
    // The last 12, oldest first.
    final shown = visits.take(12).toList().reversed.toList();
    const height = 64.0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(
          width: 110,
          child: Text('SCORE TREND', style: AppText.eyebrow.copyWith(fontSize: 11)),
        ),
        for (final v in shown)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Tooltip(
              message: '${Formatters.date(v.visitDate)} · '
                  '${v.scorePct == null ? 'no score' : '${v.scorePct}%'}',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(v.scorePct == null ? '' : '${v.scorePct}',
                      style: const TextStyle(fontFamily: kMono, fontSize: 10.5, color: AppColors.muted)),
                  const SizedBox(height: 2),
                  Container(
                    width: 22,
                    height: v.scorePct == null ? 4 : (height * v.scorePct! / 100).clamp(4, height).toDouble(),
                    decoration: BoxDecoration(
                      color: v.scorePct == null ? AppColors.line : ScoreText.colorFor(v.scorePct),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}