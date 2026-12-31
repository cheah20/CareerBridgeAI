import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../admin/brain_access.dart';
import '../auth/session.dart';

class NavItem {
  const NavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.group,
    this.description = '',
    this.phase = '',
    this.superOnly = false,
  });

  final String path;
  final String label;
  final IconData icon;

  final String group;

  // Shown on the placeholder page until the feature is built.
  final String description;
  final String phase;

  // This item is hidden from a regular admin account.
  final bool superOnly;
}

// Sidebar items; Testing and Developer groups appear in debug builds only.
List<NavItem> navItemsFor(UserRole role, {bool superAdmin = false}) {
  final items = <NavItem>[
    for (final item in navItemsByRole[role]!)
      if ((kDebugMode || (item.group != 'Testing' && item.group != 'Developer')) &&
          (!item.superOnly || superAdmin))
        item,
  ];
  final groups = switch (role) {
    UserRole.admin => const ['Admin', 'Reviews', 'AI', 'System'],
    UserRole.recruiter => const ['Recruiter', 'Hiring', 'Account'],
    UserRole.jobSeeker => const [
      'Job seeker',
      'Grow',
      'Account',
      'Testing',
      'Developer',
    ],
  };
  return [
    for (final group in groups) ...items.where((item) => item.group == group),
  ];
}

const Map<UserRole, List<NavItem>> navItemsByRole = {
  UserRole.jobSeeker: [
    NavItem(
      path: '/seeker/settings',
      label: 'Settings',
      icon: Icons.settings_outlined,
      group: 'Account',
    ),
    NavItem(
      path: '/seeker/notifications',
      label: 'Notifications',
      icon: Icons.notifications_outlined,
      group: 'Account',
    ),
    NavItem(
      path: '/seeker',
      label: 'Overview',
      icon: Icons.space_dashboard_outlined,
      group: 'Job seeker',
    ),
    NavItem(
      path: '/seeker/resume',
      label: 'Resume profile',
      icon: Icons.description_outlined,
      group: 'Job seeker',
      description: 'Upload resumes, review the extracted information and correct it before it updates your profile.',
      phase: 'Phase 2',
    ),
    NavItem(
      path: '/seeker/analyse',
      label: 'Resume analysis',
      icon: Icons.science_outlined,
      group: 'Job seeker',
    ),
    NavItem(
      path: '/seeker/jobs',
      label: 'Job matches',
      icon: Icons.work_outline,
      group: 'Job seeker',
      description: 'Browse published jobs, review skill coverage and apply with your chosen resume.',
      phase: 'Phase 3–4',
    ),
    NavItem(
      path: '/seeker/applications',
      label: 'Applications',
      icon: Icons.assignment_outlined,
      group: 'Job seeker',
      description: 'Track every application from Applied to Hired, and withdraw an application that has not ended.',
      phase: 'Phase 4',
    ),
    NavItem(
      path: '/seeker/interview',
      label: 'Interview prep',
      icon: Icons.forum_outlined,
      group: 'Grow',
      description: 'Practice questions and preparation tips generated from the job description and your resume.',
      phase: 'Phase 3',
    ),
    NavItem(
      path: '/seeker/roadmap',
      label: 'Learning roadmap',
      icon: Icons.route_outlined,
      group: 'Grow',
      description:
          'A step-by-step plan for the skills your target career still needs.',
      phase: 'Phase 3',
    ),
    NavItem(
      path: '/seeker/twin',
      label: 'Career digital twin',
      icon: Icons.insights_outlined,
      group: 'Grow',
    ),
    NavItem(
      path: '/seeker/support',
      label: 'Help & bug report',
      icon: Icons.support_agent_outlined,
      group: 'Account',
      description: 'Report a problem or contact the Admin, and follow the status of your reports.',
      phase: 'Phase 6',
    ),
    NavItem(
      path: '/seeker/logbook',
      label: 'Test logbook (dev)',
      icon: Icons.menu_book_outlined,
      group: 'Developer',
    ),
  ],
  UserRole.recruiter: [
    NavItem(
      path: '/recruiter/notifications',
      label: 'Notifications',
      icon: Icons.notifications_outlined,
      group: 'Account',
    ),
    NavItem(
      path: '/recruiter/settings',
      label: 'Settings',
      icon: Icons.settings_outlined,
      group: 'Account',
    ),
    NavItem(
      path: '/recruiter',
      label: 'Overview',
      icon: Icons.space_dashboard_outlined,
      group: 'Recruiter',
    ),
    NavItem(
      path: '/recruiter/company',
      label: 'Company profile',
      icon: Icons.apartment_outlined,
      group: 'Recruiter',
      description: 'Manage your companies and submit proof documents for Admin verification.',
      phase: 'Phase 5',
    ),
    NavItem(
      path: '/recruiter/jobs',
      label: 'Job postings',
      icon: Icons.work_outline,
      group: 'Recruiter',
      description: 'Create drafts, submit jobs for review, publish and close job postings.',
      phase: 'Phase 4',
    ),
    NavItem(
      path: '/recruiter/applicants',
      label: 'Applicants',
      icon: Icons.groups_outlined,
      group: 'Hiring',
      description: 'Review applicants in arrival order, inspect submitted evidence and update application status.',
      phase: 'Phase 5',
    ),
    NavItem(
      path: '/recruiter/talent-pool',
      label: 'Talent pool',
      icon: Icons.bar_chart_outlined,
      group: 'Hiring',
    ),
    NavItem(
      path: '/recruiter/interviews',
      label: 'Interviews',
      icon: Icons.event_outlined,
      group: 'Hiring',
      description: 'Review and schedule interviews. Approve candidate contact separately.',
      phase: 'Phase 5',
    ),
    NavItem(
      path: '/recruiter/support',
      label: 'Help & bug report',
      icon: Icons.support_agent_outlined,
      group: 'Account',
      description: 'Report a problem or contact the Admin, and follow the status of your reports.',
      phase: 'Phase 6',
    ),
  ],
  UserRole.admin: [
    NavItem(
      path: '/admin/notifications',
      label: 'Notifications',
      icon: Icons.notifications_outlined,
      group: 'System',
    ),
    NavItem(
      path: '/admin/standing-rules',
      label: 'Standing rules',
      icon: Icons.fact_check_outlined,
      group: 'AI',
      superOnly: true,
    ),
    NavItem(
      path: '/admin/reviews',
      label: 'Review list',
      icon: Icons.fact_check_outlined,
      group: 'Reviews',
    ),
    NavItem(
      path: '/admin/trace',
      label: 'Agent trace',
      icon: Icons.fact_check_outlined,
      group: 'AI',
      superOnly: true,
    ),
    NavItem(
      path: brainPath,
      label: 'System brain',
      superOnly: true,
      // Opens the brain site in its own tab.
      icon: Icons.open_in_new,
      group: 'AI',
    ),
    NavItem(
      path: '/admin',
      label: 'Overview',
      icon: Icons.space_dashboard_outlined,
      group: 'Admin',
    ),
    NavItem(
      path: '/admin/users',
      label: 'Users & roles',
      icon: Icons.manage_accounts_outlined,
      group: 'Admin',
      description: 'Manage user accounts, roles and permissions.',
      phase: 'Phase 5',
    ),
    NavItem(
      path: '/admin/admin-accounts',
      label: 'Admin accounts',
      icon: Icons.admin_panel_settings_outlined,
      group: 'Admin',
      superOnly: true,
    ),
    NavItem(
      path: '/admin/companies',
      label: 'Company verification',
      icon: Icons.verified_outlined,
      group: 'Reviews',
      description: 'Review company information and proof documents, then verify or reject.',
      phase: 'Phase 5',
    ),
    NavItem(
      path: '/admin/jobs',
      label: 'Job review',
      icon: Icons.fact_check_outlined,
      group: 'Reviews',
      description: 'Review new job postings and govern published content.',
      phase: 'Phase 4',
    ),
    NavItem(
      path: '/admin/reported-jobs',
      label: 'Reported jobs',
      icon: Icons.flag_outlined,
      group: 'Reviews',
      description: 'Check jobs that job seekers reported, then take them down or dismiss the reports.',
      phase: 'Phase 6',
    ),
    NavItem(
      path: '/admin/rejection-trends',
      label: 'Rejection reasons trends',
      icon: Icons.bar_chart_outlined,
      group: 'Reviews',
      description: 'View monthly counts for recorded rejection reasons.',
      phase: 'Phase 6',
    ),
    NavItem(
      path: '/admin/exports',
      label: 'Reports & exports',
      icon: Icons.download_outlined,
      group: 'Reviews',
      description: 'Download users, companies, jobs, applications and AI usage as CSV files.',
      phase: 'Phase 6',
    ),
    NavItem(
      path: '/admin/models',
      label: 'Models & datasets',
      icon: Icons.model_training_outlined,
      group: 'AI',
      description: 'Datasets, training, evaluation metrics, model versions, deployment and rollback.',
      phase: 'Phase 5',
      superOnly: true,
    ),
    NavItem(
      path: '/admin/monitoring',
      label: 'Alerts & API usage',
      icon: Icons.monitor_heart_outlined,
      group: 'System',
      description: 'System alerts and request counts.',
      phase: 'Phase 6',
      superOnly: true,
    ),
    NavItem(
      path: '/admin/system-check',
      superOnly: true,
      label: 'API & AI check',
      icon: Icons.health_and_safety_outlined,
      group: 'System',
      description: 'Run read-only checks of the backend, database, model and AI services.',
      phase: 'Phase 6',
    ),
    NavItem(
      path: '/admin/bug-reports',
      label: 'Bug reports',
      icon: Icons.bug_report_outlined,
      group: 'System',
      description: 'View bug reports, assign severity and update their status.',
      phase: 'Phase 6',
    ),
  ],
};

// Sidebar and bottom-bar taps: the brain opens in a new tab, others in place.
void goNav(BuildContext context, String path) {
  // Preview users have no real sign-in, so they get the page that explains it.
  final preview = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(sessionProvider).isPreview;
  if (path == brainPath && !preview) {
    openBrain(context);
  } else {
    context.go(path);
  }
}
