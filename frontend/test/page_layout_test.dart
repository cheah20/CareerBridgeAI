import 'dart:convert';

import 'package:careerbridge_ai/app/router.dart';
import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/core/widgets/glass.dart';
import 'package:careerbridge_ai/core/widgets/page_parts.dart';
import 'package:careerbridge_ai/core/widgets/record_widgets.dart';
import 'package:careerbridge_ai/features/auth/session.dart';
import 'package:careerbridge_ai/features/recruiter/job_form_page.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:careerbridge_ai/features/shell/nav_items.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'admin_workspace_test.dart' show showPage;
import 'fakes.dart';
import 'helpers.dart';

void main() {
  const desktop = Size(1366, 900);
  const recruiterEmail = 'hr@example.test';
  const seekerEmail = 'seeker@example.test';
  final roles = FakeProfileApi({
    recruiterEmail: 'recruiter',
    seekerEmail: 'job_seeker',
  });

  testWidgets('a selected dropdown value uses the regular body style', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: Scaffold(
          body: DropdownButtonFormField<String>(
            initialValue: 'entry',
            items: const [
              DropdownMenuItem(value: 'entry', child: Text('Entry')),
            ],
            onChanged: (_) {},
          ),
        ),
      ),
    );
    final rendered = find.descendant(
      of: find.text('Entry'),
      matching: find.byType(RichText),
    );
    final style = tester.widget<RichText>(rendered).text.style;
    expect(style?.fontSize, 16);
    expect(style?.fontWeight, FontWeight.w400);
  });

  testWidgets('admin sidebar has one destination for bug reports', (
    tester,
  ) async {
    const adminEmail = 'admin@example.test';
    final container = await pumpApp(
      tester,
      desktop,
      auth: FakeAuthBackend(savedToken: adminEmail),
      profiles: FakeProfileApi({adminEmail: 'admin'}),
    );
    container.read(routerProvider).go('/admin/bug-reports');
    await tester.pumpAndSettle();
    final sidebar = find.byType(ListView);
    final reports = find.descendant(
      of: sidebar,
      matching: find.text('Bug reports'),
    );
    final adminItems = navItemsFor(UserRole.admin);
    expect(
      adminItems
          .where(
            (item) =>
                item.label == 'Bug reports' ||
                item.path == '/admin/bug-reports',
          )
          .map((item) => (item.label, item.path)),
      [('Bug reports', '/admin/bug-reports')],
    );
    expect(
      adminItems.map((item) => item.label),
      isNot(contains('Help and bug reports')),
    );
    await tester.scrollUntilVisible(
      reports,
      240,
      scrollable: find.descendant(
        of: sidebar,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    expect(reports.hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: sidebar, matching: find.text('Help and bug reports')),
      findsNothing,
    );
  });

  testWidgets('stacked cards align with the page header', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(GlassTokens.paper),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                PageHeader(kicker: 'Account', title: 'Settings'),
                Card(child: Text('Email')),
                Card(child: Text('Account')),
              ],
            ),
          ),
        ),
      ),
    );

    final header = tester.getRect(find.byType(PageHeader));
    final surfaces = find.descendant(
      of: find.byType(Card),
      matching: find.byType(Material),
    );
    final first = tester.getRect(surfaces.first);
    final second = tester.getRect(surfaces.last);
    expect(first.left, header.left);
    expect(second.left, header.left);
    expect(second.top - first.bottom, 16);
  });

  testWidgets('signed-in new job route opens the scoped job form', (
    tester,
  ) async {
    const company = 'company-one';
    final client = MockClient((request) async {
      expectSync(request.method, 'GET');
      final profile = {
        'id': company,
        'name': 'Example company',
        'verification_status': 'verified',
      };
      final Object response;
      switch (request.url.path) {
        case '/recruiter/companies':
          response = [profile];
        case '/recruiter/company':
          expectSync(request.url.queryParameters['company_id'], company);
          response = profile;
        case '/recruiter/jobs':
          expectSync(request.url.queryParameters['company_id'], company);
          response = [];
        case '/recruiter/notifications':
          response = [];
        default:
          fail('Unexpected request to ${request.url.path}');
      }
      return http.Response(jsonEncode(response), 200);
    });
    addTearDown(client.close);
    final container = await pumpApp(
      tester,
      desktop,
      auth: FakeAuthBackend(savedToken: recruiterEmail),
      profiles: roles,
      seeker: SeekerApi(client, () => UniqueKey().toString()),
    );
    final overview = tester.widget<PageHeader>(
      find.widgetWithText(PageHeader, 'Hiring at a glance'),
    );
    expect(overview.kicker, isEmpty);
    expect(find.widgetWithText(CardHeader, 'Example company'), findsOneWidget);
    expect(find.widgetWithText(StatusChip, 'Verified'), findsOneWidget);
    container.read(routerProvider).go('/recruiter/jobs/new');
    await tester.pumpAndSettle();
    expect(find.byType(JobFormPage), findsOneWidget);
    expect(find.byKey(const Key('job-title')), findsOneWidget);
    expect(find.text('Save as draft'), findsOneWidget);
    expect(find.text('Sample data'), findsNothing);
    expect(find.text('Applicants', findRichText: true), findsOneWidget);
    expect(
      find.text('Recruiter / Post a job', findRichText: true),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('analysis owns its breadcrumb and sidebar selection', (
    tester,
  ) async {
    final container = await pumpApp(
      tester,
      desktop,
      auth: FakeAuthBackend(savedToken: seekerEmail),
      profiles: roles,
    );
    expect(find.text('Your saved progress'), findsNothing);
    container.read(routerProvider).go('/seeker/analyse');
    await tester.pumpAndSettle();

    expect(
      find.text('Job seeker / Resume analysis', findRichText: true),
      findsOneWidget,
    );
    expect(tester.widget<PageHeader>(find.byType(PageHeader)).kicker, isEmpty);
    final menuLabel = find.descendant(
      of: find.byType(ListView),
      matching: find.text('Resume analysis'),
    );
    expect(tester.widget<Text>(menuLabel).style?.fontWeight, FontWeight.bold);
    final form = tester.getRect(
      find.ancestor(
        of: find.text('New analysis'),
        matching: find.byType(GlassCard),
      ),
    );
    final result = tester.getRect(
      find.ancestor(
        of: find.text('Results appear here after you analyse a resume.'),
        matching: find.byType(GlassCard),
      ),
    );
    expect(form.width, 400);
    expect(result.left, greaterThan(form.right));
    expect(result.top, form.top);
  });

  testWidgets('login describes recruiter review in arrival order', (
    tester,
  ) async {
    final container = await pumpApp(tester, desktop);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsNothing);
    expect(find.textContaining('AI match'), findsNothing);
    expect(
      find.text('Publish jobs and review applicants in arrival order.'),
      findsOneWidget,
    );
  });
  testWidgets('landing and signup show titles without kickers', (tester) async {
    final container = await pumpApp(tester, desktop);
    expect(find.text('Example result'), findsNothing);
    final title = find.text('Junior Web Developer');
    final example = find.widgetWithText(StatusChip, 'Example');
    expect(title, findsOneWidget);
    expect(example, findsOneWidget);
    expect(
      tester.getTopLeft(example).dx,
      greaterThan(tester.getTopRight(title).dx),
    );
    container.read(routerProvider).go('/signup');
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsNothing);
    expect(tester.widget<PageHeader>(find.byType(PageHeader)).kicker, isEmpty);
  });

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
}
