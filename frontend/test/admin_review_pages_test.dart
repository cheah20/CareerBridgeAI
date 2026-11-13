import 'dart:convert';

import 'package:careerbridge_ai/core/widgets/glass.dart';
import 'package:careerbridge_ai/features/admin/admin_workspace.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'admin_workspace_test.dart' show showPage;

void main() {
  testWidgets(
    'job findings require an explicit sort and reset restores arrival',
    (tester) async {
      final client = MockClient((request) async {
        expectSync(request.url.path, '/admin/jobs');
        expectSync(request.url.queryParameters['status'], 'all');
        expectSync(request.method, 'GET');
        return http.Response(
          jsonEncode([
            {
              'id': 'first',
              'published_at': DateTime.now()
                  .subtract(const Duration(days: 2))
                  .toUtc()
                  .toIso8601String(),
              'title': 'First arrival',
              'status': 'pending_review',
              'check_findings': [],
            },
            {
              'id': 'second',
              'title': 'Second arrival',
              'status': 'pending_review',
              'check_findings': [
                {'text': 'Add duties', 'why': 'Describe the work'},
              ],
            },
            {
              'id': 'third',
              'published_at': DateTime.now().toUtc().toIso8601String(),
              'title': 'Third arrival',
              'status': 'published',
              'check_findings': [
                {'text': 'Add skills', 'why': 'Describe skills'},
              ],
            },
          ]),
          200,
        );
      });
      await showPage(tester, const AdminWorkspace(page: 'jobs'), client);
      void ordered(String first, String second) => expect(
        tester.getTopLeft(find.text(first)).dy,
        lessThan(tester.getTopLeft(find.text(second)).dy),
      );
      final approved = find.ancestor(
        of: find.text('Approved today'),
        matching: find.byType(GlassCard),
      );
      expect(
        find.descendant(of: approved, matching: find.text('1')),
        findsOneWidget,
      );
      ordered('First arrival', 'Second arrival');
      expect(find.text('Check findings: 0'), findsOneWidget);
      expect(find.text('Prepared automatically'), findsOneWidget);
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(
          text.data?.toLowerCase() ?? '',
          isNot(
            matches(
              r'risk|probability|confidence|severity|\bsafe\b|verified|rf-fraud',
            ),
          ),
        );
      }
      await tester.tap(find.text('Sort by check findings'));
      await tester.pumpAndSettle();
      ordered('Second arrival', 'Third arrival');
      ordered('Third arrival', 'First arrival');
      await tester.tap(find.text('Reset to arrival order'));
      await tester.pumpAndSettle();
      ordered('First arrival', 'Second arrival');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'company search and tabs preserve totals and rejection needs a note',
    (tester) async {
      final writes = <http.Request>[];
      final client = MockClient((request) async {
        expectSync(request.url.path, startsWith('/admin/companies'));
        if (request.method != 'GET') writes.add(request);
        return http.Response(
          jsonEncode([
            {
              'id': 'waiting',
              'name': 'Waiting company',
              'registration_no': 'REG-ONE',
              'verification_status': 'pending',
            },
            {
              'id': 'rejected',
              'name': 'Rejected company',
              'registration_no': 'REG-TWO',
              'verification_status': 'rejected',
              'rejection_reason': 'Missing page',
            },
          ]),
          200,
        );
      });
      await showPage(tester, const AdminWorkspace(page: 'companies'), client);
      expect(find.text('Rejection reason: Missing page'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'REG-ONE');
      await tester.pumpAndSettle();
      expect(find.text('Waiting company'), findsOneWidget);
      expect(find.text('Rejected company'), findsNothing);
      final requestChanges = find.text('Request company changes');
      await tester.ensureVisible(requestChanges);
      await tester.pumpAndSettle();
      expect(requestChanges.hitTestable(), findsOneWidget);
      await tester.tap(requestChanges);
      await tester.pumpAndSettle();
      expect(find.text('Reason category'), findsOneWidget);
      await tester.tap(find.text('Review decision'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(find.text('Confirm'), findsNothing);
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Rejected'));
      await tester.pumpAndSettle();
      expect(find.text('Rejected company'), findsOneWidget);
      expect(find.text('Waiting company'), findsNothing);
    },
  );

  for (final role in [UserRole.jobSeeker, UserRole.recruiter]) {
    for (final page in ['companies', 'jobs']) {
      testWidgets('$role cannot open $page', (tester) async {
        final client = MockClient(
          (request) async => throw StateError('unexpected request'),
        );
        await showPage(tester, AdminWorkspace(page: page), client, role: role);
        expect(
          find.text('You do not have access to this page.'),
          findsOneWidget,
        );
      });
    }
  }
}
