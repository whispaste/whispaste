/// Linux only (V1 Wayland): under the hotkey, where the desktop cannot bind
/// system-wide shortcuts for apps (no GlobalShortcuts portal). On GNOME
/// and COSMIC a button adds the hotkey to the desktop's keyboard shortcuts; elsewhere the
/// block shows the command to bind by hand.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/settings_labels.dart';
import '../../../core/config/settings_provider.dart';
import '../../../core/l10n/generated/app_localizations.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/tokens.dart';
import '../../../services/linux_desktop_shortcut.dart';
import '../../../widgets/wp_button.dart';
import '../settings_widgets.dart';
import '../../../../widgets/wp_copy_feedback.dart';

final _log = AppLogger('LinuxDesktopShortcutBlock');

class LinuxDesktopShortcutBlock extends ConsumerStatefulWidget {
  const LinuxDesktopShortcutBlock({super.key, required this.settings});

  final AppSettings settings;

  @override
  ConsumerState<LinuxDesktopShortcutBlock> createState() =>
      _LinuxDesktopShortcutBlockState();
}

class _LinuxDesktopShortcutBlockState
    extends ConsumerState<LinuxDesktopShortcutBlock> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _change({required bool add}) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final shortcut = ref.read(desktopToggleShortcutProvider);
      if (add) {
        await shortcut.install(desktopShortcutAccelerator(widget.settings));
      } else {
        await shortcut.remove();
      }
    } on Object catch (e) {
      _log.warning('Desktop shortcut not changed', e);
      if (mounted) setState(() => _failed = true);
    } finally {
      ref.invalidate(desktopToggleShortcutInstalledProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final fallback =
        ref.watch(desktopShortcutFallbackProvider).value ??
        DesktopShortcutFallback.notNeeded;
    final installed =
        ref.watch(desktopToggleShortcutInstalledProvider).value ?? false;
    final desktop = ref.watch(desktopToggleShortcutProvider).desktopName;
    final settings = widget.settings;
    final keys = formatHotkeyKeycap(
      settings.hotkeyModifiers,
      settings.hotkeyKey,
      l10n: l10n,
      displayOverride: settings.hotkey.hotkeyKeyDisplay,
    );

    final Widget child;
    if (installed) {
      // Also after a desktop upgrade brought the portal: the entry is ours
      // to take out again.
      child = _block(
        context,
        desktop: desktop,
        text: l10n.settingsDesktopShortcutInstalled(keys, desktop),
        button: WpButton(
          label: l10n.settingsDesktopShortcutRemove(desktop),
          variant: WpButtonVariant.secondary,
          testId: 'general-desktop-shortcut-remove',
          isLoading: _busy,
          onPressed: _busy ? null : () => _change(add: false),
        ),
      );
    } else if (fallback.canAdd) {
      child = _block(
        context,
        desktop: desktop,
        text: l10n.settingsDesktopShortcutGnome(keys, desktop),
        button: WpButton(
          label: l10n.settingsDesktopShortcutAdd(desktop),
          variant: WpButtonVariant.secondary,
          testId: 'general-desktop-shortcut-add',
          isLoading: _busy,
          onPressed:
              _busy ||
                  gnomeAccelerator(
                        settings.hotkeyModifiers,
                        settings.hotkeyKey,
                      ) ==
                      null
              ? null
              : () => _change(add: true),
        ),
      );
    } else if (fallback == DesktopShortcutFallback.manual) {
      final command = ref.watch(manualToggleCommandProvider);
      child = _block(
        context,
        desktop: desktop,
        text: l10n.settingsDesktopShortcutManual,
        command: command,
        button: WpCopyButton(
          testId: 'general-desktop-shortcut-copy',
          label: l10n.manualCodeCopy,
          variant: WpButtonVariant.ghost,
          icon: null,
          text: () => command,
        ),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Semantics(
      container: true,
      identifier: 'general-desktop-shortcut',
      child: Padding(
        key: const ValueKey('general-desktop-shortcut'),
        padding: const EdgeInsetsDirectional.fromSTEB(
          kSettingRowTextInset,
          0,
          kSettingRowInset,
          WpSpacing.sm,
        ),
        child: child,
      ),
    );
  }

  Widget _block(
    BuildContext context, {
    required String text,
    required String desktop,
    String? command,
    required Widget button,
  }) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          key: const ValueKey('general-desktop-shortcut-text'),
          style: theme.bodySmall?.copyWith(color: WpColors.textSecondary),
        ),
        if (command != null) ...[
          const SizedBox(height: WpSpacing.xs),
          Semantics(
            identifier: 'general-desktop-shortcut-command',
            child: SelectableText(
              command,
              key: const ValueKey('general-desktop-shortcut-command'),
              textDirection: TextDirection.ltr,
              style: theme.bodySmall?.copyWith(fontFamily: 'monospace'),
            ),
          ),
        ],
        if (_failed) ...[
          const SizedBox(height: WpSpacing.xs),
          Text(
            L10n.of(context).settingsDesktopShortcutFailed(desktop),
            key: const ValueKey('general-desktop-shortcut-failed'),
            style: theme.bodySmall?.copyWith(color: WpColors.error),
          ),
        ],
        const SizedBox(height: WpSpacing.xs),
        button,
      ],
    );
  }
}
