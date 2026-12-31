import 'theme/app_theme.dart';

import '../features/admin/admin_workspace.dart';
import '../features/admin/account_controls.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/widgets/page_parts.dart';
import '../features/admin/admin_accounts_page.dart';
import '../features/admin/admin_overview_page.dart';
import '../features/admin/exports_page.dart';
import '../features/admin/reported_jobs_page.dart';
import '../features/admin/system_check_page.dart';
import '../features/admin/brain_page.dart';
import '../features/jobs/recruiter_workspace.dart';
import '../features/jobs/job_browse_page.dart';
import '../features/jobs/job_detail_page.dart';
import '../features/jobs/outside_jobs.dart';
import '../features/jobs/fiqz_parts.dart';
import '../features/jobs/talent_pool_page.dart';
import '../features/jobs/applications_page.dart';
import '../features/admin/admin_users_page.dart';
import '../features/auth/first_login_page.dart';
import '../features/auth/loading_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/reset_page.dart';
import '../features/auth/session.dart';
import '../features/auth/signup_page.dart';
import '../features/public/landing_page.dart';
import '../features/public/public_jobs_page.dart';
import '../features/recruiter/applicant_detail_page.dart';
import '../features/recruiter/applicant_manage_page.dart';
import '../features/recruiter/applicants_page.dart';
import '../features/recruiter/company_profile_page.dart';
import '../features/recruiter/job_form_page.dart';
import '../features/recruiter/job_posts_page.dart';
import '../features/recruiter/recruiter_overview_page.dart';
import '../features/seeker/digital_twin_page.dart';
import '../features/seeker/seeker_support_page.dart';
import '../features/seeker/seeker_overview_page.dart';
import '../features/seeker/seeker_pages.dart';
import '../features/testing/logbook_page.dart';
import '../features/testing/resume_analysis_page.dart';
import '../features/testing/xray_page.dart';
import '../features/shell/app_shell.dart';
import '../features/shell/nav_items.dart';

const _publicPaths = {'/', '/jobs', '/login', '/signup', '/forgot-password'};
const _authPaths = {'/login', '/signup', '/loading'};
const _superOnlyPaths = {
  '/admin/models',
  '/admin/trace',
  '/admin/agent-traces',
  '/admin/standing-rules',
  '/admin/monitoring',
  '/admin/audit',
  '/admin/admin-accounts',
  '/admin/deletion-requests',
  '/admin/settings',
  '/admin/brain',
  '/admin/system-check',
};

// Decide where each request may go based on the session.
String? redirectFor(Session session, Uri uri) {
  final path = uri.path;
  // 1. Force an invited admin through first login.
  if (session.needsAdminSetup) {
    return path == '/admin/first-login' ? null : '/admin/first-login';
  }
  if (session.isLoggedIn && path == '/admin/first-login') {
    return session.role!.homePath;
  }
  // 2. Keep reset pages open, because a reset logs the user in but they must set a password.
  if (path == '/reset-password' || path == '/forgot-password') return null;
  final public =
      _publicPaths.contains(path) || RegExp(r'^/jobs/[^/]+$').hasMatch(path);
  final from =
      uri.queryParameters['from'] ??
      (public || path == '/loading' ? null : uri.toString());

  // 3. Send a loading session to the loading page.
  if (session.status == SessionStatus.loading) {
    return path == '/loading'
        ? null
        : Uri(
            path: '/loading',
            queryParameters: from == null ? null : {'from': from},
          ).toString();
  }

  // 4. Send guests to login unless the page is public.
  final role = session.isLoggedIn ? session.role : null;
  if (role == null) {
    if (path == '/loading') {
      return Uri(
        path: '/login',
        queryParameters: from == null ? null : {'from': from},
      ).toString();
    }
    if (public) return null;
    return Uri(
      path: '/login',
      queryParameters: {'from': uri.toString()},
    ).toString();
  }

  bool inArea(String p) =>
      p == role.homePath || p.startsWith('${role.homePath}/');
  // 5. Hide super-admin pages from other signed-in roles.
  if (!session.isSuperAdmin &&
      _superOnlyPaths.any((p) => path == p || path.startsWith('$p/'))) {
    return role.homePath;
  }
  // 6. Keep signed-in users inside their own area.
  if (_authPaths.contains(path)) {
    final target = from == null ? null : Uri.parse(from).path;
    return target != null && inArea(target) ? from : role.homePath;
  }
  if (!public && !inArea(path)) return role.homePath;
  // 7. Send the old job link to the job path.
  if (uri.queryParameters['job'] case final String job
      when path == '/seeker/jobs') {
    return '/seeker/jobs/${Uri.encodeComponent(job)}';
  }
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    redirect: (context, state) =>
        redirectFor(ref.read(sessionProvider), state.uri),
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) => _fade(state, const LandingPage()),
      ),
      GoRoute(
        path: '/jobs',
        pageBuilder: (context, state) => _fade(state, const PublicJobsPage()),
        routes: [
          GoRoute(
            path: ':id',
            pageBuilder: (context, state) => _fade(
              state,
              PublicJobsPage(jobId: state.pathParameters['id']!),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) => _fade(
          state,
          LoginPage(redirectTo: state.uri.queryParameters['from']),
        ),
      ),
      GoRoute(
        path: '/signup',
        pageBuilder: (context, state) => _fade(state, const SignUpPage()),
      ),
      GoRoute(
        path: '/forgot-password',
        pageBuilder: (context, state) =>
            _fade(state, const ForgotPasswordPage()),
      ),
      GoRoute(
        path: '/reset-password',
        pageBuilder: (context, state) =>
            _fade(state, const ResetPasswordPage()),
      ),
      GoRoute(
        path: '/loading',
        pageBuilder: (context, state) => _fade(state, const LoadingPage()),
      ),
      GoRoute(
        path: '/admin/first-login',
        pageBuilder: (context, state) =>
            _fade(state, const FirstLoginPage()),
      ),
      // Full window route: the shell scrolls, so a Scaffold here has no height.
      GoRoute(
        path: '/seeker/xray/:id',
        pageBuilder: (context, state) => _fade(
          state,
          XrayPage(entryId: state.pathParameters['id']!),
        ),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(child: child),
        routes: [
          GoRoute(
            path: '/seeker/scan',
            pageBuilder: (context, state) =>
                _fade(state, const ResumeAnalysisPage(scan: true)),
          ),
          for (final entry in navItemsByRole.entries)
            for (final item in entry.value)
              GoRoute(
                path: item.path,
                pageBuilder: (context, state) =>
                    _fade(state, _pageFor(entry.key, item, state)),
              ),
          GoRoute(
            path: '/seeker/jobs/jooble/:id',
            pageBuilder: (context, state) => _fade(
              state,
              FiqzFrame(
                child: OutsideJobPage(
                  key: ValueKey(state.pathParameters['id']),
                  jobId: state.pathParameters['id']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/seeker/jobs/:id',
            pageBuilder: (context, state) => _fade(
              state,
              FiqzFrame(
                child: JobDetailPage(
                  key: ValueKey(state.pathParameters['id']),
                  jobId: state.pathParameters['id']!,
                ),
              ),
            ),
          ),
          // Recruiter sub-pages
          GoRoute(
            path: '/recruiter/jobs/new',
            pageBuilder: (context, state) => _fade(
              state,
              const RecruiterWorkspace(page: 'new', preview: JobFormPage()),
            ),
          ),
          GoRoute(
            path: '/recruiter/jobs/:id/edit',
            pageBuilder: (context, state) => _fade(
              state,
              RecruiterWorkspace(
                page: 'edit',
                id: state.pathParameters['id'],
                preview: JobFormPage(jobId: _id(state)),
              ),
            ),
          ),
          GoRoute(
            path: '/recruiter/applicants/:id',
            pageBuilder: (context, state) => _fade(
              state,
              RecruiterWorkspace(
                page: 'detail',
                id: state.pathParameters['id'],
                reportId: state.uri.queryParameters['report'],
                preview: ApplicantDetailPage(applicantId: _id(state)),
              ),
            ),
          ),
          GoRoute(
            path: '/recruiter/applicants/:id/manage',
            pageBuilder: (context, state) => _fade(
              state,
              RecruiterWorkspace(
                page: 'manage',
                id: state.pathParameters['id'],
                reportId: state.uri.queryParameters['report'],
                preview: ApplicantManagePage(applicantId: _id(state)),
              ),
            ),
          ),
        ],
      ),
    ],
  );
  // Refresh the redirect when the user logs in or out.
  ref.listen(sessionProvider, (_, _) => router.refresh());
  ref.onDispose(router.dispose);
  return router;
});

int _id(GoRouterState state) =>
    int.tryParse(state.pathParameters['id'] ?? '') ?? -1;

Widget _pageFor(UserRole role, NavItem item, GoRouterState state) {
  if (item.path == role.homePath) {
    return switch (role) {
      UserRole.jobSeeker => const SeekerOverviewPage(),
      UserRole.recruiter => const RecruiterWorkspace(
        page: 'home',
        preview: RecruiterOverviewPage(),
      ),
      UserRole.admin => const AdminWorkspace(
        page: 'overview',
        preview: AdminOverviewPage(),
      ),
    };
  }
  return switch (item.path) {
    '/seeker/jobs' => const FiqzFrame(child: JobBrowsePage()),
    '/recruiter/talent-pool' => FiqzFrame(
      child: TalentPoolPage(
        key: ValueKey(state.uri.queryParameters['job']),
        initialJob: state.uri.queryParameters['job'],
      ),
    ),
    '/seeker/applications' => const ApplicationsPage(),
    '/seeker/resume' => const ResumeProfilePage(),
    '/seeker/roadmap' => const MissionPage(),
    '/seeker/interview' => const MissionPage(interview: true),
    '/seeker/analyse' when state.uri.queryParameters['analysis'] != null =>
      LogbookPage(
        key: ValueKey(state.uri.queryParameters['analysis']),
        initialAnalysis: state.uri.queryParameters['analysis'],
      ),
    '/seeker/analyse' => ResumeAnalysisPage(
      key: ValueKey(state.uri.queryParameters['role']),
      initialRole: state.uri.queryParameters['role'],
    ),
    '/seeker/twin' => const DigitalTwinPage(),
    '/seeker/logbook' => const LogbookPage(),
    '/admin/users' => const AdminWorkspace(
      page: 'users',
      preview: AdminUsersPage(),
    ),
    '/admin/admin-accounts' => const AdminWorkspace(
      page: 'admin-accounts',
      preview: AdminAccountsPage(),
    ),
    '/admin/companies' => AdminWorkspace(
      page: 'companies',
      recordId: state.uri.queryParameters['record'],
      reviewStatus: state.uri.queryParameters['status'],
    ),
    '/admin/jobs' => AdminWorkspace(
      page: 'jobs',
      recordId: state.uri.queryParameters['record'],
    ),
    '/admin/reported-jobs' => const ReportedJobsPage(),
    '/admin/exports' => const ExportsPage(),
    '/admin/rejection-trends' => const AdminWorkspace(page: 'rejection-trends'),
    '/admin/monitoring' => const AdminWorkspace(page: 'monitoring'),
    '/admin/bug-reports' => const AdminWorkspace(page: 'bug-reports'),
    '/admin/standing-rules' => const AdminWorkspace(page: 'standing-rules'),
    '/admin/reviews' => const AdminWorkspace(page: 'reviews'),
    '/admin/trace' => const AdminWorkspace(page: 'trace'),
    '/admin/models' => const AdminWorkspace(page: 'models'),
    '/admin/system-check' => const SystemCheckPage(),
    '/admin/brain' => const BrainPage(),
    '/seeker/support' => const SeekerSupportPage(),
    '/recruiter/support' ||
    '/admin/support' => const AccountControls(page: 'support'),
    '/seeker/settings' ||
    '/recruiter/settings' => const AccountControls(page: 'settings'),
    '/admin/notifications' ||
    '/recruiter/notifications' ||
    '/seeker/notifications' => const AccountControls(page: 'notifications'),
    '/recruiter/interviews' => const RecruiterWorkspace(
      page: 'interviews',
      preview: Text('Sign in to review and schedule interviews.'),
    ),
    '/recruiter/company' => const RecruiterWorkspace(
      page: 'company',
      preview: CompanyProfilePage(),
    ),
    '/recruiter/jobs' => const RecruiterWorkspace(
      page: 'jobs',
      preview: JobPostsPage(),
    ),
    '/recruiter/applicants' => RecruiterWorkspace(
      page: 'applicants',
      jobId: state.uri.queryParameters['job'],
      preview: ApplicantsPage(
        jobId: int.tryParse(state.uri.queryParameters['job'] ?? ''),
      ),
    ),
    _ => ComingSoonPage(
      title: item.label,
      description: item.description,
      phase: item.phase,
    ),
  };
}

// Fade and rise page transition
CustomTransitionPage<void> _fade(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: switch (state.uri.path) {
      '/' ||
      '/login' ||
      '/signup' => OwnerPageTheme(child: SelectionArea(child: child)),
      '/seeker/analyse' ||
      '/recruiter' ||
      '/admin/reviews' ||
      '/admin/rejection-trends' ||
      '/admin/monitoring' ||
      '/admin/standing-rules' ||
      '/admin/trace' ||
      '/admin/bug-reports' ||
      '/seeker/notifications' ||
      '/recruiter/notifications' ||
      '/admin/notifications' ||
      '/seeker/settings' ||
      '/recruiter/settings' => OwnerPageTheme(child: child),
      _ => child,
    },
    transitionDuration: const Duration(milliseconds: 260),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.015),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
