import 'package:careerbridge_ai/app/theme/app_theme.dart';
import 'package:careerbridge_ai/app/theme/glass_tokens.dart';
import 'package:careerbridge_ai/app/theme/theme_palettes.dart';
import 'package:careerbridge_ai/core/widgets/theme_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStore extends ThemeStore {
  String? value;

  @override
  String? read() => value;

  @override
  void write(String value) => this.value = value;
}

ProviderContainer _container(_MemoryStore store) {
  final container = ProviderContainer(
    overrides: [themeStoreProvider.overrideWithValue(store)],
  );
  addTearDown(container.dispose);
  return container;
}

Future<_MemoryStore> _pumpPicker(WidgetTester tester, Widget child) async {
  final store = _MemoryStore();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [themeStoreProvider.overrideWithValue(store)],
      child: Consumer(
        builder: (context, ref, _) => MaterialApp(
          theme: buildAppTheme(tokensFor(ref.watch(themeChoiceProvider))),
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    ),
  );
  return store;
}

GlassTokens _tokens(WidgetTester tester) =>
    GlassTokens.of(tester.element(find.byType(Scaffold)));

void main() {
  test('saved choice parses, anything odd falls back to oat light', () {
    final lagoon = ThemeChoice.parse('{"id":"lagoon","dark":true}');
    expect((lagoon.id, lagoon.dark), ('lagoon', true));
    for (final raw in [
      null,
      '',
      'not json',
      '{"id":"nope","dark":true}',
      '[1]',
    ]) {
      final choice = ThemeChoice.parse(raw);
      expect((choice.id, choice.dark), ('oat', false), reason: '$raw');
    }
    expect(tokensFor(const ThemeChoice()), same(GlassTokens.paper));
    expect(tokensFor(const ThemeChoice(dark: true)), same(GlassTokens.night));
  });

  test('choice is saved and comes back on the next visit', () {
    final store = _MemoryStore();
    _container(store).read(themeChoiceProvider.notifier)
      ..choose('merlot')
      ..setDark(true);
    expect(store.value, '{"id":"merlot","dark":true}');

    final next = _container(store).read(themeChoiceProvider);
    expect((next.id, next.dark), ('merlot', true));
  });

  test('toggle still flips light and dark and keeps the theme', () {
    final container = _container(
      _MemoryStore()..value = '{"id":"reef","dark":false}',
    );
    final notifier = container.read(themeChoiceProvider.notifier);
    notifier.toggle();
    expect(container.read(themeChoiceProvider).dark, isTrue);
    notifier.toggle();
    final choice = container.read(themeChoiceProvider);
    expect((choice.id, choice.dark), ('reef', false));
  });

  testWidgets('picker lists every theme and recolours the app', (tester) async {
    final store = await _pumpPicker(tester, const ThemePicker());
    for (final palette in themePalettes) {
      expect(find.text(palette.name), findsOneWidget);
    }
    expect(themePalettes, hasLength(9));
    expect(find.bySemanticsLabel('Oatmilk theme, selected'), findsOneWidget);
    expect(_tokens(tester), same(GlassTokens.paper));

    await tester.tap(find.text('Lagoon'));
    await tester.pumpAndSettle();
    expect(_tokens(tester), same(paletteById('lagoon').light));
    expect(find.bySemanticsLabel('Lagoon theme, selected'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(_tokens(tester), same(paletteById('lagoon').dark));
    expect(store.value, '{"id":"lagoon","dark":true}');
  });

  testWidgets('top bar button opens the picker on a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpPicker(tester, const ThemeButton());

    await tester.tap(find.byTooltip('Theme'));
    await tester.pumpAndSettle();
    expect(find.text('Velvet'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Velvet'));
    await tester.pumpAndSettle();
    expect(_tokens(tester), same(paletteById('velvet').light));
  });
}
