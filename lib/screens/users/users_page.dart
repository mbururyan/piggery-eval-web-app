import 'package:flutter/material.dart';

import '../../core/utils/formatters.dart';
import '../../data/data_store.dart';
import '../../data/users_admin.dart';
import '../../services/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_table.dart';
import '../../widgets/detail_bits.dart';
import 'user_dialogs.dart';

/// Users (step 9, 1 Dec; admins only): every account, live, with add,
/// edit, change password and deactivate / reactivate. The changes go
/// through admin-only Cloud Functions (functions/users.js), because a
/// browser can't create accounts or set other people's passwords.
///
/// "Farmers" counts who each person looks after NOW (assigned_eo_uid),
/// from the farmers the app already holds, so no extra reads.
class UsersPage extends StatefulWidget {
  const UsersPage({super.key});

  @override
  State<UsersPage> createState() => _UsersPageState();
}

enum _Show { all, eos, admins, deactivated }

class _UsersPageState extends State<UsersPage> {
  late final _users = UsersAdmin.instance.watch();
  final _search = TextEditingController();
  _Show _show = _Show.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toast(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<UserRecord>>(
      stream: _users,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Text("Couldn't load the accounts: ${snap.error}", style: const TextStyle(color: AppColors.alert)),
          );
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        return ListenableBuilder(
          listenable: DataStore.instance,
          builder: (context, _) => _body(snap.data!),
        );
      },
    );
  }

  Widget _body(List<UserRecord> all) {
    // Farmers each person looks after now.
    final farmers = <String, int>{};
    for (final f in DataStore.instance.farmers) {
      if (f.assignedEoUid.isNotEmpty) farmers[f.assignedEoUid] = (farmers[f.assignedEoUid] ?? 0) + 1;
    }

    final q = _search.text.trim().toLowerCase();
    final rows = [
      for (final u in all)
        if (switch (_show) {
              _Show.all => u.active,
              _Show.eos => u.active && !u.isAdmin,
              _Show.admins => u.active && u.isAdmin,
              _Show.deactivated => !u.active,
            } &&
            (q.isEmpty ||
                u.fullName.toLowerCase().contains(q) ||
                u.username.contains(q) ||
                u.email.toLowerCase().contains(q) ||
                u.phone.contains(q)))
          u,
    ]..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));

    int count(bool Function(UserRecord) t) => all.where(t).length;
    final me = Session.instance.user?.uid;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 16, 28, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 300,
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Name, username, email or phone',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 6),
              for (final (s, label, n) in [
                (_Show.all, 'All active', count((u) => u.active)),
                (_Show.eos, 'EOs', count((u) => u.active && !u.isAdmin)),
                (_Show.admins, 'Admins', count((u) => u.active && u.isAdmin)),
                (_Show.deactivated, 'Deactivated', count((u) => !u.active)),
              ])
                ChoiceChip(
                  label: Text('$label · $n'),
                  selected: _show == s,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _show = s),
                ),
              // Wrap has no Spacer; the button sits at the end of the row.
              const SizedBox(width: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.green, minimumSize: const Size(0, 42)),
                onPressed: () async {
                  final ok = await showUserForm(context);
                  if (ok == true) _toast('Account created.');
                },
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: const Text('Add user'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: AppTable<UserRecord>(
                rows: rows,
                emptyText: q.isEmpty ? 'No accounts here.' : 'No account matches "$q".',
                onRowTap: (u) => showUserForm(context, existing: u),
                columns: _columns(farmers, me),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<TableColumn<UserRecord>> _columns(Map<String, int> farmers, String? me) {
    const mono = TextStyle(fontFamily: kMono, fontSize: 13);
    const muted = TextStyle(fontSize: 13.5, color: AppColors.muted);
    return [
      TableColumn(
        label: 'Name',
        width: 220,
        grow: true,
        sortable: true,
        sortKey: (u) => u.displayName.toLowerCase(),
        cell: (u) => Row(children: [
          Flexible(
            child: Text(u.displayName,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                  color: u.active ? AppColors.ink : AppColors.muted,
                )),
          ),
          if (u.uid == me) ...[
            const SizedBox(width: 8),
            const Pill('You', fg: AppColors.muted, bg: AppColors.page),
          ],
        ]),
      ),
      TableColumn(
        label: 'Username',
        width: 140,
        sortable: true,
        sortKey: (u) => u.username,
        cell: (u) => Text(u.username, style: mono),
      ),
      TableColumn(
        label: 'Role',
        width: 96,
        sortable: true,
        sortKey: (u) => u.role,
        cell: (u) => Align(
          alignment: Alignment.centerLeft,
          child: u.isAdmin
              ? const Pill('Admin', fg: AppColors.redDark, bg: AppColors.redTint)
              : const Pill('EO', fg: AppColors.inkSoft, bg: AppColors.page),
        ),
      ),
      TableColumn(
        label: 'Email',
        width: 230,
        grow: true,
        sortKey: (u) => u.email.toLowerCase(),
        cell: (u) => Text(u.email, overflow: TextOverflow.ellipsis, style: muted),
      ),
      TableColumn(
        label: 'Phone',
        width: 130,
        sortKey: (u) => u.phone.isEmpty ? null : u.phone,
        cell: (u) => u.phone.isEmpty ? const Text('—', style: muted) : Text(u.phone, style: mono),
      ),
      TableColumn(
        label: 'Farmers',
        width: 104,
        numeric: true,
        sortable: true,
        sortKey: (u) => farmers[u.uid] ?? 0,
        // A deactivated person still holding farmers is the thing to
        // fix: orange, so it stands out on the Deactivated list.
        cell: (u) {
          final n = farmers[u.uid] ?? 0;
          return Text(n == 0 ? '—' : '$n',
              style: mono.copyWith(
                color: n == 0 ? AppColors.faint : (!u.active ? AppColors.alert : AppColors.ink),
                fontWeight: !u.active && n > 0 ? FontWeight.w600 : FontWeight.w400,
              ));
        },
      ),
      TableColumn(
        label: 'Status',
        width: 120,
        sortKey: (u) => u.active ? 0 : 1,
        cell: (u) => Align(
          alignment: Alignment.centerLeft,
          child: u.active
              ? const Pill('Active', fg: AppColors.green, bg: AppColors.greenTint)
              : const Pill('Deactivated', fg: AppColors.muted, bg: AppColors.page),
        ),
      ),
      TableColumn(
        label: 'Created',
        width: 120,
        sortable: true,
        sortKey: (u) => u.createdAt ?? DateTime(2000),
        cell: (u) => Text(u.createdAt == null ? '—' : Formatters.date(u.createdAt), style: muted),
      ),
      TableColumn(
        label: '',
        width: 56,
        cell: (u) => _RowMenu(user: u, isMe: u.uid == me, farmers: farmers[u.uid] ?? 0, toast: _toast),
      ),
    ];
  }
}

/// ⋯ on each row: Edit, Change password, Deactivate / Reactivate. Your own
/// row can't deactivate you (the function refuses it too).
class _RowMenu extends StatelessWidget {
  const _RowMenu({required this.user, required this.isMe, required this.farmers, required this.toast});

  final UserRecord user;
  final bool isMe;
  final int farmers;
  final void Function(String) toast;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Actions',
      icon: const Icon(Icons.more_horiz, size: 20, color: AppColors.inkSoft),
      onSelected: (a) async {
        switch (a) {
          case 'edit':
            if (await showUserForm(context, existing: user) == true) toast('Saved ${user.displayName}.');
          case 'password':
            await showPasswordDialog(context, user);
          case 'active':
            if (await showActiveDialog(context, user, farmers: farmers) == true) {
              toast(user.active ? '${user.displayName} deactivated.' : '${user.displayName} reactivated.');
            }
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'edit', child: Text('Edit details')),
        const PopupMenuItem(value: 'password', child: Text('Change password')),
        if (!isMe)
          PopupMenuItem(
            value: 'active',
            child: Text(user.active ? 'Deactivate' : 'Reactivate',
                style: TextStyle(color: user.active ? AppColors.alert : AppColors.green)),
          ),
      ],
    );
  }
}