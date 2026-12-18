import 'dart:convert';

import 'package:careerbridge_ai/core/widgets/record_widgets.dart';
import 'package:careerbridge_ai/features/admin/admin_workspace.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'admin_workspace_test.dart' show kpi, showPage;

void main() {
  testWidgets('registration number and submitted date fit their cells', (
    tester,
  ) async {
    const registration = 'DEMO-202401-0001';
    final client = MockClient((request) async {
      expectSync(request.method, 'GET');
      expectSync(request.url.path, '/admin/companies');
      expectSync(request.url.queryParameters['status'], 'all');
      return http.Response(
        jsonEncode([
          {
            'id': 'company',
            'name': 'Example Company',
            'registration_no': registration,
            'contact_person': 'Example Contact',
            'created_at': '2026-10-22T00:00:00',
            'verification_status': 'verified',
          },
        ]),
        200,
      );
    });
    addTearDown(client.close);
    await showPage(
      tester,
      const AdminWorkspace(page: 'companies'),
      client,
      desktopLayout: true,
    );
    final label = find.descendant(
      of: find.byType(Chip),
      matching: find.text(registration),
    );
    expect(label, findsOneWidget);
    final text = tester.widget<Text>(label);
    final painter = TextPainter(
      text: TextSpan(
        text: registration,
        style: DefaultTextStyle.of(tester.element(label)).style
            .merge(text.style),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    expect(
      tester.getSize(label).width,
      greaterThanOrEqualTo(painter.width - 0.5),
    );
    painter.dispose();
    expect(find.text('22 Oct 2026, 12:00 am'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'View'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final verified in [false, true]) {
    testWidgets(
      'job approval requires a note for ${verified ? 'findings' : 'an unverified company'}',
      (tester) async {
        var sent = false;
        final client = MockClient((request) async {
          if (request.method == 'POST') {
            expectSync(request.url.path, '/admin/jobs/test-job/review');
            expectSync(jsonDecode(request.body), {
              'decision': 'published',
              'note': 'Checked the job details.',
              'expected_version': 3,
            });
            sent = true;
            return http.Response('{}', 200);
          }
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/jobs');
          return http.Response(
            jsonEncode([
              {
                'id': 'test-job',
                'title': 'Database assistant',
                'company_name': 'Example Studio',
                'company_verified': verified,
                'draft_version': 3,
                'status': sent ? 'published' : 'pending_review',
                'check_findings': verified
                    ? [
                        {'text': 'Add duties', 'why': 'Describe the work'},
                      ]
                    : [],
              },
            ]),
            200,
          );
        });
        await showPage(
          tester,
          const AdminWorkspace(page: 'jobs'),
          client,
          desktopLayout: true,
        );
        await tester.tap(find.text('Approve'));
        await tester.pumpAndSettle();
        for (final note in ['', 'short']) {
          await tester.enterText(find.byType(TextFormField), note);
          await tester.tap(find.text('Confirm'));
          await tester.pumpAndSettle();
          expect(find.text('Enter at least 10 characters.'), findsOneWidget);
          expect(sent, isFalse);
        }
        await tester.enterText(
          find.byType(TextFormField),
          'Checked the job details.',
        );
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
      },
    );
  }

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
        of: find.text('Has check findings'),
        matching: find.byType(Card),
      );
      expect(
        find.descendant(of: approved, matching: find.text('2')),
        findsOneWidget,
      );
      ordered('First arrival', 'Second arrival');
      expect(find.text('No findings'), findsOneWidget);
      expect(
        find.textContaining('Prepared automatically · Zero findings'),
        findsOneWidget,
      );
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(
          text.data?.toLowerCase() ?? '',
          isNot(
            matches(
              r'%|risk|probability|confidence|severity|\bsafe\b|rf-fraud',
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
      final requestChanges = find.text('Reject');
      await tester.ensureVisible(requestChanges);
      await tester.pumpAndSettle();
      expect(requestChanges.hitTestable(), findsOneWidget);
      await tester.tap(requestChanges);
      await tester.pumpAndSettle();
      expect(find.text('Reason category'), findsOneWidget);
      await tester.tap(find.text('Confirm Reject'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(find.text('Confirm'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(
        find.ancestor(
          of: find.text('Failed verification'),
          matching: find.byType(InkWell),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rejected company'), findsOneWidget);
      expect(find.text('Waiting company'), findsNothing);
    },
  );

  for (final page in ['companies', 'jobs']) {
    testWidgets('$page decisions appear only while waiting for review', (
      tester,
    ) async {
      final states = page == 'companies'
          ? ['pending', 're_review', 'verified', 'rejected']
          : ['pending_review', 'published', 'rejected', 'draft', 'closed'];
      final client = MockClient((request) async {
        expectSync(request.method, 'GET');
        expectSync(request.url.path, '/admin/$page');
        return http.Response(
          jsonEncode([
            for (final state in states)
              {
                'id': state,
                'name': 'Company $state',
                'title': 'Job $state',
                'verification_status': state,
                'status': state,
                'check_findings': [],
              },
          ]),
          200,
        );
      });
      await showPage(tester, AdminWorkspace(page: page), client);
      final waiting = page == 'companies' ? 2 : 1;
      expect(
        find.widgetWithText(OutlinedButton, 'Approve'),
        findsNWidgets(waiting),
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Reject'),
        findsNWidgets(waiting),
      );
      final table = tester.widget<DataTable>(find.byType(DataTable));
      for (var index = 0; index < states.length; index++) {
        final actions = find.byWidget(table.rows[index].cells.last.child);
        final decisions = find.descendant(
          of: actions,
          matching: find.widgetWithText(OutlinedButton, 'Approve'),
        );
        expect(decisions, index < waiting ? findsOneWidget : findsNothing);
      }
      // Status chips take colour from the shared map, never the neutral fallback.
      final labels = tester
          .widgetList<StatusChip>(find.byType(StatusChip))
          .map((chip) => chip.label)
          .toSet();
      for (final label in [
        'Rejected',
        page == 'companies' ? 'Verified' : 'Published',
      ]) {
        expect(labels, contains(label));
        expect(StatusChip.colors[label], isNot(equals(StatusChip.neutral)));
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [1280.0, 1440.0]) {
    for (final page in ['companies', 'jobs']) {
      testWidgets('$page actions fit at $width desktop width', (tester) async {
        const finding = 'Add the main duties and a typical working day.';
        const reason = 'The description is too short to explain the work.';
        final client = MockClient((request) async {
          expectSync(request.method, 'GET');
          expectSync(request.url.path, '/admin/$page');
          return http.Response(
            jsonEncode([
              {
                'id': 'fictional-review',
                'name':
                    'Fictional Cloudberry Learning Workshop with a long name',
                'title': 'Fictional Python Workshop with a long role title',
                'company_name': 'Fictional Cloudberry Studio',
                'registration_no': 'FICT-0002',
                'industry': 'Fictional learning tools',
                'location': 'Fictional Cloudberry Quarter',
                'work_mode': 'remote',
                'created_at': '2026-11-13T08:00:00Z',
                'verification_status': 'pending',
                'status': 'pending_review',
                'check_findings': [
                  {'text': finding, 'why': reason},
                ],
              },
            ]),
            200,
          );
        });
        await showPage(
          tester,
          Padding(
            padding: const EdgeInsets.only(left: 280, top: 88, right: 40),
            child: AdminWorkspace(page: page),
          ),
          client,
        );
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
        final approve = find.widgetWithText(OutlinedButton, 'Approve');
        final reject = find.widgetWithText(OutlinedButton, 'Reject');
        await tester.ensureVisible(approve);
        await tester.pumpAndSettle();
        for (final action in [approve, reject]) {
          expect(action.hitTestable(), findsOneWidget);
          final rect = tester.getRect(action);
          expect(rect.left, greaterThanOrEqualTo(280));
          expect(rect.right, lessThanOrEqualTo(width - 40));
          expect(rect.top, greaterThanOrEqualTo(0));
          expect(rect.bottom, lessThanOrEqualTo(800));
        }
        final tableScroll = find.ancestor(
          of: find.byType(DataTable),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is SingleChildScrollView &&
                widget.scrollDirection == Axis.horizontal,
          ),
        );
        expect(tableScroll, findsOneWidget);
        final horizontal = tester.state<ScrollableState>(
          find.descendant(of: tableScroll, matching: find.byType(Scrollable)),
        );
        expect(horizontal.axisDirection, AxisDirection.right);
        expect(horizontal.position.maxScrollExtent, closeTo(0, 0.01));
        expect(find.text('Copy reference'), findsNothing);
        expect(
          find.text('View current records and choose the next action.'),
          findsNothing,
        );
        expect(
          find.text(
            page == 'companies'
                ? "Check each company's details and proof before recruiters can post jobs."
                : 'Read job details and check findings before deciding whether to publish.',
          ),
          findsOneWidget,
        );
        expect(find.byType(ExpansionTile), findsNothing);
        if (page == 'jobs') {
          final tooltip = find.byWidgetPredicate(
            (widget) =>
                widget is Tooltip && widget.message == '$finding\n$reason',
          );
          expect(tooltip, findsOneWidget);
          await tester.ensureVisible(tooltip);
          await tester.longPress(tooltip);
          await tester.pumpAndSettle();
          expect(find.text('$finding\n$reason'), findsOneWidget);
        } else {
          expect(find.text('Fictional learning tools'), findsOneWidget);
          expect(find.text('Fictional Cloudberry Quarter'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('empty company fields are omitted instead of repeated', (
    tester,
  ) async {
    await showPage(
      tester,
      const AdminWorkspace(page: 'companies'),
      MockClient((request) async {
        expectSync(request.url.path, '/admin/companies');
        expectSync(request.method, 'GET');
        return http.Response(
          jsonEncode([
            {
              'id': 'empty',
              'name': 'Fictional empty company',
              'registration_no': 'FICT-0003',
              'industry': ' ',
              'location': null,
              'verification_status': 'pending',
            },
          ]),
          200,
        );
      }),
    );
    expect(find.text('Not provided'), findsNothing);
    expect(find.textContaining('Industry:'), findsNothing);
    expect(find.textContaining('Location:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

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
