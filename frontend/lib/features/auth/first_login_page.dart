import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../public/public_frame.dart';
import 'auth_backend.dart';
import 'auth_widgets.dart';
import 'session.dart';

/// Forced first screen for an admin invited with a temporary password.
class FirstLoginPage extends ConsumerStatefulWidget {
  const FirstLoginPage({super.key});

  @override
  ConsumerState<FirstLoginPage> createState() => _FirstLoginPageState();
}

class _FirstLoginPageState extends ConsumerState<FirstLoginPage> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: ref.read(sessionProvider).fullName ?? '',
  );
  late final _email = TextEditingController(
    text: ref.read(sessionProvider).notificationEmail ??
        ref.read(sessionProvider).email ??
        '',
  );
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).completeAdminOnboarding(
            fullName: _name.text.trim(),
            notificationEmail: _email.text.trim(),
            password: _password.text,
          );
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return PublicFrame(
      centerContent: true,
      showLoginButton: false,
      child: AuthLayout(
        title: 'Finish setting up your admin account',
        subtitle: 'Choose your own password and confirm where system notices go.',
        form: GlassCard(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'First login',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: t.text, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  'The temporary password stops working after 7 days or once you finish here.',
                  style: TextStyle(fontSize: 13, color: t.textSub),
                ),
                const SizedBox(height: 20),
                if (_error != null) ...[
                  FormMessage(text: _error!),
                  const SizedBox(height: 16),
                ],
                TextFormField(
                  key: const Key('first-login-name'),
                  controller: _name,
                  enabled: !_busy,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Full name'),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? 'Enter your full name.'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('first-login-email'),
                  controller: _email,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Notification email',
                    helperText: 'Where account and system notices are sent',
                  ),
                  validator: validateEmail,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('first-login-password'),
                  controller: _password,
                  enabled: !_busy,
                  obscureText: _hidePassword,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'New password',
                    helperText: 'At least 8 characters',
                    suffixIcon: IconButton(
                      tooltip: _hidePassword ? 'Show password' : 'Hide password',
                      icon: Icon(
                        _hidePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () =>
                          setState(() => _hidePassword = !_hidePassword),
                    ),
                  ),
                  validator: validateNewPassword,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('first-login-confirm'),
                  controller: _confirm,
                  enabled: !_busy,
                  obscureText: _hidePassword,
                  onFieldSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(labelText: 'Confirm password'),
                  validator: (v) =>
                      v != _password.text ? 'Passwords do not match.' : null,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  key: const Key('first-login-submit'),
                  onPressed: _busy ? null : _submit,
                  child: BusyLabel(busy: _busy, label: 'Save and open the dashboard'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => ref.read(sessionProvider.notifier).signOut(),
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
