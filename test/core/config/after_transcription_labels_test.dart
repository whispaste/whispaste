/// Guard for the names of the after-transcription actions (#3314).
///
/// The maintainer could not tell "Auto-Paste" from "Kopieren & einfügen"
/// (2026-12-07). The names now say what happens to the text and to the
/// clipboard, and every surface reads them from one source,
/// `afterTranscriptionLabels` in `settings_labels.dart`. This test keeps it
/// that way: no other file reads the label keys directly, and every action
/// has a distinct name in every app language.
library;

import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whispaste/core/config/settings_enums.dart';
import 'package:whispaste/core/config/settings_labels.dart';
import 'package:whispaste/core/l10n/generated/app_localizations.dart';
import 'package:whispaste/features/settings/profiles/profile_options.dart';

/// The ARB getters behind the action names. Only the name source may read
/// them; everything else calls `afterTranscriptionLabels` or its wrappers.
final _labelGetter = RegExp(
  r'\.(settingsAfterTranscription(Clipboard|Paste|Both|Nothing)|'
  r'statusBarAfter(Copy|Paste|Both|Nothing|NothingUnsaved)|'
  r'dockOutput(Copy|Paste|Both|Nothing|NothingUnsaved))\b',
);

const _source = 'lib/core/config/settings_labels.dart';

void main() {
  test('only the name source reads the action label keys', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path == _source || path.contains('/l10n/generated/')) continue;
      if (_labelGetter.hasMatch(entity.readAsStringSync())) {
        offenders.add(path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Name the after-transcription actions through '
          'afterTranscriptionLabels ($_source), not through the ARB keys.',
    );
  });

  for (final locale in L10n.supportedLocales) {
    group('${locale.languageCode}:', () {
      final l10n = lookupL10n(locale);

      test('every action has a full, dock and status name', () {
        for (final action in AfterTranscriptionAction.values) {
          final labels = afterTranscriptionLabels(action, l10n);
          expect(labels.full.trim(), isNotEmpty, reason: '$action full');
          expect(labels.dock.trim(), isNotEmpty, reason: '$action dock');
          expect(labels.status.trim(), isNotEmpty, reason: '$action status');
        }
      });

      test('the full names are distinct and none is the feature name', () {
        final full = [
          for (final action in AfterTranscriptionAction.values)
            afterTranscriptionLabels(action, l10n).full,
        ];
        expect(full.toSet(), hasLength(full.length));
        // "Auto-Paste" names the feature and its permission (glossary
        // §2.7), not one of two options that both paste.
        for (final name in full) {
          expect(name.toLowerCase(), isNot(contains('auto-paste')));
        }
      });

      test('the dock names are distinct, with and without saving', () {
        for (final saves in [true, false]) {
          final dock = [
            for (final action in AfterTranscriptionAction.values)
              afterTranscriptionLabels(action, l10n, savesHistory: saves).dock,
          ];
          expect(dock.toSet(), hasLength(dock.length), reason: 'saves $saves');
          final status = [
            for (final action in AfterTranscriptionAction.values)
              afterTranscriptionLabels(
                action,
                l10n,
                savesHistory: saves,
              ).status,
          ];
          expect(status.toSet(), hasLength(status.length));
        }
      });

      // "Nur speichern" only while the text lands in the recordings (#3314).
      test('nothing is named differently when saving is off', () {
        const action = AfterTranscriptionAction.nothing;
        final saved = afterTranscriptionLabels(action, l10n);
        final unsaved = afterTranscriptionLabels(
          action,
          l10n,
          savesHistory: false,
        );
        expect(unsaved.dock, isNot(saved.dock));
        expect(unsaved.status, isNot(saved.status));
        expect(unsaved.full, saved.full);
        for (final other in AfterTranscriptionAction.values) {
          if (other == action) continue;
          expect(
            afterTranscriptionLabels(other, l10n, savesHistory: false),
            afterTranscriptionLabels(other, l10n),
          );
        }
      });

      test('the profile field on keep names the action that applies', () {
        for (final action in AfterTranscriptionAction.values) {
          final keep = profileAfterTranscriptionKeepLabel(
            l10n,
            action,
            autoPasteSupported: true,
          );
          expect(keep, contains(afterTranscriptionLabels(action, l10n).full));
          expect(keep, isNot(l10n.profileFollowSettings));
        }
      });
    });
  }

  test('a build without paste names the clipboard action it falls back to', () {
    final l10n = lookupL10n(const Locale('de'));
    expect(
      profileAfterTranscriptionKeepLabel(
        l10n,
        AfterTranscriptionAction.clipboardAndPaste,
        autoPasteSupported: false,
      ),
      contains(l10n.settingsAfterTranscriptionClipboard),
    );
  });
}
