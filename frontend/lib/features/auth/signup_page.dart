import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/glass_tokens.dart';
import '../../core/widgets/glass.dart';
import '../public/public_frame.dart';
import 'auth_backend.dart';
import 'auth_widgets.dart';
import 'session.dart';

/// Create an account as a Job Seeker or Recruiter.
class SignUpPage extends StatelessWidget {
  const SignUpPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PublicFrame(
      centerContent: true,
      child: AuthLayout(
        title: 'Join CareerBridge',
        subtitle: 'Choose how you will use CareerBridge. You can add your resume or company details after signing up.',
        form: _SignUpForm(),
      ),
    );
  }
}

class _SignUpForm extends ConsumerStatefulWidget {
  const _SignUpForm();

  @override
  ConsumerState<_SignUpForm> createState() => _SignUpFormState();
}

class _SignUpFormState extends ConsumerState<_SignUpForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  UserRole _role = UserRole.jobSeeker;
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;

  /// Set after sign-up when the email must be confirmed.
  String? _sentTo;

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final email = _email.text.trim();
    try {
      final needsConfirmation = await ref
          .read(sessionProvider.notifier)
          .signUp(
            email: email,
            password: _password.text,
            fullName: _name.text.trim(),
            role: _role,
          );
      if (needsConfirmation && mounted) setState(() => _sentTo = email);
      // Without confirmation the user is logged in and the router moves on.
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    final title = Theme.of(context).textTheme.titleLarge
        ?.copyWith(color: t.text, fontWeight: FontWeight.w600);

    if (_sentTo != null) return _CheckEmail(email: _sentTo!);

    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Sign up', style: title),
              const SizedBox(height: 16),
              Text(
                'I am a',
                style: TextStyle(fontSize: 12.5, color: t.textSub),
              ),
              const SizedBox(height: 8),
              SegmentedButton<UserRole>(
                key: const Key('signup-role'),
                segments: const [
                  ButtonSegment(
                    value: UserRole.jobSeeker,
                    label: Text('Job seeker'),
                    icon: Icon(Icons.person_search_outlined),
                  ),
                  ButtonSegment(
                    value: UserRole.recruiter,
                    label: Text('Recruiter'),
                    icon: Icon(Icons.apartment_outlined),
                  ),
                ],
                selected: {_role},
                onSelectionChanged: _busy
                    ? null
                    : (s) => setState(() => _role = s.first),
              ),
              const SizedBox(height: 18),
              if (_error != null) ...[
                FormMessage(text: _error!),
                const SizedBox(height: 16),
              ],
              TextFormField(
                key: const Key('signup-name'),
                controller: _name,
                enabled: !_busy,
                autofillHints: const [AutofillHints.name],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Full name'),
                validator: (v) => (v == null || v.trim().length < 2)
                    ? 'Enter your full name.'
                    : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const Key('signup-email'),
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Email'),
                validator: validateEmail,
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const Key('signup-password'),
                controller: _password,
                enabled: !_busy,
                obscureText: _hidePassword,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Password',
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
                key: const Key('signup-confirm'),
                controller: _confirm,
                enabled: !_busy,
                obscureText: _hidePassword,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Confirm password',
                ),
                validator: (v) =>
                    v != _password.text ? 'Passwords do not match.' : null,
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('signup-submit'),
                onPressed: _busy ? null : _submit,
                child: BusyLabel(busy: _busy, label: 'Create account'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : () => context.go('/login'),
                child: const Text('Already have an account? Log in'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Takes the 6-digit code from the sign-up email; the link in it works too.
class _CheckEmail extends ConsumerStatefulWidget {
  const _CheckEmail({required this.email});

  final String email;

  @override
  ConsumerState<_CheckEmail> createState() => _CheckEmailState();
}

class _CheckEmailState extends ConsumerState<_CheckEmail> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _note;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      await action();
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _verify() {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code from the email.');
      return;
    }
    // On success the login stream fires and the router moves on.
    _run(
      () => ref.read(authBackendProvider).verifySignupCode(widget.email, code),
    );
  }

  void _resend() => _run(() async {
    await ref.read(authBackendProvider).resendSignupCode(widget.email);
    if (mounted) setState(() => _note = 'A new code is on its way.');
  });

  @override
  Widget build(BuildContext context) {
    final t = GlassTokens.of(context);
    return GlassCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.mark_email_read_outlined, size: 32, color: t.text),
          const SizedBox(height: 12),
          Text(
            'Check your inbox',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(color: t.text, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            'We sent a 6-digit code to ${widget.email}. It works for 10 minutes. '
            'You can also open the link in the same email. '
            'If you cannot find it, check your spam folder.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          if (_error != null) ...[
            FormMessage(text: _error!),
            const SizedBox(height: 16),
          ],
          if (_note != null) ...[
            FormMessage(text: _note!, isError: false),
            const SizedBox(height: 16),
          ],
          TextField(
            key: const Key('signup-code'),
            controller: _code,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            maxLength: 6,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onSubmitted: (_) => _verify(),
            decoration: const InputDecoration(
              labelText: '6-digit code',
              counterText: '',
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('signup-verify'),
            onPressed: _busy ? null : _verify,
            child: BusyLabel(busy: _busy, label: 'Verify email'),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('signup-resend'),
            onPressed: _busy ? null : _resend,
            child: const Text('Send a new code'),
          ),
          TextButton(
            onPressed: _busy ? null : () => context.go('/login'),
            child: const Text('Go to log in'),
          ),
        ],
      ),
    );
  }
}
