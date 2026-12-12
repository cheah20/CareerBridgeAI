import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_backend.dart';

/// The three roles in CareerBridge AI (matches `user_role` in the database).
enum UserRole {
  jobSeeker('Job seeker', 'seeker', 'job_seeker'),
  recruiter('Recruiter', 'recruiter', 'recruiter'),
  admin('Admin', 'admin', 'admin');

  const UserRole(this.label, this.pathSegment, this.apiValue);

  final String label;

  /// URL area for this role, e.g. `/seeker`.
  final String pathSegment;

  /// Value used by the database and the API.
  final String apiValue;

  String get homePath => '/$pathSegment';

  /// Unknown values fall back instead of crashing an older build.
  static UserRole fromApi(String value) => switch (value) {
    'job_seeker' => jobSeeker,
    'recruiter' => recruiter,
    'admin' || 'super_admin' => admin,
    _ => jobSeeker,
  };
}

/// True when the signed-in admin may open super-admin pages.
bool isSuperAdmin(Session session) => session.isSuperAdmin;

enum SessionStatus {
  /// Not logged in.
  guest,

  /// Logged in with Supabase; loading the role from the backend.
  loading,

  /// Logged in and the role is known.
  signedIn,
}

/// Who is using the app.
class Session {
  const Session({
    this.status = SessionStatus.guest,
    this.role,
    this.email,
    this.isPreview = false,
    this.error,
    this.superAdmin = false,
    this.adminState = 'active',
    this.fullName,
    this.notificationEmail,
  });

  const Session.guest({String? error}) : this(error: error);

  final SessionStatus status;
  final UserRole? role;
  final String? email;

  /// Why the last login could not be completed (shown on the login page).
  final String? error;

  /// Developer preview (debug builds only): a role without a real login.
  final bool isPreview;

  /// Set from `is_super_admin` in `GET /me`.
  final bool superAdmin;

  /// `active`, `pending` (first login) or `locked` for admin accounts.
  final String adminState;
  final String? fullName;
  final String? notificationEmail;

  bool get isLoggedIn => status == SessionStatus.signedIn && role != null;

  /// Super-admin pages and the extra admin routes.
  bool get isSuperAdmin => role == UserRole.admin && superAdmin;

  /// The invited admin must finish the first-login form.
  bool get needsAdminSetup => isLoggedIn && adminState == 'pending';

  String get displayName => isPreview ? 'Preview ${role?.label ?? ''}' : (email ?? role?.label ?? '');
}

final sessionProvider = NotifierProvider<SessionNotifier, Session>(SessionNotifier.new);

class SessionNotifier extends Notifier<Session> {
  @override
  Session build() {
    final backend = ref.watch(authBackendProvider);
    final sub = backend.tokenChanges.listen(_onToken);
    ref.onDispose(sub.cancel);

    final token = backend.currentAccessToken;
    if (token == null) return const Session.guest();
    Future.microtask(() => _loadRole(token));
    return const Session(status: SessionStatus.loading);
  }

  void _onToken(String? token) {
    if (state.isPreview) return;
    if (token == null) {
      if (state.status != SessionStatus.guest) state = const Session.guest();
    } else if (state.status == SessionStatus.guest) {
      state = const Session(status: SessionStatus.loading);
      _loadRole(token);
    }
  }

  Future<void> _loadRole(String token) async {
    try {
      final me = await ref.read(profileApiProvider).fetchMe(token);
      state = Session(
        status: SessionStatus.signedIn,
        role: UserRole.fromApi(me.role),
        email: me.email,
        superAdmin: me.isSuperAdmin,
        adminState: me.adminState,
        fullName: me.fullName,
        notificationEmail: me.notificationEmail,
      );
    } on AuthFailure catch (e) {
      state = Session.guest(error: e.message);
      await ref.read(authBackendProvider).signOut();
    }
  }

  /// Logs in; throws [AuthFailure] with a user-friendly message.
  Future<void> signIn(String email, String password) async {
    await ref.read(authBackendProvider).signIn(email: email, password: password);
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
    required UserRole role,
  }) {
    assert(role != UserRole.admin, 'Admins are created by the developer, not by sign-up.');
    return ref.read(authBackendProvider).signUp(
          email: email,
          password: password,
          fullName: fullName,
          role: role.apiValue,
        );
  }

  Future<void> signOut() async {
    final wasPreview = state.isPreview;
    state = const Session.guest();
    if (!wasPreview) await ref.read(authBackendProvider).signOut();
  }

  /// Finishes the invited-admin screen: new password first, then the profile.
  Future<void> completeAdminOnboarding({
    required String fullName,
    required String notificationEmail,
    required String password,
  }) async {
    final token = ref.read(authBackendProvider).currentAccessToken;
    if (token == null) throw const AuthFailure('Your login expired. Please log in again.');
    await ref.read(profileApiProvider).completeAdminOnboarding(
      token,
      fullName: fullName,
      notificationEmail: notificationEmail,
      newPassword: password,
    );
    state = Session(
      status: SessionStatus.signedIn,
      role: state.role,
      email: state.email,
      superAdmin: state.superAdmin,
      adminState: 'active',
      fullName: fullName,
      notificationEmail: notificationEmail,
    );
  }

  /// Developer preview: open a role's layout without logging in (debug only).
  void previewAs(UserRole role) {
    assert(kDebugMode, 'Developer preview is only available in debug builds.');
    state = Session(status: SessionStatus.signedIn, role: role, isPreview: true,
        superAdmin: role == UserRole.admin);
  }
}
