/// The Wörterbuch card of Settings → Text & Einfügen (#3313): the switches
/// that used to be checkable rows of the dictionary's "⋯" menu change the
/// same settings as before.
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whispaste/core/config/settings_enums.dart';
import 'package:whispaste/core/config/settings_provider.dart';
import 'package:whispaste/core/data/database.dart';
import 'package:whispaste/features/settings/sections/dictionary_settings_section.dart';

import '../../../fixtures/test_helpers.dart';

class _FakeSettings extends SettingsNotifier {
  _FakeSettings([AppSettings? initial])
    : _initial = initial ?? AppSettings.defaults;
  final AppSettings _initial;

  @override
  Future<AppSettings> build() async => _initial;

  @override
  Future<void> updateSettings(AppSettings Function(AppSettings) updater) async {
    state = AsyncData(updater(state.value ?? _initial));
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  AppSettings? initial,
}) async {
  final db = HistoryDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.pumpWidget(
    makeTestable(
      const SingleChildScrollView(child: DictionarySettingsSection()),
      locale: const Locale('en'),
      size: const Size(1280, 1400),
      db: db,
      overrides: [settingsProvider.overrideWith(() => _FakeSettings(initial))],
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(DictionarySettingsSection)),
  );
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder, warnIfMissed: false);
  await tester.pumpAndSettle();
}

/// An engine without a prompt channel: only there the strict similarity
/// step runs, so only there its switch shows (as it did in the menu).
AppSettings _withoutPrompt() => AppSettings.defaults.copyWithSections(
  stt: AppSettings.defaults.stt.copyWith(
    provider: SttProviderType.onDevice.value,
    engine: OnDeviceEngine.parakeet.value,
  ),
);

void main() {
  testWidgets('each switch changes the setting it changed in the menu', (
    tester,
  ) async {
    final container = await _pump(tester, initial: _withoutPrompt());
    AppSettings now() => container.read(settingsProvider).requireValue;
    final before = now();

    await _tap(tester, 'dictionary-settings-replacements');
    await _tap(tester, 'dictionary-settings-cascade');
    await _tap(tester, 'dictionary-settings-similarity');
    await _tap(tester, 'dictionary-settings-learning');

    final after = now();
    expect(after.textReplacementsEnabled, !before.textReplacementsEnabled);
    expect(
      after.behavior.replacementsCascade,
      !before.behavior.replacementsCascade,
    );
    expect(
      after.behavior.termSimilarityEnabled,
      !before.behavior.termSimilarityEnabled,
    );
    expect(
      after.behavior.correctionLearningEnabled,
      !before.behavior.correctionLearningEnabled,
    );
  });

  testWidgets('the similarity switch shows only where its step runs', (
    tester,
  ) async {
    await _pump(
      tester,
      initial: AppSettings.defaults.copyWithSections(
        stt: AppSettings.defaults.stt.copyWith(
          provider: SttProviderType.onDevice.value,
          engine: OnDeviceEngine.whisper.value,
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('dictionary-settings-similarity')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('dictionary-settings-replacements')),
      findsOneWidget,
    );
  });
}
