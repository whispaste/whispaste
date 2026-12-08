import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:flutter_localized_locales/flutter_localized_locales.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_navigator.dart' show appNavigatorKey;
import 'core/config/settings_enums.dart'
    show OnDeviceEngine, SmartModeProviderType;
import 'core/text/name_order.dart';
import 'core/config/settings_labels.dart';
import 'core/config/smart_mode_labels.dart';
import 'core/config/selectable_speech_models.dart';
import 'core/config/stt_choice.dart';
import 'core/config/whisper_languages.dart';
import 'core/config/settings_provider.dart';
import 'core/config/language_favorites.dart' show maxFavoriteLanguages;
import 'core/config/language_favorites_provider.dart';
import 'core/navigation/page_state.dart';
import 'core/onboarding/onboarding_revision.dart';
import 'core/onboarding/onboarding_surface.dart';
import 'core/l10n/ltr_isolate.dart';
import 'core/l10n/generated/app_localizations.dart';
import 'core/l10n/locale_provider.dart';
import 'core/theme/appearance.dart';
import 'core/theme/theme.dart';
import 'core/theme/colors.dart';
import 'core/theme/generated/wp_tokens.g.dart' show WpShellTokens;
import 'core/theme/tokens.dart';
import 'services/floating_overlay/dictation_notice.dart';
import 'services/floating_overlay/overlay_notice.dart' show OverlayNoticeTone;
import 'services/selection_edit/selection_edit_preview.dart';
import 'services/smart_mode/write/smart_write_preview.dart';
import 'services/smart_mode/write/smart_write_notice.dart';
import 'services/smart_mode/write/smart_write_environment.dart';
import 'services/floating_overlay/hotkey_hint_notices.dart';
import 'services/floating_overlay/pill_hint.dart';
import 'widgets/wp_global_shortcuts.dart';
import 'widgets/app_menu_bar.dart';
import 'widgets/desktop_shortcut_toast.dart';
import 'widgets/model_ram_precheck_dialog.dart';
import 'widgets/wp_notice_bar.dart';
import 'widgets/wp_page_notice.dart';
import 'widgets/title_bar_menu.dart';
import 'services/hotkey_disturbance.dart';
import 'widgets/hotkey_fallback_toast.dart';
import 'widgets/sidebar.dart';
import 'widgets/app_shell.dart';
import 'widgets/focus_first_in.dart';
import 'widgets/page_shell.dart';
import 'widgets/wp_page_header.dart';
import 'widgets/wp_audio_drop_zone.dart';
import 'widgets/recording_dock.dart';
import 'widgets/recording_indicator_bar.dart';
import 'widgets/title_bar.dart';
import 'core/platform/desktop_window_geometry.dart';
import 'core/platform/hang_watchdog.dart';
import 'core/platform/display_bounds.dart';
import 'core/platform/window_position_clamp.dart';
import 'widgets/service_bootstrap.dart';
import 'widgets/recording_behavior.dart';
import 'features/dictionary/auto_terms_sync.dart';
import 'features/history/history_page.dart';
import 'features/overview/overview_customize_menu.dart';
import 'features/overview/overview_page.dart';
import 'features/overview/overview_providers.dart';
import 'features/history/data/history_lock.dart' show historyRevealedProvider;
import 'features/history/data/providers.dart' show groupedHistoryProvider;
import 'features/notes/data/writing_focus.dart';
import 'features/notes/notes_page.dart';
import 'features/settings/search/settings_search_entry.dart'
    show SettingsRowArea, settingsRowAnchorFor;
import 'features/settings/data_export_offer.dart';
import 'features/review/review_ask_dialog.dart';
import 'features/settings/settings_page.dart';
import 'features/smart_mode/smart_mode_page.dart';
import 'features/dictionary/dictionary_page.dart';
import 'features/replacements/replacements_page.dart';
import 'features/snippets/snippets_page.dart';
import 'features/analytics/analytics_page.dart';
import 'features/help/help_page.dart';
import 'features/help/help_shortcuts.dart';
import 'features/search/content_search_dialog.dart';
import 'features/help/manual/manual_chapters.dart'
    show manualHotkeyDisturbedSection;
import 'features/help/manual/user_manual_view.dart'
    show showManualSectionDialog;
import 'services/input_monitoring_offer.dart';
import 'services/short_press_hint.dart';
import 'services/quit_guard.dart';
import 'services/support/support_state.dart';
import 'services/transcription/slice_progress.dart';
import 'features/feedback/feedback_page.dart';
import 'features/first_steps/first_steps_watcher.dart';
import 'features/onboarding/onboarding_overlay.dart';
import 'core/platform/macos_lifecycle_channel.dart';
import 'core/recording/recording_helpers.dart' show doneMessageFor;
import 'core/recording/recording_state.dart';
import 'features/history/widgets/smart_mode_undo_actions.dart';
import 'services/smart_mode/smart_mode_name_change_notice.dart';
import 'services/smart_mode/smart_mode_undo_notice.dart';
import 'services/smart_mode/smart_mode_text_model.dart';
import 'core/data/database.dart';
import 'core/data/database_startup_gate.dart';
import 'core/data/text_writer/text_writer.dart';
import 'core/logging/app_logger.dart';
import 'core/logging/crash_reporter.dart';

import 'package:path_provider/path_provider.dart';

import 'core/config/settings_enums.dart' show AppearanceMode, OnDeviceEngine;
import 'core/config/build_config.dart' show kAutoPasteSupported;
import 'features/onboarding/mic_probe.dart'
    show MicProbeOutcome, OnboardingMicProbe;
import 'services/autostart_service.dart';
import 'services/paste/paste_capability_notifier.dart';
import 'services/paste/paste_policy.dart';
import 'services/paste/paster.dart' show PasteCapabilityStatus;
import 'services/paste/secure_input_monitor.dart';
import 'services/permissions/mic_permission_notifier.dart';
import 'services/permissions/snap_interface_service.dart';
import 'services/model_download_service.dart';
import 'services/power_event_service.dart';
import 'services/permissions/startup_permission_gate.dart';
import 'services/permissions/stale_entry_removal_guide.dart';
import 'services/permissions/tcc_entry_reset_confirm.dart';
import 'services/audio_service.dart' show audioInputDevicesProvider;
import 'services/linux_desktop_shortcut.dart';
import 'services/hotkey_service.dart'
    show
        HotkeyRegistrationStatus,
        activeGlobalHotkey,
        globalHotkeyFallbackActiveProvider,
        quickNoteHotkeyRegistrationStatusProvider,
        snippetPickerHotkeyRegistrationStatusProvider;
import 'services/automation_api/automation_api_controller.dart';
import 'services/microphone_selection_service.dart';
import 'services/settings_autosave_service.dart';
import 'services/settings_portability_service.dart'
    show buildSettingsExportBundle;
import 'services/single_instance_service.dart';
import 'services/language_cycle_service.dart';
import 'services/tray_language_menu.dart' show languageMenuName;
import 'services/quit_deadline.dart';
import 'services/stt/backend_utilization_notifier.dart';
import 'services/stt/memory_pressure_monitor.dart';
import 'services/stt/stt_bundle.dart';
import 'services/stt_parakeet/parakeet_download_service.dart'
    show ParakeetDownloadState, parakeetDownloadProvider;
import 'services/stt_parakeet/parakeet_engine_notifier.dart'
    show ParakeetEngineState, parakeetEngineProvider;
import 'services/telemetry_service.dart';
import 'services/app_profiles/app_profile_choice.dart';
import 'services/app_profiles/app_profile_resolver.dart';
import 'services/tray_host_probe.dart';
import 'services/system_attention_service.dart';
import 'services/window_activation.dart';
import 'services/tray_service.dart';
import 'services/update_service.dart';
import 'services/update_actions.dart';
import 'services/welcome_sound_service.dart' show welcomeSoundProvider;
import 'services/deploy_channel_service.dart';
import 'services/media_pause/media_pause_providers.dart';
import 'widgets/dialog.dart';
import 'widgets/multiline_paste_preview.dart';
import 'features/onboarding/data_key_explanation.dart';
import 'features/onboarding/smart_mode_usage_hint.dart';
import 'features/onboarding/onboarding_close_dialog.dart';
import 'features/onboarding/onboarding_review_hint.dart';
import 'features/startup/history_startup_notice.dart';
import 'widgets/nudge_input_listener.dart';
import 'services/user_models/user_models_provider.dart' show userModelsProvider;

// activePageProvider and settingsScrollTargetProvider are defined in
// lib/core/navigation/page_state.dart (imported above).
// Re-exported below so existing import sites (e.g. tests) that use
// `show activePageProvider` on this file continue to resolve without changes.
export 'core/navigation/page_state.dart'
    show activePageProvider, settingsScrollTargetProvider;

/// Main WhisPaste application widget.
class WhisPasteApp extends ConsumerWidget {
  const WhisPasteApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    // A language picked on the data key start screen is written into the
    // settings as soon as they load after unlocking (#1461).
    ref.listen(settingsProvider, (_, next) {
      final settings = next.value;
      if (settings == null || next.isLoading) return;
      unawaited(
        ref.read(startupLocaleChoiceProvider.notifier).commit(settings),
      );
    });
    // Number formats outside a widget (byte sizes, `formatByteSize`) follow the
    // language the user picked, not the OS one (#1152).
    Intl.defaultLocale = locale.languageCode;
    // Starts the sleep/wake channel handler (ticket, 9.5). Watched without
    // using the value: the provider lives for the whole app session.
    ref.watch(powerEventServiceProvider);
    ref.watch(autoTermsSyncProvider);
    ref.watch(memoryPressureMonitorProvider);
    ref.watch(secureInputLogProvider);
    final appearance = ref.watch(
      settingsProvider.select(
        (s) => s.value?.interface_.appearance ?? AppearanceMode.navy,
      ),
    );
    // WpColors is read statically all over the tree, so the active set is
    // switched here and the shell is rebuilt under a new key (AR-21). While
    // the onboarding surface is on top it switches to the navy stage, so the
    // whole first-run flow and its dialogs share one palette (DESIGN.md,
    // "Onboarding stage"); the user's set comes back when it closes.
    final colors = effectiveColorsFor(
      onboardingStage: ref.watch(onboardingSurfaceActiveProvider),
      mode: appearance,
      platform: MediaQuery.platformBrightnessOf(context),
    );
    WpColors.activate(colors);

    return MaterialApp(
      title: 'WhisPaste',
      navigatorKey: appNavigatorKey,
      debugShowCheckedModeBanner: false,
      // One resolved theme, no `darkTheme:`/`themeMode:` pair: the mode is
      // resolved above because the brand mode is not a brightness.
      theme: wpThemeFor(colors),
      locale: locale,
      localizationsDelegates: const [
        ...L10n.localizationsDelegates,
        LocaleNamesLocalizationsDelegate(),
      ],
      supportedLocales: L10n.supportedLocales,
      // Tracks dialog/route pushes (toasts, review prompt, file pickers) as
      // Sentry breadcrumbs and transactions. Page-level navigation is handled
      // in-shell via activePageProvider and isn't visible to this observer.
      navigatorObservers: [SentryNavigatorObserver()],
      // The macOS menu bar wraps the whole app; other platforms get the child.
      builder: (context, child) =>
          WpAppMenuBarHost(child: child ?? const SizedBox.shrink()),
      home: DatabaseStartupGate(
        child: KeyedSubtree(key: ValueKey(colors), child: const _AppShell()),
      ),
    );
  }
}

/// Navigation items — built from localized strings.
///
/// Public so the screenshot integration test can build an identical sidebar.
///
/// Ordered in two deliberate groups (separated in the sidebar via
/// [wpNavDividerAfterIds]), after the Übersicht entry that starts the list:
///
/// 1. **Recording-cycle tools** — Snippets (insert stored text), Notes
///    (freeform notes, independent of any recording), History (the record of
///    past recording cycles). [overviewBadgeHint] is the sentence of the
///    "new in this version" dot on the Übersicht entry, null without one.
/// 2. **Text and product tools** — Smart Mode (opens its Settings section),
///    Replacements (transform text), Analytics, Help. Settings is not in this
///    list: it is pinned to the bottom of the rail (see [wpSettingsNavItem]).
List<WpNavItem> wpNavItems(L10n l10n, {String? overviewBadgeHint}) => [
  WpNavItem(
    id: 'overview',
    icon: LucideIcons.house,
    label: l10n.navOverview,
    badgeHint: overviewBadgeHint,
  ),
  WpNavItem(
    id: 'snippets',
    icon: LucideIcons.fileText,
    label: l10n.navSnippets,
  ),
  WpNavItem(id: 'notes', icon: LucideIcons.stickyNote, label: l10n.navNotes),
  WpNavItem(id: 'history', icon: LucideIcons.mic, label: l10n.navHistory),
  WpNavItem(
    id: 'smartMode',
    icon: LucideIcons.sparkles,
    label: l10n.navSmartMode,
  ),
  WpNavItem(
    id: 'replacements',
    icon: LucideIcons.bookOpen,
    label: l10n.navReplacements,
  ),
  WpNavItem(
    id: 'analytics',
    icon: LucideIcons.chartNoAxesColumn,
    label: l10n.navAnalytics,
  ),
];

/// The Help entry pinned to the bottom of the rail. Feedback is reached from
/// its page, not from the rail.
WpNavItem wpHelpNavItem(L10n l10n) =>
    WpNavItem(id: 'help', icon: LucideIcons.circleHelp, label: l10n.navHelp);

/// Group break between the recording-cycle tools and the product/meta nav items —
/// single source of truth for every [WpSidebar] call site (app shell,
/// screenshot shells), so grouping stays consistent everywhere.
const Set<String> wpNavDividerAfterIds = {'history', 'replacements'};

/// The sidebar entry a page belongs to. Feedback has no entry of its own and
/// opens from Help, the tray or the menu: it lights up Hilfe, so the user
/// sees where they are and gets back to Help with one click (#1845).
String wpNavActiveId(String pageId) => pageId == 'feedback' ? 'help' : pageId;

/// The Settings entry pinned to the bottom of the rail.
///
/// Same [WpNavItem] type and same renderer as [wpNavItems] — it used to be a
/// hand-copied widget, which is how it acquired an RTL-blind indicator bar and
/// a vertical rhythm 16 px tighter than the items above it. Public so the
/// screenshot shells build the identical rail.
///
/// [badgeHint] carries the attention dot's *reason*, not a flag: pass the
/// sentence a screen reader should read, or null for no dot.
WpNavItem wpSettingsNavItem(L10n l10n, {String? badgeHint}) => WpNavItem(
  id: 'settings',
  icon: LucideIcons.settings,
  label: l10n.navSettings,
  badgeHint: badgeHint,
);

/// Whether the dictation path stays on this machine right now: local STT, ready,
/// idle, and any Smart Mode step that is active also runs locally.
bool _dictationRunsLocally({
  required AppSettings settings,
  required SttServerState sttState,
  required RecordingPhase phase,
}) =>
    settings.sttProviderType.isLocal &&
    sttState == SttServerState.ready &&
    phase == RecordingPhase.idle &&
    (settings.smartMode.standardPreset == 'off' ||
        settings.smartMode.provider == SmartModeProviderType.local.value);

/// Recognition languages for the dock dropdown: names in the UI language,
/// sorted by name, as the Settings page lists them.
List<MapEntry<String, String>> _dockLanguageOptions(BuildContext context) {
  final localeNames = LocaleNames.of(context);
  return whisperLanguages.keys
      .map(
        (code) => MapEntry(
          code,
          localeNames?.nameOf(code) ?? whisperLanguages[code]!,
        ),
      )
      .toList()
    ..sort((a, b) => compareDisplayNames(a.value, b.value));
}

/// The Smart Mode dropdown of the dock: writes the standard preset. Without a
/// usable text model only "Off" can be picked: the menu says why, and its
/// footer leads to where the model is loaded or the key entered (UIA-XP-7-05).
WpDockChoiceSet _dockSmartModeChoices(
  WidgetRef ref,
  AppSettings settings,
  L10n l10n,
) {
  final status = ref.watch(smartModeTextModelStatusProvider);
  final unavailable = smartModeUnavailableReason(status, l10n);
  final fixRow = smartModeFixRowId(status);
  return WpDockChoiceSet(
    id: 'smart-mode',
    menuId: 'smart-mode',
    overline: l10n.navSmartMode,
    icon: LucideIcons.sparkles,
    current: settings.smartMode.standardPreset,
    currentLabel: smartModePresetDisplayName(
      settings.smartMode.standardPreset,
      l10n,
      settings: settings.smartMode,
    ),
    choices: [
      for (final preset in smartModePresetValues(settings.smartMode))
        WpDockChoice(
          value: preset,
          label: smartModePresetDisplayName(
            preset,
            l10n,
            settings: settings.smartMode,
          ),
          unavailableReason: preset == 'off' ? null : unavailable,
        ),
    ],
    onChanged: (preset) => ref
        .read(settingsProvider.notifier)
        .updateSettings(
          (s) => s.copyWithSections(
            smartMode: s.smartMode.copyWith(standardPreset: preset),
          ),
        ),
    searchHint: l10n.dockMenuSearchHint,
    noMatchesLabel: l10n.dockMenuSearchNoMatches,
    footerLabel:
        smartModeFixLabel(status, l10n) ?? l10n.dockMenuSmartModeSettings,
    onFooterTap: () =>
        _openSettingsRow(ref, fixRow ?? 'text-smart-mode-preset'),
    note: l10n.dockMenuAppliesNextRecording,
  );
}

/// The recognition-language dropdown of the dock, or null where the engine
/// cannot pick a language per request (Parakeet), as in Settings.
WpDockChoiceSet? _dockLanguageChoices(
  BuildContext context,
  WidgetRef ref,
  AppSettings settings,
  L10n l10n,
) {
  if (settings.sttProviderType.isLocal &&
      settings.onDeviceEngine == OnDeviceEngine.parakeet) {
    return null;
  }
  return WpDockChoiceSet(
    id: 'language',
    menuId: 'language',
    overline: l10n.settingsLanguage,
    icon: LucideIcons.languages,
    current: settings.sttLanguageCode,
    currentLabel: sttLanguageDockLabel(
      settings,
      l10n,
      nameOf: LocaleNames.of(context)?.nameOf,
    ),
    choices: [
      WpDockChoice(value: 'auto', label: l10n.settingsLanguageAutoDetect),
      for (final entry in _dockLanguageOptions(context))
        WpDockChoice(value: entry.key, label: entry.value),
    ],
    onChanged: (code) => ref
        .read(settingsProvider.notifier)
        .updateSettings((s) => s.copyWith(sttLanguage: code)),
    searchHint: l10n.dockMenuSearchHint,
    noMatchesLabel: l10n.dockMenuSearchNoMatches,
    note: l10n.dockMenuAppliesNextRecording,
    favoriteValues: settings.stt.favoriteLanguages,
    favoritesLabel: l10n.dockMenuFavorites,
    allLabel: l10n.dockMenuAllLanguages,
    leadingValues: const ['auto'],
    pinning: WpDockChoicePinning(
      onToggle: (code) {
        final favorites = ref.read(languageFavoritesProvider.notifier);
        ref.read(languageFavoritesProvider).contains(code)
            ? favorites.unpin(code)
            : favorites.pin(code);
      },
      pinLabel: l10n.settingsLanguageFavoriteAdd,
      unpinLabel: l10n.settingsLanguageFavoriteRemove,
      max: maxFavoriteLanguages,
      limitLabel: l10n.settingsLanguageFavoritesLimit(maxFavoriteLanguages),
    ),
  );
}

/// Applies a speech choice from the dock after the shared RAM precheck. The
/// dock has no widget context, so the question goes through the app navigator.
Future<void> _applySttChoiceFromDock(WidgetRef ref, String value) async {
  final current = ref.read(settingsProvider).value;
  if (current != null &&
      !await confirmSttSettingsRamFromApp(
        settings: applySttChoice(current, value),
      )) {
    return;
  }
  ref
      .read(settingsProvider.notifier)
      .updateSettings((s) => applySttChoice(s, value));
}

/// The speech-recognition dropdown of the dock. Locked while a dictation runs.
WpDockChoiceSet _dockEngineChoices(
  WidgetRef ref,
  AppSettings settings,
  L10n l10n,
  String currentLabel,
) {
  final speechModels = ref.watch(selectableSpeechModelsProvider);
  final missing = ref.watch(missingSelectedSpeechModelProvider);
  return WpDockChoiceSet(
    id: 'engine',
    menuId: 'stt',
    overline: l10n.settingsSttEngine,
    icon: LucideIcons.audioLines,
    current: sttChoiceValue(settings),
    currentLabel: currentLabel,
    choices: [
      for (final choice in sttChoicesFrom(
        speechModels,
        l10n,
        missing: missing,
        own: ref.watch(userModelsProvider.select((s) => s.models)),
      ))
        WpDockChoice(
          value: choice.value,
          label: choice.label,
          group: choice.onDevice
              ? l10n.settingsServiceOnDevicePrivate
              : l10n.dockMenuGroupCloud,
        ),
    ],
    // Only usable models are offered (UIA-DOCK-02); more are downloaded in
    // Settings, which the footer opens.
    onChanged: (value) {
      if (missing != null && value == missing.downloadChoiceValue) {
        unawaited(
          downloadSpeechModel(
            model: missing,
            whisper: ref.read(modelDownloadProvider.notifier),
            parakeet: ref.read(parakeetDownloadProvider.notifier),
          ),
        );
        return;
      }
      unawaited(_applySttChoiceFromDock(ref, value));
    },
    searchHint: l10n.dockMenuSearchHint,
    noMatchesLabel: l10n.dockMenuSearchNoMatches,
    footerLabel: l10n.dockMenuSttModels,
    onFooterTap: () => _openSettingsRow(ref, 'stt-model'),
    lockedWhileBusy: true,
    lockedReason: l10n.dockMenuSttLockedReason,
  );
}

/// The dock chip's download progress: the Whisper download, else the
/// Parakeet bundle's when Parakeet is the engine (UIA-MDL-GATE b).
int? _speechDownloadPercent({
  required ModelDownloadState whisper,
  required ParakeetDownloadState? parakeet,
}) {
  if (whisper.isBusy) return whisper.progressPercent;
  if (parakeet != null && parakeet.isBusy) return parakeet.progressPercent;
  return null;
}

/// Opens the page that holds [rowId], scrolled to it: the dock's footer
/// links. Smart Mode rows live on the Smart Mode page (#891), all others in
/// Settings.
void _openSettingsRow(WidgetRef ref, String rowId) {
  ref.read(settingsScrollTargetProvider.notifier).set(rowId);
  final smartMode =
      settingsRowAnchorFor(rowId)?.area == SettingsRowArea.smartMode;
  ref
      .read(activePageProvider.notifier)
      .setPage(smartMode ? 'smartMode' : 'settings');
}

/// Resolves the page title — checks nav items first, falls back for
/// bottom-pinned pages (e.g. Settings).
String wpPageTitle(String pageId, List<WpNavItem> navItems, L10n l10n) {
  for (final item in navItems) {
    if (item.id == pageId) return item.label;
  }
  if (pageId == 'settings') return l10n.navSettings;
  // Feedback is reached from Help and has no sidebar entry, so its header
  // title is the only place that names it (UIA-SHL-07).
  if (pageId == 'feedback') return l10n.feedbackTitle;
  return '';
}

/// Maps Parakeet's engine-lifecycle state onto the status bar's generic
/// [SttServerState] — both enums share the same four states by name, so this
/// is a presentation-only translation (the status bar doesn't know Parakeet
/// exists).
SttServerState _sttServerStateFor(ParakeetEngineState state) => switch (state) {
  ParakeetEngineState.stopped => SttServerState.stopped,
  ParakeetEngineState.starting => SttServerState.starting,
  ParakeetEngineState.ready => SttServerState.ready,
  ParakeetEngineState.error => SttServerState.error,
};

/// Coarse device kind for the status bar's far-right backend chip —
/// deliberately `'CPU'`/`'GPU'`, never the specific architecture
/// (Metal/CUDA/Vulkan): the user asked for "just CPU or GPU" after finding
/// the specific name (e.g. "Metal") more detail than they wanted there.
/// `null` before any local model has ever loaded (nothing to report yet).
String? _sttBackendKind(WhisperBackend? backend) => switch (backend) {
  null => null,
  WhisperBackend.cpu => 'CPU',
  WhisperBackend.metal || WhisperBackend.cuda || WhisperBackend.vulkan => 'GPU',
};

/// Map page IDs to their widgets.
const wpPageWidgets = <String, Widget>{
  'overview': OverviewPage(),
  'history': HistoryPage(),
  'notes': NotesPage(),
  'settings': SettingsPage(),
  'smartMode': SmartModePage(),
  'replacements': DictionaryPage(),
  'snippets': SnippetsPage(),
  'analytics': AnalyticsPage(),
  'help': HelpPage(),
  'feedback': FeedbackPage(),
};

/// Pure decision for whether the startup permission gate should run,
/// extracted from [_AppShellState._runStartupPermissionGate] so it is
/// unit-testable without the surrounding widget tree.
///
/// The onboarding flow owns both permissions with its own richer UI — the
/// gate only takes over once that surface is not on top, i.e. from the second
/// start on for a first run, and again the moment a review reopened from
/// Settings ends. `settings == null` (not loaded yet) is treated like "not
/// completed", matching the `?? false` fallback this replaces at the call
/// site.
bool shouldRunStartupPermissionGate(
  AppSettings? settings, {
  bool onboardingManuallyOpen = false,
  bool onboardingRevisionRunning = false,
}) => !onboardingSurfaceActive(
  onboardingCompleted: settings?.onboarding.onboardingCompleted ?? false,
  manuallyOpen: onboardingManuallyOpen,
  revisionRunning: onboardingRevisionRunning,
);

/// Pure decision for whether closing the window should hide to tray (`true`)
/// or quit the app (`false`), extracted from
/// [_AppShellState.onWindowClose] so it is unit-testable without the
/// surrounding widget tree / window_manager channel.
///
/// During first-run onboarding, closing the window must always quit — never
/// hide to tray, regardless of the `closeToTray` setting. A half-onboarded
/// background process has no configured hotkey and no discoverable UI; the
/// user's mental model of the X button on the onboarding surface is "abort",
/// not "minimize". `settings == null` (not loaded yet) is treated like
/// "onboarding not completed", so an early close before settings resolve
/// quits rather than risks a stranded background process.
///
/// An onboarding revision run
/// gets the identical treatment even though `onboardingCompleted` is already
/// true for that user: the parent PRD is explicit that closing the window
/// during a run "beendet weiterhin die App und ist kein Ausgang — es
/// stempelt nichts" (still quits the app, is not an exit, stamps nothing) —
/// the visible exit is a separate, dedicated action, not the window chrome.
///
/// Without an initialized tray icon the window is not hidden ([trayReady]
/// false), because nothing would bring it back (UIA-SHL-02).
bool shouldHideToTrayOnClose(
  AppSettings? settings, {
  bool onboardingRevisionRunning = false,
  bool trayReady = true,
}) =>
    (settings?.closeToTray ?? true) &&
    (settings?.onboarding.onboardingCompleted ?? false) &&
    !onboardingRevisionRunning &&
    trayReady;

/// Whether the tray icon can bring a hidden window back. An initialized icon
/// is not enough on Linux: without a status-notifier watcher (GNOME without
/// the AppIndicator extension) it is never shown, so hiding the window would
/// strand the user.
bool trayUsableForClose({
  required bool initialized,
  required bool hostMissing,
}) => initialized && !hostMissing;

/// Root layout: title bar + sidebar + content + status bar.
class _AppShell extends ConsumerStatefulWidget {
  const _AppShell();

  @override
  ConsumerState<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<_AppShell>
    with WindowListener, WidgetsBindingObserver {
  static final _log = AppLogger('AppShell');
  Timer? _windowSaveTimer;
  Timer? _telemetryFlushTimer;
  bool _isMaximized = false;

  /// One focus anchor per page body, so a page opened by shortcut can take
  /// focus without reaching into the page that is fading out (#1845).
  final Map<String, FocusNode> _pageFocusNodes = {};

  FocusNode _pageFocus(String page) => _pageFocusNodes.putIfAbsent(
    page,
    () => FocusNode(debugLabel: 'page-$page', skipTraversal: true),
  );

  /// Opens [page] from a keyboard shortcut and moves focus to its first
  /// control, unless the user already moved focus in the meantime.
  void _openPageByShortcut(String page) {
    final before = FocusManager.instance.primaryFocus;
    ref.read(activePageProvider.notifier).setPage(page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FocusManager.instance.primaryFocus != before) return;
      final anchor = _pageFocusNodes[page];
      if (anchor != null) focusFirstIn(anchor);
    });
  }

  /// Watches the shared capability state so the native "must restart" modal
  /// fires the instant [PasteCapabilityNotifier.needsRestart] becomes true —
  /// even with the window hidden (tray-only), because the widget tree stays
  /// mounted in the background. Closed in [dispose].
  ProviderSubscription<PasteCapabilityState>? _restartWatchSub;

  /// Keeps the history provider chain (`filteredHistoryProvider` →
  /// `groupedHistoryProvider`) recomputing while the Notes page is showing
  /// and History has no listener of its own — otherwise entries saved during
  /// that time (e.g. several quick-note dictations) pile up as unflushed
  /// invalidations, and HistoryPage's first `ref.watch` on remount has to
  /// catch them all up synchronously mid-build, which Riverpod schedules via
  /// a `setState()` on `UncontrolledProviderScope` that Flutter rejects
  /// because that widget isn't part of the in-progress build — crashing (and,
  /// with a debugger attached, freezing) the Notizen→Verlauf switch. Closed
  /// in [dispose].
  ProviderSubscription<Object?>? _historyWarmupSub;

  /// Autosicherung (Ticket 26). Lives here rather than in the settings
  /// section that switches it on, because two of its three triggers — a
  /// replacement, a snippet — happen on pages of their own, and because a
  /// backup must still run with the settings page closed and the window
  /// hidden in the tray. Closed in [dispose].
  SettingsAutosaveScheduler? _autosaveScheduler;
  final List<ProviderSubscription<Object?>> _autosaveSubs = [];

  /// Last exported-content fingerprint (see [autosaveTriggerSignature]).
  /// Compared instead of the raw settings object so the settings that change
  /// constantly on their own — window geometry, and the autosave feature's
  /// own timestamps — cannot schedule a backup.
  String? _autosaveSignature;

  /// One-shot latch per restart episode: keeps a re-derived `needsRestart`
  /// (probes re-run on focus / poll) from re-invoking the modal while one is
  /// already up. Reset when the state leaves the restart-needed condition.
  bool _restartModalActive = false;

  /// Best-effort flush of session-aggregated telemetry. Drains the hot-path
  /// counters into the sender and awaits pending HTTP requests. No-op without
  /// consent/config, and never throws — telemetry must not break the app.
  Future<void> _drainAndFlushTelemetry({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    try {
      final telemetry = ref.read(telemetryProvider);
      await ref
          .read(telemetrySessionAggregatorProvider)
          .drainAndFlush(telemetry)
          .timeout(timeout, onTimeout: () {});
    } catch (e) {
      _log.debug('telemetry flush failed (non-fatal): $e');
    }
  }

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      windowManager.addListener(this);
      windowManager.setPreventClose(true);
      windowManager.isMaximized().then((v) => _isMaximized = v);
      // The fixed onboarding window size never touched the persisted regular
      // geometry (see `_debounceSaveWindowState`) — the moment onboarding
      // completes, that persisted geometry is exactly the pre-onboarding
      // state, and this puts the actual OS window back on it.
      ref.listenManual(settingsProvider, (prev, next) {
        final wasCompleted =
            prev?.value?.onboarding.onboardingCompleted ?? false;
        final settings = next.value;
        if (wasCompleted || settings == null) return;
        if (!settings.onboarding.onboardingCompleted) return;
        unawaited(_restoreRegularWindowGeometry(settings));
      });
      _listenForFirstMainWindow();
    }
    // Aggregated section opens (`nav/open`, fixed page ids only), never a
    // per-hit pageview. Sub-pages outside the main sections are not counted.
    ref.listenManual<String>(activePageProvider, (prev, next) {
      if (prev == next || !kRestorablePageIds.contains(next)) return;
      ref
          .read(telemetrySessionAggregatorProvider)
          .count(category: 'nav', action: 'open', name: next);
    });
    _historyWarmupSub = ref.listenManual(groupedHistoryProvider, (_, _) {});

    // Observe app lifecycle (background/suspend) so session-aggregated
    // telemetry is flushed even when the window-close path is skipped
    // (closeToTray is the default) — this is the flush point that actually
    // fires for most sessions, since hide-to-tray triggers `hidden`/`paused`.
    // The periodic timer below is ONLY a crash safety-net for the process
    // being killed without any lifecycle callback at all (OS force-quit,
    // power loss) — it must stay coarse. A short interval defeats the whole
    // point of session-level aggregation: live Matomo data showed an active
    // session producing a request every one-to-few minutes instead of one
    // batch, because every 60 s bucket got flushed as its own mini-batch.
    WidgetsBinding.instance.addObserver(this);
    _telemetryFlushTimer = Timer.periodic(
      const Duration(minutes: 15),
      (_) => unawaited(
        _drainAndFlushTelemetry(timeout: const Duration(seconds: 3)),
      ),
    );

    // Show one-time migration toast if Go → Flutter migration happened.
    // Force a DB query first to ensure beforeOpen/migrations have completed.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      // A dictation that crashed while it had turned playback down left the
      // old volumes in the duck journal: put them back (#1511).
      unawaited(ref.read(mediaPauseControllerProvider).restoreAfterCrash());

      // Reactively sync crash reporting consent whenever settings change.
      // This replaces the old build()-side-effect approach.
      ref.listenManual(settingsProvider, (_, next) {
        final s = next.value;
        if (s != null) {
          CrashReporter.instance?.consentGranted = s.errorReporting;
        }
      }, fireImmediately: true);

      // Another app holds the configured hotkey and the safe default stands
      // in (XP-5-09). fireImmediately also catches a fallback that happened
      // during start-up, before this frame.
      ref.listenManual<bool>(globalHotkeyFallbackActiveProvider, (
        prev,
        active,
      ) {
        if (!active || prev == true || !mounted) return;
        showHotkeyFallbackToast(context: context, ref: ref);
        notifyHotkeyFallbackIfHidden(ref: ref, l10n: L10n.of(context));
      }, fireImmediately: true);

      // macOS (#831): the in-app twin of the hotkey-disturbance notification.
      ref.listenManual<HotkeyDisturbanceNotice?>(
        hotkeyDisturbanceNoticeProvider,
        (_, notice) {
          if (notice == null || !mounted) return;
          showHotkeyDisturbanceToast(
            context: context,
            l10n: L10n.of(context),
            notice: notice,
            // #1607: the steps open on their own; closing the notice (or
            // following it) acknowledges a slow tap for this app for good.
            onHelp: () {
              if (!mounted) return;
              unawaited(
                showManualSectionDialog(context, manualHotkeyDisturbedSection),
              );
            },
            onAcknowledged: () => unawaited(
              ref.read(hotkeyDisturbanceWatcherProvider)?.acknowledge(notice),
            ),
          );
        },
      );

      _listenForPendingDesktopShortcut();
      _listenTrayHostMissing();
      _listenTextWriter();
      _listenShortPressHint();
      _listenInputMonitoringOffer();
      _listenProfileSwitchFeedback();

      _listenLanguageCycleFeedback();

      // A settings value that could not be stored was rolled back; say so
      // once per failure (UIA-SET-01).
      ref.listenManual<int>(settingsSaveFailuresProvider, (prev, next) {
        if (next <= (prev ?? 0) || !mounted) return;
        showWpAppError(
          context,
          id: 'settings-save-failed',
          message: L10n.of(context).settingsSaveFailed,
        );
      });

      _listenForHotkeyConflicts();
      unawaited(_notifyModelRamAtStartup());
      unawaited(_startHangWatchdog());

      final db = ref.read(historyDatabaseProvider);
      // Ensures Drift's beforeOpen (and _reconcileGoSchema) has run.
      await db.customSelect('SELECT 1').get();
      if (!mounted) return;
      showHistoryStartupProblems(context);
      final count = db.consumeGoMigrationCount();
      if (count != null && count > 0) {
        final l10n = L10n.of(context);
        showWpNotice(
          context,
          WpNotice(
            id: 'migration-complete',
            message: l10n.migrationComplete(count),
            duration: kWpNoticeUndoMinimum,
          ),
        );
      }

      // Show a one-time hint when a user's Groq STT provider was reset
      // to On-Device after the Groq removal in v1.2.13.
      if (db.consumeGroqMigrationFlag()) {
        final l10n = L10n.of(context);
        // Stays until closed: it changed a setting the user chose.
        showWpNotice(
          context,
          WpNotice(id: 'groq-removed', message: l10n.groqRemovedToast),
        );
      }

      unawaited(_runStartupPermissionFlows());
    });

    _setupSettingsAutosave();
    _setupAutomationApiLifecycle();
  }

  /// Starts/stops the local automation API server to match
  /// `settings.automationApi.enabled` — single-instance, same process, tied
  /// to app lifecycle exactly like the autosave scheduler above.
  /// `fireImmediately` also starts it on launch if it was left enabled from
  /// a previous session.
  void _setupAutomationApiLifecycle() {
    ref.listenManual(settingsProvider, (_, next) {
      final settings = next.value;
      if (settings == null) return;
      _log.info(
        'settingsProvider changed: automationApi.enabled='
        '${settings.automationApi.enabled}',
      );
      unawaited(
        ref
            .read(automationApiControllerProvider.notifier)
            .syncWithSettings(settings),
      );
    }, fireImmediately: true);
  }

  /// Arms the Autosicherung triggers (Ticket 26, decisions E11a–E11d).
  ///
  /// Purely event-driven: three listeners, one debounce, no periodic timer
  /// and nothing that runs at startup. The settings listener compares
  /// [autosaveTriggerSignature] rather than the settings object, so only a
  /// change that would alter the backup file counts — which is also what
  /// stops the scheduler's own success timestamp from triggering the next
  /// run.
  void _setupSettingsAutosave() {
    final scheduler = SettingsAutosaveScheduler(
      runner: SettingsAutosaveRunner(
        gather: () async => buildSettingsExportBundle(
          settings: ref.read(settingsProvider).value ?? AppSettings.defaults,
          replacements: ref.read(replacementsProvider).value ?? const [],
          snippets: ref.read(snippetsProvider).value ?? const [],
        ),
      ),
      readConfig: () =>
          (ref.read(settingsProvider).value ?? AppSettings.defaults).autosave,
      writeConfig: (update) => ref
          .read(settingsProvider.notifier)
          .updateSettings(
            (s) => s.copyWithSections(autosave: update(s.autosave)),
          ),
      reportFailure: _reportAutosaveFailure,
    );
    _autosaveScheduler = scheduler;
    _autosaveSignature = switch (ref.read(settingsProvider).value) {
      final settings? => autosaveTriggerSignature(settings),
      null => null,
    };

    final settingsSub = ref.listenManual(settingsProvider, (previous, next) {
      final after = next.value;
      if (after == null) return;
      // A run that worked again clears the failure notice it left behind.
      if (after.autosave.lastError.isEmpty &&
          (previous?.value?.autosave.lastError.isNotEmpty ?? false)) {
        _dismissAutosaveFailure();
      }
      if (autosaveNeedsImmediateRun(
        previous?.value?.autosave,
        after.autosave,
      )) {
        _autosaveSignature = autosaveTriggerSignature(after);
        scheduler.runNow();
        return;
      }
      final signature = autosaveTriggerSignature(after);
      final baseline = _autosaveSignature;
      _autosaveSignature = signature;
      // The first settled value only establishes the baseline. It is the
      // provider hydrating, not something the user did, and must not produce
      // a backup on launch.
      if (previous?.value == null || baseline == null) return;
      if (signature == baseline) return;
      scheduler.scheduleRun();
    });

    // Replacements and snippets carry no comparable fingerprint — their
    // notifiers emit when the list actually changed — so any settled value
    // after a settled value counts. The `AsyncLoading → AsyncData` hydration
    // is filtered out by requiring both sides to hold data.
    final replacementsSub = ref.listenManual(replacementsProvider, (
      previous,
      next,
    ) {
      if (previous?.value == null || next.value == null) return;
      scheduler.scheduleRun();
    });
    final snippetsSub = ref.listenManual(snippetsProvider, (previous, next) {
      if (previous?.value == null || next.value == null) return;
      scheduler.scheduleRun();
    });

    _autosaveSubs.addAll([settingsSub, replacementsSub, snippetsSub]);
  }

  void _dismissAutosaveFailure() =>
      ref.read(wpAppErrorsProvider.notifier).dismiss('autosave-failed');

  /// Decision E11d: every failed run shows a notice that stays, not just a
  /// repeated one. A successful run says nothing at all — the passive status
  /// line in the settings section is where success lives.
  void _reportAutosaveFailure(SettingsAutosaveFailure failure, String? detail) {
    if (!mounted) return;
    final l10n = L10n.of(context);
    showWpAppError(
      context,
      id: 'autosave-failed',
      message: switch (failure) {
        SettingsAutosaveFailure.locationUnavailable =>
          l10n.settingsAutosaveErrorLocation,
        SettingsAutosaveFailure.writeFailed => l10n.settingsAutosaveErrorWrite(
          detail ?? '',
        ),
      },
    );
  }

  /// Strictly ordered startup sequence for everything permission-shaped:
  /// an onboarding revision run starts first — before any of the checks
  /// below read `onboardingRevisionRunning`, so none of them can race a
  /// native dialog onto the onboarding surface — then the first capability
  /// probe hydrates the cross-process recovery state, the
  /// restart watch must be armed before any grant flow can trigger a
  /// restart, and the proactive gate runs last so it reads a settled
  /// capability state.
  Future<void> _runStartupPermissionFlows() async {
    await _maybeStartOnboardingRevisionRun();
    // Each step awaits; the shell can be torn down in between (app quit).
    if (!mounted) return;
    if (ref.read(snapInterfaceServiceProvider).isSnap) {
      await ref.read(snapInterfacesProvider.notifier).refresh();
      if (!mounted) return;
    }
    await _probeAutoPasteCapability();
    if (!mounted) return;
    _setupAutoPasteRestartWatch();
    await _runStartupPermissionGate();
  }

  /// Starts an onboarding revision run the moment settings confirm one is due for this user and
  /// platform. `onboardingRevisionDue` is the same pure trigger function the
  /// grandfathering migration checks at settings-load time
  /// (`onboarding_revision.dart`); this is the other half — turning "due"
  /// into an actual run, once per process, right before anything else that
  /// must stay out of the onboarding surface's way gets a chance to check.
  Future<void> _maybeStartOnboardingRevisionRun() async {
    final onboarding = ref.read(settingsProvider).value?.onboarding;
    if (onboarding == null) return;
    final registry = ref.read(onboardingRevisionRegistryProvider);
    final target = targetOnboardingContentVersion(
      registry,
      currentOnboardingPlatform(),
    );
    if (!onboardingRevisionDue(
      onboardingCompleted: onboarding.onboardingCompleted,
      seenContentVersion: onboarding.onboardingContentVersion,
      targetContentVersion: target,
    )) {
      return;
    }
    await ref.read(onboardingRevisionRunProvider.notifier).start();
  }

  /// Subscribes to the capability notifier and drives the native restart
  /// dialog off [PasteCapabilityNotifier.needsRestart]. Deliberately app-level
  /// (not inside a settings widget) so it works when WhisPaste is backgrounded
  /// with no window open — the whole point of the modal. Suppressed until
  /// onboarding is complete: the onboarding Auto-Paste step surfaces its own
  /// inline restart banner, and a competing OS modal there would be redundant.
  void _setupAutoPasteRestartWatch() {
    if (!Platform.isMacOS || !kAutoPasteSupported) return;
    _restartWatchSub = ref.listenManual(pasteCapabilityNotifierProvider, (
      _,
      _,
    ) {
      final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);
      final needsRestart = notifier.needsRestart;
      if (!needsRestart) {
        _restartModalActive = false;
        return;
      }
      if (_restartModalActive) return;
      final onboarding = ref.read(settingsProvider).value?.onboarding;
      // Single shared guard set (see shouldShowAutoPasteRestartSurface):
      // clipboard-only users must never see any Auto-Paste modal — the
      // permission is meaningless for them, no matter what stale state
      // (restart marker, capability probes) is lying around.
      if (!shouldShowAutoPasteRestartSurface(
        needsRestart: needsRestart,
        onboardingCompleted: onboarding?.onboardingCompleted ?? false,
        onboardingManuallyOpen: ref.read(onboardingManuallyOpenProvider),
        onboardingRevisionRunning: ref.read(onboardingRevisionRunProvider),
        userPastes: _userPastesAfterTranscription(),
      )) {
        return;
      }
      _restartModalActive = true;
      // A grant bound to another signature cannot be fixed by a plain restart
      // — the entry is stale. Guide its removal instead; that guide ends in
      // the one relaunch that does work.
      if (notifier.staleEntrySuspected) {
        unawaited(_guideStaleEntryRemoval());
      } else {
        unawaited(_offerAutoPasteRestart(notifier));
      }
    });
  }

  /// Offers the restart after the user came back from System Settings without
  /// any signal firing. The app cannot see the switch, which may still be off,
  /// so this asks and the user can say no. The marker is set by
  /// [PasteCapabilityNotifier.restartForGrant] on yes only.
  Future<void> _offerAutoPasteRestart(PasteCapabilityNotifier notifier) async {
    if (!mounted) return;
    final l10n = L10n.of(context);
    await MacOSLifecycleChannel.showPermissionGrantAlert(
      id: 'autopaste_restart',
      title: l10n.pasteRestartAlertTitle,
      body: l10n.pasteRestartAlertBody,
      confirmLabel: l10n.pasteRestartAlertConfirm,
      cancelLabel: l10n.permissionAlertLaterButton,
      onDismiss: (confirmed) {
        if (confirmed) unawaited(notifier.restartForGrant());
      },
    );
  }

  /// Guides the removal of a stale Auto-Paste entry and relaunches on
  /// confirm — see `stale_entry_removal_guide.dart`. Native and always on top,
  /// so it reaches the tray-only user too.
  Future<void> _guideStaleEntryRemoval() async {
    if (!mounted) return;
    await runStaleEntryRemovalGuide(
      l10n: L10n.of(context),
      notifier: ref.read(pasteCapabilityNotifierProvider.notifier),
    );
  }

  /// Settles the Auto-Paste capability state before any permission surface
  /// reads it. Hydrating BEFORE the first probe matters twice: the cold-start
  /// `capability.probed` breadcrumb carries the restart marker, and the
  /// signature comparison is what tells a stale entry apart from a missing
  /// toggle. Deliberately no UI here — the startup gate is the single
  /// surface that acts on the result, so a launch never stacks two dialogs.
  Future<void> _probeAutoPasteCapability() async {
    if (!Platform.isMacOS) return;
    final capNotifier = ref.read(pasteCapabilityNotifierProvider.notifier);
    await capNotifier.hydrateRestartMarker();
    if (!mounted) return;
    await capNotifier.check();
  }

  /// Proactive permission gate: on EVERY start (after onboarding has been
  /// completed once) both load-bearing permissions — microphone and
  /// Auto-Paste — are probed, and a missing one immediately triggers a
  /// native, always-on-top guided recovery instead of failing silently at
  /// the first recording/paste. See `startup_permission_gate.dart` for the
  /// full decision tree and the platform truths it encodes.
  Future<void> _runStartupPermissionGate() async {
    if (!shouldRunStartupPermissionGate(
      ref.read(settingsProvider).value,
      onboardingManuallyOpen: ref.read(onboardingManuallyOpenProvider),
      onboardingRevisionRunning: ref.read(onboardingRevisionRunProvider),
    )) {
      return;
    }

    // The gate always constructs in a fresh process (only after onboarding —
    // which owns the first in-process permission ask — has already completed
    // in an earlier process), so `request()` below is always this process's
    // first ask: it never opens Settings/polls on its own, leaving that
    // orchestration entirely to `_runMicGate()`'s own hooks below.
    final micNotifier = ref.read(micPermissionNotifierProvider.notifier);
    final gate = StartupPermissionGate(
      mic: MicGateHooks(
        checkPermission: ({required bool request}) =>
            request ? micNotifier.request() : micNotifier.check(),
        verifyCapture: _verifyMicCapture,
        showGrantAlert: _showMicGateGrantAlert,
        openSettings: _openMicPrivacySettings,
        showRestartAlert: _showMicGateRestartAlert,
      ),
      autoPaste: Platform.isMacOS && kAutoPasteSupported
          ? AutoPasteGateHooks(
              readStatus: _readAutoPasteGateStatus,
              showGrantAlert: _showAutoPasteGateGrantAlert,
              startGrantFlow: _startAutoPasteGateGrantFlow,
              guideStaleEntryRemoval: _guideStaleEntryRemoval,
            )
          : null,
    );
    await gate.run();
  }

  /// Post-recovery proof that capture actually works in THIS process: opens
  /// a short real PCM stream. `silence` counts as success — the stream
  /// opened, there just was no speech, which is expected for an unattended
  /// probe. Only `permissionDenied`/`error` mean the running process still
  /// can't record despite the on-disk grant.
  Future<bool> _verifyMicCapture() async {
    final probe = OnboardingMicProbe(
      timeout: const Duration(milliseconds: 1500),
    );
    try {
      final outcome = await probe.start();
      return outcome == MicProbeOutcome.speechDetected ||
          outcome == MicProbeOutcome.silence;
    } finally {
      await probe.dispose();
    }
  }

  /// Returns whether the user confirmed the guided fix. A decline (or a
  /// failed native dispatch) aborts the recovery — Settings opening "out of
  /// nowhere" without a confirmed dialog is exactly the kind of surprise
  /// this flow must not produce.
  Future<bool> _showMicGateGrantAlert() async {
    if (!mounted) return false;
    final l10n = L10n.of(context);
    if (Platform.isMacOS) {
      final choice = Completer<bool>();
      final dispatched = await MacOSLifecycleChannel.showPermissionGrantAlert(
        id: 'mic_gate',
        title: l10n.micGateAlertTitle,
        body: l10n.micGateAlertBody,
        confirmLabel: l10n.micGateAlertConfirm,
        cancelLabel: l10n.permissionAlertLaterButton,
        onDismiss: choice.complete,
      );
      if (!dispatched) return false;
      return choice.future;
    }
    // Windows/Linux: no native always-on-top channel — surface the window
    // and use an in-app dialog instead.
    await windowManager.show();
    await windowManager.focus();
    if (!mounted) return false;
    return showWpConfirmDialog(
      context: context,
      title: l10n.micGateAlertTitle,
      message: l10n.micGateAlertBodyGeneric,
      confirmLabel: l10n.micGateAlertConfirm,
      cancelLabel: l10n.permissionAlertLaterButton,
    );
  }

  Future<void> _openMicPrivacySettings() =>
      ref.read(micPermissionNotifierProvider.notifier).openSystemSettings();

  /// The mic pendant to [_offerAutoPasteRestart]: the grant is on disk but
  /// this process demonstrably still can't capture, so relaunch. Releases
  /// the single-instance lock FIRST — the fresh process must be able to
  /// claim it, exactly like the Auto-Paste restart path (see
  /// [PasteCapabilityNotifier.markRestartAttempted]).
  Future<void> _showMicGateRestartAlert() async {
    if (!Platform.isMacOS || !mounted) return;
    final l10n = L10n.of(context);
    await SingleInstanceService.release();
    await MacOSLifecycleChannel.showRestartRequiredAlert(
      title: l10n.micGateRestartAlertTitle,
      body: l10n.micGateRestartAlertBody,
      confirmLabel: l10n.micGateRestartAlertConfirm,
    );
  }

  /// Whether the current user's resolved after-transcription action
  /// actually injects keystrokes. The one predicate both proactive
  /// Auto-Paste surfaces (startup gate, restart watch) share — see [afterTranscriptionActionPastes]. Unloaded settings count
  /// as "doesn't paste": the factory default is clipboard-only, and a
  /// permission dialog must never fire on a guess.
  bool _userPastesAfterTranscription() {
    final settings = ref.read(settingsProvider).value;
    if (settings == null) return false;
    return afterTranscriptionActionPastes(settings.afterTranscriptionAction);
  }

  /// Collapses settings + capability state into the gate's Auto-Paste view.
  /// Users whose after-transcription action never pastes (clipboard-only /
  /// nothing) are deliberately not nagged about a permission they don't use.
  Future<AutoPasteGateStatus> _readAutoPasteGateStatus() async {
    if (!_userPastesAfterTranscription()) return AutoPasteGateStatus.notNeeded;

    final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);
    var capability = ref.read(pasteCapabilityNotifierProvider).capability;
    if (capability == null) {
      // Normally _probeAutoPasteCapability has already probed; this is the
      // fallback for an early-failed probe.
      await notifier.hydrateRestartMarker();
      await notifier.check();
      capability = ref.read(pasteCapabilityNotifierProvider).capability;
    }
    if (capability?.status != PasteCapabilityStatus.permissionMissing) {
      return AutoPasteGateStatus.notNeeded;
    }
    if (notifier.staleEntrySuspected) return AutoPasteGateStatus.staleEntry;
    // `grantRequiresEntryReset` is the live-probe (Developer-ID / ad-hoc)
    // build — the one where the grant handoff calls
    // `AXIsProcessTrustedWithOptions(prompt:)` and macOS therefore raises its
    // own Accessibility alert. Our pre-alert would be that same question
    // twice. The cached-probe (MAS) build keeps its own alert: only
    // `CGRequestPostEventAccess()` runs there, and that its dialog appears is
    // not verified on this machine.
    return notifier.grantRequiresEntryReset
        ? AutoPasteGateStatus.missingWithOsPrompt
        : AutoPasteGateStatus.missing;
  }

  /// Returns whether the user confirmed; decline or dispatch failure abort
  /// the grant flow (no Settings pane, no polling, no restart chain).
  Future<bool> _showAutoPasteGateGrantAlert() async {
    if (!mounted) return false;
    final l10n = L10n.of(context);
    final choice = Completer<bool>();
    final dispatched = await MacOSLifecycleChannel.showPermissionGrantAlert(
      id: 'autopaste_gate',
      title: l10n.autoPasteGateAlertTitle,
      body: l10n.autoPasteGateAlertBody,
      confirmLabel: l10n.autoPasteGateAlertConfirm,
      cancelLabel: l10n.permissionAlertLaterButton,
      onDismiss: choice.complete,
    );
    if (!dispatched) return false;
    return choice.future;
  }

  /// The gate's grant handoff. Splits on the same predicate as
  /// [_readAutoPasteGateStatus] so the "who shows the dialog" decision and the
  /// "how do we hand off" decision can never drift apart:
  ///
  /// * live-probe build (Developer-ID / ad-hoc) → [repairAndRequestGrant], the
  ///   repair-aware grant flow. A bare
  ///   `requestGrant()` would send the user to a Settings row that is already
  ///   switched on (live-reported dead end, verified: `repairTccEntries` never
  ///   appeared in the native log).
  /// * cached-probe build (MAS) → [requestGrant], deliberately unchanged. It
  ///   writes `sentToOsGrantFlow` + `awaitingGrant` in one atomic step and arms
  ///   the poll, so the already-armed restart watch stays quiet until the user
  ///   is back from System Settings.
  Future<void> _startAutoPasteGateGrantFlow() {
    final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);
    return notifier.repairAndRequestGrant(
      confirmReset: () => confirmTccEntryReset(l10n: L10n.of(context)),
    );
  }

  /// GNOME on Wayland without the GlobalShortcuts portal and without
  /// WhisPaste's GNOME entry (XP-6-14): the hotkey is not system-wide yet.
  /// Says so once per start and only after onboarding, whose hotkey page
  /// offers the same block; never for a binding made by hand on another
  /// desktop, which this app cannot see and would otherwise nag about forever.
  void _listenForPendingDesktopShortcut() {
    var shown = false;
    ref.listenManual<bool>(desktopShortcutPendingProvider, (_, pending) {
      if (!pending || shown || !mounted) return;
      final gnome =
          ref.read(desktopShortcutFallbackProvider).value ==
          DesktopShortcutFallback.gnome;
      final onboarded =
          ref.read(settingsProvider).value?.onboarding.onboardingCompleted ??
          false;
      if (!gnome || !onboarded) return;
      shown = true;
      showDesktopShortcutToast(context: context, ref: ref);
    }, fireImmediately: true);
  }

  /// A profile picked in the tray: confirm it at the pill (#454), so the user
  /// sees which profile the next recording uses.
  void _listenProfileSwitchFeedback() {
    ref.listenManual<ProfileSwitchFeedback?>(profileSwitchFeedbackProvider, (
      prev,
      next,
    ) {
      if (next == null || !mounted) return;
      // No hints while onboarding is open (#437); its page answers itself.
      if (ref.read(onboardingSurfaceActiveProvider)) return;
      final l10n = L10n.of(context);
      final label = switch (next.choice) {
        ProfileChoiceProfile() => next.profileName ?? '',
        ProfileChoiceNone() => l10n.trayProfileNone,
        ProfileChoiceAutomatic() => l10n.trayProfileAutomatic,
      };
      showOverlayPillHint(
        context,
        id: 'profile-switched',
        text: l10n.profileSwitchedToast(ltrIsolate(label)),
      );
    });
  }

  /// One-time hint after a hold-mode press ended before its release could be
  /// watched, typically a click on an on-screen keyboard. The overlay card
  /// (#454) offers a one-click switch to "Tap or hold", which lets a short
  /// press start and end the recording.
  void _listenShortPressHint() {
    ref.listenManual<bool>(shortPressHintProvider, (prev, due) {
      if (!due || !mounted) return;
      ref.read(shortPressHintProvider.notifier).consume();
      if (ref.read(onboardingSurfaceActiveProvider)) return;
      final hidden =
          ref.read(settingsProvider).value?.audioInput.shortPressHintHidden ??
          false;
      if (hidden) return;
      final l10n = L10n.of(context);
      showDictationNotice(context, shortPressHintNotice(l10n, ref.read));
    });
  }

  /// One-time offer of the macOS Input Monitoring permission after a key
  /// combination's release got lost (#807). The card explains why before the
  /// button shows the system prompt. Showing it records the offer for good;
  /// during onboarding it waits for the next lost release.
  void _listenInputMonitoringOffer() {
    ref.listenManual<bool>(inputMonitoringOfferProvider, (prev, due) {
      if (!due || !mounted) return;
      final offer = ref.read(inputMonitoringOfferProvider.notifier);
      if (ref.read(onboardingSurfaceActiveProvider)) {
        offer.postpone();
        return;
      }
      unawaited(offer.consume());
      final l10n = L10n.of(context);
      showDictationNotice(context, inputMonitoringOfferNotice(l10n, ref.read));
    });
  }

  /// Linux without a tray host: the tray quick switch cannot be seen, so say
  /// so in the app, and as a notification while the window is hidden.
  void _listenTrayHostMissing() {
    ref.listenManual<bool>(trayHostMissingProvider, (prev, missing) {
      if (!missing || prev == true || !mounted) return;
      final l10n = L10n.of(context);
      showWpNotice(
        context,
        WpNotice(
          id: 'tray-host-missing',
          kind: WpNoticeKind.warning,
          message: l10n.trayLinuxNoTrayHost,
          messageFor: (l10n) => l10n.trayLinuxNoTrayHost,
        ),
      );
      unawaited(() async {
        final isHidden = ref.read(mainWindowHiddenProvider);
        if (!await isHidden()) return;
        await ref
            .read(systemAttentionServiceProvider)
            .requestAttention(
              kind: AttentionKind.trayHostMissing,
              title: 'WhisPaste',
              body: l10n.trayLinuxNoTrayHost,
            );
      }());
    }, fireImmediately: true);
  }

  /// "Next favorite language" hotkey: confirm the new language at the pill,
  /// or say on the overlay card how to get favorites when there are none
  /// (#454). Fast presses replace each other, only the last one stays.
  void _listenLanguageCycleFeedback() {
    ref.listenManual<LanguageCycleFeedback?>(languageCycleFeedbackProvider, (
      prev,
      next,
    ) {
      if (next == null || !mounted) return;
      if (ref.read(onboardingSurfaceActiveProvider)) return;
      final l10n = L10n.of(context);
      final language = next.language;
      if (language == null) {
        showDictationNotice(context, noFavoriteLanguagesNotice(l10n, ref.read));
        return;
      }
      showOverlayPillHint(
        context,
        id: 'language-cycle',
        text: next.duringRecording
            ? l10n.languageCycleSwitchedNextRecordingToast(
                languageMenuName(language),
              )
            : l10n.languageCycleSwitchedToast(languageMenuName(language)),
      );
    });
  }

  @override
  void dispose() {
    for (final node in _pageFocusNodes.values) {
      node.dispose();
    }
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      windowManager.removeListener(this);
    }
    _telemetryFlushTimer?.cancel();
    unawaited(_hangWatchdog.stop());
    WidgetsBinding.instance.removeObserver(this);
    _windowSaveTimer?.cancel();
    _restartWatchSub?.close();
    _historyWarmupSub?.close();
    _autosaveScheduler?.dispose();
    for (final subscription in _autosaveSubs) {
      subscription.close();
    }
    _autosaveSubs.clear();
    unawaited(_textFailureSub?.cancel());
    unawaited(_textMergeSub?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Flush on background/suspend so telemetry is not lost when the OS
    // reclaims the app without reaching the window-close handler (logout,
    // lid-close, switch-user). On desktop `detached`/`hidden` fire late but
    // are still worth a best-effort drain.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_drainAndFlushTelemetry());
    }
    // Typed text must not wait out the quiet pause when the app goes away
    // (#676).
    if (state != AppLifecycleState.resumed) {
      unawaited(TextWriter.shared.flushAll());
    }
  }

  StreamSubscription<TextWriteFailure>? _textFailureSub;
  StreamSubscription<TextMerge>? _textMergeSub;

  /// A failed text save or a conflicting merge is never silent (#676): one
  /// notice each, deduplicated by id, naming the local backup.
  void _listenTextWriter() {
    _textFailureSub = TextWriter.shared.failures.listen((failure) {
      _log.warning(
        'Text save failed: ${failure.key.kind}/${failure.key.id}',
        failure.error,
      );
      if (!mounted) return;
      showWpNotice(
        context,
        WpNotice(
          id: 'text-write-failed',
          kind: WpNoticeKind.warning,
          message: L10n.of(
            context,
          ).textWriteFailedBackup(failure.backupPath ?? '—'),
          messageFor: (l10n) =>
              l10n.textWriteFailedBackup(failure.backupPath ?? '—'),
        ),
      );
    });
    _textMergeSub = TextWriter.shared.merges.listen((merge) {
      if (!merge.conflict || !mounted) return;
      showWpNotice(
        context,
        WpNotice(
          id: 'text-write-conflict',
          kind: WpNoticeKind.warning,
          message: L10n.of(context).textWriteMergeConflict,
          messageFor: (l10n) => l10n.textWriteMergeConflict,
        ),
      );
    });
  }

  /// Debounced save to avoid excessive DB writes during drag/resize.
  void _debounceSaveWindowState() {
    _windowSaveTimer?.cancel();
    _windowSaveTimer = Timer(const Duration(milliseconds: 400), () async {
      final current = ref.read(settingsProvider).value;
      if (current == null || !shouldPersistWindowGeometry(current)) {
        // Unfinished onboarding: this resize/move belongs to the fixed
        // onboarding window, not the user's regular geometry — see
        // `desktop_window_geometry.dart`.
        return;
      }
      if (_isMaximized) {
        // Only persist the maximized flag; keep pre-maximize geometry.
        ref
            .read(settingsProvider.notifier)
            .updateSettings((s) => s.copyWith(windowMaximized: true));
        return;
      }
      final bounds = await windowManager.getBounds();
      ref
          .read(settingsProvider.notifier)
          .updateSettings(
            (s) => s.copyWith(
              windowX: bounds.left,
              windowY: bounds.top,
              windowWidth: bounds.width,
              windowHeight: bounds.height,
              windowMaximized: false,
            ),
          );
    });
  }

  /// Puts the OS window back on the user's regular geometry the moment
  /// onboarding completes — the persisted values themselves never moved
  /// during onboarding (see `_debounceSaveWindowState`'s guard), so this is
  /// just re-applying them to a window that has been sitting at the fixed
  /// onboarding size.
  Future<void> _restoreRegularWindowGeometry(AppSettings settings) async {
    final geometry = resolveDesktopWindowGeometry(settings);
    // Same work-area fit as the start placement in `main.dart`. A fresh
    // install (no stored position) is centered in the primary work area; the
    // window has been sitting wherever the onboarding session left it.
    final placement = WindowPositionClamp.place(
      position: geometry.position,
      size: geometry.size,
      minimum: const Size(WpLayout.minWindowWidth, WpLayout.minWindowHeight),
      displays: await currentDisplayBounds(),
      primary: await currentPrimaryWorkArea(),
    );
    await windowManager.setSize(placement.size);
    final position = placement.position;
    if (position != null) {
      await windowManager.setPosition(position);
    } else {
      await windowManager.center();
    }
    if (geometry.maximized) {
      await windowManager.maximize();
    }
  }

  @override
  void onWindowMoved() => _debounceSaveWindowState();

  @override
  void onWindowResized() => _debounceSaveWindowState();

  @override
  void onWindowMaximize() {
    _isMaximized = true;
    _debounceSaveWindowState();
  }

  @override
  void onWindowUnmaximize() {
    _isMaximized = false;
    _debounceSaveWindowState();
  }

  bool _trayUnavailableHintShown = false;

  /// Whether the first-run close question is on screen (V08), so a second X
  /// press does not stack a second dialog.
  bool _firstRunCloseOpen = false;

  /// The window's X during the first run (V08, E4 a+b). Asks "Pause setup or
  /// quit WhisPaste?". Pausing hides the window and keeps the app in the tray
  /// or the menu bar; the tray entry "Resume setup" brings it back. Quitting
  /// is the same shutdown as before. Without a tray, pausing is not offered.
  Future<void> _closeDuringFirstRun({required bool trayReady}) async {
    if (_firstRunCloseOpen) return;
    _firstRunCloseOpen = true;
    try {
      final container = ProviderScope.containerOf(context);
      final choice = await showOnboardingCloseDialog(
        context: context,
        l10n: L10n.of(context),
        pauseAvailable: firstRunCanPause(
          trayReady: trayReady,
          trayHostMissing: ref.read(trayHostMissingProvider),
        ),
      );
      switch (choice) {
        case OnboardingCloseChoice.pause:
          _log.info('First-run setup paused: window hidden, app stays running');
          await windowManager.hide();
          ref.read(historyRevealedProvider.notifier).conceal();
          if (Platform.isMacOS && trayReady) {
            unawaited(MacOSLifecycleChannel.setAccessory());
          }
        case OnboardingCloseChoice.quit:
          // Bounded like every quit path (#1609, quit_deadline.dart).
          await quitFromWindow(container);
        case OnboardingCloseChoice.continueSetup:
          break;
      }
    } finally {
      _firstRunCloseOpen = false;
    }
  }

  @override
  void onWindowClose() async {
    final settings = ref.read(settingsProvider).value;
    final onboardingRunning = ref.read(onboardingRevisionRunProvider);
    final trayReady = trayUsableForClose(
      initialized: ref.read(trayServiceProvider.notifier).isInitialized,
      hostMissing: ref.read(trayHostMissingProvider),
    );
    if (settings != null && !settings.onboarding.onboardingCompleted) {
      // First run: X asks whether to pause the setup or quit (V08, E4 a+b).
      await _closeDuringFirstRun(trayReady: trayReady);
      return;
    }
    if (shouldHideToTrayOnClose(
      settings,
      onboardingRevisionRunning: onboardingRunning,
      trayReady: trayReady,
    )) {
      // Just hide — the engine keeps running so floating windows, hotkeys,
      // and recording all continue to work.
      await windowManager.hide();
      // Whoever reopens the window next must not land in revealed history.
      ref.read(historyRevealedProvider.notifier).conceal();

      // On macOS, hide from Dock only when the tray icon is available.
      // Without a working tray icon the user would be stranded.
      if (Platform.isMacOS && trayReady) {
        unawaited(MacOSLifecycleChannel.setAccessory());
      }
      return;
    }

    // The user wants close-to-tray, but there is no tray icon to come back
    // from: minimize, keep the app running, and say so once per session.
    if (shouldHideToTrayOnClose(
      settings,
      onboardingRevisionRunning: onboardingRunning,
    )) {
      await windowManager.minimize();
      if (!_trayUnavailableHintShown && mounted) {
        _trayUnavailableHintShown = true;
        showWpNotice(
          context,
          WpNotice(
            id: 'tray-unavailable',
            message: L10n.of(context).trayUnavailableMinimizedHint,
          ),
        );
      }
      return;
    }

    // User opted for "close = quit": run the same graceful engine teardown
    // as the native applicationShouldTerminate path (Cmd+Q / Dock Quit —
    // see graceful_shutdown.dart) before destroying the window, under the
    // same 3 s hard deadline as tray quit and SIGTERM (#1609). A second
    // click on the X during the shutdown joins the running quit.
    if (appQuit.isRunning) return;
    if (!await ref.read(quitGuardProvider).allowQuit()) return;
    if (!mounted) return;
    await quitFromWindow(ProviderScope.containerOf(context));
  }

  /// The sound logo greets the main window once per install: right after
  /// the onboarding, or at the first visible start of a user who already had
  /// it. A start hidden in the tray waits for the first focus.
  void _listenForFirstMainWindow() {
    ref.listenManual(settingsProvider, (_, next) {
      if (next.value?.onboarding.onboardingCompleted ?? false) {
        unawaited(_playLogoIfShown());
      }
    }, fireImmediately: true);
  }

  /// Plays the sound logo when the main window is on screen with the
  /// onboarding done; the service keeps it to once per install.
  Future<void> _playLogoIfShown() async {
    final onboarded =
        ref.read(settingsProvider).value?.onboarding.onboardingCompleted ??
        false;
    if (!onboarded || !mounted) return;
    try {
      if (!await windowManager.isVisible()) return;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    await ref.read(welcomeSoundProvider).playLogoOnce();
  }

  /// Leaving the window saves typed text at once (#676).
  @override
  void onWindowBlur() {
    unawaited(TextWriter.shared.flushAll());
  }

  @override
  void onWindowFocus() {
    unawaited(_playLogoIfShown());
    // The user has just returned to WhisPaste — the common case being "came
    // back from System Settings after (maybe) flipping the Accessibility
    // switch". Re-probe the Auto-Paste capability so the grant resolves the
    // moment they return, rather than only on the next recording or a poll
    // timeout. Proactively surfacing the correct grant-vs-restart action here
    // is what keeps every entry point in lock-step. Runs on every platform
    // with Auto-Paste, so a revoked permission (macOS TCC, Linux uinput) shows
    // up on return instead of on the next failed paste.
    if (kAutoPasteSupported) {
      unawaited(
        ref
            .read(pasteCapabilityNotifierProvider.notifier)
            .recheckOnForeground(),
      );
    }

    // Same moment for a login item awaiting approval in Login Items: the user
    // may have switched it on there, and the hint must clear without a restart.
    unawaited(ref.read(autostartServiceProvider.notifier).recheckApproval());

    if (ref.read(snapInterfaceServiceProvider).isSnap) {
      unawaited(_recheckSnapInterfaces());
    }

    // Same "back from System Settings" moment for the microphone permission,
    // but only while onboarding is still running: page 1 shows the mic
    // permission chip, and a side-effect-free check() promotes it to "ready"
    // the instant the user returns after granting outside the app — no poll
    // tick, no restart. All platforms (the check never prompts). Outside
    // onboarding no chip consumes the status, so skip the probe entirely.
    final settings = ref.read(settingsProvider).value;
    if (settings != null && !settings.onboarding.onboardingCompleted) {
      unawaited(ref.read(micPermissionNotifierProvider.notifier).check());
    }
  }

  Future<void> _recheckSnapInterfaces() async {
    final before = ref.read(snapInterfacesProvider).audioRecord;
    final after = await ref.read(snapInterfacesProvider.notifier).refresh();
    if (!mounted) return;
    if (before == SnapPlugStatus.disconnected &&
        after.audioRecord == SnapPlugStatus.connected) {
      ref.invalidate(audioInputDevicesProvider);
    }
  }

  /// Turns each Smart-Mode undo notice into the "Rückgängig" toast.
  /// Turns each new AI edit proposal into the preview card (#589): Enter or
  /// the first button applies it, Esc, the close button or the second
  /// button discards it, holding the edit hotkey again refines it.
  void _listenSelectionEditPreview() {
    ref.listen<SelectionEditPreview?>(selectionEditPreviewProvider, (
      previous,
      next,
    ) {
      if (next == null || next.serial == previous?.serial || !mounted) return;
      final l10n = L10n.of(context);
      final preview = ref.read(selectionEditPreviewProvider.notifier);
      showDictationNotice(
        context,
        DictationNotice(
          id: kSelectionEditPreviewNoticeId,
          cause: l10n.selectionEditPreviewTitle,
          nextStep: l10n.selectionEditPreviewRefineHint,
          detail: next.proposal.edited,
          offersNewDictation: false,
          firstActionOnEnter: true,
          onDismiss: preview.discard,
          actions: [
            DictationNoticeAction(
              id: 'apply',
              label: l10n.selectionEditPreviewApply,
              onPressed: () => unawaited(_applySelectionEditPreview()),
            ),
            DictationNoticeAction(
              id: 'discard',
              label: l10n.selectionEditPreviewDiscard,
              onPressed: preview.discard,
            ),
          ],
        ),
      );
    });
  }

  /// Applies the waiting edit; a failed paste says so on the card, the
  /// selection then stays as it was.
  Future<void> _applySelectionEditPreview() async {
    final outcome = await ref
        .read(selectionEditPreviewProvider.notifier)
        .apply();
    final code = outcome?.failureCode;
    if (code == null || !mounted) return;
    showDictationNotice(
      context,
      DictationNotice(
        id: 'selection-edit-apply-failed',
        cause: localizeRecordingError(L10n.of(context), code),
        tone: OverlayNoticeTone.error,
        offersNewDictation: false,
      ),
    );
  }

  bool _presetMovedChecked = false;

  /// The write route of the Smart Mode hotkey (#248): the draft preview card
  /// (Enter inserts, Esc discards), the "nothing selected" hint and the
  /// one-time note that a bound preset is no longer applied.
  void _listenSmartWrite() {
    ref.listen(wpPageNoticeProvider(kAppNoticePage), (previous, next) {
      if (next == null &&
          const {
            'dictation-smart-write-preview',
            'dictation-smart-write-error-target-changed',
            'dictation-smart-write-target-unverifiable-hint',
          }.contains(previous?.id)) {
        ref.read(smartWritePreviewProvider.notifier).discard();
      }
    });
    // Ask the native overlay host early whether the preview may offer its
    // edit field (#254, Linux X11), so the first preview already knows.
    ref.listen<AsyncValue<bool>>(smartWriteOverlayEditFocusProvider, (_, _) {});
    ref.listen<SmartWriteDraft?>(smartWritePreviewProvider, (previous, next) {
      if (next == null) {
        // Dropped elsewhere (a new start): its card goes too, and with it the
        // Enter/Esc keys the card holds system-wide.
        final notices = ref.read(dictationNoticeProvider.notifier);
        if (previous != null &&
            ref.read(dictationNoticeProvider)?.managesOwnKeys == true) {
          notices.dismiss();
        }
        final banner = ref.read(wpPageNoticeProvider(kAppNoticePage));
        if (previous != null &&
            const {
              'dictation-smart-write-preview',
              'dictation-smart-write-error-target-changed',
              'dictation-smart-write-target-unverifiable-hint',
            }.contains(banner?.id)) {
          ref.read(wpPageNoticeProvider(kAppNoticePage).notifier).dismiss();
        }
        return;
      }
      if (next.serial == previous?.serial || !mounted) return;
      final l10n = L10n.of(context);
      final preview = ref.read(smartWritePreviewProvider.notifier);
      showDictationNotice(
        context,
        smartWriteDraftNotice(
          l10n,
          next,
          onInsert: () => unawaited(_insertSmartWriteDraft()),
          onDiscard: preview.discard,
          // The edit field only where the focus can go back (D13, #254).
          editor: ref.read(smartWriteEnvironmentProvider).canEditPreview
              ? preview
              : null,
          localModel: SmartModeProviderType.fromValue(
            (ref.read(settingsProvider).value ?? AppSettings.defaults)
                .smartMode
                .provider,
          ).isLocal,
        ),
      );
    });
    ref.listen<SmartWriteNotice?>(smartWriteNoticeProvider, (previous, next) {
      if (next == null || next.serial == previous?.serial || !mounted) return;
      final l10n = L10n.of(context);
      // A write job of the automation API pasted without a preview (D22).
      final automation =
          next.hint == SmartWriteHint.automationInserted ||
          next.hint == SmartWriteHint.automationInsertedWayland;
      final code = switch (next.hint) {
        SmartWriteHint.noSelection ||
        SmartWriteHint.clipboardNotRestored ||
        SmartWriteHint.automationInserted ||
        SmartWriteHint.automationInsertedWayland => null,
        SmartWriteHint.targetChanged => 'smart_write_target_changed',
        SmartWriteHint.targetUnknown => 'smart_write_target_unknown',
        SmartWriteHint.pasteFailed => 'smart_write_paste_failed',
        SmartWriteHint.keysFailed => 'smart_write_keys_failed',
        SmartWriteHint.expired => 'smart_write_preview_timeout',
        SmartWriteHint.clipboardFailed => 'smart_write_clipboard_failed',
      };
      showDictationNotice(
        context,
        DictationNotice(
          id: switch (next.hint) {
            SmartWriteHint.noSelection => kSmartWriteHintNoSelectionNoticeId,
            SmartWriteHint.expired => 'smart-write-error-timeout',
            SmartWriteHint.pasteFailed => 'smart-write-error-paste-failed',
            _ => 'smart-write-${next.hint.name}',
          },
          cause: code != null
              ? localizeRecordingError(l10n, code)
              : automation
              ? l10n.smartWriteAutomationInserted
              : next.hint == SmartWriteHint.noSelection
              ? l10n.smartWriteHintNoSelection
              : l10n.smartWriteClipboardNotRestored,
          nextStep: next.hint == SmartWriteHint.automationInsertedWayland
              ? l10n.smartWriteWaylandHint
              : '',
          offersNewDictation: false,
          autoDismiss: next.retainedText != null
              ? null
              : code == null
              ? const Duration(seconds: 4)
              : kDictationHintTime,
          detail: next.retainedText ?? '',
        ),
      );
    });
    ref.listen<AsyncValue<AppSettings>>(
      settingsProvider,
      (_, next) => _announcePresetMoved(next.value),
    );
    _announcePresetMoved(ref.read(settingsProvider).value);
  }

  /// Once, after the update: an enabled Smart Mode hotkey that still carries a
  /// preset binding now writes text instead (a toast, never a dialog).
  void _announcePresetMoved(AppSettings? settings) {
    if (_presetMovedChecked || settings == null) return;
    _presetMovedChecked = true;
    if (!smartWritePresetMovedNoticeDue(settings.smartModeHotkey)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final l10n = L10n.of(context);
      showDictationNotice(
        context,
        DictationNotice(
          id: kSmartWritePresetMovedNoticeId,
          cause: l10n.smartWritePresetMovedTitle,
          nextStep: l10n.smartWritePresetMovedBody,
          offersNewDictation: false,
        ),
      );
      unawaited(
        ref
            .read(settingsProvider.notifier)
            .updateSettings(
              (s) => s.copyWithSections(
                smartModeHotkey: s.smartModeHotkey.copyWith(
                  smartWriteMigrationNoticeShown: true,
                ),
              ),
            ),
      );
    });
  }

  /// Enter checks the target before pasting; the preview owns failure notices.
  Future<void> _insertSmartWriteDraft() async {
    await ref.read(smartWritePreviewProvider.notifier).insert();
  }

  void _listenSmartModeUndo() {
    ref.listen<SmartModeUndoNotice?>(smartModeUndoNoticeProvider, (_, next) {
      if (next == null || !mounted) return;
      showSmartModeUndoToast(context: context, ref: ref, entryId: next.entryId);
    });
    ref.listen<SmartModeNameChangeNotice?>(smartModeNameChangeNoticeProvider, (
      _,
      next,
    ) {
      if (next == null || !mounted) return;
      showSmartModeNameChangeToast(context: context, ref: ref, notice: next);
    });
  }

  HangWatchdogClient get _hangWatchdog => HangWatchdogClient.instance;

  /// Arms the native hang watchdog (#338) once the app is up, and reports a
  /// hang of the previous session: one calm notice, one Sentry crash event.
  Future<void> _startHangWatchdog() async {
    final Directory dir;
    try {
      dir = await getApplicationSupportDirectory();
    } on Object {
      return;
    }
    final marker = await consumeHangMarker(dir.path);
    if (marker != null) {
      _log.warning(
        'previous session hung (stalled_ms=${marker.stalledMs}, '
        'restarted=${marker.restarted})',
      );
      CrashReporter.instance?.captureError(
        message: 'UI hang detected by the native watchdog',
        fingerprint: const ['ui-hang-watchdog'],
        severity: 'fatal',
        type: 'hang',
        extras: {'stalled_ms': marker.stalledMs, 'restarted': marker.restarted},
      );
      if (mounted) {
        final l10n = L10n.of(context);
        showWpNotice(
          context,
          WpNotice(
            id: 'app-hang-watchdog',
            message: marker.restarted
                ? l10n.hangWatchdogRestartedNotice
                : l10n.hangWatchdogDetectedNotice,
          ),
        );
      }
    }
    await _hangWatchdog.start(markerDirectory: dir.path);
    // Debug/profile only: WHISPASTE_DEBUG_HANG_AFTER_S=<n> blocks the UI
    // isolate n seconds after start, so each platform can prove the restart.
    final debugDelay = int.tryParse(
      Platform.environment['WHISPASTE_DEBUG_HANG_AFTER_S'] ?? '',
    );
    if (!kReleaseMode && debugDelay != null) {
      Timer(Duration(seconds: debugDelay), () {
        HangWatchdogClient.debugBlockUiIsolate(const Duration(seconds: 60));
      });
    }
  }

  /// One-time notice at start when the chosen local model clearly needs more
  /// RAM than is free (decision 9a). Start never blocks: the model still loads,
  /// and unknown free memory says nothing.
  Future<void> _notifyModelRamAtStartup() async {
    final settings = ref.read(settingsProvider).value;
    if (settings == null || !settings.sttProviderType.isLocal || !mounted) {
      return;
    }
    await showWpModelRamStartupNotice(
      context: context,
      engine: settings.onDeviceEngine,
      modelId: settings.effectiveModelId,
    );
  }

  /// A quick-note or snippet-picker hotkey that another app holds says so once,
  /// with a way to its setting (UIA-SHL-05).
  void _listenForHotkeyConflicts() {
    void openSetting(String rowId) {
      ref.read(settingsScrollTargetProvider.notifier).set(rowId);
      ref.read(activePageProvider.notifier).setPage('settings');
    }

    ref.listenManual<HotkeyRegistrationStatus>(
      quickNoteHotkeyRegistrationStatusProvider,
      (prev, next) {
        if (!mounted || !isNewHotkeyConflict(prev, next)) return;
        showHotkeyConflictToast(
          context: context,
          l10n: L10n.of(context),
          actionName: L10n.of(context).settingsHotkeyActionQuickNote,
          status: next,
          onChange: () => openSetting('general-hotkey-quick-note'),
        );
      },
      fireImmediately: true,
    );
    ref.listenManual<HotkeyRegistrationStatus>(
      snippetPickerHotkeyRegistrationStatusProvider,
      (prev, next) {
        if (!mounted || !isNewHotkeyConflict(prev, next)) return;
        showHotkeyConflictToast(
          context: context,
          l10n: L10n.of(context),
          actionName: L10n.of(context).settingsHotkeyActionSnippetPicker,
          status: next,
          onChange: () => openSetting('general-hotkey-snippet-picker'),
        );
      },
      fireImmediately: true,
    );
  }

  /// The sentence of the "new in this version" dot on the Übersicht entry;
  /// null while there is nothing new.
  String? _overviewBadgeHint(L10n l10n) =>
      ref.watch(overviewNavDotProvider) ? l10n.overviewBadgeHint : null;

  @override
  Widget build(BuildContext context) {
    _listenSmartModeUndo();
    _listenSelectionEditPreview();
    _listenSmartWrite();
    final activePage = ref.watch(activePageProvider);
    // Focus mode of the note editor (#669) owns the whole window, but only
    // while the notes area is on screen.
    final writingFocus =
        ref.watch(writingFocusProvider) && activePage == 'notes';
    final recordingPhase = ref.watch(recordingPhaseProvider);
    // Changes only when a slice of a long recording finishes.
    final sliceProgress = ref.watch(transcriptionSliceProgressProvider);
    final settings = ref.watch(settingsProvider).value ?? AppSettings.defaults;
    final onboardingRevisionRunning = ref.watch(onboardingRevisionRunProvider);
    final resolvedAfterAction = resolveAfterTranscriptionAction(
      settings.afterTranscriptionAction,
    );
    // Done label from the real outcome: the target of the finished
    // recording and whether its paste failed, not just the setting.
    final doneTarget = ref.watch(recordingTargetProvider);
    final pasteFailed = ref.watch(
      recordingProvider.select((s) => s.pasteFailed),
    );
    final copiedOnly = ref.watch(recordingProvider.select((s) => s.copiedOnly));
    final historyOnly = ref.watch(
      recordingProvider.select((s) => s.historyOnly),
    );
    final pasteUnconfirmed = ref.watch(
      recordingProvider.select((s) => s.pasteUnconfirmed),
    );
    final pastedInto = ref.watch(pastedAppNameProvider);

    final l10n = L10n.of(context);
    final activeHotkey = activeGlobalHotkey(
      settings,
      fallback:
          settings.hotkeyEnabled &&
          ref.watch(globalHotkeyFallbackActiveProvider),
    );
    final navItems = wpNavItems(
      l10n,
      overviewBadgeHint: _overviewBadgeHint(l10n),
    );
    final sttStatus = ref.watch(localSttBundleProvider);
    final isParakeetEngine = settings.onDeviceEngine == OnDeviceEngine.parakeet;
    final parakeetStatus = isParakeetEngine
        ? ref.watch(parakeetEngineProvider)
        : null;
    final statusBarSttState = parakeetStatus != null
        ? _sttServerStateFor(parakeetStatus.state)
        : sttStatus.serverState;
    // Whisper and Parakeet alike, from the dock selector's own list
    // (UIA-MDL-GATE b).
    final sttModelMissing =
        ref.watch(missingSelectedSpeechModelProvider) != null;
    final modelDownload = ref.watch(modelDownloadProvider);
    final parakeetDownload = ref.watch(parakeetDownloadProvider);
    final sttModelDownloadPercent = _speechDownloadPercent(
      whisper: modelDownload,
      parakeet: isParakeetEngine ? parakeetDownload : null,
    );
    // The indicator only earns its keep for the local Whisper engine, where
    // "GPU or CPU?" is an actual question with two possible answers. Parakeet
    // picks its own backend (GPU with a CPU fallback) and does not surface it.
    //
    // A live GPU→CPU fallback (`cpuFallbackActive`) always earns this chip
    // regardless of `showBackendUtilization` — that setting is about
    // interface chrome for interested users, but a degraded-mode signal
    // ("your transcription may sound different right now") is exactly the
    // kind of thing users hit by the transcription-quality-under-load
    // feedback should be able to see without first discovering and
    // enabling a settings toggle. The one-time toast
    // (`recording_behavior.dart`) still fires the moment the fallback
    // starts; this chip covers everything after that moment for the rest
    // of the process's lifetime.
    final sttBackendKind = parakeetStatus == null
        ? (settings.interface_.showBackendUtilization ||
                  sttStatus.cpuFallbackActive
              ? _sttBackendKind(sttStatus.backend)
              : null)
        : null;
    final statusBarModel = buildStatusBarModel(settings: settings, l10n: l10n);
    // Below the compact breakpoint the sidebar collapses to its icon rail.
    final compactRail =
        MediaQuery.sizeOf(context).width < WpShellTokens.breakpointCompact;
    // "Lokal bereit" only when dictation provably runs on this machine:
    // local STT, ready, idle, and any active Smart Mode step runs locally too.
    final localProcessing = _dictationRunsLocally(
      settings: settings,
      sttState: statusBarSttState,
      phase: recordingPhase,
    );
    final updateState = ref.watch(updateProvider);
    final deployChannel = ref.watch(deployChannelProvider);

    // Microphone quick-switch chip — mirror the tray submenu: hidden when
    // only the default pseudo-device was enumerated (nothing to switch to).
    final micDevices =
        ref.watch(audioInputDevicesProvider).value ?? const [micDefaultLabel];
    final currentMic = settings.audioInput.microphone;
    final micOptions = micDevices.length > 1
        ? buildMicrophoneOptions(
            deviceLabels: micDevices,
            selectedLabel: currentMic,
          )
        : null;

    const contentRadius = BorderRadius.only(
      topLeft: Radius.circular(WpRadius.xl),
      bottomLeft: Radius.circular(WpRadius.xl),
    );

    // Content panel uses a warm gradient for depth (both themes)
    final contentDecoration = BoxDecoration(
      gradient: WpColors.warmSurfaceGradient,
      borderRadius: contentRadius,
    );

    // Also fires when focus rests outside the shell, e.g. after a click
    // on a sidebar item (#1845).
    return WpGlobalShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        // Ctrl+, / Cmd+,: jump to Settings — the platform-standard
        // "Preferences" shortcut, so it's always reachable regardless of
        // which page currently has focus.
        SingleActivator(
          LogicalKeyboardKey.comma,
          control: !Platform.isMacOS,
          meta: Platform.isMacOS,
        ): () =>
            _openPageByShortcut('settings'),
        // Cmd/Ctrl+K: the search over Aufnahmen, Notizen and Textbausteine
        // (#628), from every page.
        contentSearchActivator: () =>
            ref.read(contentSearchRequestProvider.notifier).request(),
        // F1 and Cmd/Ctrl+?: open Help from anywhere (ticket).
        ...helpShortcuts(() => _openPageByShortcut('help')),
      },
      child: WpNudgeInputListener(
        child: SmartModeUsageHintWatcher(
          child: DataKeyExplanationWatcher(
            child: KeychainMigrationWatcher(
              child: WpServiceBootstrap(
                child: WpRecordingBehavior(
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    body: WpAudioDropZone(
                      child: Stack(
                        children: [
                          // Feeds the "Erste Schritte" card; renders nothing.
                          const FirstStepsWatcher(),
                          // Offers the regular export of recordings and
                          // dictionary (#1023); renders nothing.
                          const DataExportOfferWatcher(),
                          // Opens the rating dialog at a good moment
                          // (#2185); renders nothing.
                          const ReviewAskWatcher(),
                          // Opens the search over every area on request.
                          const ContentSearchLauncher(),
                          // The frame — one diagonal ambient for title bar, nav
                          // rail and status bar together, painted here and
                          // nowhere else. None of the three bars carries a ground
                          // of its own (gated in frame_single_paint_test.dart):
                          // a flat fill on one strip would cut a seam across a
                          // gradient that has to read as a single light source.
                          // Any future depth belongs *inside* this DecoratedBox,
                          // never as a second layer above it — see *The
                          // One-Atmosphere Rule*.
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: WpColors.frame.frameGradient,
                            ),
                            child: const SizedBox.expand(),
                          ),
                          // Main layout: the title band, the full-height sidebar and the
                          // content panel with its dock (chat-08, ticket).
                          WpAppShell(
                            titleBar: WpTitleBar(
                              // macOS has the global menu bar instead.
                              actions: [
                                if (!Platform.isMacOS)
                                  const WpTitleBarMenuButton(),
                              ],
                            ),
                            sidebar: WpSidebar(
                              compact: compactRail,
                              items: navItems,
                              dividerAfterIds: wpNavDividerAfterIds,
                              activeId: wpNavActiveId(activePage),
                              onItemTap: (id) => ref
                                  .read(activePageProvider.notifier)
                                  .setPage(id),
                              bottomItems: [
                                wpHelpNavItem(l10n),
                                // Attention dot on the gear whenever a
                                // newer version is waiting — reuses the
                                // existing `updateProvider` phase rather
                                // than tracking a second "seen" state,
                                // and reuses the sentence the status bar
                                // already shows so the dot is never a
                                // bare, unexplained mark.
                                wpSettingsNavItem(
                                  l10n,
                                  badgeHint:
                                      updateState.phase == UpdatePhase.available
                                      ? l10n.updateAvailable(
                                          updateState.latestVersion ?? '',
                                        )
                                      : null,
                                ),
                              ],
                            ),
                            contentDecoration: contentDecoration,
                            focusMode: writingFocus,
                            content: Column(
                              children: [
                                // Recording indicator — thin pulsing bar
                                WpRecordingIndicatorBar(phase: recordingPhase),
                                // Page header with smooth title transition
                                AnimatedSwitcher(
                                  duration: WpMotion.durationFor(
                                    context,
                                    WpMotion.fast,
                                  ),
                                  // Start-aligned like the page below it,
                                  // not centred in the default Stack.
                                  layoutBuilder: (current, previous) => Stack(
                                    alignment: AlignmentDirectional.topStart,
                                    children: [...previous, ?current],
                                  ),
                                  child: writingFocus
                                      ? const SizedBox.shrink(
                                          key: ValueKey('header-focus'),
                                        )
                                      : _PageHeader(
                                          key: ValueKey('header-$activePage'),
                                          title: wpPageTitle(activePage, [
                                            ...navItems,
                                            wpHelpNavItem(l10n),
                                          ], l10n),
                                          trailing: wpPageHeaderTrailing(
                                            activePage,
                                          ),
                                        ),
                                ),
                                // One-time notice for users who finished an
                                // earlier onboarding (V08, E1 a); empty on
                                // every other page and for everyone else.
                                const OnboardingReviewHintBanner(),
                                // Dictation messages while the overlay is off
                                // (#453); with the overlay on they show there.
                                const WpPageNoticeSlot(page: kAppNoticePage),
                                const WpAppErrorSlot(),
                                // Content with page transition animation
                                Expanded(
                                  child: AnimatedSwitcher(
                                    duration: WpMotion.durationFor(
                                      context,
                                      WpMotion.normal,
                                    ),
                                    switchInCurve: WpMotion.defaultCurve,
                                    switchOutCurve: WpMotion.defaultCurve,
                                    // Pages fill the content area from its
                                    // top. The default layout is a centred
                                    // Stack with loose constraints, which
                                    // shrank a short page's scroll view to
                                    // its content and centred it vertically.
                                    layoutBuilder: (current, previous) => Stack(
                                      fit: StackFit.expand,
                                      alignment: AlignmentDirectional.topStart,
                                      children: [...previous, ?current],
                                    ),
                                    transitionBuilder: (child, animation) {
                                      return FadeTransition(
                                        opacity: animation,
                                        child: SlideTransition(
                                          position: Tween<Offset>(
                                            begin: const Offset(0.0, 0.015),
                                            end: Offset.zero,
                                          ).animate(animation),
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: KeyedSubtree(
                                      key: ValueKey(activePage),
                                      child: Focus(
                                        focusNode: _pageFocus(activePage),
                                        skipTraversal: true,
                                        child:
                                            wpPageWidgets[activePage] ??
                                            const SizedBox.shrink(),
                                      ),
                                    ),
                                  ),
                                ),
                                // Undo and hints without a fixed place
                                // (#455): below the page, never over it.
                                const WpNoticeBar(),
                              ],
                            ),
                            dock: // Recording dock — inside the content panel, under the page.
                                //
                                // `backendUtilizationPercent` alone is wrapped in a
                                // `Consumer`: `backendUtilizationProvider` ticks
                                // every ~3 s (see backend_utilization_notifier.dart),
                                // and watching it directly in this method's `build`
                                // would rebuild the entire app shell — nav rail,
                                // active page, animations — on every tick for a
                                // value only this one status-bar chip renders. The
                                // `.select` narrows it further to just the field
                                // this chip actually reads, so only this `Consumer`
                                // rebuilds each tick.
                                Consumer(
                                  builder: (context, ref, child) {
                                    final backendUtilizationPercent = ref.watch(
                                      backendUtilizationProvider.select(
                                        (s) => s.cpuPercent,
                                      ),
                                    );
                                    final automationApiState = ref.watch(
                                      automationApiControllerProvider,
                                    );
                                    final supportStatus = ref.watch(
                                      supportStatusProvider,
                                    );
                                    final supportChipMode =
                                        !supportStatus.showsSponsorChip
                                        ? null
                                        : supportStatus.suppressesPrompts
                                        ? WpSupportChipMode.thanks
                                        : WpSupportChipMode.sponsor;
                                    return WpRecordingDock(
                                      localProcessing: localProcessing,
                                      smartMode: _dockSmartModeChoices(
                                        ref,
                                        settings,
                                        l10n,
                                      ),
                                      language: _dockLanguageChoices(
                                        context,
                                        ref,
                                        settings,
                                        l10n,
                                      ),
                                      supportChipMode: supportChipMode,
                                      onSupportTap: () => ref
                                          .read(activePageProvider.notifier)
                                          .setPage('support'),
                                      sttModeLabel: statusBarModel.sttModeLabel,
                                      engine: _dockEngineChoices(
                                        ref,
                                        settings,
                                        l10n,
                                        statusBarModel.sttModeLabel,
                                      ),
                                      sttState: statusBarSttState,
                                      backendKind: sttBackendKind,
                                      backendUtilizationPercent:
                                          backendUtilizationPercent,
                                      // Parakeet has no starting-since timestamp (no
                                      // "warming up" phase to time) — the status bar
                                      // simply shows no elapsed-time hint for it.
                                      sttStartingSince: parakeetStatus != null
                                          ? null
                                          : sttStatus.startingSince,
                                      sttModelMissing: sttModelMissing,
                                      sttModelDownloadPercent:
                                          sttModelDownloadPercent,
                                      recordingPhase: recordingPhase,
                                      sliceProgress: sliceProgress,
                                      doneMessage: doneMessageFor(
                                        resolvedAfterAction.value,
                                        l10n,
                                        target: doneTarget,
                                        pasteFailed: pasteFailed,
                                        copiedOnly: copiedOnly,
                                        historyOnly: historyOnly,
                                        pasteUnconfirmed: pasteUnconfirmed,
                                        pastedInto: pastedInto,
                                      ),
                                      donePasteFailed: pasteFailed,
                                      doneUnconfirmed: pasteUnconfirmed,
                                      afterActionLabel:
                                          afterTranscriptionDockLabel(
                                            resolvedAfterAction,
                                            l10n,
                                            savesHistory:
                                                settings.history.saveHistory,
                                          ),
                                      afterAction: resolvedAfterAction,
                                      savesHistory:
                                          settings.history.saveHistory,
                                      microphoneLabel: currentMic,
                                      microphoneOptions: micOptions,
                                      onMicrophoneChanged: (label) {
                                        unawaited(
                                          ref
                                              .read(
                                                microphoneSelectionServiceProvider,
                                              )
                                              .select(label),
                                        );
                                      },
                                      onMicrophoneMenuOpened: () =>
                                          ref.invalidate(
                                            audioInputDevicesProvider,
                                          ),
                                      hotkeyLabel: formatHotkeyKeycap(
                                        activeHotkey.modifiers,
                                        activeHotkey.key,
                                        l10n: l10n,
                                        displayOverride: activeHotkey.display,
                                      ),
                                      hotkeyEnabled: settings.hotkeyEnabled,
                                      updateVersion:
                                          updateState.phase ==
                                              UpdatePhase.available
                                          ? updateState.latestVersion
                                          : null,
                                      updateReadyToInstall:
                                          updateState.phase ==
                                          UpdatePhase.readyToInstall,
                                      showAutoPasteOffHint:
                                          shouldShowAutoPasteOffHint(
                                            afterAction: resolvedAfterAction,
                                            onboardingCompleted: settings
                                                .onboarding
                                                .onboardingCompleted,
                                            autoPasteOffHintDismissed: settings
                                                .onboarding
                                                .autoPasteOffHintDismissed,
                                          ),
                                      onAutoPasteOffHintTap: () {
                                        ref
                                            .read(
                                              settingsScrollTargetProvider
                                                  .notifier,
                                            )
                                            .set('text-after-dictation-action');
                                        ref
                                            .read(activePageProvider.notifier)
                                            .setPage('settings');
                                      },
                                      onAutoPasteOffHintDismiss: () {
                                        ref
                                            .read(settingsProvider.notifier)
                                            .updateSettings(
                                              (s) => s.copyWithSections(
                                                onboarding: s.onboarding
                                                    .copyWith(
                                                      autoPasteOffHintDismissed:
                                                          true,
                                                    ),
                                              ),
                                            );
                                      },
                                      onHotkeyTap: () {
                                        ref
                                            .read(
                                              settingsScrollTargetProvider
                                                  .notifier,
                                            )
                                            .set('general-hotkey-dictation');
                                        ref
                                            .read(activePageProvider.notifier)
                                            .setPage('settings');
                                      },
                                      onSttTap: () {
                                        ref
                                            .read(
                                              settingsScrollTargetProvider
                                                  .notifier,
                                            )
                                            .set('stt-model');
                                        ref
                                            .read(activePageProvider.notifier)
                                            .setPage('settings');
                                      },
                                      onAfterActionChanged: (action) {
                                        ref
                                            .read(settingsProvider.notifier)
                                            .updateSettings(
                                              (s) => s.copyWith(
                                                afterTranscription:
                                                    action.value,
                                              ),
                                            );
                                      },
                                      onUpdateTap: () => triggerUpdateAction(
                                        ref: ref,
                                        updateState: updateState,
                                        channel: deployChannel,
                                      ),
                                      automationApiRunState:
                                          automationApiState.runState,
                                      automationApiPort:
                                          automationApiState.port,
                                      automationApiRequestedPort:
                                          automationApiState.requestedPort,
                                      onAutomationApiTap: () {
                                        ref
                                            .read(
                                              settingsScrollTargetProvider
                                                  .notifier,
                                            )
                                            .set('advanced-automation-api');
                                        ref
                                            .read(activePageProvider.notifier)
                                            .setPage('settings');
                                      },
                                    );
                                  },
                                ),
                          ),
                          // Onboarding overlay — the first launch, a review the
                          // user reopened from Settings, or an onboarding
                          // revision run. `onboardingCompleted` alone no longer
                          // decides which of the latter two it is — both start
                          // with setup already done — so the ephemeral revision
                          // flag breaks the tie; the two are mutually exclusive
                          // by construction (see `OnboardingOverlay.revisionRun`).
                          // Multiline preview for automation inserts (ticket / 8.5).
                          const WpMultilinePastePreviewHost(),
                          if (ref.watch(onboardingSurfaceActiveProvider))
                            Positioned.fill(
                              child: OnboardingOverlay(
                                manualReview:
                                    settings.onboarding.onboardingCompleted &&
                                    !onboardingRevisionRunning,
                                revisionRun: onboardingRevisionRunning,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ), // Scaffold
                ), // WpRecordingBehavior
              ), // WpServiceBootstrap
            ), // KeychainMigrationWatcher
          ), // DataKeyExplanationWatcher
        ), // SmartModeUsageHintWatcher
      ), // WpNudgeInputListener
    ); // CallbackShortcuts
  }
}

/// The head action of a page, or null. One place, so every page that gets
/// one uses the same slot of [WpPageHeader].
Widget? wpPageHeaderTrailing(String page) => switch (page) {
  'overview' => const OverviewCustomizeMenu(),
  _ => null,
};

/// Page header — displays the active page title with clean styling.
class _PageHeader extends StatelessWidget {
  const _PageHeader({super.key, required this.title, this.trailing});

  final String title;

  /// The page's own head action, shown by [WpPageHeader] beside the title.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // The gap below the title is owned by WpPageShell (WpPageFrame), so the
      // header adds no bottom inset of its own.
      padding: const EdgeInsets.fromLTRB(
        WpPageFrame.inset,
        WpPageFrame.titleTop,
        WpPageFrame.inset,
        0,
      ),
      child: WpPageHeader(title: title, trailing: trailing),
    );
  }
}

/// Thin animated bar at the top of the content panel.
///
/// Re-exported from [WpRecordingIndicatorBar] (lib/widgets/recording_indicator_bar.dart).
/// Kept as a comment anchor for git-blame readability.
