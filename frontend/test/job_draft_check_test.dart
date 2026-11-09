import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/recruiter/job_form_page.dart';
import 'package:careerbridge_ai/features/recruiter/recruiter_sample.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final clean in [false, true]) {
    testWidgets(
      clean
          ? 'a clean draft shows its receipt'
          : 'findings are grouped and explained',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 2200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var calls = 0;
        Map<String, dynamic>? sent;
        final store = RecruiterSample();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: const [GlassTokens.paper]),
            home: Scaffold(
              body: SingleChildScrollView(
                child: JobFormPage(
                  store: store,
                  checkDraft: (draft) async {
                    calls++;
                    sent = draft;
                    return {
                      'findings': clean
                          ? []
                          : [
                              {
                                'level': 'fix',
                                'field': 'description',
                                'text': 'Remove contact details.',
                                'why': 'Apply through CareerBridge.',
                              },
                              {
                                'level': 'look',
                                'field': 'title',
                                'text': 'Use a clear role name.',
                                'why': 'Help applicants understand the work.',
                              },
                            ],
                      'receipt': {
                        'finished_at': '2026-11-09',
                        'next_decision': 'You decide what to change',
                      },
                    };
                  },
                ),
              ),
            ),
          ),
        );
        expect(find.text('No problems found'), findsNothing);
        expect(calls, 0);
        await tester.enterText(
          find.byKey(const Key('job-title')),
          'Data Analyst',
        );
        await tester.tap(find.text('Check this draft'));
        await tester.pumpAndSettle();
        expect(calls, 1);
        expect(sent!['title'], 'Data Analyst');
        expect(
          sent!.keys,
          containsAll([
            'required_skills',
            'closing_date',
            'experience',
            'work_type',
            'education',
            'salary',
          ]),
        );
        expect(
          find.text('Prepared automatically · Job draft check'),
          findsOneWidget,
        );
        expect(
          find.text('No problems found'),
          clean ? findsOneWidget : findsNothing,
        );
        expect(find.text('Please fix'), clean ? findsNothing : findsOneWidget);
        expect(
          find.text('Worth a look'),
          clean ? findsNothing : findsOneWidget,
        );
        await tester.tap(find.text('Why this appeared'));
        await tester.pumpAndSettle();
        expect(find.textContaining('No AI was used'), findsOneWidget);
        await tester.ensureVisible(find.text('Save as draft'));
        await tester.tap(find.text('Save as draft'));
        await tester.pumpAndSettle();
        expect(calls, 2);
        expect(store.jobs.first.title, 'Data Analyst');
        expect(store.jobs.first.status, JobStatus.draft);
        expect(
          find.text('Prepared automatically · Job draft check'),
          findsOneWidget,
        );
        final count = store.jobs.length;
        await tester.tap(find.text('Save as draft'));
        await tester.pumpAndSettle();
        expect(store.jobs.length, count);
        await tester.enterText(
          find.byKey(const Key('job-title')),
          'Senior Data Analyst',
        );
        await tester.pump();
        expect(
          find.text('Prepared automatically · Job draft check'),
          findsNothing,
        );
      },
    );
  }
}
