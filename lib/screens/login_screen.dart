import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_info.dart';
import '../services/session.dart';
import '../theme/app_theme.dart';
import '../widgets/brand.dart';

/// Sign-in, laid out like Ranch Evaluator's: brand on the left, form card
/// on the right. Below [_wideBreakpoint] the brand stacks above the card.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const _wideBreakpoint = 900.0;

  final _formKey = GlobalKey<FormState>();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _remember = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Arriving here because a remembered login was turned away on page
    // load (e.g. deactivated since last time): say why straight away.
    _error = Session.instance.refusal;
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return; // Enter pressed twice
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    final error = await Session.instance.signIn(
      username: _usernameCtrl.text,
      password: _passwordCtrl.text,
      remember: _remember,
    );

    if (error == null) {
      // Tells the browser the login worked, so it offers to save the
      // password (and doesn't offer after a failed attempt).
      TextInput.finishAutofillContext();
      // No navigation here. The session is now "ready", and the router's
      // redirect moves us to Overview (or the page in ?from=) by itself.
      return;
    }

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= _wideBreakpoint;
          return Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                  horizontal: wide ? 64 : 24, vertical: 40),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: wide
                    ? Row(
                        children: [
                          const Expanded(child: _BrandPanel(large: true)),
                          const SizedBox(width: 48),
                          SizedBox(width: 440, child: _formCard()),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _BrandPanel(large: false),
                          const SizedBox(height: 32),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: _formCard(),
                          ),
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 15, color: AppColors.inkSoft)),
      );

  Widget _formCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(32, 34, 32, 32),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
      ),
      // AutofillGroup + autofillHints: lets Chrome/Edge fill a saved
      // username and password, which office staff will expect from a website.
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUnfocus,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _label('Username'),
              TextFormField(
                controller: _usernameCtrl,
                autofocus: true,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                style: const TextStyle(fontSize: 15.5),
                decoration: const InputDecoration(hintText: 'e.g. jkamau'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Username cannot be blank'
                    : null,
              ),
              const SizedBox(height: 20),
              _label('Password'),
              TextFormField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _submit(),
                style: const TextStyle(fontSize: 15.5),
                decoration: InputDecoration(
                  hintText: 'Your password',
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: IconButton(
                      tooltip:
                          _obscurePassword ? 'Show password' : 'Hide password',
                      icon: Icon(_obscurePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                ),
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Password cannot be blank' : null,
              ),
              const SizedBox(height: 10),

              // Off by default: the web shows every farmer's phone and ID
              // number, and an office PC is often shared. Ticked, the login
              // survives closing the browser; unticked, it ends with the tab.
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _remember = !_remember),
                child: Row(
                  children: [
                    Checkbox(
                      value: _remember,
                      onChanged: (v) => setState(() => _remember = v ?? false),
                    ),
                    const Flexible(
                      child: Text('Keep me signed in on this computer',
                          style: TextStyle(fontSize: 14, color: AppColors.ink)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppColors.white),
                        )
                      : const Text('Sign in', style: TextStyle(fontSize: 18)),
                ),
              ),
              const SizedBox(height: 20),

              // The RE "same login as the app" note. Amber because it's
              // advice, not a problem. Also covers password resets: there's
              // no self-service reset, accounts belong to the office (step 9).
              const _Banner(
                text: 'Use the same username and password as the mobile app. '
                    'Ask an admin if you need an account or a password reset.',
                fill: AppColors.amberTint,
                textColor: AppColors.amberText,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                // Orange + border: a problem, never brand red.
                _Banner(
                  text: _error!,
                  fill: AppColors.alertTint,
                  textColor: AppColors.alert,
                  border: AppColors.alertBorder,
                  icon: Icons.error_outline,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Left half on wide screens (top on narrow): lockup, mono tagline, the big
/// condensed title and a one-line description, as on RE's sign-in.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel({required this.large});

  final bool large;

  @override
  Widget build(BuildContext context) {
    final titleSize = large ? 68.0 : 44.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandLockup(width: large ? 330 : 240),
        SizedBox(height: large ? 34 : 24),
        Text(AppInfo.tagline,
            style: AppText.eyebrow.copyWith(fontSize: 13, letterSpacing: 2.6)),
        const SizedBox(height: 14),
        // Two lines on purpose, as on RE: "PIGGERY / EVALUATOR" stacks into
        // a solid block instead of one long thin line.
        Text(
          'PIGGERY\nEVALUATOR',
          style: TextStyle(
            fontFamily: kCondensed,
            fontWeight: FontWeight.w700,
            fontSize: titleSize,
            height: 0.95,
            letterSpacing: -0.5,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 18),
        Text(AppInfo.loginBlurb,
            style: TextStyle(
                fontSize: large ? 18 : 16, color: AppColors.muted)),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    required this.fill,
    required this.textColor,
    this.border,
    this.icon,
  });

  final String text;
  final Color fill;
  final Color textColor;
  final Color? border;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(12),
        border: border == null ? null : Border.all(color: border!),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 18, color: textColor),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 14.5, height: 1.5, color: textColor)),
          ),
        ],
      ),
    );
  }
}