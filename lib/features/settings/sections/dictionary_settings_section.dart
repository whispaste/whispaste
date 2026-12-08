// Wörterbuch settings (#3313): the switches that change how the dictionary
// works during every dictation. They were checkable rows with long hints in
// the dictionary's "⋯" menu; a menu holds actions, so the switches live here,
// in the area "Text & Einfügen", next to the other text steps. The menu keeps
// one entry, "Wörterbuch-Einstellungen…", that jumps to this card.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/settings_provider.dart';
import '../../../core/config/settings_sections.dart';
import '../../../core/l10n/generated/app_localizations.dart';
import '../../../services/dictionary/term_hint_effect.dart';
import '../settings_widgets.dart';
import '../widgets/wp_settings_group.dart';

/// Row the dictionary menu's "Wörterbuch-Einstellungen…" lands on.
const String kDictionarySettingsFirstRowId = 'text-replacements-enabled';

class DictionarySettingsSection extends ConsumerWidget {
  const DictionarySettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = L10n.of(context);
    final settings = ref.watch(settingsProvider).value ?? AppSettings.defaults;
    final behavior = settings.behavior;

    void update(BehaviorSettings Function(BehaviorSettings b) change) => ref
        .read(settingsProvider.notifier)
        .updateSettings(
          (s) => s.copyWithSections(behavior: change(s.behavior)),
        );

    // The strict similarity switch (#147) only where it runs: engines
    // without a prompt channel, where only replacements change the text.
    final similarityApplies =
        termHintEffectFor(
          provider: settings.sttProviderType,
          engine: settings.onDeviceEngine,
        ) ==
        TermHintEffect.replacementOnly;
    final replacementsOn = settings.textReplacementsEnabled;

    return WpSettingsGroup(
      heading: l10n.settingsAreaDictionary,
      children: [
        WpSettingsRow(
          rowId: kDictionarySettingsFirstRowId,
          title: l10n.replacementsToggleLabel,
          switchNamesRow: true,
          trailing: settingsToggle(
            label: l10n.replacementsToggleLabel,
            key: const ValueKey('dictionary-settings-replacements'),
            testId: 'dictionary-settings-replacements',
            value: replacementsOn,
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .updateSettings((s) => s.copyWith(textReplacementsEnabled: v)),
          ),
        ),
        WpSettingsRow(
          rowId: 'text-replacements-cascade',
          title: l10n.replacementsCascadeToggleLabel,
          subtitle: l10n.replacementsCascadeOnHint,
          switchNamesRow: true,
          trailing: settingsToggle(
            label: l10n.replacementsCascadeToggleLabel,
            key: const ValueKey('dictionary-settings-cascade'),
            testId: 'dictionary-settings-cascade',
            value: behavior.replacementsCascade,
            onChanged: (v) => update((b) => b.copyWith(replacementsCascade: v)),
          ),
        ),
        if (similarityApplies)
          WpSettingsRow(
            rowId: 'text-term-similarity',
            title: l10n.dictionaryTermsSimilarityLabel,
            subtitle: l10n.dictionaryTermsSimilarityHint,
            switchNamesRow: true,
            trailing: settingsToggle(
              label: l10n.dictionaryTermsSimilarityLabel,
              key: const ValueKey('dictionary-settings-similarity'),
              testId: 'dictionary-settings-similarity',
              value: behavior.termSimilarityEnabled,
              onChanged: (v) =>
                  update((b) => b.copyWith(termSimilarityEnabled: v)),
            ),
          ),
        WpSettingsRow(
          rowId: 'text-correction-learning',
          title: l10n.correctionLearningToggleLabel,
          subtitle: behavior.correctionLearningEnabled
              ? l10n.correctionLearningToggleEnabled
              : l10n.correctionLearningToggleDisabled,
          switchNamesRow: true,
          trailing: settingsToggle(
            label: l10n.correctionLearningToggleLabel,
            key: const ValueKey('dictionary-settings-learning'),
            testId: 'dictionary-settings-learning',
            value: behavior.correctionLearningEnabled,
            onChanged: (v) =>
                update((b) => b.copyWith(correctionLearningEnabled: v)),
          ),
        ),
      ],
    );
  }
}
