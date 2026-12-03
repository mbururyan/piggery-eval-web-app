import 'package:flutter/material.dart';

import '../../core/models/farmer.dart';
import '../../core/utils/formatters.dart';
import '../../data/data_quality.dart';
import '../../data/data_store.dart';
import '../../theme/app_theme.dart';
import '../../utils/num_format.dart';
import '../../widgets/app_table.dart';
import '../shell/top_bar.dart';
import 'dq_farmer_table.dart';

/// Data quality → Never visited (admins, 3 Dec): farmers with no visit on
/// record. "By EO" first (how many each EO has, and what share of their
/// farmers that is); "See list" opens that EO's farmers, with the export.
class NeverVisitedPage extends StatefulWidget {
  const NeverVisitedPage({super.key});

  @override
  State<NeverVisitedPage> createState() => _NeverVisitedPageState();
}

class _EoLine {
  _EoLine(this.uid, this.name);
  final String uid; // '' = Unassigned
  final String name;
  int never = 0;
  int all = 0;
  DateTime? oldest;
}

class _NeverVisitedPageState extends State<NeverVisitedPage> {
  bool _byEo = true;
  String? _eo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DataStore.instance,
      builder: (context, _) {
        final store = DataStore.instance;
        final q = DataQuality.compute(store.farmers, store.pfClashes);

        final tabs = [
          ChoiceChip(
            label: const Text('By EO'),
            selected: _byEo,
            showCheckmark: false,
            onSelected: (_) => setState(() => _byEo = true),
          ),
          ChoiceChip(
            label: Text('All farmers · ${fmtInt(q.neverVisited.length)}'),
            selected: !_byEo,
            showCheckmark: false,
            onSelected: (_) => setState(() => _byEo = false),
          ),
        ];

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DetailTopBar(title: 'Never visited', fallback: '/data-quality', backTooltip: 'Back to Data quality'),
          Expanded(
            child: _byEo
                ? _ByEo(
                    lines: _lines(store.farmers, q.neverVisited),
                    tabs: tabs,
                    onOpen: (uid) => setState(() {
                      _eo = uid;
                      _byEo = false;
                    }),
                  )
                : DqFarmerTable(
                    farmers: q.neverVisited,
                    title: 'Never visited',
                    ask: 'These farmers have no visit on record. Visit them, or tell the office if they no longer keep pigs.',
                    eoUid: _eo,
                    onEoChanged: (v) => setState(() => _eo = v),
                    leading: tabs,
                  ),
          ),
        ]);
      },
    );
  }

  List<_EoLine> _lines(List<Farmer> all, List<Farmer> never) {
    final lines = <String, _EoLine>{};
    _EoLine line(Farmer f) => lines.putIfAbsent(
        f.assignedEoUid, () => _EoLine(f.assignedEoUid, f.assignedEoUid.isEmpty ? 'Unassigned' : f.assignedEoName));
    for (final f in all) {
      line(f).all++;
    }
    for (final f in never) {
      final l = line(f);
      l.never++;
      final r = f.registeredAt;
      if (r != null && (l.oldest == null || r.isBefore(l.oldest!))) l.oldest = r;
    }
    return lines.values.where((l) => l.never > 0).toList()
      ..sort((a, b) {
        if (a.uid.isEmpty) return 1; // Unassigned last
        if (b.uid.isEmpty) return -1;
        return b.never.compareTo(a.never);
      });
  }
}

class _ByEo extends StatelessWidget {
  const _ByEo({required this.lines, required this.tabs, required this.onOpen});
  final List<_EoLine> lines;
  final List<Widget> tabs;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 14, 28, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, children: tabs),
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: AppTable<_EoLine>(
              rows: lines,
              emptyText: 'Every farmer has been visited at least once.',
              onRowTap: (l) => onOpen(l.uid),
              columns: [
                TableColumn(
                  label: 'EO',
                  width: 220,
                  grow: true,
                  sortKey: (l) => l.name.toLowerCase(),
                  cell: (l) => Text(l.name,
                      style: TextStyle(fontWeight: FontWeight.w600, color: l.uid.isEmpty ? AppColors.muted : AppColors.ink)),
                ),
                TableColumn(
                  label: 'Never visited',
                  width: 130,
                  numeric: true,
                  sortKey: (l) => l.never,
                  cell: (l) => Text(fmtInt(l.never), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                TableColumn(
                  label: 'Of their farmers',
                  width: 160,
                  numeric: true,
                  sortKey: (l) => l.all == 0 ? 0 : l.never / l.all,
                  cell: (l) => Text('${fmtInt(l.all)} (${(100 * l.never / l.all).round()}%)'),
                ),
                TableColumn(
                  label: 'Oldest registered',
                  width: 160,
                  sortKey: (l) => l.oldest,
                  cell: (l) => Text(l.oldest == null ? '—' : Formatters.date(l.oldest)),
                ),
                TableColumn(
                  label: '',
                  width: 110,
                  cell: (l) => const Text('See list →', style: TextStyle(color: AppColors.red)),
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}