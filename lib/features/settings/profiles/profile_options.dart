/// The choices the profile editor offers per field. Each list reads the source
/// the dock and the tray read: the speech-model choices (`sttChoices`), the
/// recognition languages (`whisperLanguages`), the Smart Mode presets
/// (`kTraySmartModePresets`), the after-transcription actions and the
/// microphone devices. The Smart Mode labels come from
/// `smartModePresetDisplayName`, the one name source of Settings, dock and
/// overlay.
library;

import 'package:flutter_localized_locales/flutter_localized_locales.dart';

import '../../../core/config/build_config.dart' show kAutoPasteSupported;
import '../../../core/config/settings_enums.dart' show AfterTranscriptionAction;
import '../../../core/config/settings_labels.dart'
    show afterTranscriptionSettingsLabel;
import '../../../core/text/name_order.dart';
import '../../../core/config/selectable_speech_models.dart';
import '../../../core/config/smart_mode_labels.dart';
import '../../../core/config/stt_choice.dart';
import '../../../core/config/whisper_languages.dart';
import '../../../core/l10n/generated/app_localizations.dart';
import '../../../services/app_commands/tray_choice_commands.dart'
    show kTraySmartModePresets;
import '../../../services/app_profiles/app_profile.dart';
import '../../../services/microphone_selection_service.dart'
    show micDefaultLabel;
import '../../../services/paste/paste_policy.dart'
    show resolveAfterTranscriptionAction;

/// Value of the "Wie in den Einstellungen" entry. It never reaches the stored
/// profile: the editor writes `null` (or [AppProfileSmartMode.standard]).
const kProfileKeepValue = 'keep';

/// One entry of a profile field's dropdown.
typedef ProfileOption = ({String value, String label});

/// [options] behind the leading "Wie in den Einstellungen" entry.
List<ProfileOption> withKeepEntry(
  String keepLabel,
  List<ProfileOption> options,
) => [(value: kProfileKeepValue, label: keepLabel), ...options];

/// [options], plus [stored] when the stored value is no longer offered (a
/// model that was removed, a microphone that is unplugged), so the dropdown
/// still shows the value the profile holds.
List<ProfileOption> withStoredEntry(
  List<ProfileOption> options,
  String? stored,
  String Function(String value) unavailableLabel,
) {
  if (stored == null || options.any((o) => o.value == stored)) return options;
  return [...options, (value: stored, label: unavailableLabel(stored))];
}

/// Speech-model choices a profile can select: the downloaded models and the
/// engines that work now. Choices that still need a download are left out, as
/// in the tray. The stored value is the dock's choice value.
List<ProfileOption> profileSpeechModelOptions({
  required List<SelectableSpeechModel> models,
  required L10n l10n,
}) => [
  for (final choice in sttChoicesFrom(models, l10n))
    (value: choice.value, label: choice.label),
];

/// Recognition languages: auto-detect first, then every catalogue language in
/// the UI language, sorted by name, as the dock lists them.
List<ProfileOption> profileLanguageOptions({
  required L10n l10n,
  required LocaleNames? localeNames,
}) {
  final named = [
    for (final code in whisperLanguages.keys)
      (
        value: code,
        label: localeNames?.nameOf(code) ?? whisperLanguages[code]!,
      ),
  ]..sort((a, b) => compareDisplayNames(a.label, b.label));
  return [(value: 'auto', label: l10n.settingsLanguageAutoDetect), ...named];
}

/// Smart Mode presets, as the dock and the tray name them.
List<ProfileOption> profileSmartModeOptions(L10n l10n) => [
  for (final preset in kTraySmartModePresets)
    (value: preset, label: smartModePresetDisplayName(preset, l10n)),
];

/// After-transcription actions. The paste actions are left out where this
/// build cannot paste (the store sandbox), as in the dock.
List<ProfileOption> profileAfterTranscriptionOptions(
  L10n l10n, {
  bool autoPasteSupported = kAutoPasteSupported,
}) => [
  for (final action in AfterTranscriptionAction.values)
    if (autoPasteSupported ||
        (action != AfterTranscriptionAction.paste &&
            action != AfterTranscriptionAction.clipboardAndPaste))
      (
        value: action.value,
        label: afterTranscriptionSettingsLabel(action, l10n),
      ),
];

/// The explanation under the after-transcription field while it is on "Wie in
/// den Einstellungen": names the action that applies ([current], resolved as
/// the dictation resolves it), because "as in settings" alone does not say
/// whether the text is pasted, copied or both (maintainer 2026-12-07, #3314).
/// Below the field, not inside the option, so the dropdown keeps its width.
String profileAfterTranscriptionKeepLabel(
  L10n l10n,
  AfterTranscriptionAction current, {
  bool autoPasteSupported = kAutoPasteSupported,
}) => l10n.profileFollowSettingsCurrent(
  afterTranscriptionSettingsLabel(
    resolveAfterTranscriptionAction(
      current,
      autoPasteSupported: autoPasteSupported,
    ),
    l10n,
  ),
);

/// Microphones: the system default, then the enumerated devices.
List<ProfileOption> profileMicrophoneOptions({
  required L10n l10n,
  required List<String> devices,
}) => [
  (value: micDefaultLabel, label: l10n.settingsMicSystemDefault),
  for (final device in devices)
    if (device != micDefaultLabel && device.isNotEmpty)
      (value: device, label: device),
];
