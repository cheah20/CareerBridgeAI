import 'dart:convert';

import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/features/admin/job_helper_settings.dart';
import 'package:careerbridge_ai/features/jobs/jobs_api.dart';
import 'package:careerbridge_ai/features/seeker/seeker_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Future<void> mount(
    WidgetTester tester,
    Future<http.Response> Function(http.Request) respond,
  ) async {
    final api = SeekerApi(
      MockClient(respond),
      () => const String.fromEnvironment('TEST_ACCESS_TOKEN'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [jobsApiProvider.overrideWithValue(JobsApi(api))],
        child: MaterialApp(
          theme: buildAppTheme(GlassTokens.paper),
          home: const Scaffold(body: JobHelperSettings()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final defaults = {
    'job_helper': false,
    'helper_drafts': false,
    'digest_email': false,
  };

  testWidgets('starts off and saves each explicit switch change', (
    tester,
  ) async {
    var stored = {...defaults};
    final writes = <Map<String, dynamic>>[];
    await mount(tester, (request) async {
      expectSync(request.url.path, '/seeker/job-helper');
      if (request.method == 'PUT') {
        stored = Map<String, bool>.from(jsonDecode(request.body) as Map);
        writes.add({...stored});
      }
      return http.Response(jsonEncode(stored), 200);
    });
    expect(
      tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .every((s) => !s.value),
      isTrue,
    );
    expect(writes, isEmpty);
    for (final key in defaults.keys) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byKey(ValueKey(key))).value,
        isTrue,
      );
    }
    expect(writes.length, 3);
    expect(writes.last.values.every((value) => value == true), isTrue);
  });

  testWidgets('load failure disables switches and retry restores them', (
    tester,
  ) async {
    var fail = true;
    await mount(
      tester,
      (_) async => fail
          ? http.Response('{}', 503)
          : http.Response(jsonEncode(defaults), 200),
    );
    expect(
      find.text('Your settings could not be loaded. Please try again.'),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .every((s) => s.onChanged == null),
      isTrue,
    );
    fail = false;
    await tester.tap(find.text('Retry helper settings'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<SwitchListTile>(find.byType(SwitchListTile))
          .every(
            (s) =>
                (s.onChanged == null) ==
                (s.key == const ValueKey('digest_email')),
          ),
      isTrue,
    );
  });

  testWidgets('digest switch explains that it needs Job helper', (
    tester,
  ) async {
    var stored = {...defaults};
    await mount(tester, (request) async {
      expectSync(request.url.path, '/seeker/job-helper');
      if (request.method == 'PUT') {
        final body = jsonDecode(request.body) as Map;
        expectSync(body['job_helper'], isTrue);
        expectSync(body['digest_email'], isFalse);
        stored = Map<String, bool>.from(body);
      } else {
        expectSync(request.method, 'GET');
      }
      return http.Response(jsonEncode(stored), 200);
    });
    final digest = find.byKey(const ValueKey('digest_email'));
    expect(tester.widget<SwitchListTile>(digest).onChanged, isNull);
    expect(find.text('Turn on Job helper to use this.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('job_helper')));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(digest).onChanged, isNotNull);
    expect(find.text('Turn on Job helper to use this.'), findsNothing);
  });

  testWidgets('failed save keeps confirmed settings', (tester) async {
    await mount(
      tester,
      (request) async => request.method == 'PUT'
          ? http.Response('{}', 503)
          : http.Response(jsonEncode(defaults), 200),
    );
    await tester.tap(find.byKey(const ValueKey('job_helper')));
    await tester.pumpAndSettle();
    expect(
      find.text('Your change could not be saved. Please try again.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const ValueKey('job_helper')))
          .value,
      isFalse,
    );
  });
}
