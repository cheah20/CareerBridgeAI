import 'dart:async';
import 'dart:convert';

import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/core/widgets/page_parts.dart';
import 'package:careerbridge_ai/core/widgets/confirm.dart';
import 'package:careerbridge_ai/core/widgets/glass.dart';
import 'package:careerbridge_ai/core/widgets/list_parts.dart';
import 'package:careerbridge_ai/core/widgets/motion.dart';
import 'package:careerbridge_ai/core/widgets/record_widgets.dart';
import 'package:careerbridge_ai/features/admin/admin_workspace.dart';
import 'package:careerbridge_ai/features/admin/account_controls.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/jobs/job_widgets.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/features/shell/nav_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

class SignedIn extends SessionNotifier {
  SignedIn(this.role, {this.superAdmin = false});
  final UserRole role;
  final bool superAdmin;

  @override
  Session build() =>
      Session(status: SessionStatus.signedIn, role: role, superAdmin: superAdmin);
}

Future<void> showPage(
  WidgetTester tester,
  Widget page,
  MockClient client, {
  UserRole role = UserRole.admin,
  bool superAdmin = true,
  double textScale = 1,
  bool desktopLayout = false,
  double? width,
  bool still = false,
  bool settle = true,
}) async {
  tester.view.physicalSize = Size(width ?? (desktopLayout ? 1280 : 1440), 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (width == 1366) {
    await tester.runAsync(() async {
      final fonts = FontLoader(appFont)
        ..addFont(rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/inter/Inter-Bold.ttf'));
      await fonts.load();
    });
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => SignedIn(role, superAdmin: superAdmin)),
        seekerApiProvider.overrideWithValue(
          SeekerApi(
            client,
            () => const String.fromEnvironment('TEST_ACCESS_TOKEN'),
          ),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: still,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: desktopLayout
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(272, 28, 40, 48),
                    child: page,
                  )
                : page,
          ),
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Finder kpi(String hint) =>
    find.ancestor(of: find.text(hint), matching: find.byType(InkWell));

// Fails the test if a controller is never disposed.
final _leaks = LeakTesting.settings.withTrackedAll().withIgnored(
  createdByTestHelpers: true,
);

MockClient trendsClient() => MockClient((request) async {
  expectSync(request.url.path, '/admin/rejection-trends');
  return http.Response(
    jsonEncode([
      {'month': '2026-10', 'reason': 'skills', 'count': '12'},
      {'month': '2026-11', 'reason': 'skills', 'count': '6'},
      {'month': '2026-11', 'reason': 'experience', 'count': '8'},
    ]),
    200,
  );
});

Future<void> showTrends(
  WidgetTester tester, {
  bool still = false,
}) async {
  await showPage(
    tester,
    const AdminWorkspace(page: 'rejection-trends'),
    trendsClient(),
    still: still,
    settle: false,
  );
  for (var i = 0; i < 30 && find.byTooltip('Skills: 12').evaluate().isEmpty; i++) {
    await tester.pump();
  }
  expect(find.byTooltip('Skills: 12'), findsOneWidget);
}

double barHeight(WidgetTester tester, String tooltip) => tester
    .getSize(
      find.descendant(
        of: find.byTooltip(tooltip),
        matching: find.byType(ColoredBox),
      ),
    )
    .height;

void main() {
  for (final page in [
    'overview',
    'users',
    'monitoring',
    'rejection-trends',
    'trace',
    'standing-rules',
    'bug-reports',
  ]) {
    testWidgets('admin $page fits beside the sidebar at 1280 pixels', (
      tester,
    ) async {
      final client = MockClient((request) async {
        expectSync(request.method, 'GET');
        final Object data = switch (request.url.path) {
          '/admin/dashboard' => {
            'users': 15,
            'job_seekers': 10,
            'recruiters': 4,
            'admins': 1,
            'active_users': 14,
            'applications': 28,
            'applications_by_status': {'applied': 23, 'under_review': 5},
            'pending_companies': 2,
            'pending_jobs': 3,
            'ai_usage': {'available': false},
          },
          '/admin/alerts' => <Map>[],
          '/admin/rejection-trends' => [
            {'month': '2026-11', 'reason': 'skills', 'count': '6'},
          ],
          '/admin/patrol' => {'last_pass': null},
          '/admin/models' => {'deployed': null, 'versions': []},
          '/admin/agent-traces' => [
            {'id': 'trace', 'kind': 'career_coach', 'status': 'completed'},
          ],
          '/admin/standing-rules' => [
            {'id': 'rule', 'scope': 'approval', 'version': 2, 'enabled': false},
          ],
          '/admin/bug-reports' => [
            {
              'id': 'issue',
              'description': 'Saved details did not appear',
              'status': 'investigating',
            },
          ],
          '/admin/users' => [
            {
              'id': 'user',
              'full_name': 'Example Person',
              'role': 'recruiter',
              'account_status': 'active',
            },
          ],
          '/admin/helper-oversight' => {
            'queued': {},
            'usage': {'available': false},
          },
          _ => throw StateError('Unexpected path: ${request.url.path}'),
        };
        return http.Response(jsonEncode(data), 200);
      });
      await showPage(
        tester,
        AdminWorkspace(page: page),
        client,
        desktopLayout: true,
      );
      expect(tester.takeException(), isNull);
      if (page == 'overview') {
        expect(find.text('Applications by status'), findsOneWidget);
        expect(find.text('Under review'), findsOneWidget);
        expect(find.text('23'), findsOneWidget);
      }
    });
  }

  for (final role in [UserRole.jobSeeker, UserRole.recruiter]) {
    for (final page in ['settings', 'support']) {
      testWidgets('$role $page fits beside the sidebar at 1280 pixels', (
        tester,
      ) async {
        final client = MockClient((request) async {
          expectSync(request.method, 'GET');
          final Object data = switch (request.url.path) {
            '/seeker/job-helper' => {
              'job_helper': false,
              'helper_drafts': false,
              'digest_email': false,
            },
            '/seeker/emails' => {'application_emails': true},
            '/account/deletion-request' => {'requested': false},
            '/bug-reports' => [
              {'description': 'Unable to save a draft', 'status': 'open'},
            ],
            _ => throw StateError('Unexpected path: ${request.url.path}'),
          };
          return http.Response(jsonEncode(data), 200);
        });
        await showPage(
          tester,
          AccountControls(page: page),
          client,
          role: role,
          desktopLayout: true,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final count in [2, 12]) {
    testWidgets('model footer fits at 1366 with $count versions', (
      tester,
    ) async {
      await showPage(
        tester,
        const AdminWorkspace(page: 'models'),
        MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/models');
          return http.Response(
            jsonEncode({
              'deployed': null,
              'versions': [
                for (var n = 1; n <= count; n++)
                  {'version': 'v$n', 'algorithm': 'Synthetic classifier'},
              ],
            }),
            200,
          );
        }),
        width: 1366,
        desktopLayout: true,
      );

      final previous = find.widgetWithText(OutlinedButton, 'Previous');
      final next = find.widgetWithText(OutlinedButton, 'Next');
      final select = find.byType(DropdownButton<int>);
      if (count == 2) {
        expect(find.text('2 model versions'), findsOneWidget);
        expect(previous, findsNothing);
        expect(next, findsNothing);
        expect(select, findsNothing);
        return;
      }
      final range = find.text('Showing 1 to 5 of 12');
      final label = find.text('Rows per page');
      final footer = find.ancestor(of: label, matching: find.byType(Row)).first;
      final selectFrame = find
          .ancestor(of: select, matching: find.byType(Container))
          .first;
      final controls = [
        selectFrame,
        previous,
        for (var n = 1; n <= 3; n++)
          find.descendant(
            of: footer,
            matching: find.widgetWithText(OutlinedButton, '$n'),
          ),
        next,
      ];
      expect(tester.widget<OutlinedButton>(previous).onPressed, isNull);
      expect(tester.getCenter(label).dy, tester.getCenter(range).dy);
      final viewport = find
          .ancestor(of: footer, matching: find.byType(SingleChildScrollView))
          .first;
      var right = tester.getRect(label).right;
      for (final control in controls) {
        expect(tester.getSize(control).height, 32);
        expect(tester.getCenter(control).dy, tester.getCenter(range).dy);
        expect(tester.getRect(control).left, greaterThan(right));
        right = tester.getRect(control).right;
      }
      expect(right, lessThanOrEqualTo(tester.getRect(viewport).right));
      expect(
        tester
            .widget<OutlinedButton>(controls[2])
            .style
            ?.backgroundColor
            ?.resolve({}),
        GlassTokens.paper.ink,
      );
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Showing 6 to 10 of 12'), findsOneWidget);
      await tester.ensureVisible(select);
      await tester.tap(select);
      await tester.pumpAndSettle();
      await tester.tap(find.text('20').last);
      await tester.pumpAndSettle();
      expect(find.text('12 model versions'), findsOneWidget);
      expect(next, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'models fit beside the sidebar and never invent missing evaluations',
    (tester) async {
      await showPage(
        tester,
        const AdminWorkspace(page: 'models'),
        MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/models');
          return http.Response(
            jsonEncode({
              'deployed': 'v2',
              'versions': [
                {
                  'version': 'v2',
                  'status': 'deployed',
                  'algorithm': 'Synthetic practice classifier',
                  'dataset': 'Fictional examples',
                  'metrics': {},
                },
              ],
            }),
            200,
          );
        }),
        width: 1366,
        desktopLayout: true,
      );
      expect(find.textContaining('Not recorded'), findsWidgets);
      expect(find.textContaining('0.71'), findsNothing);
      expect(find.textContaining('%'), findsNothing);
      final method = find.descendant(
        of: find.text('Synthetic practice classifier'),
        matching: find.byType(RichText),
      );
      final paragraph = tester.renderObject<RenderParagraph>(method);
      expect(paragraph.text.style?.fontFamily, 'Inter');
      final painter = TextPainter(
        text: paragraph.text,
        textDirection: paragraph.textDirection,
        maxLines: paragraph.maxLines,
        ellipsis: '…',
      )..layout(maxWidth: paragraph.size.width);
      expect(painter.computeLineMetrics(), hasLength(1));
      expect(painter.didExceedMaxLines, isFalse);
      painter.dispose();
      final version = find.descendant(
        of: find.widgetWithText(Chip, 'v2'),
        matching: find.text('v2'),
      );
      double baseline(Finder finder) {
        final box = tester.renderObject<RenderBox>(finder);
        return tester.getTopLeft(finder).dy +
            box.getDryBaseline(box.constraints, TextBaseline.alphabetic)!;
      }

      expect(baseline(method), closeTo(baseline(version), 0.01));
      expect(
        tester.getTopLeft(method).dx,
        greaterThan(tester.getTopRight(find.widgetWithText(Chip, 'v2')).dx),
      );
      final table = find.ancestor(of: method, matching: find.byType(DataTable));
      final viewport = find
          .ancestor(of: table, matching: find.byType(SingleChildScrollView))
          .first;
      expect(
        tester.getRect(method).right,
        lessThanOrEqualTo(tester.getRect(viewport).right),
      );
      expect(
        tester.getTopLeft(find.text('Dataset: Fictional examples')).dy,
        greaterThan(tester.getBottomLeft(method).dy),
      );
      final codeStyle = tester.widget<Text>(version).style!;
      expect(codeStyle.fontWeight, FontWeight.w600);
      expect(
        codeStyle.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final role in UserRole.values) {
    testWidgets(
      '$role notifications group real dates and mark only unread rows on explicit action',
      (tester) async {
        final requests = <http.Request>[];
        final now = DateTime.now().toUtc().toIso8601String();
        final rows = <Map<String, dynamic>>[
          {
            'id': 'today-notice',
            'title': 'Evidence report ready',
            'body': 'Prepared automatically. Evidence report ready.',
            'created_at': now,
            'read_at': null,
          },
          {
            'id': 'earlier-notice',
            'title': 'Job update',
            'created_at': '2020-01-01T12:00:00Z',
            'read_at': '2020-01-01T13:00:00Z',
          },
        ];
        final base =
            '/${role == UserRole.jobSeeker ? 'seeker' : role.apiValue}/notifications';
        await showPage(
          tester,
          const AccountControls(page: 'notifications'),
          MockClient((request) async {
            requests.add(request);
            if (request.method == 'POST') {
              expectSync(request.url.path, '$base/today-notice/read');
              rows.first['read_at'] = now;
            } else {
              expectSync(request.method, 'GET');
              expectSync(request.url.path, base);
            }
            return http.Response(jsonEncode(rows), 200);
          }),
          role: role,
          desktopLayout: true,
        );
        expect(find.text('New'), findsOneWidget);
        expect(find.text('Today'), findsNothing);
        expect(find.text('NEW'), findsNothing);
        final semantics = tester.ensureSemantics();
        try {
          await tester.pump();
          expect(find.bySemanticsLabel('Unread'), findsOneWidget);
        } finally {
          semantics.dispose();
        }
        expect(find.text('Prepared automatically'), findsOneWidget);
        expect(
          find.text('Evidence report ready', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('Earlier'), findsOneWidget);
        expect(requests.every((request) => request.method == 'GET'), isTrue);
        await tester.tap(find.text('Mark all as read'));
        await tester.pumpAndSettle();
        expect(
          requests.where((request) => request.method == 'POST'),
          hasLength(1),
        );
        expect(find.text('Mark all as read'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Admin traces support enlarged text without inventing a model marker',
    (tester) async {
      await showPage(
        tester,
        const AdminWorkspace(page: 'trace'),
        MockClient((request) async {
          expectSync(request.url.path, '/admin/agent-traces');
          expectSync(request.method, 'GET');
          return http.Response(
            jsonEncode([
              {
                'id': 'recorded-run',
                'kind': 'career_coach',
                'status': 'paused_for_approval',
                'receipt_marker': 'Prepared automatically',
              },
            ]),
            200,
          );
        }),
        textScale: 2,
      );
      expect(find.text('Prepared automatically'), findsOneWidget);
      expect(find.text('AI-assisted preparation'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('overview keeps missing patrol separate and refresh only reads', (
    tester,
  ) async {
    final methods = <String>[];
    var fail = false;
    final client = MockClient((request) async {
      methods.add(request.method);
      expectSync(request.method, 'GET');
      if (fail || request.url.path == '/admin/patrol') {
        return http.Response('{}', 503);
      }
      final Object response = switch (request.url.path) {
        '/admin/dashboard' => {'pending_companies': 2, 'pending_jobs': 1},
        '/admin/agent-traces' => <Object>[],
        '/admin/standing-rules' => [
          {
            'version': 4,
            'scope': 'failed',
            'enabled': true,
            'expires_at': '2000-01-01T00:00:00Z',
            'allowed_action_ids': ['prepare_evidence_request'],
          },
          {
            'version': 5,
            'scope': 'failed',
            'enabled': true,
            'expires_at': '2099-01-01T00:00:00Z',
            'allowed_action_ids': ['create_incident'],
          },
        ],
        '/admin/models' => {'deployed': null, 'versions': <Object>[]},
        _ => throw StateError('Unexpected read'),
      };
      return http.Response(jsonEncode(response), 200);
    });
    await showPage(tester, const AdminWorkspace(page: 'overview'), client);
    expect(find.text('Users per role'), findsOneWidget);
    expect(find.text('System operations'), findsOneWidget);
    expect(find.text('Company reviews'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('Prepare an evidence request'), findsNothing);
    expect(find.textContaining('Open an incident'), findsOneWidget);
    expect(find.text('Model unavailable'), findsOneWidget);
    expect(find.text('AI-assisted preparation'), findsNothing);
    expect(find.textContaining('Source unavailable.'), findsWidgets);
    fail = true;
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Company reviews'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('Not refreshed.'), findsWidgets);
    expect(find.textContaining('Open an incident'), findsNothing);
    expect(methods.every((method) => method == 'GET'), isTrue);
  });

  testWidgets('monitoring never treats unavailable usage as zero', (
    tester,
  ) async {
    await showPage(
      tester,
      const AdminWorkspace(page: 'monitoring'),
      MockClient((request) async {
        expectSync(request.method, 'GET');
        final Object response = switch (request.url.path) {
          '/admin/alerts' => <Map>[],
          '/admin/dashboard' => {
            'ai_usage': {'available': false, 'month': '2026-11'},
          },
          _ => fail('Unexpected request to ${request.url.path}'),
        };
        return http.Response(jsonEncode(response), 200);
      }),
    );
    expect(find.text('Active critical'), findsOneWidget);
    expect(
      find.text(
        'Could not read this month’s preparation usage. Refresh to try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Admin'), findsNothing);
    expect(
      find.text('Patrol findings reset when the server restarts.'),
      findsOneWidget,
    );
    expect(find.textContaining('Requests: 0'), findsNothing);
    expect(find.textContaining('session:'), findsNothing);
  });

  testWidgets('monitoring prioritises unresolved alerts and filters by KPI', (
    tester,
  ) async {
    await showPage(
      tester,
      const AdminWorkspace(page: 'monitoring'),
      MockClient((request) async {
        expectSync(request.method, 'GET');
        final response = switch (request.url.path) {
          '/admin/dashboard' => {
            'ai_usage': {'available': true, 'requests': 0},
          },
          '/admin/alerts' => [
            {
              'id': 'resolved',
              'summary': 'Resolved run',
              'service': 'Agent runs',
              'severity': 'critical',
              'status': 'resolved',
              'observed_at': '2026-11-13T15:03:02Z',
            },
            {
              'id': 'warning',
              'summary': 'Preparation overdue',
              'service': 'Patrol',
              'severity': 'warning',
              'status': 'open',
              'observed_at': '2026-11-13T15:03:02Z',
            },
            {
              'id': 'critical',
              'summary': 'Preparation failed',
              'service': 'Agent runs',
              'severity': 'critical',
              'status': 'investigating',
              'observed_at': '2026-11-12T15:03:02Z',
            },
          ],
          _ => fail('Unexpected request to ${request.url.path}'),
        };
        return http.Response(jsonEncode(response), 200);
      }),
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Preparation failed'), lessThan(top('Preparation overdue')));
    expect(top('Preparation overdue'), lessThan(top('Resolved run')));
    await tester.tap(find.text('Active critical'));
    await tester.pumpAndSettle();
    expect(find.text('Preparation failed'), findsOneWidget);
    expect(find.text('Preparation overdue'), findsNothing);
    expect(find.text('Resolved run'), findsNothing);
    expect(find.text('Viewing'), findsOneWidget);
  });

  testWidgets('monitoring places usage below the KPI row', (tester) async {
    await showPage(
      tester,
      const OwnerPageTheme(child: AdminWorkspace(page: 'monitoring')),
      MockClient((request) async {
        expectSync(request.method, 'GET');
        final data = switch (request.url.path) {
          '/admin/alerts' => <Map>[],
          '/admin/dashboard' => {
            'pending_companies': 1,
            'pending_jobs': 2,
            'ai_usage': {'available': true, 'requests': 0},
          },
          _ => fail('Unexpected request to ${request.url.path}'),
        };
        return http.Response(jsonEncode(data), 200);
      }),
      desktopLayout: true,
      width: 1366,
    );
    Rect card(String title) => tester.getRect(
      find.ancestor(of: find.text(title), matching: find.byType(GlassCard)),
    );
    final all = card('Active critical');
    final resolved = card('Resolved');
    final usage = card('Preparation usage');
    expect(all.top, resolved.top);
    expect(usage.top, greaterThan(all.bottom));
    expect(
      find.text('No preparation runs recorded this month yet.'),
      findsOneWidget,
    );
    final header = find.widgetWithText(PageHeader, 'Alerts & API usage');
    final refresh = find.textContaining('Last successful refresh:');
    expect(find.descendant(of: header, matching: refresh), findsOneWidget);
    expect(tester.widget<Text>(refresh).style?.fontSize, 14);
    expect(tester.takeException(), isNull);
  });

  for (final page in [
    'overview',
    'monitoring',
    'standing-rules',
    'models',
    'bug-reports',
    'deletion-requests',
  ]) {
    testWidgets('non-admin cannot read $page', (tester) async {
      await showPage(
        tester,
        AdminWorkspace(page: page),
        MockClient((request) async {
          throw StateError('Non-admin must never request Admin data');
        }),
        role: UserRole.jobSeeker,
      );
      expect(find.text('You do not have access to this page.'), findsOneWidget);
    });
  }

  for (final page in ['users', 'deletion-requests']) {
    testWidgets('$page displays the account name', (tester) async {
      await showPage(
        tester,
        AdminWorkspace(page: page),
        MockClient((request) async {
          expectSync(request.url.path, '/admin/$page');
          return http.Response(
            jsonEncode([
              {
                'id': 'account',
                'full_name': 'Synthetic Rowan',
                if (page == 'users') 'role': 'job_seeker',
                'account_status': 'active',
                if (page == 'deletion-requests') ...{
                  'deletion_requested_at': '2026-11-13T15:03:02Z',
                  'disable_after': '2026-12-13T15:03:02Z',
                },
              },
            ]),
            200,
          );
        }),
      );
      expect(find.text('Synthetic Rowan'), findsOneWidget);
      if (page == 'deletion-requests') {
        expect(find.text('Requested'), findsOneWidget);
        expect(find.text('Disable after'), findsOneWidget);
      }
    });
  }
  testWidgets(
    'help report dates use shared formatting and refresh is in the header',
    (tester) async {
      const timestamp = '2026-11-13T15:03:02.995033+08:00';
      await showPage(
        tester,
        const AccountControls(page: 'support'),
        MockClient((request) async {
          expectSync(request.url.path, '/bug-reports');
          return http.Response(
            jsonEncode([
              {
                'description': 'Synthetic report',
                'created_at': timestamp,
                'status': 'open',
              },
            ]),
            200,
          );
        }),
      );
      expect(find.textContaining(timestamp), findsNothing);
      expect(find.textContaining('13 Nov 2026'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Refresh'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Refresh')).dy,
        lessThan(tester.getTopLeft(find.text('Synthetic report')).dy),
      );
    },
  );

  testWidgets('recruiters see the support hours, admins do not', (tester) async {
    final empty = MockClient((request) async => http.Response('[]', 200));
    await showPage(
      tester,
      const AccountControls(page: 'support'),
      empty,
      role: UserRole.recruiter,
    );
    expect(find.text('Support hours'), findsOneWidget);
    expect(
      find.text(
        'Monday to Friday, 9 am to 6 pm.\nWe usually reply within 2 working days.',
      ),
      findsOneWidget,
    );
    expect(find.text('Submit support ticket'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await showPage(tester, const AccountControls(page: 'support'), empty);
    expect(find.text('Support hours'), findsNothing);
    expect(find.text('Report a problem'), findsOneWidget);
  });

  testWidgets('review navigation selects only the requested current record', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path == '/admin/companies/wanted/proof') {
        expectSync(request.method, 'GET');
        return http.Response(
          'Fictional proof',
          200,
          headers: {'content-type': 'text/plain'},
        );
      }
      expectSync(request.url.path, '/admin/companies');
      expectSync(request.method, 'GET');
      return http.Response(
        jsonEncode([
          {
            'id': 'wanted',
            'name': 'Selected company',
            'verification_status': 'pending',
          },
          {
            'id': 'other',
            'name': 'Other company',
            'verification_status': 'pending',
          },
        ]),
        200,
      );
    });
    await showPage(
      tester,
      const AdminWorkspace(page: 'companies', recordId: 'wanted'),
      client,
    );
    expect(find.text('Selected company'), findsOneWidget);
    expect(find.textContaining('Other company'), findsNothing);
    expect(find.text('Approve'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.text('Copy reference'), findsNothing);
    expect(find.text('wanted'), findsNothing);
    await tester.tap(find.text('Selected company'));
    await tester.pumpAndSettle();
    expect(find.text('Company profile and proof'), findsOneWidget);
    expect(find.text('wanted'), findsOneWidget);
    expect(find.text('other'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'review list names records and keeps unavailable relations without decision buttons',
    (tester) async {
      final client = MockClient((request) async {
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/admin/reviews');
        return http.Response(
          jsonEncode({
            'companies': [
              {
                'id': 'company',
                'company_name': 'Synthetic Birch',
                'verification_status': 'pending',
                'created_at': null,
              },
            ],
            'jobs': [
              {
                'id': 'job',
                'job_title': 'Analyst',
                'company_name': 'Company unavailable',
                'status': 'unknown',
                'created_at': 'invalid',
              },
            ],
            'incidents': [
              {'id': 'notice', 'rule_version': 3, 'created_at': null},
            ],
          }),
          200,
        );
      });
      await showPage(
        tester,
        const OwnerPageTheme(child: AdminWorkspace(page: 'reviews')),
        client,
        desktopLayout: true,
        width: 1366,
      );
      final tables = tester
          .widgetList<DataTable>(find.byType(DataTable))
          .toList();
      expect(tables.map((table) => table.rows.length), [1, 1]);
      for (final table in tables) {
        final dateColumn = table.columns.indexWhere(
          (column) => (column.label as Text).data == 'Submitted',
        );
        final cell = table.rows.single.cells[dateColumn].child as FadeSlideIn;
        final date = cell.child as Text;
        expect(date.maxLines, 1);
        expect(date.softWrap, isFalse);
      }
      expect(find.text('Admin'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(find.text('Review list'), findsOneWidget);
      expect(find.text('Synthetic Birch'), findsOneWidget);
      expect(find.text('Analyst'), findsOneWidget);
      expect(find.text('Company unavailable'), findsOneWidget);
      expect(find.text('Status unavailable'), findsOneWidget);
      expect(find.text('Submitted'), findsNWidgets(2));
      expect(find.text('Date unavailable'), findsOneWidget);
      expect(find.text('Review job'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Reject'), findsNothing);
    },
  );

  testWidgets('dashboard reads saved totals without sample fallback', (
    tester,
  ) async {
    final reads = <String>[];
    final client = MockClient((request) async {
      reads.add(request.url.path);
      expectSync(request.method, 'GET');
      if (request.url.path == '/admin/helper-oversight') {
        return http.Response(
          jsonEncode({
            'queued': {'scout': 4},
            'failed': 1,
            'drafts': 2,
            'digests': 3,
            'usage': {
              'available': true,
              'requests': 5,
              'prompt_tokens': 60,
              'completion_tokens': 20,
            },
          }),
          200,
        );
      }
      final Object result = switch (request.url.path) {
        '/admin/dashboard' => {'pending_companies': 1, 'pending_jobs': 2},
        '/admin/patrol' => {'last_pass': null},
        '/admin/agent-traces' || '/admin/standing-rules' => <Object>[],
        '/admin/models' => {'deployed': null, 'versions': <Object>[]},
        '/admin/alerts' => [
          {
            'id': 'a1',
            'summary': 'Model errors rising',
            'severity': 'critical',
            'status': 'open',
            'service': 'api',
          },
          {
            'id': 'a2',
            'summary': 'Old',
            'severity': 'critical',
            'status': 'resolved',
          },
        ],
        _ => throw StateError('Unexpected read'),
      };
      return http.Response(jsonEncode(result), 200);
    });
    await showPage(tester, const AdminWorkspace(page: 'overview'), client);
    expect(reads, containsAll(['/admin/dashboard', '/admin/helper-oversight']));
    expect(reads.length, 7);
    // Open critical alerts sit inline on the dashboard, not in a popup.
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Critical alert: Model errors rising'), findsOneWidget);
    expect(find.textContaining('Old'), findsNothing);
    await tester.tap(find.byTooltip('Hide this alert'));
    await tester.pumpAndSettle();
    expect(find.text('Show alerts again (1)'), findsOneWidget);
    expect(find.widgetWithText(LevelBar, '4 waiting'), findsOneWidget);
    Finder tile(String label) =>
        find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
    for (final (label, value) in [
      ('Failed', '1'),
      ('Drafts', '2'),
      ('Summaries', '3'),
      ('Input tokens', '60'),
    ]) {
      expect(
        find.descendant(of: tile(label), matching: find.text(value)),
        findsOneWidget,
      );
    }
    final reviewTotals = find.ancestor(
      of: find.text('Job reviews'),
      matching: find.byType(StatStrip),
    );
    final jobReviews = find
        .ancestor(of: find.text('Job reviews'), matching: find.byType(Column))
        .first;
    expect(reviewTotals, findsOneWidget);
    expect(
      find.descendant(of: jobReviews, matching: find.text('2')),
      findsOneWidget,
    );
    expect(find.textContaining('users:'), findsNothing);
    expect(find.text('Sample data'), findsNothing);
  });

  testWidgets('company proof opens only after a protected backend read', (
    tester,
  ) async {
    final paths = <String>[];
    var refused = false;
    final client = MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/admin/companies') {
        return http.Response(
          jsonEncode([
            {'id': 'company', 'name': 'Synthetic company'},
          ]),
          200,
        );
      }
      expectSync(request.url.path, '/admin/companies/company/proof');
      expectSync(request.headers['Authorization'], isNotNull);
      return refused
          ? http.Response('{}', 403)
          : http.Response(
              '%PDF-1.7',
              200,
              headers: {'content-type': 'application/pdf'},
            );
    });
    await showPage(tester, const AdminWorkspace(page: 'companies'), client);
    expect(paths, ['/admin/companies']);
    await tester.tap(find.text('View proof'));
    await tester.pumpAndSettle();
    expect(find.text('Company profile and proof'), findsOneWidget);
    expect(paths.last, '/admin/companies/company/proof');
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    refused = true;
    await tester.tap(find.text('View proof'));
    await tester.pumpAndSettle();
    expect(find.text('Company profile and proof'), findsNothing);
    expect(find.textContaining('Proof is unavailable.'), findsOneWidget);
  });

  test('navigation stays within each role', () {
    for (final role in UserRole.values) {
      expect(
        navItemsFor(role).every((item) => item.path.startsWith(role.homePath)),
        isTrue,
      );
      final session = Session(status: SessionStatus.signedIn, role: role);
      expect(
        redirectFor(session, Uri.parse('/admin/users')),
        role == UserRole.admin ? null : role.homePath,
      );
    }
  });

  testWidgets('wrong role cannot read admin data', (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      return http.Response('[]', 200);
    });
    await showPage(
      tester,
      const AdminWorkspace(page: 'users'),
      client,
      role: UserRole.jobSeeker,
    );
    expect(find.text('You do not have access to this page.'), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets(
    'models page lists versions and changes the live one only after confirmation',
    (tester) async {
      final calls = <http.Request>[];
      var live = 'v2';
      final client = MockClient((request) async {
        calls.add(request);
        if (request.method == 'POST') {
          final rollback = live == 'v1';
          expectSync(request.url.path, '/admin/models/rollback');
          expectSync(jsonDecode(request.body), {
            'current_version': live,
            'target_version': rollback ? 'v2' : 'v1',
            'reason': 'Reviewed the recorded metrics.',
          });
          live = rollback ? 'v2' : 'v1';
        } else {
          expectSync(request.url.path, '/admin/models');
        }
        return http.Response(
          jsonEncode({
            'deployed': live,
            'rollback_to': live == 'v2' ? 'v1' : 'v2',
            'versions': [
              {
                'version': 'v1',
                'status': live == 'v1' ? 'deployed' : 'previous',
                'algorithm': 'Random Forest',
                'metrics': {'f1_macro': 0.66},
              },
              {
                'version': 'v2',
                'status': live == 'v2' ? 'deployed' : 'previous',
                'algorithm': 'Linear SVM',
                'metrics': {'f1_macro': 0.71},
              },
            ],
          }),
          200,
        );
      });
      await showPage(
        tester,
        const AdminWorkspace(page: 'models'),
        client,
        desktopLayout: true,
      );
      final rollBack = find.text('Roll back');
      expect(find.text('v2'), findsNWidgets(2));
      expect(find.text('F1: 71.0%'), findsOneWidget);
      expect(rollBack, findsOneWidget);
      expect(find.text('In use'), findsOneWidget);
      await tester.ensureVisible(rollBack);
      await tester.tap(rollBack);
      await tester.pumpAndSettle();
      expect(find.text('Current version'), findsOneWidget);
      expect(find.text('Target version'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls.where((request) => request.method != 'GET'), isEmpty);
      await tester.ensureVisible(rollBack);
      await tester.tap(rollBack);
      await tester.pumpAndSettle();
      for (final reason in ['', 'short']) {
        await tester.enterText(find.byType(TextFormField), reason);
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(find.text('Enter at least 10 characters.'), findsOneWidget);
        expect(calls.where((request) => request.method == 'POST'), isEmpty);
      }
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'Reviewed the recorded metrics.',
      );
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(calls.where((request) => request.method == 'POST').length, 1);
      expect(find.text('v1'), findsNWidgets(2));
      await tester.ensureVisible(rollBack);
      await tester.tap(rollBack);
      await tester.pumpAndSettle();
      expect(find.text('Current version'), findsOneWidget);
      expect(find.text('Target version'), findsOneWidget);
      for (final reason in ['', 'short']) {
        await tester.enterText(find.byType(TextFormField), reason);
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(find.text('Enter at least 10 characters.'), findsOneWidget);
        expect(calls.where((request) => request.method == 'POST').length, 1);
      }
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'Reviewed the recorded metrics.',
      );
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(calls.where((request) => request.method == 'POST').length, 2);
      expect(find.text('v2'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('seekers switch application emails off from their settings', (
    tester,
  ) async {
    final writes = <http.Request>[];
    final client = MockClient((request) async {
      if (request.url.path == '/seeker/job-helper') {
        expectSync(request.method, 'GET');
        return http.Response(
          jsonEncode({
            'job_helper': false,
            'helper_drafts': false,
            'digest_email': false,
          }),
          200,
        );
      }
      if (request.url.path == '/account/deletion-request') {
        expectSync(request.method, 'GET');
        return http.Response(jsonEncode({'requested': false}), 200);
      }
      expectSync(request.url.path, '/seeker/emails');
      if (request.method == 'PUT') {
        writes.add(request);
        expect(jsonDecode(request.body), {'enabled': false});
        return http.Response(jsonEncode({'application_emails': false}), 200);
      }
      return http.Response(jsonEncode({'application_emails': true}), 200);
    });
    await showPage(
      tester,
      const AccountControls(page: 'settings'),
      client,
      role: UserRole.jobSeeker,
    );
    expect(find.text('Email me when an application changes'), findsOneWidget);
    final applicationEmails = find.widgetWithText(
      SwitchListTile,
      'Email me when an application changes',
    );
    final helperSwitches = ['job_helper', 'helper_drafts', 'digest_email'];
    expect(find.byType(SwitchListTile), findsNWidgets(4));
    expect(writes, isEmpty);
    expect(tester.widget<SwitchListTile>(applicationEmails).value, isTrue);
    await tester.tap(applicationEmails);
    await tester.pumpAndSettle();
    expect(writes.length, 1);
    expect(tester.widget<SwitchListTile>(applicationEmails).value, isFalse);
    for (final key in helperSwitches) {
      expect(
        tester.widget<SwitchListTile>(find.byKey(ValueKey(key))).value,
        isFalse,
      );
    }
  });

  testWidgets('confirmation cancellation does not mutate selected user', (
    tester,
  ) async {
    final calls = <http.Request>[];
    final client = MockClient((request) async {
      calls.add(request);
      if (request.url.path == '/admin/dashboard') {
        return http.Response(
          '{"users":1,"active_users":1,"recruiters":0,"admins":0}',
          200,
        );
      }
      expectSync(request.url.path, '/admin/users');
      return http.Response(
        jsonEncode([
          {
            'id': 'selected-account',
            'full_name': 'Selected Person',
            'role': 'job_seeker',
            'account_status': 'active',
          },
        ]),
        200,
      );
    });
    await showPage(tester, const AdminWorkspace(page: 'users'), client);
    await tester.tap(find.text('Disable account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Selected: Selected Person'), findsOneWidget);
    expect(find.textContaining('selected-account'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls.where((request) => request.method != 'GET'), isEmpty);
  });

  testWidgets('signed-in users show a table and confirm role changes', (
    tester,
  ) async {
    var writes = 0;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        expectSync(request.url.path, '/admin/users/example-user/change');
        expectSync(jsonDecode(request.body), {
          'action': 'role',
          'role': 'recruiter',
        });
        writes++;
        return http.Response('{}', 200);
      }
      expectSync(request.method, 'GET');
      if (request.url.path == '/admin/dashboard') {
        return http.Response(
          '{"users":72,"active_users":60,"recruiters":12,"admins":2}',
          200,
        );
      }
      expectSync(request.url.path, '/admin/users');
      expectSync(request.url.queryParameters, {'limit': '50', 'offset': '0'});
      return http.Response(
        jsonEncode([
          {
            'id': 'example-user',
            'full_name': 'Example User',
            'role': writes == 0 ? 'job_seeker' : 'recruiter',
            'account_status': 'active',
          },
        ]),
        200,
      );
    });
    addTearDown(client.close);
    await showPage(tester, const AdminWorkspace(page: 'users'), client);
    expect(find.text('User management list'), findsOneWidget);
    expect(find.text('72'), findsOneWidget);
    expect(find.text('Search by name'), findsOneWidget);
    for (final heading in ['Name', 'Role', 'Status', 'Actions']) {
      expect(find.text(heading), findsWidgets);
    }
    expect(find.text('Example User'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Job seeker'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Active'), findsOneWidget);
    expect(find.text('Sample data'), findsNothing);

    for (final button in ['Cancel', 'Confirm']) {
      await tester.tap(find.text('Change role'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make recruiter'));
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmDialog), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.textContaining('Selected: Example User'), findsOneWidget);
      expect(writes, 0);
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }
    expect(writes, 1);
    expect(find.widgetWithText(StatusChip, 'Recruiter'), findsOneWidget);
  });

  testWidgets('admin account actions call the account routes', (tester) async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      final path = request.url.path;
      if (request.method == 'GET' && path == '/admin/admin-accounts') {
        return http.Response(
          jsonEncode([
            {
              'id': 'pending-admin',
              'full_name': 'Pending Person',
              'email': 'pending@example.test',
              'admin_state': 'pending',
              'temp_password_expires_at': '2026-12-19T09:00:00Z',
              'created_by_name': 'Owner',
            },
            {
              'id': 'locked-admin',
              'full_name': 'Locked Person',
              'email': 'locked@example.test',
              'admin_state': 'locked',
              'created_by_name': 'Owner',
            },
            {
              'id': 'super-admin',
              'full_name': 'Owner Person',
              'email': 'owner@example.test',
              'admin_state': 'active',
              'is_super_admin': true,
              'created_by_name': 'Bootstrap',
            },
          ]),
          200,
        );
      }
      if (request.method == 'POST' && path == '/admin/admin-accounts') {
        return http.Response(
          jsonEncode({'id': 'new-admin', 'temporary_password': 'CreatePass123'}),
          200,
        );
      }
      if (request.method == 'POST' &&
          path == '/admin/admin-accounts/pending-admin/reset') {
        return http.Response(
          jsonEncode({'temporary_password': 'ResetPass123'}),
          200,
        );
      }
      if (request.method == 'POST' &&
          path == '/admin/admin-accounts/locked-admin/unlock') {
        return http.Response(
          jsonEncode({'temporary_password': 'UnlockPass123'}),
          200,
        );
      }
      throw StateError('Unexpected request: ${request.method} $path');
    });
    addTearDown(client.close);
    await showPage(
      tester,
      const AdminWorkspace(page: 'admin-accounts'),
      client,
    );

    expect(find.text('Pending Person'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Pending'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Locked'), findsOneWidget);
    expect(find.text('Protected'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add-admin')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('admin-email')),
      'new.admin@example.test',
    );
    await tester.enterText(find.byKey(const Key('admin-name')), 'New Admin');
    await tester.tap(find.byKey(const Key('admin-create')));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /admin/admin-accounts'));
    expect(find.text('CreatePass123'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('admin-reset-pending-admin')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reset password'));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /admin/admin-accounts/pending-admin/reset'));
    expect(find.text('ResetPass123'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('admin-unlock-locked-admin')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /admin/admin-accounts/locked-admin/unlock'));
    expect(find.text('UnlockPass123'), findsOneWidget);
  });

  testWidgets('rule conflict reloads current version', (tester) async {
    var reads = 0;
    Map<String, dynamic>? saved;
    final client = MockClient((request) async {
      if (request.method == 'PUT') {
        saved = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{}', 409);
      }
      reads++;
      return http.Response(
        jsonEncode([
          {
            'id': 'selected rule',
            'version': reads == 1 ? 2 : 3,
            'scope': 'failed',
            'enabled': true,
            'allowed_action_ids': ['create_incident'],
            'expires_at': '2099-01-01T00:00:00Z',
          },
        ]),
        200,
      );
    });
    await showPage(
      tester,
      const AdminWorkspace(page: 'standing-rules'),
      client,
    );
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review change'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Expected version: 2'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(saved?['expected_version'], 2);
    expect(saved?['enabled'], false);
    expect(reads, 2);
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(
      find.textContaining('latest data has been reloaded'),
      findsOneWidget,
    );
  });

  testWidgets(
    'user name search queries the server and stays available after no matches',
    (tester) async {
      final queries = <String?>[];
      final client = MockClient((request) async {
        expectSync(request.method, 'GET');
        if (request.url.path == '/admin/dashboard') {
          return http.Response(
            '{"users":70,"active_users":69,"recruiters":3,"admins":1}',
            200,
          );
        }
        expectSync(request.url.path, '/admin/users');
        final params = request.url.queryParameters;
        expectSync(params['offset'], '0');
        expectSync(params['limit'], '50');
        final query = params['q'];
        queries.add(query);
        return http.Response(
          jsonEncode([
            if (query == 'Rowan %')
              {
                'id': 'rowan',
                'full_name': 'Example Rowan %',
                'role': 'job_seeker',
                'account_status': 'active',
              },
          ]),
          200,
        );
      });
      await showPage(tester, const AdminWorkspace(page: 'users'), client);
      final field = find.byKey(const Key('user-search'));
      await tester.enterText(field, 'Missing');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.textContaining('No accounts match'), findsOneWidget);
      await tester.enterText(field, ' Rowan % ');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(queries, [null, 'Missing', 'Rowan %']);
      expect(find.text('Example Rowan %'), findsOneWidget);
      expect(find.text('70'), findsOneWidget);
    },
  );

  testWidgets('admin accounts keep the 50-row page size and exact range', (
    tester,
  ) async {
    final offsets = <int>[];
    await showPage(
      tester,
      const AdminWorkspace(page: 'users'),
      MockClient((request) async {
        expectSync(request.method, 'GET');
        if (request.url.path == '/admin/dashboard') {
          return http.Response('{"users":51}', 200);
        }
        expectSync(request.url.path, '/admin/users');
        expectSync(request.url.queryParameters['limit'], '50');
        final offset = int.parse(request.url.queryParameters['offset']!);
        expectSync(offset, anyOf(0, 50));
        offsets.add(offset);
        return http.Response(
          jsonEncode([
            for (var n = offset + 1; n <= (offset == 0 ? 50 : 51); n++)
              {
                'id': 'account-$n',
                'full_name': 'Example account $n',
                'role': 'job_seeker',
                'account_status': 'active',
              },
          ]),
          200,
        );
      }),
    );
    expect(offsets, [0, 50]);
    expect(find.text('Showing 1 to 50 of 51'), findsOneWidget);
    expect(find.text('Example account 51'), findsNothing);
    final next = find.widgetWithText(OutlinedButton, 'Next');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Showing 51 to 51 of 51'), findsOneWidget);
    expect(find.text('Example account 51'), findsOneWidget);
    expect(find.text('Example account 50'), findsNothing);
    expect(tester.widget<OutlinedButton>(next).onPressed, isNull);
  });

  testWidgets('service failure offers retry and never shows sample users', (
    tester,
  ) async {
    var reads = 0;
    final client = MockClient((request) async {
      expectSync(request.method, 'GET');
      if (request.url.path == '/admin/dashboard') {
        return http.Response('{}', 200);
      }
      expectSync(request.url.path, '/admin/users');
      reads++;
      return http.Response(reads == 1 ? '{}' : '[]', reads == 1 ? 503 : 200);
    });
    await showPage(tester, const AdminWorkspace(page: 'users'), client);
    expect(find.textContaining('unavailable'), findsOneWidget);
    expect(find.text('Sample data'), findsNothing);
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.textContaining('unavailable'), findsNothing);
    expect(find.text('Sample data'), findsNothing);
    expect(
      find.text('No accounts match. Try a shorter search or another role.'),
      findsOneWidget,
    );
  });

  testWidgets('bug report requires text and uses explicit submit', (
    tester,
  ) async {
    final posts = <http.Request>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') posts.add(request);
      return http.Response(request.method == 'GET' ? '[]' : '{}', 200);
    });
    await showPage(
      tester,
      const AccountControls(page: 'support'),
      client,
      role: UserRole.recruiter,
    );
    await tester.tap(find.text('Send bug report'));
    await tester.pumpAndSettle();
    expect(posts, isEmpty);
    await tester.enterText(
      find.widgetWithText(TextField, 'Problem description'),
      'The page did not load.',
    );
    expect(posts, isEmpty);
    await tester.tap(find.text('Send bug report'));
    await tester.pumpAndSettle();
    expect(posts.single.url.path, '/bug-reports');
    expect(
      jsonDecode(posts.single.body)['description'],
      'The page did not load.',
    );
    expect(jsonDecode(posts.single.body).containsKey('subject'), isFalse);
  });

  testWidgets('recruiter subject is sent when filled and reports are a table', (
    tester,
  ) async {
    final posts = <http.Request>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        posts.add(request);
        return http.Response('{}', 200);
      }
      return http.Response(
        jsonEncode([
          {
            'subject': 'Login problem',
            'description': 'Cannot sign in',
            'created_at': '2026-11-13T15:03:02+08:00',
            'status': 'open',
          },
          {
            'description': 'Page is slow\nafter filtering',
            'created_at': '2026-11-12T10:00:00+08:00',
            'status': 'resolved',
          },
        ]),
        200,
      );
    });
    await showPage(
      tester,
      const AccountControls(page: 'support'),
      client,
      role: UserRole.recruiter,
    );
    expect(find.text('Subject'), findsOneWidget);
    expect(find.text('Login problem'), findsOneWidget);
    expect(find.text('Page is slow'), findsOneWidget);
    expect(find.text('Resolved'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Subject (optional)'),
      'Cannot upload proof',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Problem description'),
      'The upload button does nothing.',
    );
    await tester.tap(find.text('Send bug report'));
    await tester.pumpAndSettle();
    expect(jsonDecode(posts.single.body)['subject'], 'Cannot upload proof');
  });
  testWidgets('forbidden response stays visible without sample data', (
    tester,
  ) async {
    final client = MockClient((request) async => http.Response('{}', 403));
    await showPage(tester, const AdminWorkspace(page: 'users'), client);
    expect(find.textContaining('You do not have access'), findsOneWidget);
    expect(find.text('Sample data'), findsNothing);
  });

  testWidgets('account deletion waits for the selected account confirmation', (
    tester,
  ) async {
    final writes = <http.Request>[];
    var requested = false;
    final client = MockClient((request) async {
      expectSync(request.url.path, '/account/deletion-request');
      if (request.method == 'GET') {
        return http.Response(jsonEncode({'requested': requested}), 200);
      }
      writes.add(request);
      requested = request.method == 'POST';
      return http.Response('{}', 200);
    });
    await showPage(
      tester,
      const AccountControls(page: 'settings'),
      client,
      role: UserRole.recruiter,
    );
    await tester.tap(find.text('Request account deletion'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.textContaining('Selected account:'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Request account deletion'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(writes.single.url.path, '/account/deletion-request');
    expect(writes.single.method, 'POST');
    expect(find.text('Request account deletion'), findsNothing);
    expect(find.text('Cancel deletion request'), findsOneWidget);
    await tester.tap(find.text('Cancel deletion request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(writes.last.method, 'DELETE');
    expect(find.text('Request account deletion'), findsOneWidget);
    expect(find.text('Cancel deletion request'), findsNothing);
  });
  testWidgets('recruiter inbox uses recruiter endpoints', (tester) async {
    final reads = <String>[];
    final client = MockClient((request) async {
      reads.add(request.url.path);
      expectSync(
        request.url.path.startsWith('/recruiter/notifications'),
        isTrue,
      );
      return http.Response(
        jsonEncode([
          {'id': 'notice', 'title': 'Your job was approved'},
        ]),
        200,
      );
    });
    await showPage(
      tester,
      const AccountControls(page: 'notifications'),
      client,
      role: UserRole.recruiter,
    );
    expect(find.text('Account'), findsNothing);
    expect(find.text('Your job was approved'), findsOneWidget);
    await tester.tap(find.text('Mark all as read'));
    await tester.pumpAndSettle();
    expect(reads, contains('/recruiter/notifications/notice/read'));
    expect(reads.any((path) => path.startsWith('/seeker')), isFalse);
  });

  testWidgets('account settings and empty notifications have no kicker', (
    tester,
  ) async {
    await showPage(
      tester,
      const AccountControls(page: 'settings'),
      MockClient((request) async {
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/account/deletion-request');
        return http.Response('{"requested":false}', 200);
      }),
      role: UserRole.recruiter,
    );
    expect(find.text('Account settings'), findsOneWidget);
    expect(find.text('Account'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await showPage(
      tester,
      const AccountControls(page: 'notifications'),
      MockClient((request) async {
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/recruiter/notifications');
        return http.Response('[]', 200);
      }),
      role: UserRole.recruiter,
    );
    expect(find.text('Account'), findsNothing);
    expect(
      find.text('Check back after an application or account update.'),
      findsOneWidget,
    );
  });

  testWidgets('admin selects a trace and sees safe steps', (tester) async {
    final detail = Completer<http.Response>();
    final client = MockClient((request) async {
      if (request.url.path == '/admin/agent-traces') {
        return http.Response(
          jsonEncode([
            {
              'id': 'run',
              'kind': 'recruitment',
              'receipt_marker': 'Prepared automatically',
              'updated_at': '2026-11-27T13:03:00Z',
            },
            {
              'id': 'other-run',
              'kind': 'analysis',
              'status': 'completed',
              'updated_at': '2026-11-26T06:30:00Z',
            },
          ]),
          200,
        );
      }
      expectSync(request.url.path, '/admin/agent-traces/run');
      expectSync(request.method, 'GET');
      return detail.future;
    });
    await showPage(
      tester,
      const OwnerPageTheme(child: AdminWorkspace(page: 'trace')),
      client,
      desktopLayout: true,
      width: 1366,
    );
    final table = tester.widget<DataTable>(find.byType(DataTable));
    expect(table.rows, hasLength(2));
    final dateColumn = table.columns.indexWhere(
      (column) => (column.label as Text).data == 'Last activity',
    );
    for (final (index, row) in table.rows.indexed) {
      final date = row.cells[dateColumn].child as Text;
      expect(date.maxLines, 1);
      expect(date.softWrap, isFalse);
      expect(
        date.data,
        displayDate(['2026-11-27T13:03:00Z', '2026-11-26T06:30:00Z'][index]),
      );
    }
    expect(find.text('Admin'), findsNothing);
    expect(tester.takeException(), isNull);
    final action = find.text('View steps').first;
    expect(tester.getRect(action).right, lessThanOrEqualTo(1366 - 40));
    await tester.tap(action);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Run steps'), findsNothing);
    detail.complete(
      http.Response(
        jsonEncode({
          'steps': [
            {'tool': 'read_resume', 'result': 'Step completed', 'status': 'ok'},
          ],
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Result'), findsOneWidget);
    expect(find.text('Step completed'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Run steps'), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'View steps').first,
          )
          .onPressed,
      isNotNull,
    );
  });

  for (final (page, path, message) in [
    (
      'trace',
      'agent-traces',
      'Refresh after a preparation run starts to see its recorded steps.',
    ),
    (
      'bug-reports',
      'bug-reports',
      'Refresh to check for newly submitted reports.',
    ),
    (
      'standing-rules',
      'standing-rules',
      'Refresh to check whether any rules have been configured.',
    ),
  ]) {
    testWidgets('$page has no kicker and explains what to do when empty', (
      tester,
    ) async {
      await showPage(
        tester,
        AdminWorkspace(page: page),
        MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/$path');
          return http.Response('[]', 200);
        }),
      );
      expect(find.text('Admin'), findsNothing);
      expect(find.text(message), findsOneWidget);
      expect(find.byType(DataTable), findsNothing);
    });
  }

  testWidgets('a bug report row keeps triage behind confirmation', (
    tester,
  ) async {
    final writes = <http.Request>[];
    var status = 'open';
    await showPage(
      tester,
      const OwnerPageTheme(child: AdminWorkspace(page: 'bug-reports')),
      MockClient((request) async {
        if (request.method == 'POST') {
          expectSync(request.url.path, '/admin/bug-reports/example/triage');
          expectSync(jsonDecode(request.body), {
            'status': 'resolved',
            'category': 'frontend',
            'note': 'Verified after refreshing.',
            'confirmed': true,
          });
          writes.add(request);
          status = 'resolved';
          return http.Response('{}', 200);
        }
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/admin/bug-reports');
        return http.Response(
          jsonEncode([
            {
              'id': 'example',
              'description': 'A saved setting did not appear.',
              'status': status,
              'severity': 'low',
            },
          ]),
          200,
        );
      }),
      desktopLayout: true,
      width: 1366,
    );
    expect(find.byType(DataTable), findsNothing);
    expect(find.text('Open (1)'), findsOneWidget);
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(tester.widget<DataTable>(find.byType(DataTable)).rows, hasLength(1));
    await tester.tap(find.text('Kanban board'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start fix'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resolved'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    final confirm = find.widgetWithText(FilledButton, 'Confirm resolve');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fixed and verified in the frontend').last);
    await tester.pumpAndSettle();
    final note = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(note, 'Verified after refreshing.');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    expect(find.text('Resolved (1)'), findsOneWidget);
  });

  testWidgets(
    'rejection trends omit small counts from visible totals and CSV',
    (tester) async {
      String? exported;
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          exported = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await showPage(
        tester,
        const AdminWorkspace(page: 'rejection-trends'),
        MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/rejection-trends');
          return http.Response(
            jsonEncode([
              {'month': '2026-10', 'reason': 'skills', 'count': '12'},
              {'month': '2026-11', 'reason': 'skills', 'count': 'Fewer than 5'},
              {'month': '2026-11', 'reason': 'experience', 'count': '7'},
            ]),
            200,
          );
        }),
      );
      expect(find.text('Fewer than 5'), findsOneWidget);
      expect(find.text('19'), findsOneWidget);
      expect(find.byTooltip('Skills: 12'), findsOneWidget);
      await tester.tap(find.text('Export anonymized CSV'));
      await tester.pumpAndSettle();
      expect(
        exported,
        'Month,Reason,Count\r\n2026-10,Skills,12\r\n2026-11,Experience,7\r\n',
      );
    },
  );

  testWidgets('monthly matrix and aligned KPIs fit at 1366 pixels', (
    tester,
  ) async {
    await showPage(
      tester,
      const AdminWorkspace(page: 'rejection-trends'),
      MockClient((request) async {
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/admin/rejection-trends');
        return http.Response(
          jsonEncode([
            {'month': '2026-11', 'reason': 'skills', 'count': '12'},
          ]),
          200,
        );
      }),
      width: 1366,
      desktopLayout: true,
    );
    final matrix = find.byType(DataTable);
    final viewport = find
        .ancestor(of: matrix, matching: find.byType(SingleChildScrollView))
        .first;
    for (final label in [
      'Month',
      'Skills',
      'Experience',
      'Availability',
      'Role closed',
      'Other candidate',
    ]) {
      final header = find.descendant(of: matrix, matching: find.text(label));
      expect(header, findsOneWidget);
      expect(
        tester.getRect(header).right,
        lessThanOrEqualTo(tester.getRect(viewport).right),
      );
    }
    final cards = [
      for (final label in [
        'Total visible rejections',
        'Top visible reason',
        'Latest month change',
        'Fastest improving issue',
      ])
        tester.getRect(
          find
              .ancestor(of: find.text(label), matching: find.byType(GlassCard))
              .first,
        ),
    ];
    for (final card in cards) {
      expect(card.top, cards.first.top);
      expect(card.height, cards.first.height);
    }
    final values = tester.widgetList<Text>(
      find.text('Needs two months of data'),
    );
    expect(values, hasLength(2));
    expect(values.first.style?.fontSize, values.last.style?.fontSize);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'trend bars grow a month at a time and replay on filter change',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await showTrends(tester);
      expect(barHeight(tester, 'Skills: 12'), 0);
      expect(barHeight(tester, 'Experience: 8'), 0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(barHeight(tester, 'Skills: 12'), closeTo(184 * 12 / 14, .01));
      expect(barHeight(tester, 'Experience: 8'), 0);
      await tester.pumpAndSettle();
      expect(barHeight(tester, 'Skills: 6'), closeTo(184 * 6 / 14, .01));
      expect(barHeight(tester, 'Experience: 8'), closeTo(184 * 8 / 14, .01));

      await tester.tap(find.widgetWithText(FilterChip, 'Experience'));
      await tester.pump();
      expect(barHeight(tester, 'Skills: 12'), 0);
      await tester.pumpAndSettle();
      expect(barHeight(tester, 'Skills: 12'), closeTo(184, .01));
    },
  );

  testWidgets(
    'trend bars keep going on an unrelated rebuild',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await showTrends(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final before = barHeight(tester, 'Skills: 12');
      expect(before, greaterThan(0));
      tester.element(find.byType(AdminWorkspace)).markNeedsBuild();
      await tester.pump();
      expect(barHeight(tester, 'Skills: 12'), before);
      await tester.pumpAndSettle();
      expect(barHeight(tester, 'Skills: 12'), closeTo(184 * 12 / 14, .01));
    },
  );

  testWidgets(
    'trend bars show full heights at once with reduced motion',
    experimentalLeakTesting: _leaks,
    (tester) async {
      await showTrends(tester, still: true);
      expect(barHeight(tester, 'Skills: 12'), closeTo(184 * 12 / 14, .01));
      expect(barHeight(tester, 'Experience: 8'), closeTo(184 * 8 / 14, .01));
      expect(await tester.pumpAndSettle(), lessThan(30));
      // Bars stand on the baseline instead of hanging from the top.
      var checked = 0;
      for (final clip in find.byType(ClipRect).evaluate()) {
        final box = tester.getRect(find.byWidget(clip.widget));
        if (box.height != 184) continue;
        final bars = find.descendant(
          of: find.byWidget(clip.widget),
          matching: find.byType(Tooltip),
        );
        if (bars.evaluate().isEmpty) continue;
        final lowest = bars
            .evaluate()
            .map((e) => tester.getRect(find.byWidget(e.widget)).bottom)
            .reduce((a, b) => a > b ? a : b);
        expect(lowest, closeTo(box.bottom, .5));
        checked++;
      }
      expect(checked, greaterThan(0));
    },
  );

  testWidgets('recruiter cannot open admin traces', (tester) async {
    final client = MockClient(
      (request) async => throw StateError('unexpected request'),
    );
    await showPage(
      tester,
      const AdminWorkspace(page: 'trace'),
      client,
      role: UserRole.recruiter,
    );
    expect(find.text('You do not have access to this page.'), findsOneWidget);
  });

  test('seeker navigation keeps one account group after grow', () {
    final items = navItemsFor(UserRole.jobSeeker);
    final groups = <String>[];
    for (final item in items) {
      if (groups.isEmpty || groups.last != item.group) groups.add(item.group);
    }
    expect(groups, ['Job seeker', 'Grow', 'Account', 'Developer']);
    expect(
      items
          .where((item) => item.group == 'Job seeker')
          .map((item) => item.label),
      [
        'Overview',
        'Resume profile',
        'Resume analysis',
        'Job matches',
        'Applications',
      ],
    );
  });

  testWidgets(
    'model KPI cards filter versions and missing evaluation appears once per version',
    (tester) async {
      await showPage(
        tester,
        const AdminWorkspace(page: 'models'),
        MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/models');
          return http.Response(
            jsonEncode({
              'deployed': 'v2',
              'rollback_to': 'v1',
              'versions': [
                for (final version in ['v1', 'v2'])
                  {
                    'version': version,
                    'algorithm': 'Fictional method $version',
                    'pipeline': 'Resume career categories',
                    'created_at': '2026-11-01',
                    'metrics': {},
                  },
              ],
            }),
            200,
          );
        }),
        desktopLayout: true,
      );
      final table = find.byType(DataTable).first;
      expect(
        find.descendant(of: table, matching: find.text('Not recorded')),
        findsNWidgets(2),
      );
      expect(
        find.text(
          'No datasets recorded. Dataset details appear here when they are recorded in the registry.',
        ),
        findsOneWidget,
      );
      await tester.tap(kpi('Currently in use'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional method v1'), findsNothing);
      expect(find.text('Fictional method v2'), findsOneWidget);
      expect(
        find.descendant(of: table, matching: find.text('Not recorded')),
        findsOneWidget,
      );
      await tester.tap(kpi('Available for deploy or rollback'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional method v1'), findsOneWidget);
      expect(find.text('Fictional method v2'), findsNothing);
      expect(find.text('Roll back'), findsOneWidget);
      await tester.tap(kpi('Live version'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional method v1'), findsOneWidget);
      expect(find.text('Fictional method v2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
