import 'package:flutter/material.dart';

import '../../data/data_quality.dart';
import '../../data/data_store.dart';
import '../../utils/num_format.dart';
import '../shell/top_bar.dart';
import 'dq_farmer_table.dart';

/// Data quality → Missing details (admins, 3 Dec): farmers with no
/// location, ID number, phone or email, one tab each. "Export for EOs"
/// gives each EO their own sheet to fill in on their next visits; ✎ Fix
/// opens the Edit farmer form here.
class MissingDetailsPage extends StatefulWidget {
  const MissingDetailsPage({super.key});

  @override
  State<MissingDetailsPage> createState() => _MissingDetailsPageState();
}

enum _Gap { location, id, phone, email }

class _MissingDetailsPageState extends State<MissingDetailsPage> {
  _Gap _gap = _Gap.location;
  String? _eo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DataStore.instance,
      builder: (context, _) {
        final store = DataStore.instance;
        final q = DataQuality.compute(store.farmers, store.pfClashes);
        final (list, title, ask) = switch (_gap) {
          _Gap.location => (q.noLocation, 'No location', 'Fill in the county and sub-county on your next visit (Edit farmer on the phone).'),
          _Gap.id => (q.noId, 'No ID number', "Ask for the farmer's national ID number on your next visit."),
          _Gap.phone => (q.noPhone, 'No phone', "Get the farmer's phone number on your next visit."),
          _Gap.email => (q.noEmail, 'No email', 'Ask for an email if the farmer has one: their visit report is emailed to it.'),
        };
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const DetailTopBar(title: 'Missing details', fallback: '/data-quality', backTooltip: 'Back to Data quality'),
          Expanded(
            child: DqFarmerTable(
              key: ValueKey(_gap), // a new tab starts with an empty search
              farmers: list,
              title: title,
              ask: ask,
              eoUid: _eo,
              onEoChanged: (v) => setState(() => _eo = v),
              leading: [
                for (final (g, label, n) in [
                  (_Gap.location, 'No location', q.noLocation.length),
                  (_Gap.id, 'No ID number', q.noId.length),
                  (_Gap.phone, 'No phone', q.noPhone.length),
                  (_Gap.email, 'No email', q.noEmail.length),
                ])
                  ChoiceChip(
                    label: Text('$label · ${fmtInt(n)}'),
                    selected: _gap == g,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _gap = g),
                  ),
              ],
            ),
          ),
        ]);
      },
    );
  }
}