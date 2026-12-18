import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/admin/helper_oversight_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'unknown summary mail count stays visible without a resend action',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            helperOversightProvider.overrideWith(
              (ref) async => {
                'queued': <String, dynamic>{},
                'failed': 0,
                'drafts': 0,
                'digests': 0,
                'unknown_digest_mail': 2,
                'usage': {'available': false},
              },
            ),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [GlassTokens.paper]),
            home: Scaffold(
              body: SingleChildScrollView(child: HelperOversightCard()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unknown mail'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Usage counts are unavailable.'), findsOneWidget);
      expect(find.text('Resend'), findsNothing);
    },
  );
}
