/// Live capability indicator for Auto-Paste — shown in the After
/// Transcription settings section.
///
/// Thin presentational widget: all probe/poll/repair logic lives in
/// [PasteCapabilityNotifier]. The widget only reads notifier state and
/// dispatches user intents (test, grant, repair, open settings) back to it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/accessibility/announce.dart';
import '../core/l10n/generated/app_localizations.dart';
import '../features/settings/widgets/settings_notice.dart';
import '../core/theme/colors.dart';
import '../core/theme/tokens.dart';
import '../features/onboarding/steps/auto_paste_step.dart'
    show linuxPasteFormatForOnboarding;
import '../services/desktop_paste/linux_desktop_paste_controller.dart'
    show
        kLinuxPortalCapabilityDetail,
        kSnapUinputConnectedHostMissingDetail,
        linuxUinputCopyCommand,
        linuxUinputRemoveCommand;
import '../services/desktop_paste/linux_uinput_access.dart';
import '../services/desktop_paste/linux_package_format.dart';
import '../services/paste/paste_capability_notifier.dart';
import '../services/permissions/snap_interface_service.dart';
import '../services/permissions/stale_entry_removal_guide.dart';
import '../services/permissions/tcc_entry_reset_confirm.dart';
import '../services/paste/paster.dart';
import 'paste_capability_restart_banner.dart';
import 'wp_button.dart';
import 'wp_command_box.dart';
import 'wp_copy_feedback.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where this card's notices show ([showSettingsNotice]).
const _kNoticeArea = 'paste';

class WpPasteCapabilityIndicator extends ConsumerStatefulWidget {
  const WpPasteCapabilityIndicator({super.key});

  @override
  ConsumerState<WpPasteCapabilityIndicator> createState() =>
      _WpPasteCapabilityIndicatorState();
}

class _WpPasteCapabilityIndicatorState
    extends ConsumerState<WpPasteCapabilityIndicator> {
  bool _busy = false;
  bool _showTroubleshoot = false;

  /// Whether the .deb's own udev rule is installed (R-02); only then can
  /// the card remove it again.
  bool _linuxGranted = false;
  late final void Function() _releaseWatch;

  @override
  void initState() {
    super.initState();
    // Keep the status live while this card is on screen (30 s recheck).
    _releaseWatch = ref
        .read(pasteCapabilityNotifierProvider.notifier)
        .watchWhileVisible();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _run(() => ref.read(pasteCapabilityNotifierProvider.notifier).check());
      unawaited(_loadLinuxGrant());
    });
  }

  @override
  void dispose() {
    _releaseWatch();
    super.dispose();
  }

  /// Linux, ready, and the access is the .deb's own rule (see [_loadLinuxGrant]).
  bool _linuxRemovable(PasteCapability cap) =>
      cap.status == PasteCapabilityStatus.ready &&
      defaultTargetPlatform == TargetPlatform.linux &&
      _linuxGranted;

  /// Linux, ready, and only a copied command can take the access back: the
  /// install has no helper, so the app never held the grant itself (R-02).
  /// A portal grant is withdrawn in the Linux input setup instead.
  String? _linuxRemoveCommand(PasteCapability cap) {
    if (cap.status != PasteCapabilityStatus.ready ||
        cap.detail == kLinuxPortalCapabilityDetail ||
        defaultTargetPlatform != TargetPlatform.linux) {
      return null;
    }
    final access = ref.read(linuxUinputAccessProvider);
    if (access.canManage) return null;
    return linuxUinputRemoveCommand(
      _linuxFormat,
      hostRule: access.hostRuleInstalled,
    );
  }

  Future<void> _loadLinuxGrant() async {
    if (defaultTargetPlatform != TargetPlatform.linux) return;
    final access = ref.read(linuxUinputAccessProvider);
    if (!access.canManage) return;
    final granted = await access.isGranted();
    if (mounted) setState(() => _linuxGranted = granted);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _repair() async {
    if (defaultTargetPlatform != TargetPlatform.macOS) return;
    final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);
    // The sandboxed build cannot reset its own entry — the guided removal
    // is its repair.
    if (notifier.requiresManualEntryRemoval) {
      await runStaleEntryRemovalGuide(
        l10n: L10n.of(context),
        notifier: notifier,
      );
      return;
    }
    // Without evidence of a stale entry the only honest action is the
    // Settings deep-link: a reset would wipe a grant that is not even stale.
    if (!notifier.staleEntryResetCandidate) {
      await notifier.openAccessibilitySettings();
      return;
    }
    await _run(() async {
      final result = await notifier.resetStaleEntry(
        confirmReset: () => confirmTccEntryReset(l10n: L10n.of(context)),
      );
      // Declined in the dialog: nothing was reset, nothing to report.
      if (!mounted || result == null) return;
      final l10n = L10n.of(context);
      final cleared =
          result.accessibilityCleared.clamp(0, 999) +
          result.appleEventsCleared.clamp(0, 999);
      final message = result.isSupported
          ? l10n.pasteCapabilityRepairDone(cleared)
          : l10n.pasteCapabilityRepairFailed;
      // A failed permission reset must not look like a successful one: the
      // failure stays until it is closed, the result closes itself.
      showSettingsNotice(
        context,
        area: _kNoticeArea,
        id: result.isSupported ? 'repair-done' : 'repair-failed',
        message: message,
        failed: !result.isSupported,
        confirmFor: const Duration(seconds: 8),
      );
      // Re-check capability without prompting so the indicator reflects the
      // post-reset state (will likely still be "missing" until the next
      // paste triggers the fresh prompt).
      await notifier.check();
    });
  }

  /// Shown only when the user has to act (permission missing, restart needed,
  /// Wayland or unsupported). A ready capability renders nothing, the way other
  /// apps stay quiet when everything works, except a .deb access WhisPaste
  /// granted itself, which can be taken back here. A status that is still
  /// unknown renders nothing either.
  @override
  Widget build(BuildContext context) {
    // The notice sits outside the card: a repair can make the card vanish.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCardOrNothing(context),
        const SettingsNoticeSlot(area: _kNoticeArea),
      ],
    );
  }

  Widget _buildCardOrNothing(BuildContext context) {
    final cap = ref.watch(pasteCapabilityNotifierProvider).capability;
    if (cap == null) return const SizedBox.shrink();
    if (cap.status == PasteCapabilityStatus.ready &&
        !_linuxRemovable(cap) &&
        _linuxRemoveCommand(cap) == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WpSpacing.sm,
        WpSpacing.sm,
        WpSpacing.sm,
        WpSpacing.xs,
      ),
      child: _buildCard(context),
    );
  }

  Widget _buildCard(BuildContext context) {
    final l10n = L10n.of(context);
    final capState = ref.watch(pasteCapabilityNotifierProvider);
    final cap = capState.capability;
    final notifier = ref.read(pasteCapabilityNotifierProvider.notifier);

    final missing =
        cap?.status == PasteCapabilityStatus.permissionMissing &&
        defaultTargetPlatform == TargetPlatform.macOS;
    final snapUinputDisconnected = ref
        .watch(snapInterfacesProvider)
        .uinputDisconnected;
    // Linux: the uinput device needs a one-time udev rule that only the user
    // can install. The failed-paste notification leads here (XP-5-06), so the
    // card hands over the command instead of the macOS grant flow. Inside a
    // Snap with a disconnected uinput plug, /dev/uinput may be hidden from the
    // sandbox (`unsupported`); connecting the plug is still the setup step.
    final linuxSetupNeeded =
        defaultTargetPlatform == TargetPlatform.linux &&
        (cap?.status == PasteCapabilityStatus.permissionMissing ||
            (cap?.status == PasteCapabilityStatus.unsupported &&
                snapUinputDisconnected));
    final snapHostRuleOnly =
        cap?.detail == kSnapUinputConnectedHostMissingDetail;
    final linuxCommand = linuxUinputCopyCommand(
      _linuxFormat,
      capabilityDetail: cap?.detail,
    );
    final linuxAccess = ref.watch(linuxUinputAccessProvider);
    final linuxRemovable = cap != null && _linuxRemovable(cap);
    final linuxRemoveCommand = cap == null ? null : _linuxRemoveCommand(cap);
    final waiting =
        _busy || capState.pollingPhase == PollingPhase.awaitingGrant;

    // Restart-first: the grant demonstrably happened but this running process
    // can't see it yet (stale in-process TCC view — macOS only re-evaluates
    // on a fresh launch). Showing the regular "not yet allowed" card here
    // would gaslight the user into granting again, so the prominent restart
    // banner replaces the status card entirely; the collapsed troubleshoot
    // section stays reachable for the rare repair/test edge cases.
    if (missing && notifier.needsRestart) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WpPasteCapabilityRestartBanner(
            onRestart: () => notifier.restartForGrant(),
          ),
          const SizedBox(height: WpSpacing.xxs),
          _buildTroubleshoot(context, l10n, notifier),
        ],
      );
    }

    final status = _resolveStatus(
      cap,
      l10n,
      restartIneffective: notifier.restartWasIneffective,
      snapUinputDisconnected: snapUinputDisconnected,
    );

    // Neutral card + tinted icon badge: status is carried by the badge and
    // the copy, not by flooding the whole surface with a status colour —
    // matches the onboarding cards and the quiet macOS-Settings register.
    final surface = (WpColors.surfaceVariant).withValues(alpha: 0.5);
    final border = WpColors.borderSubtle;
    final textSecondary = WpColors.textSecondary;

    return Container(
      key: const ValueKey('settings-paste-capability-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(WpSpacing.md),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: WpRadius.borderMd,
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: status.color.withValues(alpha: 0.12),
                  borderRadius: WpRadius.borderSm,
                ),
                child: Center(
                  child: Icon(
                    status.icon,
                    size: WpIconSize.sm,
                    color: status.color,
                  ),
                ),
              ),
              const SizedBox(width: WpSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status.title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (status.subtitle != null) ...[
                      const SizedBox(height: WpSpacing.xxxs),
                      Text(
                        status.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (waiting) ...[
                const SizedBox(width: WpSpacing.sm),
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
          // One clear path when the permission is missing: explain why (the
          // subtitle above), offer a single primary action, and tuck self-help
          // away. (With stable code-signing the grant now survives updates, so
          // the old multi-button repair cluster is no longer the default
          // surface.)
          if (missing) ...[
            const SizedBox(height: WpSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: WpButton(
                key: const ValueKey('settings-paste-grant-button'),
                label: l10n.pasteCapabilityGrantButton,
                variant: WpButtonVariant.primary,
                icon: LucideIcons.shield,
                // Prompt, open the right Settings pane, then poll so the status
                // flips to "ready" on its own once the user ticks the box.
                onPressed: _busy
                    ? null
                    : () => _run(() => notifier.requestGrant()),
              ),
            ),
            _buildTroubleshoot(context, l10n, notifier),
          ],
          if (linuxSetupNeeded) ...[
            if (snapHostRuleOnly) ...[
              const SizedBox(height: WpSpacing.xs),
              Text(
                l10n.snapUinputHostRuleHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: WpSpacing.xs),
            Text(
              l10n.linuxUinputConsentDetail,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: WpSpacing.sm),
            // The command runs with sudo, so it is shown, not only copied.
            WpCommandBox(
              command: linuxCommand,
              textKey: const ValueKey('settings-paste-linux-command'),
            ),
            const SizedBox(height: WpSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              // A .deb grants it itself after the password prompt; every
              // other format hands over the command (R-02).
              child: linuxAccess.canManage
                  ? WpButton(
                      key: const ValueKey('settings-paste-linux-grant-button'),
                      label: l10n.linuxUinputGrantButton,
                      variant: WpButtonVariant.primary,
                      icon: LucideIcons.shield,
                      onPressed: _busy
                          ? null
                          : () => _run(() => _grantLinuxAccess(l10n)),
                    )
                  : WpCopyButton(
                      testId: 'settings-paste-linux-copy-command',
                      label: l10n.pasteFailureLinuxUinputCopy,
                      variant: WpButtonVariant.primary,
                      text: () => linuxCommand,
                    ),
            ),
          ],
          if (linuxRemovable) ...[
            const SizedBox(height: WpSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: WpButton(
                key: const ValueKey('settings-paste-linux-revoke-button'),
                label: l10n.linuxUinputRevokeButton,
                variant: WpButtonVariant.secondary,
                icon: LucideIcons.shieldOff,
                onPressed: _busy
                    ? null
                    : () => _run(() => _revokeLinuxAccess(l10n)),
              ),
            ),
          ],
          if (linuxRemoveCommand != null) ...[
            const SizedBox(height: WpSpacing.xs),
            Text(
              l10n.linuxUinputRevokeCommandHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: WpSpacing.sm),
            WpCommandBox(
              command: linuxRemoveCommand,
              textKey: const ValueKey('settings-paste-linux-revoke-command'),
            ),
            const SizedBox(height: WpSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: WpCopyButton(
                testId: 'settings-paste-linux-revoke-copy-command',
                label: l10n.pasteFailureLinuxUinputCopy,
                variant: WpButtonVariant.secondary,
                text: () => linuxRemoveCommand,
              ),
            ),
          ],
        ],
      ),
    );
  }

  LinuxPackageFormat get _linuxFormat =>
      linuxPasteFormatForOnboarding() ?? LinuxPackageFormat.native;

  Future<void> _grantLinuxAccess(L10n l10n) async {
    final result = await ref.read(linuxUinputAccessProvider).enable();
    if (!mounted) return;
    switch (result) {
      case UinputAccessChange.done:
        setState(() => _linuxGranted = true);
        await ref.read(pasteCapabilityNotifierProvider.notifier).check();
      case UinputAccessChange.failed || UinputAccessChange.unavailable:
        showSettingsNotice(
          context,
          area: _kNoticeArea,
          id: 'grant-failed',
          message: l10n.linuxUinputGrantFailed,
          failed: true,
        );
      case UinputAccessChange.cancelled:
        break;
    }
  }

  Future<void> _revokeLinuxAccess(L10n l10n) async {
    final result = await ref.read(linuxUinputAccessProvider).disable();
    if (!mounted || result != UinputAccessChange.done) return;
    setState(() => _linuxGranted = false);
    // The card shows the access is gone, so there is nothing to confirm; a
    // screen reader hears it.
    await ref.read(pasteCapabilityNotifierProvider.notifier).check();
    if (!mounted) return;
    announce(
      View.of(context),
      l10n.linuxUinputRevokeDone,
      Directionality.of(context),
    );
  }

  /// Collapsed self-help for the rare stale-TCC-entry case. Unnecessary with
  /// stable signing, but still rescues users updating from older ad-hoc builds.
  Widget _buildTroubleshoot(
    BuildContext context,
    L10n l10n,
    PasteCapabilityNotifier notifier,
  ) {
    final muted = Theme.of(
      context,
    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.85);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: WpButton(
            key: const ValueKey('settings-paste-troubleshoot-toggle'),
            label: l10n.pasteCapabilityTroubleshoot,
            variant: WpButtonVariant.ghost,
            tone: WpButtonTone.neutral,
            size: WpButtonSize.dense,
            icon: _showTroubleshoot
                ? LucideIcons.chevronDown
                : LucideIcons.chevronRight,
            onPressed: () =>
                setState(() => _showTroubleshoot = !_showTroubleshoot),
          ),
        ),
        if (_showTroubleshoot) ...[
          Text(
            l10n.pasteCapabilityRepairHint,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: WpSpacing.xs),
          // Neutral, not accent — deliberately, because the accent these three
          // wore before the WpButton migration was never chosen: they simply
          // inherited `colorScheme.primary` from the TextButton theme, while
          // the toggle right above them already opted out to
          // `onSurfaceVariant`. They are three co-equal self-help options with
          // no recommended one among them, sitting under the card's single
          // accent CTA ("Grant"). Painting them accent would spend the colour
          // on structure instead of meaning and put three further claims on
          // the eye in a card that wants to make exactly one.
          Wrap(
            spacing: WpSpacing.buttonGap,
            runSpacing: 6,
            children: [
              WpButton(
                key: const ValueKey('settings-paste-test-button'),
                label: l10n.pasteCapabilityTestButton,
                variant: WpButtonVariant.ghost,
                tone: WpButtonTone.neutral,
                size: WpButtonSize.dense,
                icon: LucideIcons.refreshCw,
                onPressed: _busy ? null : () => _run(() => notifier.check()),
              ),
              WpButton(
                key: const ValueKey('settings-paste-repair-button'),
                label: l10n.pasteCapabilityRepairButton,
                variant: WpButtonVariant.ghost,
                tone: WpButtonTone.neutral,
                size: WpButtonSize.dense,
                icon: LucideIcons.wrench,
                onPressed: _busy ? null : _repair,
              ),
              // Covers the case this indicator otherwise can't recover
              // from on its own: the permission was actually granted (in
              // System Settings, possibly without ever using the "Grant"
              // button above) but this still-running process's own
              // in-process check of that grant is stale — macOS doesn't
              // re-evaluate it without a fresh process. Always offered
              // here rather than only after the polling-timeout heuristic
              // fires, since that heuristic only engages if the user went
              // through the Grant button first.
              if (defaultTargetPlatform == TargetPlatform.macOS)
                WpButton(
                  key: const ValueKey('settings-paste-restart-button'),
                  label: l10n.pasteCapabilityRestartButton,
                  variant: WpButtonVariant.ghost,
                  tone: WpButtonTone.neutral,
                  size: WpButtonSize.dense,
                  icon: LucideIcons.rotateCw,
                  onPressed: _busy
                      ? null
                      : () => _run(() => notifier.restartForGrant()),
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// Icon, badge colour, title and optional supporting line per status.
  ///
  /// `permissionMissing` uses the warning palette (not error): on first
  /// contact nothing is broken yet — the state is an invitation to grant,
  /// and red stays reserved for actual paste failures.
  ({IconData icon, Color color, String title, String? subtitle}) _resolveStatus(
    PasteCapability? cap,
    L10n l10n, {
    bool restartIneffective = false,
    bool snapUinputDisconnected = false,
  }) {
    if (cap == null) {
      return (
        icon: LucideIcons.loaderCircle,
        color: WpColors.accent,
        title: l10n.pasteCapabilityCheckTitle,
        subtitle: null,
      );
    }
    if (cap.status == PasteCapabilityStatus.unsupported &&
        defaultTargetPlatform == TargetPlatform.linux &&
        snapUinputDisconnected) {
      return (
        icon: LucideIcons.shieldAlert,
        color: WpColors.warning,
        title: l10n.pasteCapabilityPermissionMissing,
        subtitle: l10n.pasteFailureLinuxUinputHint,
      );
    }
    return switch (cap.status) {
      PasteCapabilityStatus.ready => (
        icon: LucideIcons.circleCheck,
        color: WpColors.success,
        title: l10n.pasteCapabilityReady,
        subtitle: l10n.pasteCapabilityReadySubtitle,
      ),
      PasteCapabilityStatus.permissionMissing => (
        icon: LucideIcons.shieldAlert,
        color: WpColors.warning,
        // After a grant-driven restart that still reads missing, drop the
        // first-contact "not yet allowed / why" copy (which reads as "you
        // never did anything" and re-confuses) for an honest "the restart
        // didn't apply it — re-check in System Settings" message.
        title: restartIneffective
            ? l10n.pasteCapabilityRestartIneffectiveTitle
            : l10n.pasteCapabilityPermissionMissing,
        subtitle: restartIneffective
            ? l10n.pasteCapabilityRestartIneffectiveSubtitle
            : defaultTargetPlatform == TargetPlatform.macOS
            ? l10n.pasteCapabilityWhyMac
            : defaultTargetPlatform == TargetPlatform.linux
            ? l10n.pasteFailureLinuxUinputHint
            : null,
      ),
      PasteCapabilityStatus.unsupported => (
        icon: LucideIcons.info,
        color: WpColors.textMuted,
        title: defaultTargetPlatform == TargetPlatform.linux
            ? l10n.pasteCapabilityUnavailableLinux
            : l10n.pasteCapabilityUnsupported,
        subtitle: null,
      ),
    };
  }
}
