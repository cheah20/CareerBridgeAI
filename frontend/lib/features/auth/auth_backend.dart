import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../app/config.dart';

// Login and sign-up operations for every auth backend.
abstract class AuthBackend {
  // Access token of the current login, or null when logged out.
  String? get currentAccessToken;

  // Emits the new access token on login or refresh, and null on logout.
  Stream<String?> get tokenChanges;

  Future<void> signIn({required String email, required String password});

  // Returns true when the account must confirm its email before logging in.
  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
    required String role,
  });

  Future<void> signOut();

  Future<void> sendPasswordReset(String email);

  // Confirms a new account with the 6-digit code from its email.
  Future<void> verifySignupCode(String email, String code);

  Future<void> resendSignupCode(String email);

  // Leaves the page for Google; the login arrives when the browser returns.
  Future<void> signInWithGoogle();

  bool get googleLinked;

  Future<void> linkGoogle();

  // Sets a new password for the login opened from a reset link.
  Future<void> updatePassword(String password);

  // Uses the 6-digit code from the reset email, so it works on any device.
  Future<void> resetWithCode(String email, String code, String password);
}

// Profile data from the backend GET /me endpoint.
class Me {
  const Me({
    required this.id,
    required this.email,
    required this.role,
    this.isSuperAdmin = false,
    this.adminState = 'active',
    this.fullName,
    this.notificationEmail,
  });

  final String id;
  final String? email;

  // The role value from the backend: job_seeker, recruiter or admin.
  final String role;
  final bool isSuperAdmin;
  final String adminState;
  final String? fullName;
  final String? notificationEmail;
}

abstract class ProfileApi {
  Future<Me> fetchMe(String accessToken);

  Future<void> completeAdminOnboarding(
    String accessToken, {
    required String fullName,
    required String notificationEmail,
    required String newPassword,
  });
}

// A failure the user should see, with a plain-language message.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

final authBackendProvider = Provider<AuthBackend>(
  (ref) => AppConfig.isComplete ? SupabaseAuthBackend(sb.Supabase.instance.client) : const UnconfiguredAuthBackend(),
);

// Used when config/dev.json is missing; login explains what to do.
class UnconfiguredAuthBackend implements AuthBackend {
  const UnconfiguredAuthBackend();

  static const _failure = AuthFailure(
    'Login is not configured. Start the app with --dart-define-from-file=config/dev.json.',
  );

  @override
  String? get currentAccessToken => null;

  @override
  Stream<String?> get tokenChanges => const Stream.empty();

  @override
  Future<void> signIn({required String email, required String password}) => Future.error(_failure);

  @override
  Future<bool> signUp({required String email, required String password, required String fullName, required String role}) =>
      Future.error(_failure);

  @override
  Future<void> signOut() async {}

  @override
  Future<void> sendPasswordReset(String email) => Future.error(_failure);

  @override
  Future<void> verifySignupCode(String email, String code) => Future.error(_failure);

  @override
  Future<void> resendSignupCode(String email) => Future.error(_failure);

  @override
  Future<void> signInWithGoogle() => Future.error(_failure);

  @override
  bool get googleLinked => false;

  @override
  Future<void> linkGoogle() => Future.error(_failure);

  @override
  Future<void> updatePassword(String password) => Future.error(_failure);

  @override
  Future<void> resetWithCode(String email, String code, String password) => Future.error(_failure);
}
final profileApiProvider = Provider<ProfileApi>((ref) => HttpProfileApi(AppConfig.apiBaseUrl));

class SupabaseAuthBackend implements AuthBackend {
  SupabaseAuthBackend(this._client) {
    // Only a reset link or code may change the password without the old one.
    _client.auth.onAuthStateChange.listen((state) {
      if (state.event == sb.AuthChangeEvent.passwordRecovery) _recovering = true;
      if (state.event == sb.AuthChangeEvent.signedOut) _recovering = false;
    });
  }

  final sb.SupabaseClient _client;
  bool _recovering = false;

  @override
  String? get currentAccessToken => _client.auth.currentSession?.accessToken;

  @override
  Stream<String?> get tokenChanges => _client.auth.onAuthStateChange.map((state) => state.session?.accessToken);

  @override
  Future<void> signIn({required String email, required String password}) async {
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
    required String role,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email,
        password: password,
        // Read by the database sign-up trigger; "admin" is never accepted there.
        data: {'full_name': fullName, 'role': role},
        emailRedirectTo: Uri.base.origin,
      );
      return response.session == null;
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  Future<void> signOut() => _client.auth.signOut();

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email, redirectTo: '${Uri.base.origin}/#/reset-password');
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  Future<void> verifySignupCode(String email, String code) async {
    try {
      await _client.auth.verifyOTP(type: sb.OtpType.signup, email: email, token: code);
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  Future<void> resendSignupCode(String email) async {
    try {
      await _client.auth.resend(type: sb.OtpType.signup, email: email, emailRedirectTo: Uri.base.origin);
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  Future<void> signInWithGoogle() async {
    try {
      await _client.auth.signInWithOAuth(sb.OAuthProvider.google, redirectTo: Uri.base.origin);
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  bool get googleLinked => _client.auth.currentUser?.identities?.any((i) => i.provider == 'google') ?? false;

  @override
  Future<void> linkGoogle() async {
    try {
      await _client.auth.linkIdentity(sb.OAuthProvider.google, redirectTo: Uri.base.toString());
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  Future<void> updatePassword(String password) async {
    if (!_recovering || _client.auth.currentSession == null) {
      throw const AuthFailure('This reset link has expired. Ask for a new one.');
    }
    try {
      await _client.auth.updateUser(sb.UserAttributes(password: password));
      _recovering = false;
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
  }

  @override
  Future<void> resetWithCode(String email, String code, String password) async {
    try {
      await _client.auth.verifyOTP(type: sb.OtpType.recovery, email: email, token: code);
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendly(e));
    }
    _recovering = true;
    await updatePassword(password);
  }

  static String _friendly(sb.AuthException e) => e is sb.AuthRetryableFetchException
      ? 'Cannot reach the sign-in service. Please try again in a moment.'
      : switch (e.code) {
        'invalid_credentials' => 'Email or password is incorrect.',
        'email_not_confirmed' => 'Please confirm your email first. Check your inbox for the link.',
        'user_already_exists' || 'email_exists' => 'An account with this email already exists. Try logging in.',
        'identity_already_exists' => 'This Google account is already linked to another CareerBridge account.',
        'manual_linking_disabled' => 'Linking Google is not turned on yet.',
        'otp_expired' => 'This code is wrong or has expired. Check it or send a new one.',
        'same_password' => 'Choose a password you have not used here before.',
        'weak_password' => 'Choose a stronger password (at least 8 characters).',
        'over_email_send_rate_limit' || 'over_request_rate_limit' => 'Too many attempts. Please wait a few minutes and try again.',
        _ => e.message,
      };
}

class HttpProfileApi implements ProfileApi {
  HttpProfileApi(this._baseUrl, {http.Client? client}) : _client = client ?? http.Client();

  final String _baseUrl;
  final http.Client _client;

  @override
  Future<Me> fetchMe(String accessToken) async {
    final http.Response response;
    try {
      response = await _client
          .get(Uri.parse('$_baseUrl/me'), headers: {'Authorization': 'Bearer $accessToken'})
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const AuthFailure('Cannot reach the CareerBridge server. Please try again in a moment.');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      final error = body['error'] as Map<String, dynamic>?;
      throw AuthFailure(error?['message'] as String? ?? 'Could not load your account.');
    }
    return Me(
      id: body['id'] as String,
      email: body['email'] as String?,
      role: body['role'] as String,
      isSuperAdmin: body['is_super_admin'] == true || body['role'] == 'super_admin',
      adminState: body['admin_state'] as String? ?? 'active',
      fullName: body['full_name'] as String?,
      notificationEmail: body['notification_email'] as String?,
    );
  }

  @override
  Future<void> completeAdminOnboarding(
    String accessToken, {
    required String fullName,
    required String notificationEmail,
    required String newPassword,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$_baseUrl/admin/onboarding'),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'full_name': fullName,
              'notification_email': notificationEmail,
              'new_password': newPassword,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const AuthFailure('Cannot reach the CareerBridge server. Please try again in a moment.');
    }
    if (response.statusCode == 200) return;
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final error = body['error'] as Map<String, dynamic>?;
    throw AuthFailure(error?['message'] as String? ?? 'Could not finish setting up the account.');
  }
}
