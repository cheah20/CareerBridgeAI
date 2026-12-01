import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/seeker/helper_drafts_card.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('stale copy names both sources and missing skills stay honest', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          helperDraftsProvider.overrideWith(
            (ref) async => [
              {
                'id': 'draft',
                'job_title': 'Analyst',
                'marker': 'Prepared automatically',
                'state': 'stale',
                'draft': 'I have not yet shown Python in my resume.',
                'claims': [
                  {
                    'skill': 'SQL',
                    'evidence': 'listed',
                    'source': 'your resume analysis',
                  },
                ],
                'missing_skills': ['Python'],
              },
            ],
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: const [GlassTokens.paper]),
          home: Scaffold(
            body: SingleChildScrollView(child: HelperDraftsCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Your profile or the job changed after this draft was written. Check it before you use it.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('These skills are not claimed as experience: Python'),
      findsOneWidget,
    );
    expect(find.textContaining('leaves it out'), findsNothing);
    expect(find.text('Copy draft'), findsOneWidget);
  });
}
