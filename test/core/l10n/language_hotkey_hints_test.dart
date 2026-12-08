import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// #2752: each of the three language shortcuts must say in its own text
/// whether a recording starts.
void main() {
  final de =
      jsonDecode(File('lib/core/l10n/app_de.arb').readAsStringSync())
          as Map<String, dynamic>;
  final en =
      jsonDecode(File('lib/core/l10n/app_en.arb').readAsStringSync())
          as Map<String, dynamic>;

  test('Umschalt-Kürzel sagen „keine Aufnahme“ (de)', () {
    expect(de['settingsLanguageCycleHotkeyHint'], contains('keine Aufnahme'));
    expect(
      de['settingsFavoriteLanguageHotkeysHint'],
      contains('keine Aufnahme'),
    );
    expect(de['shortcutsGroupLanguage'], contains('keine Aufnahme'));
  });

  test('Diktiertasten sagen, dass sofort aufgenommen wird (de)', () {
    expect(de['settingsDictationKeysHint'], contains('Startet sofort'));
  });

  test('switch shortcuts say no recording (en)', () {
    expect(en['settingsLanguageCycleHotkeyHint'], contains('no recording'));
    expect(en['settingsFavoriteLanguageHotkeysHint'], contains('no recording'));
    expect(en['shortcutsGroupLanguage'], contains('no recording'));
  });

  test('dictation keys say recording starts right away (en)', () {
    expect(en['settingsDictationKeysHint'], contains('right away'));
  });
}
