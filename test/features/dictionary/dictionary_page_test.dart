/// Tests for [DictionaryPage]: the shared workflow, the live replacement test
/// field, the empty suggestions state, the CSV review page, and the test IDs
/// the UI tests address the page by.
library;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whispaste/core/navigation/page_state.dart';
import 'package:whispaste/features/settings/search/settings_search_entry.dart';
import 'package:whispaste/features/settings/sections/dictionary_settings_section.dart';
import 'package:whispaste/core/config/settings_provider.dart';
import 'package:whispaste/core/data/database.dart';
import 'package:whispaste/core/l10n/generated/app_localizations.dart';
import 'package:whispaste/core/theme/tokens.dart';
import 'package:whispaste/features/dictionary/correction_learning_log.dart';
import 'package:whispaste/features/dictionary/dictionary_csv_preview_page.dart';
import 'package:whispaste/widgets/section.dart';
import 'package:whispaste/features/dictionary/dictionary_page.dart';
import 'package:whispaste/features/dictionary/widgets/dictionary_terms_list.dart';
import 'package:whispaste/services/dictionary/replacement_csv.dart';
import 'package:whispaste/services/dictionary/replacement_import_plan.dart';
import 'package:whispaste/widgets/wp_search_field.dart';

import '../../fixtures/test_helpers.dart';

class _FakeSettingsNotifier extends SettingsNotifier {
  _FakeSettingsNotifier([AppSettings? settings])
    : _settings = settings ?? AppSettings.defaults;

  final AppSettings _settings;

  @override
  Future<AppSettings> build() async => _settings;
}

late L10n l10n;

void main() {
  setUpAll(() async {
    l10n = await L10n.delegate.load(const Locale('en'));
  });

  Future<void> pumpPage(WidgetTester tester) async {
    final db = HistoryDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(
      makeTestable(
        const DictionaryPage(),
        db: db,
        overrides: [settingsProvider.overrideWith(_FakeSettingsNotifier.new)],
        locale: const Locale('en'),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('DictionaryPage', () {
    testWidgets('is one list of replacements with one search (#1969)', (
      tester,
    ) async {
      await pumpPage(tester);

      // No term section and no replacements heading any more.
      expect(find.text(l10n.dictionaryTabTerms), findsNothing);
      expect(find.text(l10n.dictionaryTabReplacements), findsNothing);
      expect(find.byKey(const ValueKey('dictionary-term-row-0')), findsNothing);
      expect(find.text(l10n.dictionaryTabSuggestions), findsOneWidget);
      expect(find.byType(DictionaryTermsList), findsOneWidget);
      expect(find.byType(WpSearchField), findsOneWidget);
    });

    // Guard for #3313: the ⋯ menu holds actions only. Every action it had
    // stays in it; every switch it had moved to Settings → Text & Einfügen
    // → Wörterbuch, which the last entry opens.
    testWidgets('the menu keeps every action and leads to the switches', (
      tester,
    ) async {
      await pumpPage(tester);

      await tester.tap(find.byKey(const ValueKey('dictionary-more')));
      await tester.pumpAndSettle();
      for (final key in const [
        'dictionary-add-replacement',
        'dictionary-terms-import',
        'dictionary-contacts-import',
        'dictionary-csv-import',
        'replacements-import-folder',
        'replacements-symbol-pack',
        'dictionary-csv-export',
        'dictionary-test-open',
        'dictionary-settings-open',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      for (final key in const [
        'replacements-toggle',
        'replacements-cascade-toggle',
        'dictionary-learning-toggle',
        'dictionary-terms-similarity-toggle',
      ]) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DictionaryPage)),
      );
      await tester.tap(find.byKey(const ValueKey('dictionary-settings-open')));
      await tester.pumpAndSettle();
      expect(container.read(activePageProvider), 'settings');
      expect(
        container.read(settingsScrollTargetProvider),
        kDictionarySettingsFirstRowId,
      );
      // The landing row is one the settings search knows.
      expect(
        kSettingsSearchTable.map((e) => e.rowId),
        contains(kDictionarySettingsFirstRowId),
      );
    });

    testWidgets('test field reports when no replacement applies', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.pumpAndSettle();

      // The try-it dialog opens from the ⋯ menu.
      await tester.tap(find.byKey(const ValueKey('dictionary-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dictionary-test-open')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('dictionary-test-input')),
        'nothing to change here',
      );
      await tester.pump();

      expect(find.textContaining(l10n.dictionaryTestNoChange), findsOneWidget);
    });

    testWidgets('shows the empty suggestions state without candidates', (
      tester,
    ) async {
      await pumpPage(tester);

      await tester.pumpAndSettle();

      expect(find.text(l10n.dictionarySuggestionsEmpty), findsOneWidget);
      expect(
        find.byKey(const ValueKey('dictionary-suggestions-list')),
        findsNothing,
      );
    });

    testWidgets('Escape clears the shared search', (tester) async {
      final db = HistoryDatabase.forTesting(NativeDatabase.memory());
      await tester.runAsync(
        () => db.upsertReplacementWithTriggers(
          id: 'seed',
          triggers: ['seed'],
          replacement: 'seed',
          createdAt: DateTime(2026),
        ),
      );
      await tester.pumpWidget(
        makeTestable(
          const DictionaryPage(),
          db: db,
          overrides: [settingsProvider.overrideWith(_FakeSettingsNotifier.new)],
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      final search = find.descendant(
        of: find.byType(WpSearchField),
        matching: find.byType(TextField),
      );
      await tester.enterText(search, 'zzz-no-match');
      await tester.pumpAndSettle();
      // Precondition: the filter really produced the no-results state, so the
      // Escape below is what clears it and not a list that never filtered.
      expect(
        find.byKey(const ValueKey('replacements-row-seed')),
        findsNothing,
        reason: 'the search must have emptied the list before Escape',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: search, matching: find.byType(EditableText)),
            )
            .controller
            .text,
        isEmpty,
      );
    });
  });

  testWidgets('toolbar reopens a learning log that was collapsed', (
    tester,
  ) async {
    await pumpPage(tester);
    bool? expanded() => tester
        .widget<Semantics>(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.identifier == 'dictionary-learning-log',
          ),
        )
        .properties
        .expanded;
    final open = find.byKey(const ValueKey('dictionary-log-open'));
    final log = find.byType(CorrectionLearningLog);
    final before = tester.element(log);
    await tester.tap(open);
    await tester.pump();
    // #1969: opens in place, animated, not by a remount that pops it open.
    expect(tester.element(log), same(before));
    await tester.pumpAndSettle();
    expect(expanded(), isTrue);
    expect(
      tester.widget<WpSection>(find.byType(WpSection).last).padding.top,
      WpSpacing.xl,
    );
    final heading = find.text(l10n.dictionaryLogTitle).last;
    await tester.ensureVisible(heading);
    await tester.tap(heading);
    await tester.pumpAndSettle();
    expect(expanded(), isFalse);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(expanded(), isTrue);
  });

  group('DictionaryCsvPreviewPage', () {
    testWidgets('lists rows and skipped lines, and imports only on confirm', (
      tester,
    ) async {
      const result = ReplacementCsvParseResult(
        rows: [
          ReplacementCsvRow(triggers: ['mfg'], replacement: 'Manufacturing'),
        ],
        errors: [
          ReplacementCsvError(
            line: 3,
            reason: ReplacementCsvErrorReason.emptyReplacement,
          ),
        ],
      );
      ReplacementImportPlan? confirmed;
      await tester.pumpWidget(
        makeTestable(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                confirmed = await Navigator.of(context)
                    .push<ReplacementImportPlan>(
                      MaterialPageRoute(
                        builder: (_) => const DictionaryCsvPreviewPage(
                          result: result,
                          existing: [],
                        ),
                      ),
                    );
              },
              child: const Text('open'),
            ),
          ),
          locale: const Locale('en'),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('dictionary-csv-preview-row-0')),
        findsOneWidget,
      );
      expect(
        find.text(
          l10n.dictionaryCsvLineError(
            3,
            l10n.dictionaryCsvReasonEmptyReplacement,
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('dictionary-csv-preview-import')),
      );
      await tester.pumpAndSettle();

      expect(confirmed!.writeCount, 1);
      expect(confirmed!.inserts.single.replacement, 'Manufacturing');
    });
  });
}
