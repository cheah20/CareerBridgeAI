import 'dart:convert';

import 'package:careerbridge_ai/core/widgets/page_parts.dart';
import 'package:careerbridge_ai/features/admin/admin_workspace.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/shell/nav_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'admin_workspace_test.dart' show showPage;

Finder kpi(String hint) =>
    find.ancestor(of: find.text(hint), matching: find.byType(InkWell));

void main() {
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
    'job KPI cards filter rows without changing arrival order or inventing scores',
    (tester) async {
      await showPage(
        tester,
        const AdminWorkspace(page: 'jobs'),
        MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/jobs');
          return http.Response(
            jsonEncode([
              {
                'id': 'first',
                'title': 'First job',
                'company_name': 'Fictional Studio',
                'status': 'published',
                'company_verified': true,
                'check_findings': [],
              },
              {
                'id': 'second',
                'title': 'Second job',
                'company_name': 'Fictional Studio',
                'status': 'pending_review',
                'company_verified': false,
                'check_findings': [
                  {
                    'text': 'Add duties',
                    'why': 'Explain the work',
                    'field': 'description',
                  },
                ],
              },
            ]),
            200,
          );
        }),
        desktopLayout: true,
      );
      expect(
        tester.getTopLeft(find.text('First job')).dy,
        lessThan(tester.getTopLeft(find.text('Second job')).dy),
      );
      await tester.tap(kpi('Checks to review'));
      await tester.pumpAndSettle();
      expect(find.text('First job'), findsNothing);
      expect(find.text('Second job'), findsOneWidget);
      expect(find.text('Viewing'), findsOneWidget);
      await tester.tap(kpi('Click to view all'));
      await tester.pumpAndSettle();
      expect(find.text('First job'), findsOneWidget);
      await tester.tap(kpi('Needs admin action'));
      await tester.pumpAndSettle();
      expect(find.text('First job'), findsNothing);
      expect(find.text('Second job'), findsOneWidget);
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(text.data ?? '', isNot(contains('%')));
      }
      expect(find.text('Unverified company'), findsOneWidget);
      expect(find.text('Description'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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

  testWidgets(
    'shared page header aligns its action with the title and leaves 24 pixels',
    (tester) async {
      await showPage(
        tester,
        Column(
          children: [
            PageHeader(
              kicker: 'Job seeker',
              title: 'Example page',
              trailing: OutlinedButton(
                onPressed: () {},
                child: const Text('Example action'),
              ),
            ),
            const SizedBox(
              key: Key('first-card'),
              height: 80,
              width: double.infinity,
            ),
          ],
        ),
        MockClient((request) async => throw StateError('unexpected request')),
        desktopLayout: true,
      );
      final title = tester.getRect(find.text('Example page'));
      final action = tester.getRect(
        find.widgetWithText(OutlinedButton, 'Example action'),
      );
      expect(title.center.dy, closeTo(action.center.dy, 1));
      expect(
        tester.getTopLeft(find.byKey(const Key('first-card'))).dy -
            [title.bottom, action.bottom].reduce((a, b) => a > b ? a : b),
        closeTo(24, 1),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'company KPI cards filter every status and numbered pages preserve the full totals',
    (tester) async {
      final rows = [
        for (var index = 0; index < 7; index++)
          {
            'id': 'company-$index',
            'name': 'Fictional company $index',
            'registration_no': 'FICT-$index',
            'verification_status': index == 0
                ? 'verified'
                : index == 1
                ? 'rejected'
                : 'pending',
          },
      ];
      await showPage(
        tester,
        const AdminWorkspace(page: 'companies'),
        MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/companies');
          return http.Response(jsonEncode(rows), 200);
        }),
        desktopLayout: true,
      );
      expect(find.text('Fictional company 0'), findsOneWidget);
      expect(find.text('Fictional company 6'), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, '2'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional company 0'), findsNothing);
      expect(find.text('Fictional company 6'), findsOneWidget);
      await tester.tap(kpi('Verified employers'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional company 0'), findsOneWidget);
      expect(find.text('Fictional company 6'), findsNothing);
      await tester.tap(kpi('Failed verification'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional company 1'), findsOneWidget);
      expect(find.text('Fictional company 0'), findsNothing);
      await tester.tap(kpi('Needs admin action'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional company 2'), findsOneWidget);
      expect(find.text('Fictional company 0'), findsNothing);
      expect(find.text('Displaying: Waiting review (5)'), findsOneWidget);
      await tester.tap(kpi('Click to view all'));
      await tester.pumpAndSettle();
      expect(find.text('Displaying: All submissions (7)'), findsOneWidget);
      expect(find.text('Copy reference'), findsNothing);
      expect(find.text('Viewing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('company approval requires the verification checkbox', (
    tester,
  ) async {
    var sent = false;
    await showPage(
      tester,
      const AdminWorkspace(page: 'companies'),
      MockClient((request) async {
        if (request.method == 'POST') {
          expectSync(
            request.url.path,
            '/admin/companies/fictional-company/review',
          );
          expectSync(jsonDecode(request.body), {'decision': 'verified'});
          sent = true;
          return http.Response('{}', 200);
        }
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/admin/companies');
        return http.Response(
          jsonEncode([
            {
              'id': 'fictional-company',
              'name': 'Fictional Studio',
              'registration_no': 'FICT-29',
              'verification_status': sent ? 'verified' : 'pending',
            },
          ]),
          200,
        );
      }),
      desktopLayout: true,
    );
    expect(sent, isFalse);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(sent, isFalse);
    expect(
      find.text('Please confirm that you have reviewed this change.'),
      findsOneWidget,
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(sent, isTrue);
    expect(find.text('Approve'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
