/// Replacement commands and rows, embedded in the shared dictionary page.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/settings_provider.dart';
import '../../core/l10n/generated/app_localizations.dart';
import '../../core/theme/tokens.dart';
import '../../services/replacements/text_replacement_matcher.dart';
import '../../widgets/dialog.dart';
import '../../widgets/searchable_list_page.dart';
import '../../widgets/wp_text_field.dart';
import '../replacements/replacements_page.dart';
import 'dictionary_csv_actions.dart';

class DictionaryReplacementsTab extends ConsumerWidget {
  const DictionaryReplacementsTab({
    super.key,
    this.dictionaryBuilder,
    this.query = '',
  });
  final String query;
  final Widget Function(
    Widget rows,
    List<WpListMenuAction> actions,
    VoidCallback add,
    Widget sortControl,
  )?
  dictionaryBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = L10n.of(context);
    final items =
        ref.watch(replacementsProvider).value ?? const <Replacement>[];
    return ReplacementsPage(
      dictionaryBuilder: dictionaryBuilder,
      query: query,
      // Import group first, then export, then the tool (#3313). The CSV
      // format is described where it matters: in the manual and in the
      // notice when a file does not fit, not in the menu.
      leadingMenuActions: [
        WpListMenuAction(
          itemKey: const ValueKey('dictionary-csv-import'),
          label: dictionaryBuilder == null
              ? l10n.dictionaryCsvImport
              : '${l10n.dictionaryTabReplacements}: ${l10n.dictionaryCsvImport}',
          icon: LucideIcons.fileUp,
          onSelected: () => importReplacementsCsv(context, ref),
        ),
      ],
      trailingMenuActions: [
        WpListMenuAction(
          itemKey: const ValueKey('dictionary-csv-export'),
          label: dictionaryBuilder == null
              ? l10n.dictionaryCsvExport
              : '${l10n.dictionaryTabReplacements}: ${l10n.dictionaryCsvExport}',
          icon: LucideIcons.fileDown,
          dividerBefore: true,
          // A disabled row says why: the empty list is the reason.
          hint: items.isEmpty ? l10n.dictionaryCsvExportEmpty : null,
          enabled: items.isNotEmpty,
          onSelected: () => exportReplacementsCsv(context, items),
        ),
        WpListMenuAction(
          itemKey: const ValueKey('dictionary-test-open'),
          label: l10n.dictionaryTestTitle,
          icon: LucideIcons.flaskConical,
          dividerBefore: true,
          onSelected: () => _openTestDialog(context),
        ),
      ],
    );
  }
}

Future<void> _openTestDialog(BuildContext context) {
  return showWpFormDialog<void>(
    context: context,
    builder: (_, a) => _TestReplacementDialog(animation: a),
  );
}

/// "Try it": a sentence in, the rewrite out, live. It was a card above the
/// list; as a dialog it costs the list nothing while the user adds or finds
/// replacements. Its subtitle is the one line that says what to type.
class _TestReplacementDialog extends ConsumerStatefulWidget {
  const _TestReplacementDialog({required this.animation});

  final Animation<double> animation;

  @override
  ConsumerState<_TestReplacementDialog> createState() =>
      _TestReplacementDialogState();
}

class _TestReplacementDialogState
    extends ConsumerState<_TestReplacementDialog> {
  final _testController = TextEditingController();
  String _testInput = '';

  @override
  void dispose() {
    _testController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final items =
        ref.watch(replacementsProvider).value ?? const <Replacement>[];
    final rules = [
      for (final r in items)
        TextReplacementRule(
          triggers: r.triggers,
          replacement: r.replacement,
          matchMode: r.matchMode,
          fuzzyThreshold: r.fuzzyThreshold,
        ),
    ];
    // Same mode as a real dictation, so the test never promises another
    // result (#1004).
    final cascade =
        ref.watch(
          settingsProvider.select((s) => s.value?.behavior.replacementsCascade),
        ) ??
        true;
    final output = _testInput.trim().isEmpty
        ? ''
        : applyTextReplacements(_testInput, rules, cascade: cascade);
    final theme = Theme.of(context);

    return WpFormDialogShell(
      animation: widget.animation,
      title: l10n.dictionaryTestTitle,
      subtitle: l10n.dictionaryTestInputHint,
      fields: [
        WpTextField(
          key: const ValueKey('dictionary-test-input'),
          controller: _testController,
          variant: WpTextFieldVariant.form,
          semanticsLabel: l10n.dictionaryTestInputLabel,
          onChanged: (v) => setState(() => _testInput = v),
        ),
        if (_testInput.trim().isNotEmpty) ...[
          const SizedBox(height: WpSpacing.xs),
          Text(
            key: const ValueKey('dictionary-test-result'),
            '${l10n.dictionaryTestResultLabel}: '
            '${output == _testInput ? l10n.dictionaryTestNoChange : output}',
            style: theme.textTheme.bodyMedium,
          ),
        ],
        // Says why export is off, as visible text (UIA-DIC-08).
        if (items.isEmpty) ...[
          const SizedBox(height: WpSpacing.xs),
          Text(l10n.dictionaryCsvExportEmpty, style: theme.textTheme.bodySmall),
        ],
      ],
      actions: [
        WpDialogAction(
          label: l10n.actionClose,
          testId: 'dictionary-test-close',
          role: WpDialogActionRole.cancel,
        ),
      ],
    );
  }
}
