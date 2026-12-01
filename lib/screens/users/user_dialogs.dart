import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/users_admin.dart';
import '../../theme/app_theme.dart';

/// The Users page's dialogs: add / edit, change password, deactivate.
/// Each one calls the Cloud Function itself and stays open on an error,
/// so the admin can fix the box and try again without retyping.

// ───────────────────────────── add / edit ────────────────────────────────

/// Add a user ([existing] null) or edit one. Returns true when saved.
Future<bool?> showUserForm(BuildContext context, {UserRecord? existing}) =>
    showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _UserForm(existing));

class _UserForm extends StatefulWidget {
  const _UserForm(this.existing);
  final UserRecord? existing;

  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  late final _name = TextEditingController(text: widget.existing?.fullName);
  late final _username = TextEditingController(text: widget.existing?.username);
  late final _email = TextEditingController(text: widget.existing?.email);
  late final _phone = TextEditingController(text: widget.existing?.phone);
  final _password = TextEditingController();
  late String _role = widget.existing?.role ?? 'eo';
  bool _showPassword = false;
  bool _busy = false;
  bool _tried = false; // show box errors only after the first Save
  String? _serverError;

  /// Set after a successful create: the form turns into the hand-over card.
  String? _createdPassword;

  bool get _isNew => widget.existing == null;

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String?> get _errors => {
        'name': UserRules.name(_name.text),
        if (_isNew) 'username': UserRules.username(_username.text),
        'email': UserRules.email(_email.text),
        'phone': UserRules.phone(_phone.text),
        if (_isNew) 'password': UserRules.password(_password.text),
      };

  Future<void> _save() async {
    setState(() {
      _tried = true;
      _serverError = null;
    });
    if (_errors.values.any((e) => e != null)) return;
    setState(() => _busy = true);
    try {
      if (_isNew) {
        await UsersAdmin.instance.create(
          fullName: _name.text,
          username: _username.text,
          email: _email.text,
          phone: _phone.text,
          role: _role,
          password: _password.text,
        );
        if (mounted) setState(() => _createdPassword = _password.text);
      } else {
        await UsersAdmin.instance.update(
          uid: widget.existing!.uid,
          fullName: _name.text,
          email: _email.text,
          phone: _phone.text,
          role: _role,
        );
        if (mounted) Navigator.pop(context, true);
      }
    } on UserAdminError catch (e) {
      if (mounted) setState(() => _serverError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_createdPassword != null) {
      return _HandOver(
        title: 'Account ready',
        name: _name.text.trim(),
        username: _username.text.trim().toLowerCase(),
        password: _createdPassword!,
      );
    }
    final e = _tried ? _errors : const <String, String?>{};
    return AlertDialog(
      title: Text(_isNew ? 'Add a user' : 'Edit ${widget.existing!.displayName}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Field('Full name', _name, error: e['name'], onChanged: _refresh),
            _Field(
              'Username',
              _username,
              error: e['username'],
              enabled: _isNew,
              mono: true,
              // Fixed once created (Ryan, 1 Dec): it's the login lock.
              helper: _isNew ? 'What they type to sign in. Can\'t be changed later.' : 'Can\'t be changed.',
              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9._]'))],
              onChanged: _refresh,
            ),
            _Field('Email', _email,
                error: e['email'], helper: 'Not shown at sign-in; Firebase signs in with it.', onChanged: _refresh),
            _Field('Phone (optional)', _phone, error: e['phone'], mono: true, onChanged: _refresh),
            const SizedBox(height: 4),
            const Text('Role', style: TextStyle(fontSize: 13, color: AppColors.inkSoft)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'eo', label: Text('EO')),
                ButtonSegment(value: 'admin', label: Text('Admin')),
              ],
              selected: {_role},
              onSelectionChanged: (s) => setState(() => _role = s.first),
              showSelectedIcon: false,
            ),
            const SizedBox(height: 4),
            Text(
              _role == 'admin'
                  ? 'Sees every farmer and visit, on the phone and here, and can manage accounts.'
                  : 'Sees only the farmers they look after.',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            if (_isNew) ...[
              const SizedBox(height: 14),
              _PasswordField(
                controller: _password,
                show: _showPassword,
                error: e['password'],
                onToggle: () => setState(() => _showPassword = !_showPassword),
                onChanged: _refresh,
              ),
            ],
            if (_serverError != null) _ErrorLine(_serverError!),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        _BusyButton(label: _isNew ? 'Create user' : 'Save changes', busy: _busy, onPressed: _save),
      ],
    );
  }

  void _refresh() => setState(() {});
}

// ───────────────────────────── password ──────────────────────────────────

Future<bool?> showPasswordDialog(BuildContext context, UserRecord user) =>
    showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => _PasswordDialog(user));

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog(this.user);
  final UserRecord user;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  bool _show = false;
  bool _busy = false;
  bool _tried = false;
  String? _serverError;
  bool _done = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _tried = true;
      _serverError = null;
    });
    if (UserRules.password(_password.text) != null) return;
    setState(() => _busy = true);
    try {
      await UsersAdmin.instance.setPassword(widget.user.uid, _password.text);
      if (mounted) setState(() => _done = true);
    } on UserAdminError catch (e) {
      if (mounted) setState(() => _serverError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    if (_done) {
      return _HandOver(title: 'Password changed', name: u.displayName, username: u.username, password: _password.text);
    }
    return AlertDialog(
      title: Text('New password for ${u.displayName}'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Username: ${u.username}', style: const TextStyle(fontFamily: kMono, fontSize: 13, color: AppColors.muted)),
          const SizedBox(height: 14),
          _PasswordField(
            controller: _password,
            show: _show,
            error: _tried ? UserRules.password(_password.text) : null,
            onToggle: () => setState(() => _show = !_show),
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 6),
          const Text(
            "Their phone stays signed in; the new password is for their next sign-in.",
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          if (_serverError != null) _ErrorLine(_serverError!),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        _BusyButton(label: 'Change password', busy: _busy, onPressed: _save),
      ],
    );
  }
}

// ───────────────────────────── deactivate / reactivate ───────────────────

/// [farmers]: how many farmers this person looks after now.
Future<bool?> showActiveDialog(BuildContext context, UserRecord user, {required int farmers}) =>
    showDialog<bool>(context: context, builder: (_) => _ActiveDialog(user, farmers));

class _ActiveDialog extends StatefulWidget {
  const _ActiveDialog(this.user, this.farmers);
  final UserRecord user;
  final int farmers;

  @override
  State<_ActiveDialog> createState() => _ActiveDialogState();
}

class _ActiveDialogState extends State<_ActiveDialog> {
  bool _busy = false;
  String? _serverError;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _serverError = null;
    });
    try {
      await UsersAdmin.instance.setActive(widget.user.uid, !widget.user.active);
      if (mounted) Navigator.pop(context, true);
    } on UserAdminError catch (e) {
      if (mounted) setState(() => _serverError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final deactivating = u.active;
    final n = widget.farmers;
    return AlertDialog(
      title: Text(deactivating ? 'Deactivate ${u.displayName}?' : 'Reactivate ${u.displayName}?'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (deactivating) ...[
            const Text('• They can\'t sign in any more, and the phone signs them out within the hour.'),
            const SizedBox(height: 6),
            const Text('• Their visits stay, under their name.'),
            const SizedBox(height: 6),
            Text(n == 0
                ? '• They look after no farmers.'
                : '• Their $n farmer${n == 1 ? '' : 's'} stay assigned to them. Move them with the '
                    'bulk assign on Farmers; until then they show under their name on EO performance.'),
          ] else
            const Text('They can sign in again with their current password.'),
          if (_serverError != null) _ErrorLine(_serverError!),
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        _BusyButton(
          label: deactivating ? 'Deactivate' : 'Reactivate',
          busy: _busy,
          onPressed: _go,
          colour: deactivating ? AppColors.alert : AppColors.green,
        ),
      ],
    );
  }
}

// ───────────────────────────── bits ──────────────────────────────────────

/// After a create or a password change: the details to hand over, with a
/// Copy button. Shown once; the password isn't stored anywhere readable.
class _HandOver extends StatelessWidget {
  const _HandOver({required this.title, required this.name, required this.username, required this.password});

  final String title;
  final String name;
  final String username;
  final String password;

  @override
  Widget build(BuildContext context) {
    final both = 'Piggery Evaluator\nUsername: $username\nPassword: $password';
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 90, child: Text(label, style: const TextStyle(color: AppColors.muted))),
            SelectableText(value, style: const TextStyle(fontFamily: kMono, fontSize: 16)),
          ]),
        );
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.check_circle, color: AppColors.green),
        const SizedBox(width: 10),
        Text(title),
      ]),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Give these to $name:', style: const TextStyle(color: AppColors.inkSoft)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: AppColors.page, borderRadius: BorderRadius.circular(10)),
            child: Column(children: [line('Username', username), line('Password', password)]),
          ),
          const SizedBox(height: 10),
          const Text(
            "This is the only time the password shows. They can change it on the phone (drawer → Change password).",
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ]),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: both));
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied username and password')));
          },
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('Copy both'),
        ),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Done')),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(
    this.label,
    this.controller, {
    this.error,
    this.helper,
    this.enabled = true,
    this.mono = false,
    this.formatters,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String? error;
  final String? helper;
  final bool enabled;
  final bool mono;
  final List<TextInputFormatter>? formatters;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        enabled: enabled,
        inputFormatters: formatters,
        style: TextStyle(fontFamily: mono ? kMono : null, fontSize: 14.5),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          errorText: error,
          helperText: error == null ? helper : null,
          helperMaxLines: 2,
        ),
        onChanged: (_) => onChanged(),
      ),
    );
  }
}

/// Password box with show/hide and the two rules ticking green as typed.
class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.controller,
    required this.show,
    required this.error,
    required this.onToggle,
    required this.onChanged,
  });

  final TextEditingController controller;
  final bool show;
  final String? error;
  final VoidCallback onToggle;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final p = controller.text;
    Widget rule(bool ok, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 15, color: ok ? AppColors.green : AppColors.faint),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 12.5, color: ok ? AppColors.green : AppColors.muted)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(
        controller: controller,
        obscureText: !show,
        style: const TextStyle(fontFamily: kMono, fontSize: 14.5),
        decoration: InputDecoration(
          labelText: 'Password',
          isDense: true,
          errorText: error,
          suffixIcon: IconButton(
            tooltip: show ? 'Hide' : 'Show',
            icon: Icon(show ? Icons.visibility_off : Icons.visibility, size: 18),
            onPressed: onToggle,
          ),
        ),
        onChanged: (_) => onChanged(),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 16, children: [
        rule(UserRules.passwordLongEnough(p), '${UserRules.minPassword}+ characters'),
        rule(UserRules.passwordHasNumber(p), 'a number'),
      ]),
    ]);
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.alertTint,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.alertBorder),
        ),
        child: Text(text, style: const TextStyle(color: AppColors.alert, fontSize: 13)),
      );
}

class _BusyButton extends StatelessWidget {
  const _BusyButton({required this.label, required this.busy, required this.onPressed, this.colour = AppColors.green});

  final String label;
  final bool busy;
  final VoidCallback onPressed;
  final Color colour;

  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(backgroundColor: colour),
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : Text(label),
      );
}