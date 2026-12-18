import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/glass.dart';
import 'package:careerbridge_ai/features/admin/admin_workspace.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Admin extends SessionNotifier {
  _Admin(this.superAdmin);
  final bool superAdmin;

  @override
  Session build() => Session(
    status: SessionStatus.signedIn,
    role: UserRole.admin,
    superAdmin: superAdmin,
  );
}

Object _reply(String path, bool superAdmin) => switch (path) {
  '/admin/dashboard' => {
    'users': 40,
    'active_users': 31,
    'job_seekers': 30,
    'recruiters': 8,
    'admins': 2,
    'pending_companies': 3,
    'pending_jobs': 5,
    'applications': 64,
    'applications_by_status': {
      'applied': 20,
      'under_review': 12,
      'shortlisted': 9,
      'interview': 7,
      'offer': 4,
      'hired': 3,
      'rejected': 6,
      'withdrawn': 3,
    },
    // The backend leaves these out for a regular admin.
    if (superAdmin) ...{
      'agent_runs': 14,
      'errors': 1,
      'ai_usage': {'available': true, 'requests': 9},
    },
  },
  '/admin/agent-traces' => [
    for (var i = 0; i < 8; i++)
      {
        'id': 'run-$i',
        'kind': 'career_coach',
        'status': 'completed',
        'updated_at': '2026-12-0${i + 1}T09:00:00Z',
        'receipt_marker': 'Prepared automatically',
      },
  ],
  '/admin/standing-rules' => [
    {
      'version': 2,
      'scope': 'failed',
      'enabled': true,
      'expires_at': '2099-01-01T00:00:00Z',
      'allowed_action_ids': ['create_incident'],
    },
  ],
  '/admin/models' => {
    'deployed': 'v3',
    'versions': [
      {
        'version': 'v3',
        'deployed_at': '2026-11-02T00:00:00Z',
        'metrics': {
          'f1_macro': 0.81,
          'accuracy': 0.84,
          'precision_macro': 0.8,
          'recall_macro': 0.79,
          'top3_accuracy': 0.95,
        },
      },
    ],
  },
  '/admin/patrol' => {
    'last_pass': {'at': '2026-12-16T08:00:00Z', 'findings': []},
  },
  '/admin/alerts' => <Object>[],
  '/admin/helper-oversight' => {
    'queued': {'scout': 6, 'digest': 2},
    'failed': 1,
    'drafts': 4,
    'digests': 2,
    'unknown_digest_mail': 0,
    'usage': {
      'available': true,
      'requests': 12,
      'prompt_tokens': 1800,
      'completion_tokens': 700,
    },
  },
  _ => throw StateError('Unexpected read $path'),
};

Future<void> _show(WidgetTester tester, Size size, bool superAdmin) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final phone = size.width < 760;
  final client = MockClient((request) async {
    expectSync(request.method, 'GET');
    return http.Response(jsonEncode(_reply(request.url.path, superAdmin)), 200);
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => _Admin(superAdmin)),
        seekerApiProvider.overrideWithValue(SeekerApi(client, () => '')),
      ],
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          // Same insets and width cap as the desktop shell.
          body: SingleChildScrollView(
            padding: phone
                ? const EdgeInsets.fromLTRB(12, 8, 12, 24)
                : const EdgeInsets.fromLTRB(272, 88, 40, 48),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1360),
                child: const AdminWorkspace(page: 'overview'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _card(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(GlassCard)).first;

void main() {
  for (final size in const [
    Size(390, 844),
    Size(1280, 800),
    Size(1900, 1000),
  ]) {
    final label = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('super admin overview fits at $label', (tester) async {
      await _show(tester, size, true);
      expect(tester.takeException(), isNull);
      for (final title in [
        'Current AI model',
        'Recorded errors',
        'What was prepared?',
        'What is allowed?',
        'Which model is live?',
        'Last patrol check',
        'Preparation overview',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text('Preparation runs'), findsOneWidget);
      final runs = find.descendant(
        of: _card('What was prepared?'),
        matching: find.byType(ListTile),
      );
      expect(runs, findsNWidgets(5));
      expect(find.text('View all traces'), findsOneWidget);
      expect(find.textContaining('Input tokens:'), findsNothing);
      expect(find.text('Input tokens'), findsOneWidget);
      expect(find.text('1800'), findsOneWidget);
      expect(find.text('6 waiting'), findsOneWidget);
      expect(find.text('Loading source...'), findsNothing);
      if (size.width >= 1100) {
        // Bento rows line up with no holes beside a shorter card.
        expect(
          tester.getSize(_card('What was prepared?')).height,
          tester.getSize(_card('What is allowed?')).height,
        );
        expect(
          tester.getSize(_card('Which model is live?')).height,
          tester.getSize(_card('Last patrol check')).height,
        );
        expect(
          tester.getRect(_card('Applications by status')).bottom,
          tester.getRect(_card('Recorded errors')).bottom,
        );
      }
    });

    testWidgets('regular admin overview fits at $label', (tester) async {
      await _show(tester, size, false);
      expect(tester.takeException(), isNull);
      expect(find.text('Applications by status'), findsOneWidget);
      expect(find.text('Company reviews'), findsOneWidget);
      for (final title in [
        'Current AI model',
        'Recorded errors',
        'Preparation runs',
        'What was prepared?',
        'What is allowed?',
        'Which model is live?',
        'Last patrol check',
        'Preparation overview',
        'Unavailable',
      ]) {
        expect(find.text(title), findsNothing);
      }
    });
  }

  testWidgets('big text scrolls inside a fixed desktop card', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _show(tester, const Size(1900, 1000), true);
    expect(tester.takeException(), isNull);
  });
}
