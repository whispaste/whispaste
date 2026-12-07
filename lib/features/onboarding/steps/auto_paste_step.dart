/// Content of the Auto-Paste onboarding page — the permission that lets a
/// transcript land at the cursor.
///
/// On macOS: walks the user through granting the Accessibility permission
/// so Auto-Paste can simulate ⌘V into the focused window. Watches the
/// shared [PasteCapabilityNotifier] for state, opens the macOS Settings
/// panel via the standard `x-apple.systempreferences:` deep link, and
/// polls for the capability to flip to [PasteCapabilityStatus.ready] while
/// the user toggles the setting in System Settings.
///
/// On Windows: Auto-Paste needs no extra permission in the 99% case — but
/// the factory default after-transcription action is clipboard-only, so the
/// step is where the feature is actually switched on. It renders the probe
/// verdict as a status card and a real, reversible choice: with Auto-Paste
/// off, an enable CTA (persists `clipboard_and_paste`); with it on, the
/// opt-out button back to clipboard-only. The remaining edge case is
/// UIPI/UAC-protected windows (e.g. Auto-Paste running un-elevated while
/// the focused target is an elevated process) — there the probe surfaces as
/// `permissionMissing` and the step shows a non-blocking warn card plus the
/// explicit Skip path (analogue to the macOS Skip).
///
/// On Linux: no permission prompt, but the same real choice as on Windows
/// (XP-5-05). Without write access to `/dev/uinput` the status card says so
/// and offers the one-time setup command to copy; switching Auto-Paste on
/// stays possible, the transcript then lands on the clipboard until the
/// access is set up. Sandboxed formats keep their package-specific hint, see
/// [LinuxPasteHint]. See `onboardingIncludesAutoPasteStep`.
///
/// The Skip path persists `afterTranscription = clipboard` (the codebase's
/// representation of "Auto-Paste off, copy still happens"); page navigation
/// is owned by the onboarding shell, so Skip is a pure mode choice and no
/// longer advances the flow itself. Polling is stopped on dispose so there
/// is never a leftover timer once the user leaves the step.
library;

import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../../core/config/settings_enums.dart';
import '../../../core/config/settings_labels.dart';
import '../../../core/config/settings_provider.dart';
import '../../../core/l10n/generated/app_localizations.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/onboarding/onboarding_surface.dart';
import '../../../core/theme/colors.dart';
import '../../settings/sections/linux_input_setup.dart';
import '../../../core/theme/tokens.dart';
import '../../../services/desktop_paste/desktop_paste_controller.dart';
import '../../../services/desktop_paste/linux_desktop_paste_controller.dart'
    show kSnapUinputConnectedHostMissingDetail, linuxUinputCopyCommand;
import '../../../services/desktop_paste/linux_package_format.dart';
import '../../../services/desktop_paste/linux_uinput_access.dart';
import '../../../services/paste/paste_capability_notifier.dart';
import '../../../services/paste/paste_policy.dart';
import '../../../services/paste/paster.dart';
import '../../../services/permissions/mic_permission_notifier.dart';
import '../../../services/permissions/permissions_overview_provider.dart';
import '../../../services/permissions/settings_window_placement.dart';
import '../../../services/permissions/snap_interface_service.dart';
import '../../../services/permissions/stale_entry_removal_guide.dart';
import '../../../services/permissions/tcc_entry_reset_confirm.dart';
import '../../../widgets/paste_capability_restart_banner.dart';
import '../../../widgets/wp_button.dart';
import '../../../widgets/wp_command_box.dart';
import '../../../widgets/wp_permission_row.dart';
import '../../../widgets/wp_page_notice.dart';
import '../../../widgets/wp_copy_feedback.dart';
import '../../settings/settings_widgets.dart' show kSettingRowInset;

/// Edge of the square status badge, from DESIGN.md's Quiet Status Rule
/// ("a tinted 32px icon badge plus copy"). Not a [WpIconSize] value — the
/// 32 there is an *icon* grade, and this is the badge the 16-px icon sits in.
const double _kStatusBadgeSize = 32;

class AutoPasteStep extends ConsumerStatefulWidget {
  const AutoPasteStep({super.key, this.showMicrophone = true});

  /// Whether the Windows body repeats the microphone card. The access page
  /// lists the microphone itself and embeds only the paste choice (#3048).
  final bool showMicrophone;

  @override
  ConsumerState<AutoPasteStep> createState() => _AutoPasteStepState();
}

class _AutoPasteStepState extends ConsumerState<AutoPasteStep> {
  static final _log = AppLogger('AutoPasteStep');

  /// Cached notifier reference so [dispose] can stop polling without
  /// touching `ref` — Riverpod forbids `ref` access after deactivation.
  PasteCapabilityNotifier? _cachedNotifier;

  /// Latest TCC repair attempt outcome, if any. Drives the inline banner
  /// that confirms a successful self-heal or surfaces an error so the user
  /// can retry. `null` means "no repair has run yet in this step".
  TccRepairResult? _lastRepairResult;

  /// Guard against double-tapping the repair button while the native call
  /// is still resolving. Re-enables once the result is bound to state.
  bool _repairInFlight = false;

  /// Guard against double-tapping the Grant CTA while the async sequence
  /// (`notifier.check(prompt: true)` → `startPolling` → settings deep-link)
  /// is still resolving. Re-enables once the chain completes — even on the
  /// error path — so the user can retry without re-mounting the step.
  bool _grantInFlight = false;

  /// Sticky latch: once the TCC-mismatch banner has surfaced for the first
  /// time in this step lifecycle, we don't want a duplicate
  /// `restart_hint.surfaced` breadcrumb every time the banner re-renders
  /// during the same mount. Re-set when the step is re-mounted via the
  /// fresh [State] instance.
  bool _restartHintEmitted = false;

  /// The user asked for the paste permission in this step: macOS "Allow"
  /// (also via repair) or the copied Linux setup command. Only then does a
  /// change to ready switch Auto-Paste on (see
  /// [shouldEnableAutoPasteAfterGrant]).
  bool _grantRequestedHere = false;

  /// Live check of the permission cards (Onboarding v6, S1). While the step is
  /// on screen both permissions are re-read every second, so a switch flipped
  /// in System Settings shows its checkmark within two seconds, without a click
  /// and without the user returning to the window first.
  Timer? _liveTimer;

  @override
  void initState() {
    super.initState();
    _emitBreadcrumb('step.mounted');
    // Probe once on mount without prompting so the UI immediately reflects
    // the current OS state. The shared notifier handles in-flight coalescing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _cachedNotifier = ref.read(pasteCapabilityNotifierProvider.notifier);
      _cachedNotifier!.check();
      _liveTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _liveCheck(),
      );
    });
  }

  @override
  void dispose() {
    // Polling lives in the shared notifier; stop it explicitly when the user
    // leaves the step so we don't keep a timer alive after navigation.
    // Use the cached reference because `ref` is unsafe in dispose().
    _liveTimer?.cancel();
    _cachedNotifier?.stopPolling();
    super.dispose();
  }

  /// One live tick: re-reads the microphone (every platform but Linux, which
  /// has no microphone card) and, where Auto-Paste is a permission, the
  /// capability until it reads ready. A failed read keeps the last shown
  /// status; the next tick tries again.
  void _liveCheck() {
    if (!mounted) return;
    final platform = defaultTargetPlatform;
    if (platform != TargetPlatform.linux) {
      unawaited(
        ref
            .read(micPermissionNotifierProvider.notifier)
            .check()
            .catchError((Object _) => false),
      );
    }
    // Linux only after the setup command was copied: from then on a working
    // /dev/uinput shows up without a click, the same as a macOS grant.
    if (platform != TargetPlatform.windows &&
        (platform != TargetPlatform.linux || _grantRequestedHere) &&
        ref.read(pasteCapabilityNotifierProvider).capability?.status !=
            PasteCapabilityStatus.ready) {
      unawaited(
        ref
            .read(pasteCapabilityNotifierProvider.notifier)
            .check()
            .catchError((Object _) {}),
      );
    }
  }

  Future<void> _onGrantPressed() async {
    if (_grantInFlight) return;
    _emitBreadcrumb('grant.requested');
    _grantRequestedHere = true;
    setState(() => _grantInFlight = true);
    _emitBreadcrumb('grant.busy_state_armed');
    try {
      final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);
      await notifier.requestGrant();
      // The deep-link has just been asked for; the window moves beside it
      // once System Settings is up (no-op off macOS).
      unawaited(placeBesideSystemSettings());
    } finally {
      if (mounted) {
        setState(() => _grantInFlight = false);
      }
    }
  }

  /// Microphone row action on the permission page. The notifier decides between
  /// the one-time OS dialog and the Settings deep-link, so the step only hands
  /// over the tap.
  void _onMicActionPressed() {
    final mic = ref.read(micPermissionNotifierProvider.notifier);
    // A hung status read is retried as a read; it must not spend the dialog.
    if (ref.read(micPermissionNotifierProvider).status ==
        MicPermissionStatus.unresponsive) {
      unawaited(mic.check());
      return;
    }
    unawaited(mic.request());
  }

  /// Runs the macOS TCC self-heal and — on success — chains into a fresh
  /// grant attempt so the user lands in the working sequence without having
  /// to click a second button. On failure the result is kept in
  /// [_lastRepairResult] so the inline banner can surface the error and let
  /// the user retry or skip.
  Future<void> _onRepairPressed() async {
    if (_repairInFlight) return;
    final capNotifier = ref.read(pasteCapabilityNotifierProvider.notifier);
    // The sandboxed build cannot reset its own entry — the guided removal
    // (ending in a relaunch) is its repair.
    if (capNotifier.requiresManualEntryRemoval) {
      await runStaleEntryRemovalGuide(
        l10n: L10n.of(context),
        notifier: capNotifier,
      );
      return;
    }
    final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);
    // No evidence of a stale entry: a reset would wipe a grant that is not
    // stale, so the only action is the Settings deep-link.
    if (!notifier.staleEntryResetCandidate) {
      await notifier.openAccessibilitySettings();
      return;
    }
    setState(() {
      _repairInFlight = true;
      _lastRepairResult = null;
    });
    TccRepairResult? result;
    try {
      result = await notifier.resetStaleEntry(
        confirmReset: () => confirmTccEntryReset(l10n: L10n.of(context)),
      );
    } on Exception catch (e, st) {
      _log.warning('Repair call threw', e, st);
      result = const TccRepairResult(
        accessibilityCleared: -1,
        appleEventsCleared: -1,
        error: 'exception',
      );
    }
    if (!mounted) return;
    // Declined in the confirmation dialog: nothing was reset.
    if (result == null) {
      setState(() => _repairInFlight = false);
      return;
    }
    setState(() {
      _lastRepairResult = result;
      _repairInFlight = false;
    });
    _emitBreadcrumb(
      'repair.invoked',
      data: {'result_kind': result.isSupported ? 'success' : 'failure'},
    );
    // On success: smoothly chain into a second grant attempt so the user
    // ends up in the working flow without having to click "Grant" again.
    // The result still shows in the banner so they understand what just
    // happened ("Cleared N stale entries — now retrying permission").
    if (result.isSupported) {
      await _onGrantPressed();
    }
  }

  /// Windows only: turns Auto-Paste on by persisting the after-transcription
  /// action. `clipboardAndPaste`, not `paste`: the clipboard keeps a copy of
  /// every transcript as the fallback for targets the keystroke bridge cannot
  /// reach (elevated/UIPI-protected windows), which is also what the step's
  /// caveat line promises.
  Future<void> _onEnableAutoPastePressed() async {
    _emitBreadcrumb('enabled');
    await ref
        .read(settingsProvider.notifier)
        .updateSettings(
          (s) => s.copyWith(
            afterTranscription:
                AfterTranscriptionAction.clipboardAndPaste.value,
          ),
        );
  }

  /// A grant asked for in this step took effect: Auto-Paste goes on, the way
  /// the Windows button and the .deb grant already do (maintainer 2026-10-31,
  /// 1a). Existing values elsewhere are never migrated.
  void _onCapabilityStatusChanged(
    PasteCapabilityStatus? previous,
    PasteCapabilityStatus? next,
  ) {
    final settings = ref.read(settingsProvider).value ?? AppSettings.defaults;
    // Only the first run sets the choice. A revision run or a review reopened
    // from Settings belongs to an existing install (maintainer 2026-11-02).
    final freshOnboarding =
        !settings.onboarding.onboardingCompleted &&
        !ref.read(onboardingManuallyOpenProvider) &&
        !ref.read(onboardingRevisionRunProvider);
    if (!shouldEnableAutoPasteAfterGrant(
      grantRequestedHere: _grantRequestedHere,
      previous: previous,
      next: next,
      current: settings.afterTranscriptionAction,
      freshOnboarding: freshOnboarding,
      // The first probe of the step (no previous state) on macOS finds a grant
      // that was there before this step. Windows and Linux have no such
      // grant; there the explicit switch is the only way on.
      alreadyGrantedAtStart:
          defaultTargetPlatform == TargetPlatform.macOS && previous == null,
    )) {
      return;
    }
    _emitBreadcrumb('grant.took_effect');
    unawaited(_onEnableAutoPastePressed());
  }

  /// Linux installs without the password grant (AppImage, Flatpak, tarball):
  /// the copied command is the user's request for the access.
  void _onSetupCommandCopied() {
    _grantRequestedHere = true;
  }

  /// .deb only: grants /dev/uinput through the password prompt (R-02),
  /// then re-checks and switches Auto-Paste on, which is what the user just
  /// agreed to.
  Future<void> _onGrantLinuxPressed(bool autoPasteEnabled) async {
    final result = await ref.read(linuxUinputAccessProvider).enable();
    if (!mounted) return;
    switch (result) {
      case UinputAccessChange.done:
        await ref.read(pasteCapabilityNotifierProvider.notifier).check();
        if (!autoPasteEnabled) await _onEnableAutoPastePressed();
      case UinputAccessChange.failed || UinputAccessChange.unavailable:
        showWpAppError(
          context,
          id: 'linux-uinput-grant-failed',
          message: L10n.of(context).linuxUinputGrantFailed,
        );
      case UinputAccessChange.cancelled:
        break;
    }
  }

  Future<void> _onSkipPressed() async {
    // Capture the grant-handoff bit BEFORE persisting the skip so the
    // breadcrumb describes the state the user actually skipped from.
    final sentToOsGrantFlow = ref
        .read(pasteCapabilityNotifierProvider)
        .sentToOsGrantFlow;
    _emitBreadcrumb(
      'skipped',
      data: {'sent_to_os_grant_flow': sentToOsGrantFlow},
    );
    // A later grant after the skip must not turn Auto-Paste on: the user
    // declined here, so the step stays on clipboard.
    _grantRequestedHere = false;
    // Skip explicitly disables Auto-Paste rather than silently leaving the
    // user in a half-state. "clipboard" is the codebase's encoding for
    // "transcript goes to clipboard, no automated paste". Navigation stays
    // with the onboarding shell — this is a mode choice, not an advance.
    await ref
        .read(settingsProvider.notifier)
        .updateSettings(
          (s) => s.copyWith(
            afterTranscription: AfterTranscriptionAction.clipboard.value,
          ),
        );
  }

  /// Emits a Sentry breadcrumb under the shared onboarding Auto-Paste
  /// category. Always carries the host `platform` tag so funnel queries can
  /// slice across macOS / Windows / Linux. PII-free by construction.
  void _emitBreadcrumb(String message, {Map<String, Object?> data = const {}}) {
    Sentry.addBreadcrumb(
      Breadcrumb(
        message: message,
        category: onboardingAutoPasteBreadcrumbCategory,
        level: SentryLevel.info,
        data: {'platform': _autoPastePlatformTag(), ...data},
      ),
    );
  }

  String _autoPastePlatformTag() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      _ => 'unknown',
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<PasteCapabilityStatus?>(
      pasteCapabilityNotifierProvider.select((s) => s.capability?.status),
      _onCapabilityStatusChanged,
    );
    // Branch on `defaultTargetPlatform` (not `dart:io` Platform) so widget
    // tests can simulate the Windows surface from a macOS / Linux test host
    // via `debugDefaultTargetPlatformOverride`. The macOS-only inner call
    // (`PasteCapabilityNotifier.requestGrant`) still guards with
    // `defaultTargetPlatform == TargetPlatform.macOS`, which is fine: those code paths only fire from
    // user-driven taps the Windows branch never exposes.
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    if (isWindows || defaultTargetPlatform == TargetPlatform.linux) {
      // Whether Auto-Paste is actually ON — i.e. the after-transcription
      // action injects the transcript at the cursor. The factory default is
      // clipboard-only, so a first run lands here with Auto-Paste *off*;
      // this page is where the choice is made (see [_WindowsBody]).
      final settings =
          ref.watch(settingsProvider).value ?? AppSettings.defaults;
      final autoPasteEnabled = switch (settings.afterTranscriptionAction) {
        AfterTranscriptionAction.paste ||
        AfterTranscriptionAction.clipboardAndPaste => true,
        AfterTranscriptionAction.clipboard ||
        AfterTranscriptionAction.nothing => false,
      };
      if (!isWindows) {
        return _LinuxBody(
          state: ref.watch(pasteCapabilityNotifierProvider),
          format: linuxPasteFormatForOnboarding(),
          snapUinputDisconnected: ref
              .watch(snapInterfacesProvider)
              .uinputDisconnected,
          autoPasteEnabled: autoPasteEnabled,
          canGrant: ref.watch(linuxUinputAccessProvider).canManage,
          onGrant: () => _onGrantLinuxPressed(autoPasteEnabled),
          onEnable: _onEnableAutoPastePressed,
          onSetupCommandCopied: _onSetupCommandCopied,
          onSkip: _onSkipPressed,
        );
      }
      return _WindowsBody(
        state: ref.watch(pasteCapabilityNotifierProvider),
        autoPasteEnabled: autoPasteEnabled,
        permissions: widget.showMicrophone
            ? ref.watch(permissionsOverviewProvider)
            : const [],
        onMicAction: _onMicActionPressed,
        onEnable: _onEnableAutoPastePressed,
        onSkip: _onSkipPressed,
      );
    }
    final state = ref.watch(pasteCapabilityNotifierProvider);
    final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);
    _cachedNotifier = notifier;
    // The grant hand-off happened and the permission still reads missing —
    // the state the recovery phase exists for. Formerly `notifier.needsRestart`,
    // which ties the whole phase to one *recovery* rather than to the
    // *situation*: on a live-probe (Developer-ID) build that flag is never
    // true, so the repair button — the only fix for a stale TCC entry pinned
    // to an older build's cdhash — became unreachable on exactly the build
    // that suffers from it.
    final showTccMismatchBanner = notifier.grantDidNotTakeEffect;
    // Whether a relaunch is a real recovery here. Only the cached-probe (MAS)
    // build can learn anything from a fresh process; see [needsRestart].
    final restartCanRecover = notifier.needsRestart;
    // Sticky-latch the `restart_hint.surfaced` breadcrumb so it fires exactly
    // once per step mount the first time the banner becomes visible — repeat
    // rebuilds while the banner is up must not spam Sentry. The latch is an
    // instance field, so a re-mount (fresh State) naturally resets it.
    if (showTccMismatchBanner && !_restartHintEmitted) {
      _restartHintEmitted = true;
      _emitBreadcrumb('restart_hint.surfaced');
    }
    return _MacOsBody(
      state: state,
      notifier: notifier,
      repairInFlight: _repairInFlight,
      grantInFlight: _grantInFlight,
      lastRepairResult: _lastRepairResult,
      showTccMismatchBanner: showTccMismatchBanner,
      restartCanRecover: restartCanRecover,
      permissions: ref.watch(permissionsOverviewProvider),
      onGrant: _onGrantPressed,
      onMicAction: _onMicActionPressed,
      onRepair: _onRepairPressed,
      onSkip: _onSkipPressed,
    );
  }
}

// =============================================================================
// macOS body — full Grant/Repair/Skip flow.
// =============================================================================

/// One permission card of the access page (Onboarding v6, S1): icon, name, one
/// purpose sentence and its own "Erlauben" button. The status (granted
/// checkmark) comes from [permissionsOverviewProvider], which the step keeps
/// fresh with a one-second live check while it is on screen.
Widget _permissionCard({
  required PermissionOverviewEntry entry,
  required L10n l10n,
  required bool grantInFlight,
  required VoidCallback onMicAction,
  Future<void> Function()? onGrant,
}) {
  final isMic = entry.id == PermissionOverviewId.microphone;
  return Semantics(
    container: true,
    identifier: 'onboarding-access-card-${isMic ? 'microphone' : 'auto-paste'}',
    child: WpPermissionRow(
      actionTestId:
          'onboarding-autopaste-permission-${entry.id.name.toLowerCase()}-action',
      id: isMic ? 'microphone' : 'auto-paste',
      icon: isMic ? LucideIcons.mic : LucideIcons.clipboardPaste,
      title: isMic ? l10n.permissionRowMicTitle : l10n.permissionRowPasteTitle,
      purpose: switch ((isMic, entry.status)) {
        (true, PermissionOverviewStatus.unresponsive) =>
          l10n.permissionRowMicNoResponse,
        (true, _) => l10n.permissionRowMicPurpose,
        _ => l10n.permissionRowPastePurpose,
      },
      status: entry.status,
      optional: entry.optional,
      actionLabel: switch (entry.status) {
        PermissionOverviewStatus.granted => null,
        PermissionOverviewStatus.unresponsive => l10n.actionRetry,
        _ => l10n.permissionRowAllow,
      },
      actionLoading: !isMic && grantInFlight,
      onAction: isMic
          ? onMicAction
          : (grantInFlight || onGrant == null
                ? null
                : () => unawaited(onGrant())),
    ),
  );
}

class _MacOsBody extends StatelessWidget {
  const _MacOsBody({
    required this.state,
    required this.notifier,
    required this.repairInFlight,
    required this.grantInFlight,
    required this.lastRepairResult,
    required this.showTccMismatchBanner,
    required this.restartCanRecover,
    required this.permissions,
    required this.onGrant,
    required this.onMicAction,
    required this.onRepair,
    required this.onSkip,
  });

  final PasteCapabilityState state;
  final PasteCapabilityNotifier notifier;
  final bool repairInFlight;
  final bool grantInFlight;
  final TccRepairResult? lastRepairResult;

  /// True when the parent has decided the recovery phase should be visible
  /// (driven by [PasteCapabilityNotifier.grantDidNotTakeEffect]). Threaded as
  /// a flag rather than recomputed inline so the parent owns the single source
  /// of truth and can co-locate the sticky-latch breadcrumb emission with the
  /// render decision.
  final bool showTccMismatchBanner;

  /// Whether a relaunch can actually recover the grant on this build
  /// ([PasteCapabilityNotifier.needsRestart]). Splits the recovery phase in
  /// two: the cached-probe (MAS) leg leads with the restart banner, the
  /// live-probe leg leads with the status card carrying the reset-the-entry
  /// hint, since a relaunch would only re-read the same stale TCC entry.
  final bool restartCanRecover;

  /// Every permission this page is about, microphone and Auto-Paste alike, so
  /// the user sees the whole picture in one place (see [_permissionRows]).
  final List<PermissionOverviewEntry> permissions;

  final Future<void> Function() onGrant;
  final VoidCallback onMicAction;
  final Future<void> Function() onRepair;
  final Future<void> Function() onSkip;

  /// One row per permission, above the phase body. Auto-Paste's row carries
  /// the grant action that used to sit under the status card; the card keeps
  /// the explanation and the way out.
  List<Widget> _permissionRows(L10n l10n) {
    return [
      for (final entry in permissions) ...[
        _permissionCard(
          entry: entry,
          l10n: l10n,
          grantInFlight: grantInFlight,
          onMicAction: onMicAction,
          onGrant: onGrant,
        ),
        const SizedBox(height: WpSpacing.xs),
      ],
      const SizedBox(height: WpSpacing.sm),
    ];
  }

  /// Phase the UI is currently rendering. Derived from `state.capability`
  /// and `state.pollingPhase` so the build is a pure function of state.
  _AutoPastePhase get _phase {
    final cap = state.capability;
    if (cap == null) return _AutoPastePhase.checking;
    if (cap.status == PasteCapabilityStatus.ready) {
      return _AutoPastePhase.granted;
    }
    if (cap.status == PasteCapabilityStatus.unsupported) {
      // Defensive: Linux returns before this point (see build), so the
      // capability status only reaches here on macOS and Windows.
      return _AutoPastePhase.intro;
    }
    if (showTccMismatchBanner) return _AutoPastePhase.troubleshoot;
    if (state.pollingPhase == PollingPhase.awaitingGrant) {
      return _AutoPastePhase.waiting;
    }
    return _AutoPastePhase.intro;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final textPrimary = WpColors.textPrimary;
    final textSecondary = WpColors.textSecondary;
    final textMuted = WpColors.textMuted;
    // Ticket 15: `okColor` where `successColor` used to be. A granted
    // permission is a state at rest — it is still granted tomorrow — and the
    // repair banner reports on a run that is over by the time it is read.
    // Neither is the instant *The Earned-Green Rule* keeps green for, and
    // both are the succeeding-flow register DESIGN.md answers with accent.
    final okColor = WpColors.accent;
    final warningColor = WpColors.warning;
    final errorColor = WpColors.error;

    final phase = _phase;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // No title here: Auto-Paste has its own page now and the page owns
        // the heading (see the overlay's page composition) — the same two
        // strings this block used to carry as a section label.
        //
        // -- Every permission on one page, then the phase body ------------
        // The recovery phases (waiting, troubleshoot) drop the rows: their
        // banner or card is the one status object, and the rows would push
        // the page past the fixed window (measured at text scale 1.3).
        if (phase != _AutoPastePhase.waiting &&
            phase != _AutoPastePhase.troubleshoot)
          ..._permissionRows(l10n),
        ..._buildPhase(
          phase: phase,
          l10n: l10n,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          textMuted: textMuted,
          okColor: okColor,
          warningColor: warningColor,
          errorColor: errorColor,
        ),
      ],
    );
  }

  List<Widget> _buildPhase({
    required _AutoPastePhase phase,
    required L10n l10n,
    required Color textPrimary,
    required Color textSecondary,
    required Color textMuted,
    required Color okColor,
    required Color warningColor,
    required Color errorColor,
  }) {
    // -- One page, five states of it -------------------------------------
    //
    // The five branches used to be five *pages*: `checking` was a lone status
    // line with no explanation and no control (the state a first run lands in
    // first, and the one it is most likely to be photographed in), `intro`
    // opened with a full-width CTA and no statement of where the permission
    // actually stood, `waiting` swapped the status card out for a different
    // card entirely, and `troubleshoot` stacked 492 px against `checking`'s
    // 189. Nothing was wrong with any one of them; there was simply no state
    // the page had been designed *to*, so every branch had invented its own
    // shape and the user re-read the page on each transition.
    //
    // There is one shape now, and only its contents change:
    //
    //   status card   — where the permission stands, always, with the same
    //                   badge geometry the Settings surface uses
    //   action        — the phase's single primary control, if it has one
    //   why           — what happens if the answer is no; constant while the
    //                   permission is missing, because that is exactly the
    //                   question the user is weighing in every one of those
    //                   states
    //   skip          — the way out, in every state that has one
    //
    // `granted` is the one deliberate exception and reads as a terminal: no
    // why (the caveat no longer applies) and no skip (there is nothing left
    // to skip). Everything else differs only in what the card says, which is
    // what makes the transitions read as one page updating rather than as
    // four pages taking turns.
    final skip = Align(
      alignment: AlignmentDirectional.centerStart,
      child: WpButton(
        testId: 'onboarding-autopaste-skip-button',
        label: l10n.onboardingPasteSkip,
        variant: WpButtonVariant.secondary,
        tone: WpButtonTone.neutral,
        onPressed: onSkip,
      ),
    );

    final why = Padding(
      padding: const EdgeInsetsDirectional.only(start: kSettingRowInset),
      child: Text(
        l10n.onboardingPasteWhyMac,
        textAlign: TextAlign.start,
        style: TextStyle(
          fontSize: WpTypography.small,
          color: textMuted,
          height: 1.4,
        ),
      ),
    );

    // Card contents per phase. `permissionMissing` is amber, not red: the
    // Quiet Status Rule reserves red for actual failures, and a permission
    // the user has simply not been asked for yet is not one — it is the
    // normal opening state of this page.
    final (
      IconData icon,
      Color color,
      Color tint,
      String title,
    ) = switch (phase) {
      _AutoPastePhase.checking => (
        LucideIcons.loaderCircle,
        textSecondary,
        WpColors.mutedActiveFill,
        l10n.onboardingPasteChipPending,
      ),
      _AutoPastePhase.granted => (
        LucideIcons.circleCheck,
        okColor,
        WpColors.accentActiveFill,
        l10n.onboardingPasteChipReady,
      ),
      _AutoPastePhase.waiting => (
        LucideIcons.squareCheckBig,
        warningColor,
        WpColors.warningActiveFill,
        l10n.onboardingPasteWaitingForGrantTitle,
      ),
      _AutoPastePhase.intro || _AutoPastePhase.troubleshoot => (
        LucideIcons.shieldAlert,
        warningColor,
        WpColors.warningActiveFill,
        l10n.onboardingPasteChipAction,
      ),
    };

    // The detail line is what turned a 640-px card holding three words into a
    // card holding its own explanation — the `waiting` phase's step-by-step
    // hint used to need a second card of its own for this (`_PollingHintCard`,
    // now gone), which is precisely how the page ended up with two different
    // card shapes for one job.
    // `null` on the phases whose title already says the whole thing —
    // `granted` in particular: the page header above this card already runs
    // [AppLocalizations.onboardingPasteSubtitle], so repeating it here would
    // print the same sentence twice on one screen, in the future tense, for a
    // permission the user has just granted.
    final String? detail = switch (phase) {
      _AutoPastePhase.waiting =>
        '${l10n.onboardingPasteWaitingForGrantHint}\n\n'
            '${l10n.onboardingAccessRemoveReAddHint}',
      // Live-probe leg of the recovery phase: no restart banner leads here, so
      // the card is the status object and has to say what went wrong. The
      // repair hint is exactly that sentence ("macOS remembers an old entry
      // and forgets the new approval") and it already names the fix the button
      // below performs.
      _AutoPastePhase.troubleshoot when !restartCanRecover =>
        l10n.pasteCapabilityRepairHint,
      _ => null,
    };

    final card = _PermissionStatusCard(
      icon: icon,
      color: color,
      tint: tint,
      title: title,
      detail: detail,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
    );

    // `intro` has no button of its own any more: its grant action is the
    // Auto-Paste row above the card, so the page does not carry two "allow"
    // buttons for the same permission.
    final actions = switch (phase) {
      _AutoPastePhase.troubleshoot => <Widget>[
        if (restartCanRecover) ...[
          // Start-inset like the status card — the banner is the branch's
          // status object and shares the same reading edge.
          Padding(
            padding: const EdgeInsetsDirectional.only(start: kSettingRowInset),
            child: WpPasteCapabilityRestartBanner(
              onRestart: () => notifier.restartForGrant(),
            ),
          ),
          // `sm`, not the page's `md`: these three are one recovery stack —
          // the problem, the fix, and the fallback with its outcome — so they
          // group tighter than the blocks the page separates with `md`. It is
          // also the only branch where that matters, because it is the only
          // one that stacks four things at once.
          const SizedBox(height: WpSpacing.sm),
        ],
        // Secondary fallback: reset the entry instead of restarting.
        // Surfaces the existing repair flow without giving it equal weight.
        Padding(
          padding: const EdgeInsetsDirectional.only(start: kSettingRowInset),
          child: WpButton(
            testId: 'onboarding-autopaste-repair-button',
            label: l10n.pasteCapabilityRepairButton,
            variant: WpButtonVariant.secondary,
            tone: WpButtonTone.neutral,
            icon: LucideIcons.wrench,
            isLoading: repairInFlight,
            onPressed: onRepair,
          ),
        ),
        if (lastRepairResult != null) ...[
          const SizedBox(height: WpSpacing.sm),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: kSettingRowInset),
            child: _RepairResultBanner(
              result: lastRepairResult!,
              errorColor: errorColor,
              okColor: okColor,
              textSecondary: textSecondary,
              l10n: l10n,
              onRestart: () => notifier.restartForGrant(),
            ),
          ),
        ],
      ],
      _ => const <Widget>[],
    };

    // One gap value between blocks (`md`) against one inside the card
    // (`xxs`) — 4:1, which is what makes the card read as one object and the
    // page as four. It used to run `sm` against `xs`, 1.5:1, close enough
    // that the Skip button looked like part of the block above it.
    // Granted: the Auto-Paste row above already carries the checkmark, so a
    // second "ready" card would repeat it (Onboarding v6 screen 3).
    if (phase == _AutoPastePhase.granted) return const [];
    return [
      // `troubleshoot` is the one phase whose leading block is not the card:
      // [WpPasteCapabilityRestartBanner] is already a status object — it
      // states what went wrong and carries the single action that fixes it —
      // so putting "action needed" in a card directly above it says the same
      // thing twice and costs the page 86 px it does not have (that branch
      // stacks banner + repair + result + skip and was the tallest state on
      // the page before any of this). The shape is unchanged: one status
      // object, then the action, then why, then the way out.
      // …which is why the suppression follows the banner, not the phase: on
      // the live-probe leg no banner leads, so dropping the card too would
      // leave the recovery with no status object at all — just a lone "Reset
      // entry" button under the page header, with nothing saying why.
      // `intro` and `checking` drop the card: the Auto-Paste row above already
      // states that status and carries the action, so the card would only
      // repeat it. At text scale 1.3 the page otherwise runs past the fixed
      // window.
      if (phase != _AutoPastePhase.intro &&
          phase != _AutoPastePhase.checking &&
          (phase != _AutoPastePhase.troubleshoot || !restartCanRecover)) ...[
        card,
        const SizedBox(height: WpSpacing.md),
      ],
      ...actions,
      if (actions.isNotEmpty) const SizedBox(height: WpSpacing.md),
      // …and the one phase that drops the why-line. Its job is to help a user
      // decide *whether* to grant; in `troubleshoot` that decision is behind
      // them — they granted, macOS did not take it, and the page's whole
      // content is now the recovery. Keeping it there also costs the tallest
      // branch on the page 81 px it does not have: with the line in, German
      // at text scale 1.3 ran 631 px against the 567 px the fixed window
      // offers (measured; see the troubleshoot fold tests, which now run at
      // every scale in `foldTextScales` rather than at 1.0 only).
      // `intro` and `checking` drop the why-line too: the Auto-Paste row says
      // the same ("the text lands on the clipboard").
      if (phase != _AutoPastePhase.troubleshoot &&
          phase != _AutoPastePhase.intro &&
          phase != _AutoPastePhase.checking) ...[
        why,
        const SizedBox(height: WpSpacing.md),
      ],
      skip,
    ];
  }
}

/// Discrete UI phases of the macOS Auto-Paste onboarding step. Derived from
/// `PasteCapabilityState` so the build method stays declarative — exactly
/// one branch renders at a time and each branch shows a single primary CTA.
enum _AutoPastePhase {
  /// Initial probe still resolving — show only a soft "one moment" card.
  checking,

  /// Permission is granted; render a success card and let the user advance.
  granted,

  /// Default missing-permission state: big "Continue" CTA + Skip.
  intro,

  /// `_onGrantPressed` armed polling; show the "tick the box" hint card
  /// while the OS settings pane is open.
  waiting,

  /// Polling timed out with the suspected TCC-cache mismatch; surface the
  /// big "Restart WhisPaste" CTA (inside the banner) with the reset button
  /// as a secondary fallback.
  troubleshoot,
}

// =============================================================================
// Windows body — minimal verify in the 99% case, non-blocking UIPI warn
// for the rare edge where the probe reports permissionMissing.
// =============================================================================

class _WindowsBody extends StatelessWidget {
  const _WindowsBody({
    required this.state,
    required this.autoPasteEnabled,
    required this.permissions,
    required this.onMicAction,
    required this.onEnable,
    required this.onSkip,
  });

  final PasteCapabilityState state;

  /// Only the microphone is a permission on Windows; Auto-Paste needs none and
  /// is decided by the choice below instead of a card with a grant button.
  final List<PermissionOverviewEntry> permissions;
  final VoidCallback onMicAction;

  /// Whether the persisted after-transcription action currently injects the
  /// transcript at the cursor. The factory default is clipboard-only, so the
  /// first run arrives here with this `false` — which is exactly why the
  /// page carries a real choice now: it used to announce "Auto-Paste ready /
  /// nothing to do here" while the feature it announced was off, and stayed
  /// off unless the user later found the Settings row for it.
  final bool autoPasteEnabled;
  final Future<void> Function() onEnable;
  final Future<void> Function() onSkip;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final cap = state.capability;
    // UIPI/UAC edge: the SendInput bridge cannot deliver keystrokes into an
    // elevated target window when WhisPaste itself runs un-elevated. We
    // surface this as a non-blocking warning — the user keeps the choice
    // between leaving Auto-Paste on or skipping to clipboard-only mode.
    final isUipiEdge = cap?.status == PasteCapabilityStatus.permissionMissing;

    final textPrimary = WpColors.textPrimary;
    final textSecondary = WpColors.textSecondary;
    final textMuted = WpColors.textMuted;
    // Accent, not green — see the macOS body above (Ticket 15).
    final okColor = WpColors.accent;
    final warningColor = WpColors.warning;

    // Same object as the macOS body renders, on purpose: this is one page in
    // the flow, and it had two private card classes of its own here — a
    // 20-px-icon verify card and a warn card — that said the same kind of
    // thing in a third and fourth shape. Windows now shows the page's status
    // card with a Windows status in it, so the two platforms differ in what
    // they say rather than in how the page is built.
    //
    // Two non-edge states, and the card flips between them so every tap on
    // this page answers with a visible state change:
    //  - Auto-Paste OFF (the factory default): "ready" card explaining what
    //    turning it on does, plus the enable CTA.
    //  - Auto-Paste ON: "on" card stating what now happens after each
    //    dictation, plus the opt-out button (the same `onboardingPasteSkip`
    //    wording the macOS flow and the UIPI edge use).
    // Each state shows only the transition it can make, which is what keeps
    // a mis-tap harmless — the card says what changed, and the way back is
    // on the same page.
    final card = isUipiEdge
        ? _PermissionStatusCard(
            icon: LucideIcons.triangleAlert,
            color: warningColor,
            tint: WpColors.warningActiveFill,
            // Titleless on purpose — see [_PermissionStatusCard.title]. UIPI
            // is a caveat about *some* target windows, not a task: Auto-Paste
            // works in every non-elevated app, and the correct default here is
            // to do nothing. "Action needed" would be a lie with a button-less
            // card under it.
            title: null,
            detail: l10n.onboardingPasteWhyWinUipi,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          )
        : _PermissionStatusCard(
            icon: LucideIcons.circleCheck,
            color: okColor,
            tint: WpColors.accentActiveFill,
            title: autoPasteEnabled
                ? l10n.onboardingPasteWinOnTitle
                : l10n.onboardingPasteChipReady,
            detail: autoPasteEnabled
                ? l10n.onboardingPasteWinOnDetail
                : l10n.onboardingPasteWhyWin,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          );

    // The elevated-apps caveat, in the macOS body's "why" register (muted,
    // start-inset): it is the one Windows-specific fact worth knowing about
    // Auto-Paste, and it holds in both non-edge states.
    final adminCaveat = Padding(
      padding: const EdgeInsetsDirectional.only(start: kSettingRowInset),
      child: Text(
        l10n.onboardingPasteWinAdminCaveat,
        textAlign: TextAlign.start,
        style: TextStyle(
          fontSize: WpTypography.small,
          color: textMuted,
          height: 1.4,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // No title — the page owns the heading (see the macOS body).
        for (final entry in permissions.where(
          (e) => e.id == PermissionOverviewId.microphone,
        )) ...[
          _permissionCard(
            entry: entry,
            l10n: l10n,
            grantInFlight: false,
            onMicAction: onMicAction,
          ),
          const SizedBox(height: WpSpacing.sm),
        ],
        card,
        if (isUipiEdge) ...[
          // The UIPI edge keeps its original shape: warn card + the explicit
          // opt-out, nothing else.
          const SizedBox(height: WpSpacing.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: WpButton(
              testId: 'onboarding-autopaste-skip-button',
              label: l10n.onboardingPasteSkip,
              variant: WpButtonVariant.secondary,
              tone: WpButtonTone.neutral,
              onPressed: onSkip,
            ),
          ),
        ] else if (!autoPasteEnabled) ...[
          const SizedBox(height: WpSpacing.md),
          // A `primary` WpButton, not a hero — same one-loud-action split as
          // the macOS Grant CTA directly above in this file.
          Padding(
            padding: const EdgeInsetsDirectional.only(start: kSettingRowInset),
            child: SizedBox(
              width: double.infinity,
              child: WpButton(
                testId: 'onboarding-autopaste-win-enable',
                label: l10n.onboardingPasteWinEnableCta,
                variant: WpButtonVariant.primary,
                onPressed: onEnable,
              ),
            ),
          ),
          const SizedBox(height: WpSpacing.md),
          adminCaveat,
        ] else ...[
          const SizedBox(height: WpSpacing.md),
          adminCaveat,
          const SizedBox(height: WpSpacing.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: WpButton(
              testId: 'onboarding-autopaste-skip-button',
              label: l10n.onboardingPasteSkip,
              variant: WpButtonVariant.secondary,
              tone: WpButtonTone.neutral,
              onPressed: onSkip,
            ),
          ),
        ],
      ],
    );
  }
}

/// Linux: the Windows choice plus the honest uinput state (XP-5-05).
class _LinuxBody extends StatelessWidget {
  const _LinuxBody({
    required this.state,
    required this.format,
    this.snapUinputDisconnected = false,
    required this.autoPasteEnabled,
    required this.canGrant,
    required this.onGrant,
    required this.onEnable,
    required this.onSetupCommandCopied,
    required this.onSkip,
  });

  final PasteCapabilityState state;

  /// Whether this install grants the access itself (the .deb, R-02).
  final bool canGrant;
  final Future<void> Function() onGrant;

  /// How the app was installed, or null when that cannot be detected.
  final LinuxPackageFormat? format;

  /// Whether `snapctl is-connected uinput` confirmed a disconnected Snap plug.
  final bool snapUinputDisconnected;

  /// See [_WindowsBody.autoPasteEnabled].
  final bool autoPasteEnabled;
  final Future<void> Function() onEnable;

  /// The setup command was copied; see [_AutoPasteStepState._onSetupCommandCopied].
  final VoidCallback onSetupCommandCopied;
  final Future<void> Function() onSkip;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    // On Linux `permissionMissing` means this user cannot write to
    // /dev/uinput. Only the user can fix that (with sudo), so the page names
    // it and hands over the command instead of claiming Auto-Paste works.
    final status = state.capability?.status;
    final detail = state.capability?.detail;
    final snapHostRuleOnly = detail == kSnapUinputConnectedHostMissingDetail;
    final setupNeeded =
        status == PasteCapabilityStatus.permissionMissing ||
        (status == PasteCapabilityStatus.unsupported && snapUinputDisconnected);
    // No /dev/uinput node at all (`unsupported`): no command can fix that
    // from here, so the page says so instead of showing the ready card.
    final unavailable =
        status == PasteCapabilityStatus.unsupported && !setupNeeded;
    final linuxCommand = linuxUinputCopyCommand(
      format ?? LinuxPackageFormat.native,
      capabilityDetail: detail,
    );
    // Clipboard fallback applies whenever the paste itself cannot work yet.
    final blocked = setupNeeded || unavailable;
    final textPrimary = WpColors.textPrimary;
    final textSecondary = WpColors.textSecondary;
    final textMuted = WpColors.textMuted;
    const inset = EdgeInsetsDirectional.only(start: kSettingRowInset);

    final card = setupNeeded
        ? _PermissionStatusCard(
            icon: LucideIcons.triangleAlert,
            color: WpColors.warning,
            tint: WpColors.warningActiveFill,
            title: null,
            detail: l10n.pasteFailureLinuxUinputHint,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          )
        : unavailable
        ? _PermissionStatusCard(
            icon: LucideIcons.triangleAlert,
            color: WpColors.warning,
            tint: WpColors.warningActiveFill,
            // On Linux the state is about this system, not the platform.
            title: defaultTargetPlatform == TargetPlatform.linux
                ? l10n.pasteCapabilityUnavailableLinux
                : l10n.pasteCapabilityUnsupported,
            // The text still reaches the user: the clipboard, then a paste key.
            detail: l10n.onboardingPasteLinuxUnavailableDetail(
              pasteShortcutLabel(l10n: l10n),
            ),
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          )
        : status == null
        ? _PermissionStatusCard(
            icon: LucideIcons.loaderCircle,
            color: WpColors.accent,
            tint: WpColors.accentActiveFill,
            title: l10n.pasteCapabilityCheckTitle,
            detail: null,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          )
        : _PermissionStatusCard(
            icon: LucideIcons.circleCheck,
            color: WpColors.accent,
            tint: WpColors.accentActiveFill,
            title: autoPasteEnabled
                ? l10n.onboardingPasteWinOnTitle
                : l10n.onboardingPasteChipReady,
            detail: autoPasteEnabled
                ? l10n.onboardingPasteWinOnDetail
                : l10n.onboardingPasteWhyWin,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // No title — the page owns the heading (see the macOS body).
        card,
        if (setupNeeded) ...[
          const SizedBox(height: WpSpacing.sm),
          // The command runs with sudo, so it is shown, not only copied.
          Padding(
            padding: inset,
            child: WpCommandBox(
              command: linuxCommand,
              textKey: const ValueKey('onboarding-autopaste-linux-command'),
            ),
          ),
          const SizedBox(height: WpSpacing.sm),
          Padding(
            padding: inset,
            child: Text(
              l10n.linuxUinputConsentDetail,
              key: const ValueKey('onboarding-autopaste-linux-consent'),
              style: TextStyle(
                fontSize: WpTypography.small,
                color: textSecondary,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: WpSpacing.sm),
          Padding(
            padding: inset,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: canGrant
                  ? WpButton(
                      testId: 'onboarding-autopaste-linux-grant-button',
                      label: l10n.linuxUinputGrantButton,
                      icon: LucideIcons.shield,
                      variant: WpButtonVariant.secondary,
                      onPressed: onGrant,
                    )
                  : WpCopyButton(
                      testId: 'onboarding-autopaste-linux-copy-command',
                      label: l10n.pasteFailureLinuxUinputCopy,
                      variant: WpButtonVariant.secondary,
                      text: () => linuxCommand,
                      onCopied: onSetupCommandCopied,
                    ),
            ),
          ),
          // Sandboxed installs need more than the udev rule (Flatpak device
          // access, the snap interface); their hint explains it. Once the Snap
          // uinput plug is already connected, explain that only the host rule
          // remains instead of asking for `snap connect` again.
          if (snapHostRuleOnly) ...[
            const SizedBox(height: WpSpacing.sm),
            Padding(
              padding: inset,
              child: Text(
                l10n.snapUinputHostRuleHint,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: textSecondary),
              ),
            ),
          ] else if (format != LinuxPackageFormat.native) ...[
            const SizedBox(height: WpSpacing.sm),
            Padding(
              padding: inset,
              child: LinuxPasteHint(
                format: format,
                l10n: l10n,
                includeNative: false,
              ),
            ),
          ],
        ],
        // Only Snap has a fix without the device: connecting the uinput
        // interface. Native and Flatpak need a device that does not exist here.
        if (unavailable && format == LinuxPackageFormat.snap) ...[
          const SizedBox(height: WpSpacing.sm),
          Padding(
            padding: inset,
            child: LinuxPasteHint(
              format: format,
              l10n: l10n,
              includeNative: false,
            ),
          ),
        ],
        // Optional setups the user starts: desktop permission, GNOME extension.
        const LinuxInputSetup(idPrefix: 'onboarding'),
        const SizedBox(height: WpSpacing.md),
        if (!autoPasteEnabled && !unavailable)
          // Switching on stays possible without the access: the transcript
          // then goes to the clipboard, and the notice below says so.
          Padding(
            padding: inset,
            child: SizedBox(
              width: double.infinity,
              child: WpButton(
                testId: 'onboarding-autopaste-linux-enable-button',
                label: l10n.onboardingPasteWinEnableCta,
                variant: WpButtonVariant.primary,
                onPressed: onEnable,
              ),
            ),
          )
        else ...[
          if (autoPasteEnabled && blocked) ...[
            Padding(
              padding: inset,
              child: Text(
                l10n.onboardingPasteLinuxClipboardFallback,
                key: const ValueKey(
                  'onboarding-autopaste-linux-fallback-notice',
                ),
                style: TextStyle(
                  fontSize: WpTypography.small,
                  color: textMuted,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: WpSpacing.md),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: WpButton(
              testId: 'onboarding-autopaste-skip-button',
              label: l10n.onboardingPasteSkip,
              variant: WpButtonVariant.secondary,
              tone: WpButtonTone.neutral,
              onPressed: onSkip,
            ),
          ),
        ],
      ],
    );
  }
}

/// Where the Auto-Paste permission stands, in the shape DESIGN.md's Quiet
/// Status Rule prescribes: a neutral card, a 32-px icon badge tinted to 12 %
/// of the status hue, a 13-px title and an optional secondary line — the same
/// object `paste_capability_indicator.dart` renders in Settings, so the
/// permission looks the same in both places the user meets it.
///
/// It replaces a card that was a bare 20-px icon plus one 14/600 label on a
/// full-width surface. That is what made the page read as empty rather than
/// as quiet: the card was the width of the page and carried three words, and
/// the badge — the element the rule makes responsible for *carrying* status —
/// was not there at all. Width is not the fix (the page's head and body have
/// to end on the same edge, so the card stays full-bleed); content is.
class _PermissionStatusCard extends StatelessWidget {
  const _PermissionStatusCard({
    required this.icon,
    required this.color,
    required this.tint,
    required this.title,
    required this.detail,
    required this.textPrimary,
    required this.textSecondary,
  });

  final IconData icon;

  /// Status hue for the glyph, and [tint] its 12 % rung for the badge fill.
  /// Passed rather than derived: the phase that owns the state also owns what
  /// the state *means*, and deriving a colour from an icon here would put
  /// that decision in two places.
  final Color color;
  final Color tint;

  /// `null` turns the card into a *statement* card: no status label, just the
  /// badge and [detail]. The Windows UIPI edge needs exactly that — the state
  /// there is a caveat, not a task, and every status label this app owns
  /// ("action needed", "pending", "ready") would either demand work the user
  /// cannot do or claim a readiness that branch does not have. A titleless
  /// card keeps that honest without a new string in three locales.
  final String? title;

  /// Secondary line. `null` on the phases whose title already says the whole
  /// thing — a card padded out with a restatement is the same emptiness with
  /// more words in it.
  final String? detail;

  final Color textPrimary;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    // ── Why onboarding takes `floatingSurface` and not `cardFill` ─────────
    //
    // Ticket 15 puts the narrative screens on the card material. About takes
    // the translucent `cardFill`, because it sits inside the content panel
    // with the one ambient running live underneath it. Onboarding cannot:
    // the flow covers the whole window with a flat, opaque
    // `WpColors.background` (`onboarding_overlay.dart`, deliberately no blur
    // and no scrim), and a 3–5 % frost tint over near-black is the "rounding
    // error, not a material" case `floatingSurface`'s own doc comment
    // describes. So these surfaces take the *pre-composited* spelling of the
    // same recipe — same hue, same `cardEdgeHighlight` rim.
    //
    // No shadow, though. `floatingSurface` is where the app's one remaining
    // shadow is spent, but that is a property of *floating*, not of the
    // colour: these cards sit in the page's own plane, and depth here is
    // still position plus the lit rim (*The Depth-Source Rule*).
    //
    // Two spellings of one material, because the grounds differ. Do not
    // "fix" this back to `cardFill`.
    final surface = WpColors.floatingSurface;
    final border = WpColors.cardEdgeHighlight;

    // Start-inset like the page heading above and the why-line below: every
    // text block on this page starts `kSettingRowInset` into the frame (the
    // shared reading edge), and the card used to start at the bare frame
    // edge — 12 px left of everything else, reading as an overhang. Inside
    // the card class rather than at the call sites so every phase and both
    // platform bodies stay on one edge.
    return Container(
      width: double.infinity,
      margin: const EdgeInsetsDirectional.only(start: kSettingRowInset),
      padding: const EdgeInsets.symmetric(
        horizontal: WpSpacing.md,
        vertical: WpSpacing.md,
      ),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: WpRadius.borderMd,
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: _kStatusBadgeSize,
            height: _kStatusBadgeSize,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: WpRadius.borderSm,
            ),
            child: Center(
              child: Icon(icon, size: WpIconSize.sm, color: color),
            ),
          ),
          const SizedBox(width: WpSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(
                    title!,
                    style: TextStyle(
                      fontSize: WpTypography.body,
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                if (detail != null) ...[
                  if (title != null) const SizedBox(height: WpSpacing.xxs),
                  Text(
                    detail!,
                    // Metadata under a title (12 px), but body when it *is*
                    // the message — the 13-px Baseline Rule steps down for a
                    // second line, not for the only line on the card.
                    style: TextStyle(
                      fontSize: title == null
                          ? WpTypography.body
                          : WpTypography.small,
                      color: textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          // No spinner, deliberately. The card carried an (unused) polling
          // indicator, and wiring it up to `checking`/`waiting` is the
          // obvious way to show "something is happening" — but a
          // never-ending animation on an onboarding page is an animation the
          // golden capture and every `pumpAndSettle` in the flow's tests wait
          // on forever, and it is louder than this app's motion register
          // allows for a state that resolves in milliseconds. Progress is
          // carried by the badge glyph and the copy instead: `checking`
          // shows the loader mark and says the access is pending, `waiting`
          // shows a checkbox mark and says which box to tick.
        ],
      ),
    );
  }
}

class _RepairResultBanner extends StatelessWidget {
  const _RepairResultBanner({
    required this.result,
    required this.errorColor,
    required this.okColor,
    required this.textSecondary,
    required this.l10n,
    required this.onRestart,
  });

  final TccRepairResult result;
  final Color errorColor;

  /// Accent, not green (Ticket 15). By the time this banner is read the
  /// repair run is over and its result is a standing fact on the page.
  final Color okColor;
  final Color textSecondary;
  final L10n l10n;

  /// Routed through [PasteCapabilityNotifier.restartForGrant] so the
  /// cross-process restart marker is set before the relaunch — same as every
  /// other grant-driven restart surface.
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    final ok = result.isSupported;
    final color = ok ? okColor : errorColor;
    final icon = ok ? LucideIcons.circleCheck : LucideIcons.circleAlert;
    // Special-case "supported but nothing actually cleared": the generic
    // pluralised "0 entries removed" copy reads as a no-op, while the
    // honest message is "we couldn't clean anything — your reliable next
    // step is restarting WhisPaste". Route the user there explicitly.
    final nothingCleared =
        ok &&
        result.accessibilityCleared == 0 &&
        result.appleEventsCleared == 0;
    final String message;
    if (!ok) {
      message = l10n.pasteCapabilityRepairFailed;
    } else if (nothingCleared) {
      message = l10n.pasteCapabilityRepairNothingToClear;
    } else {
      message = l10n.pasteCapabilityRepairDone(
        result.accessibilityCleared.clamp(0, 999) +
            result.appleEventsCleared.clamp(0, 999),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: WpIconSize.sm, color: color),
            const SizedBox(width: WpSpacing.xs),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: WpTypography.small,
                  color: textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        // Offer the restart shortcut whenever the repair didn't actually
        // clear anything — that's the case where macOS won't re-evaluate
        // trust without a fresh process, so the only reliable recovery is
        // relaunching WhisPaste.
        if (nothingCleared) ...[
          const SizedBox(height: WpSpacing.sm),
          WpButton(
            testId: 'onboarding-autopaste-restart-button',
            label: l10n.pasteCapabilityRestartButton,
            variant: WpButtonVariant.secondary,
            tone: WpButtonTone.neutral,
            icon: LucideIcons.rotateCw,
            onPressed: onRestart,
          ),
        ],
      ],
    );
  }
}

/// Test seam: forces the Linux package format the onboarding hint uses.
@visibleForTesting
LinuxPackageFormat? debugLinuxPackageFormatOverride;

/// The format the Linux onboarding hint describes: the override when a test
/// set one, otherwise detected from this process (environment, executable
/// path and the runtime's marker files).
LinuxPackageFormat? linuxPasteFormatForOnboarding() {
  final override = debugLinuxPackageFormatOverride;
  if (override != null) return override;
  // Without an executable path neither a snap nor a native install can be
  // told apart, so the caller shows the hint for every format.
  if (Platform.resolvedExecutable.isEmpty) return null;
  final env = Platform.environment;
  final appImage = env['APPIMAGE'] ?? '';
  return linuxPackageFormatFrom(
    env: env,
    executable: Platform.resolvedExecutable,
    flatpakInfoPresent: File('/.flatpak-info').existsSync(),
    appImageFilePresent: appImage.isNotEmpty && File(appImage).existsSync(),
  );
}

String linuxPasteHintText(L10n l10n, LinuxPackageFormat format) =>
    switch (format) {
      LinuxPackageFormat.native => l10n.onboardingPasteLinuxNative,
      LinuxPackageFormat.flatpak => l10n.onboardingPasteLinuxFlatpak,
      LinuxPackageFormat.snap => l10n.onboardingPasteLinuxSnap,
      LinuxPackageFormat.appimage => l10n.onboardingPasteLinuxAppImage,
    };

/// The Linux Auto-Paste hint. Shows the text for [format]; when the install
/// cannot be detected ([format] is null) it shows the hint for every format.
class LinuxPasteHint extends StatelessWidget {
  const LinuxPasteHint({
    super.key,
    required this.format,
    required this.l10n,
    this.includeNative = true,
  });

  final LinuxPackageFormat? format;
  final L10n l10n;

  /// Whether the undetected case lists the native hint too. The onboarding
  /// page leaves it out: it already shows the real uinput state.
  final bool includeNative;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: WpColors.textSecondary);
    final formats = format == null
        ? [
            for (final f in LinuxPackageFormat.values)
              if (includeNative || f != LinuxPackageFormat.native) f,
          ]
        : [format!];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Selectable, so the commands in the hint can be copied.
        for (final f in formats)
          Semantics(
            container: true,
            identifier: 'onboarding-autopaste-linux-hint-${f.name}',
            child: SelectableText(linuxPasteHintText(l10n, f), style: style),
          ),
      ],
    );
  }
}
