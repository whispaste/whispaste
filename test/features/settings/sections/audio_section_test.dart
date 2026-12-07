/// Round-trip widget tests for [AudioSection].
///
/// Covers: microphone selector visibility (real vs. default-only devices),
/// automatic level and manual volume, clipping banner show/hide/dismiss.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:whispaste/core/config/settings_provider.dart';
import 'package:whispaste/core/l10n/generated/app_localizations.dart';
import 'package:whispaste/features/recording/clipping_state.dart';
import 'package:whispaste/core/config/settings_sections.dart'
    show MediaWhileRecording;
import 'package:whispaste/features/settings/sections/recording_sections.dart';
import 'package:whispaste/features/settings/widgets/wp_settings_group.dart';
import 'package:whispaste/services/audio_service.dart';
import 'package:whispaste/services/desktop_paste/linux_package_format.dart';
import 'package:whispaste/services/media_pause/media_pause_providers.dart';
import 'package:whispaste/services/permissions/snap_interface_service.dart';

import '../../../fixtures/test_helpers.dart';

/// The microphone dropdown: every `DropdownButton<String>` except the media
/// choice (#1511), which sits in the same card.
final _micDropdown = find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is WpSettingsRow && w.rowId == 'recording-microphone',
  ),
  matching: find.byType(DropdownButton<String>),
);

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeSettingsNotifier extends SettingsNotifier {
  _FakeSettingsNotifier(this._settings);
  AppSettings _settings;

  @override
  Future<AppSettings> build() async => _settings;

  @override
  Future<void> updateSettings(AppSettings Function(AppSettings) updater) async {
    _settings = updater(state.value ?? _settings);
    state = AsyncData(_settings);
  }
}

class _FakeClippingNotifier extends ClippingStateNotifier {
  _FakeClippingNotifier(this._initial);
  final ClippingState _initial;

  @override
  ClippingState build() => _initial;
  // dismiss() from base class mutates state correctly — no override needed.
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

List<Object> _overrides({
  required _FakeSettingsNotifier settings,
  List<String> devices = const ['Default'],
  ClippingState clipping = const ClippingState(),
}) {
  return [
    settingsProvider.overrideWith(() => settings),
    audioInputDevicesProvider.overrideWith((ref) async => devices),
    clippingStateProvider.overrideWith(() => _FakeClippingNotifier(clipping)),
  ];
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AudioSection', () {
    // ── Microphone selector ─────────────────────────────────────────────────

    testWidgets(
      'shows static system-default label when only one device available',
      (tester) async {
        final notifier = _FakeSettingsNotifier(AppSettings.defaults);
        await tester.pumpWidget(
          makeTestable(
            const SingleChildScrollView(child: AudioSection()),
            overrides: _overrides(settings: notifier, devices: ['Default']),
          ),
        );
        await tester.pumpAndSettle();

        // Only one device → dropdown is suppressed, no DropdownButton in tree.
        expect(_micDropdown, findsNothing);
      },
    );

    testWidgets('says why no microphone is offered once devices resolved', (
      tester,
    ) async {
      // UIA-SET-07: the row stays, and it says no input device was found.
      final l10n = await L10n.delegate.load(const Locale('en'));
      final notifier = _FakeSettingsNotifier(AppSettings.defaults);
      await tester.pumpWidget(
        makeTestable(
          const SingleChildScrollView(child: AudioSection()),
          overrides: _overrides(settings: notifier, devices: ['Default']),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(l10n.settingsMicNoDeviceHint), findsOneWidget);
      expect(find.text(l10n.settingsMicSystemHint), findsNothing);
    });

    testWidgets(
      'Snap with disconnected audio-record shows connect command instead of no-device hint',
      (tester) async {
        final l10n = await L10n.delegate.load(const Locale('en'));
        final notifier = _FakeSettingsNotifier(AppSettings.defaults);
        await tester.pumpWidget(
          makeTestable(
            const SingleChildScrollView(child: AudioSection()),
            overrides: [
              ..._overrides(settings: notifier, devices: ['Default']),
              snapInterfaceServiceProvider.overrideWithValue(
                SnapInterfaceService(
                  packageFormat: () => LinuxPackageFormat.snap,
                  run: (_) async => ProcessResult(1, 1, '', ''),
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('recording-microphone-snap-audio-record')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<SelectableText>(
                find.byKey(const ValueKey('recording-microphone-snap-command')),
              )
              .data,
          'sudo snap connect whispaste:audio-record',
        );
        expect(find.text(l10n.settingsMicNoDeviceHint), findsNothing);
      },
    );

    testWidgets('shows microphone dropdown when real devices are enumerated', (
      tester,
    ) async {
      final notifier = _FakeSettingsNotifier(AppSettings.defaults);
      await tester.pumpWidget(
        makeTestable(
          const SingleChildScrollView(child: AudioSection()),
          overrides: _overrides(
            settings: notifier,
            devices: ['Default', 'Built-in Microphone'],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_micDropdown, findsOneWidget);
    });

    testWidgets(
      'a microphone plugged in later shows up when the page reopens',
      (tester) async {
        // The device list used to be cached for the whole app run, so a new
        // microphone only appeared after a restart (XP-5-15).
        var devices = ['Default'];
        final shown = ValueNotifier(true);
        addTearDown(shown.dispose);
        final notifier = _FakeSettingsNotifier(AppSettings.defaults);
        await tester.pumpWidget(
          makeTestable(
            ValueListenableBuilder<bool>(
              valueListenable: shown,
              builder: (_, show, _) => show
                  ? const SingleChildScrollView(child: AudioSection())
                  : const SizedBox.shrink(),
            ),
            overrides: [
              settingsProvider.overrideWith(() => notifier),
              audioInputDevicesProvider.overrideWith((ref) async => devices),
              clippingStateProvider.overrideWith(
                () => _FakeClippingNotifier(const ClippingState()),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(_micDropdown, findsNothing);

        shown.value = false;
        await tester.pumpAndSettle();
        devices = ['Default', 'USB Microphone'];
        shown.value = true;
        await tester.pumpAndSettle();

        expect(_micDropdown, findsOneWidget);
      },
    );

    // ── Volume (#1611) ──────────────────────────────────────────────────────

    testWidgets('automatic level is on and hides the manual volume', (
      tester,
    ) async {
      final notifier = _FakeSettingsNotifier(AppSettings.defaults);
      await tester.pumpWidget(
        makeTestable(
          const SingleChildScrollView(child: AudioSection()),
          overrides: _overrides(settings: notifier),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Slider), findsNothing);
      await tester.tap(find.byKey(const Key('autoLevelToggle')));
      await tester.pump();

      expect(notifier.state.value!.audioInput.autoLevel, isFalse);
    });

    testWidgets('manual volume slider writes a bounded gain', (tester) async {
      final notifier = _FakeSettingsNotifier(
        AppSettings.defaults.copyWithSections(
          audioInput: AppSettings.defaults.audioInput.copyWith(
            autoLevel: false,
          ),
        ),
      );
      await tester.pumpWidget(
        makeTestable(
          const SingleChildScrollView(child: AudioSection()),
          overrides: _overrides(settings: notifier),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 dB'), findsOneWidget);
      // Dragging fully right lands on the +18 dB maximum.
      await tester.drag(find.byType(Slider).first, const Offset(300, 0));
      await tester.pump();

      expect(notifier.state.value!.audioInput.inputGain, closeTo(7.943, 0.001));
    });

    // ── Clipping banner ─────────────────────────────────────────────────────

    testWidgets(
      'clipping banner hidden when no clipping occurred (count = 0)',
      (tester) async {
        final notifier = _FakeSettingsNotifier(AppSettings.defaults);
        await tester.pumpWidget(
          makeTestable(
            const SingleChildScrollView(child: AudioSection()),
            overrides: _overrides(
              settings: notifier,
              clipping: const ClippingState(count: 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // alertTriangle icon lives only in the clipping banner.
        expect(find.byIcon(LucideIcons.alertTriangle), findsNothing);
      },
    );

    testWidgets('clipping banner visible when clipping occurred (count > 0)', (
      tester,
    ) async {
      final notifier = _FakeSettingsNotifier(AppSettings.defaults);
      await tester.pumpWidget(
        makeTestable(
          const SingleChildScrollView(child: AudioSection()),
          overrides: _overrides(
            settings: notifier,
            clipping: ClippingState(
              count: 42,
              recordingFinishedAt: DateTime.now(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(LucideIcons.alertTriangle), findsOneWidget);
    });

    testWidgets('clipping banner disappears after tapping dismiss', (
      tester,
    ) async {
      final clippingNotifier = _FakeClippingNotifier(
        ClippingState(count: 10, recordingFinishedAt: DateTime.now()),
      );
      final settingsNotifier = _FakeSettingsNotifier(AppSettings.defaults);
      await tester.pumpWidget(
        makeTestable(
          const SingleChildScrollView(child: AudioSection()),
          overrides: [
            settingsProvider.overrideWith(() => settingsNotifier),
            audioInputDevicesProvider.overrideWith((ref) async => ['Default']),
            clippingStateProvider.overrideWith(() => clippingNotifier),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Confirm banner is visible.
      expect(find.byIcon(LucideIcons.alertTriangle), findsOneWidget);

      // Tap dismiss (×).
      await tester.tap(find.byIcon(LucideIcons.x));
      await tester.pump();

      // Banner gone — count reset to 0.
      expect(find.byIcon(LucideIcons.alertTriangle), findsNothing);
    });
  });

  group('Media while dictating (#1511)', () {
    testWidgets('picking a choice stores it', (tester) async {
      final notifier = _FakeSettingsNotifier(AppSettings.defaults);
      await tester.pumpWidget(
        makeTestable(
          const SingleChildScrollView(child: AudioSection()),
          overrides: [
            ..._overrides(settings: notifier),
            mediaPauseAvailableProvider.overrideWith((ref) async => true),
            mediaDuckAvailableProvider.overrideWith((ref) async => true),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('mediaWhileRecording')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .byKey(const ValueKey<String>('mediaWhileRecording-item-duck'))
            .last,
      );
      await tester.pumpAndSettle();

      expect(
        notifier._settings.audioInput.mediaWhileRecording,
        MediaWhileRecording.duck,
      );
    });
  });
}
