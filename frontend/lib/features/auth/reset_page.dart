import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../public/public_frame.dart';
import 'auth_backend.dart';
import 'auth_widgets.dart';

// Asks for an email and sends a reset code and link.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _codeKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (!_codeKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authBackendProvider)
          .resetWithCode(_email.text.trim(), _code.text.trim(), _password.text);
      if (mounted) setState(() => _done = true);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authBackendProvider).sendPasswordReset(_email.text.trim());
      if (mounted) setState(() => _sent = true);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return const _Changed();
    return _ResetFrame(
      title: 'Forgot your password?',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              FormMessage(text: _error!),
              const SizedBox(height: 16),
            ],
            // Same answer for every email so nobody can probe for accounts.
            if (_sent) ...[
              const FormMessage(
                isError: false,
                text:
                    'If an account uses this email, a code and a link are on their way. '
                    'They work for 10 minutes. Check your spam folder too.',
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              key: const Key('forgot-email'),
              controller: _email,
              enabled: !_busy,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: 'Email'),
              validator: validateEmail,
            ),
            const SizedBox(height: 20),
            FilledButton(
              key: const Key('forgot-submit'),
              onPressed: _busy ? null : _submit,
              child: BusyLabel(
                busy: _busy,
                label: _sent ? 'Send again' : 'Send reset link',
              ),
            ),
            if (_sent) ...[
              const SizedBox(height: 24),
              Form(
                key: _codeKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const Key('forgot-code'),
                      controller: _code,
                      enabled: !_busy,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: '6-digit code from the email',
                        counterText: '',
                      ),
                      validator: (v) => (v ?? '').length == 6
                          ? null
                          : 'Enter the 6-digit code from the email.',
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      key: const Key('forgot-password'),
                      controller: _password,
                      enabled: !_busy,
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: const InputDecoration(
                        labelText: 'New password',
                        helperText: 'At least 8 characters',
                      ),
                      validator: validateNewPassword,
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('forgot-reset'),
                      onPressed: _busy ? null : _reset,
                      child: BusyLabel(busy: _busy, label: 'Save new password'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => context.go('/login'),
              child: const Text('Back to log in'),
            ),
          ],
        ),
      ),
    );
  }
}

// Opened from the reset email; sets the new password.
class ResetPasswordPage extends ConsumerStatefulWidget {
  const ResetPasswordPage({super.key});

  @override
  ConsumerState<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends ConsumerState<ResetPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  bool _done = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void dispose() {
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
      await ref.read(authBackendProvider).updatePassword(_password.text);
      if (mounted) setState(() => _done = true);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return const _Changed();
    return _ResetFrame(
      title: 'Choose a new password',
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              FormMessage(text: _error!),
              const SizedBox(height: 16),
            ],
            TextFormField(
              key: const Key('reset-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: _hidePassword,
              autofillHints: const [AutofillHints.newPassword],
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
              key: const Key('reset-confirm'),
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
              key: const Key('reset-submit'),
              onPressed: _busy ? null : _submit,
              child: BusyLabel(busy: _busy, label: 'Save new password'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Changed extends StatelessWidget {
  const _Changed();

  @override
  Widget build(BuildContext context) => _ResetFrame(
    title: 'Password changed',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FormMessage(isError: false, text: 'Your new password is saved.'),
        const SizedBox(height: 20),
        FilledButton(
          // The router sends a logged-in user on to their home page.
          onPressed: () => context.go('/login'),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
}

class _ResetFrame extends StatelessWidget {
  const _ResetFrame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return PublicFrame(
      centerContent: true,
      showLoginButton: false,
      child: AuthLayout(
        title: 'Reset your password',
        subtitle: 'We will email you a link to choose a new one.',
        form: GlassCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: t.text, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 20),
              child,
            ],
          ),
        ),
      ),
    );
  }
}
