import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/admin/admin_accounts_page.dart';
import 'package:careerbridge_ai/features/admin/admin_users_page.dart';
import 'package:careerbridge_ai/features/admin/admin_workspace.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Admin extends SessionNotifier {
  @override
  Session build() => Session(
    status: SessionStatus.signedIn,
    role: UserRole.admin,
    superAdmin: true,
  );
}

Future<void> pumpPhone(
  WidgetTester tester,
  Widget page, {
  Object Function(String path)? reply,
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = MockClient(
    (req) async =>
        http.Response(jsonEncode(reply?.call(req.url.path) ?? []), 200),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(_Admin.new),
        seekerApiProvider.overrideWithValue(SeekerApi(client, () => 'token')),
      ],
      child: MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: page,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Offset at(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text));

void main() {
  testWidgets('company tiles are two per row and filters sit under the title', (
    tester,
  ) async {
    await pumpPhone(
      tester,
      const AdminWorkspace(page: 'companies'),
      reply: (_) => [
        {'id': 'a', 'name': 'Acme', 'verification_status': 'pending'},
        {'id': 'b', 'name': 'Birch', 'verification_status': 'verified'},
      ],
    );
    expect(tester.takeException(), isNull);
    expect(at(tester, 'All submissions').dy, at(tester, 'Waiting review').dy);
    expect(
      at(tester, 'Approved').dy,
      greaterThan(at(tester, 'Waiting review').dy),
    );
    expect(at(tester, 'Approved').dy, at(tester, 'Rejected').dy);
    final search = tester.getTopLeft(find.byType(TextField));
    expect(search.dy, greaterThan(at(tester, 'Verification queue').dy));
    expect(tester.getSize(find.byType(TextField)).width, greaterThan(300));
  });

  testWidgets('model registry stacks its title and filters', (tester) async {
    await pumpPhone(
      tester,
      const AdminWorkspace(page: 'models'),
      reply: (_) => {
        'deployed': 'v1',
        'versions': [
          {'version': 'v1', 'algorithm': 'Classifier'},
        ],
      },
    );
    expect(tester.takeException(), isNull);
    final title = at(tester, 'AI Model Version Registry');
    final search = tester.getTopLeft(
      find.widgetWithText(TextField, 'Search versions, methods or datasets'),
    );
    expect(search.dy, greaterThan(title.dy));
    expect(
      at(tester, 'Active in use').dy,
      at(tester, 'Total model versions').dy,
    );
  });

  testWidgets('alerts show two tiles per row and readable alert rows', (
    tester,
  ) async {
    await pumpPhone(
      tester,
      const AdminWorkspace(page: 'monitoring'),
      reply: (path) => path == '/admin/alerts'
          ? [
              {
                'id': 'x',
                'summary': 'Disk full',
                'service': 'Agent runs',
                'severity': 'critical',
                'status': 'open',
                'observed_at': '2026-11-12T15:03:02Z',
              },
            ]
          : {
              'ai_usage': {'available': false},
            },
    );
    expect(tester.takeException(), isNull);
    expect(at(tester, 'All').dy, at(tester, 'Active critical').dy);
    expect(
      at(tester, 'Open or investigating').dy,
      greaterThan(at(tester, 'All').dy),
    );
    expect(
      tester.getSize(find.widgetWithText(TextField, 'Search alerts')).width,
      greaterThan(300),
    );
    expect(tester.getSize(find.text('Disk full')).height, lessThan(30));
    expect(
      at(tester, 'Investigate').dy,
      greaterThan(at(tester, 'Disk full').dy),
    );
  });

  testWidgets('rejection trends stack tiles in pairs and the two cards', (
    tester,
  ) async {
    await pumpPhone(
      tester,
      const AdminWorkspace(page: 'rejection-trends'),
      reply: (_) => [
        {'month': '2026-10', 'reason': 'skills', 'count': '12'},
        {'month': '2026-11', 'reason': 'skills', 'count': '6'},
      ],
    );
    expect(tester.takeException(), isNull);
    expect(
      at(tester, 'Total visible rejections').dy,
      at(tester, 'Top visible reason').dy,
    );
    expect(
      at(tester, 'Latest month change').dy,
      greaterThan(at(tester, 'Top visible reason').dy),
    );
    final share = at(tester, 'Reason share breakdown');
    final matrix = at(tester, 'Monthly count matrix');
    expect(matrix.dy, greaterThan(share.dy));
    expect(matrix.dx, share.dx);
  });

  testWidgets('users list shows each account as a stacked block', (
    tester,
  ) async {
    await pumpPhone(tester, const AdminUsersPage());
    expect(tester.takeException(), isNull);
    expect(find.text('Actions'), findsNothing);
    expect(tester.getSize(find.text('Job seeker').first).height, lessThan(24));
    expect(tester.getSize(find.byType(TextField)).width, greaterThan(300));
    final role = at(tester, 'All roles');
    expect(role.dy, greaterThan(tester.getTopLeft(find.byType(TextField)).dy));
  });

  testWidgets('admin accounts show each account as a stacked block', (
    tester,
  ) async {
    await pumpPhone(tester, const AdminAccountsPage());
    expect(tester.takeException(), isNull);
    expect(find.text('Setup deadline'), findsNothing);
    expect(tester.getSize(find.text('Super admin').first).height, lessThan(24));
    expect(find.text('No admin accounts yet.'), findsNothing);
  });

  testWidgets('review list rows keep their action on screen', (tester) async {
    await pumpPhone(
      tester,
      const OwnerPageTheme(child: AdminWorkspace(page: 'reviews')),
      reply: (path) => path == '/admin/reviews'
          ? {
              'companies': [],
              'jobs': [
                {
                  'id': 'j1',
                  'job_title': 'Data Engineer',
                  'company_name': 'Teratai Insight Sdn Bhd',
                  'status': 'pending_review',
                  'created_at': '2026-12-16T08:00:00Z',
                },
              ],
              'incidents': [],
            }
          : [],
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(DataTable), findsNothing);
    final button = tester.getRect(find.text('Review job'));
    expect(button.right, lessThan(390));
  });
}
