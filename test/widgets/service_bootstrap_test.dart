/// Widget tests for [WpServiceBootstrap] — verifies that the
/// [RecordingTriggerHandler] survives parent rebuilds so Push-to-Talk
/// keyDown/keyUp pairs are wired to the SAME handler instance.
///
/// This is the regression net for the trigger-handler persistent-state bug (hotkey modifier storage fix).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:whispaste/services/recording_trigger_handler.dart'
    show kShortTapMaxDuration;
import 'package:whispaste/core/config/settings_provider.dart';
import 'package:whispaste/core/logging/ui_thread_watchdog.dart';
import 'package:whispaste/core/config/settings_sections.dart';
import 'package:whispaste/core/recording/recording_state.dart';
import 'package:whispaste/services/autostart_service.dart';
import 'package:whispaste/services/clipboard_history/clipboard_history_monitor_service.dart';
import 'package:whispaste/services/floating_button/floating_button_controller.dart';
import 'package:whispaste/services/floating_button/floating_button_service.dart';
import 'package:whispaste/services/floating_overlay/floating_overlay_controller.dart';
import 'package:whispaste/services/floating_overlay/floating_overlay_service.dart';
import 'package:whispaste/core/navigation/page_state.dart';
import 'package:whispaste/services/hotkey_service.dart';
import 'package:whispaste/services/paste/paste_capability_notifier.dart';
import 'package:whispaste/services/recording_orchestrator.dart';
import 'package:whispaste/services/side_panel/side_panel_controller_interface.dart';
import 'package:whispaste/services/smart_mode/smart_mode_presets.dart';
import 'package:whispaste/services/side_panel/side_panel_service.dart';
import 'package:whispaste/services/single_instance_service.dart';
import 'package:whispaste/services/tray_service.dart';
import 'package:whispaste/widgets/service_bootstrap.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// Fake [HotkeyService] that exposes the assigned callbacks for direct
/// invocation in tests. Skips real platform registration entirely.
class _FakeHotkeyService extends HotkeyService {
  _FakeHotkeyService({this.fakeSupportsKeyUp = true});

  final bool fakeSupportsKeyUp;

  /// Counts calls and captures the latest callback — issue #145's
  /// cancel-dictation Escape key. Overridden (rather than left to the real
  /// implementation) so the test doesn't hit the real `hotkey_manager`
  /// platform channel.
  int registerCancelDictationCalls = 0;
  int unregisterCancelDictationCalls = 0;
  VoidCallback? capturedOnCancel;

  @override
  bool get supportsKeyUp => fakeSupportsKeyUp;

  @override
  void build() {
    // Skip platform registration — production-side wiring is irrelevant
    // for this test; we only care about the [onHotkeyPressed] /
    // [onHotkeyReleased] field assignments coming from the bootstrap.
  }

  @override
  Future<bool> registerCancelDictationKey({
    LogicalKeyboardKey key = LogicalKeyboardKey.escape,
    required VoidCallback onCancel,
  }) async {
    registerCancelDictationCalls++;
    capturedOnCancel = onCancel;
    return true;
  }

  @override
  Future<void> unregisterCancelDictationKey() async {
    unregisterCancelDictationCalls++;
  }
}

/// Counter-mock orchestrator — records how many times each entry point
/// was invoked from the [RecordingTriggerHandler].
class _CounterOrchestrator extends RecordingOrchestrator {
  int startCalls = 0;
  int stopCalls = 0;
  int toggleCalls = 0;
  int cancelCalls = 0;

  @override
  Future<void> cancelRecording() async {
    cancelCalls++;
  }

  @override
  void build() {
    // Do not run the real orchestrator's heavy setup.
  }

  @override
  Future<void> startRecording({
    RecordingTarget target = RecordingTarget.clipboard,
    SmartModePreset? forcedSmartModePreset,
    String? languageOverride,
    double? silenceTimeoutOverride,
    Duration startToneNotBefore = Duration.zero,
  }) async {
    startCalls++;
    // The trigger handler owns a press only while a recording really runs,
    // so the fake reports one like the real orchestrator does.
    ref.read(recordingProvider.notifier).startRecording();
  }

  @override
  Future<void> stopRecording() async {
    stopCalls++;
    ref.read(recordingProvider.notifier).reset();
  }

  @override
  Future<void> toggleRecording({
    RecordingTarget target = RecordingTarget.clipboard,
    SmartModePreset? forcedSmartModePreset,
    String? languageOverride,
    double? silenceTimeoutOverride,
  }) async {
    toggleCalls++;
    final recording = ref.read(recordingProvider.notifier);
    if (ref.read(recordingProvider).isRecording) {
      recording.reset();
    } else {
      recording.startRecording();
    }
  }
}

/// No-op tray service — avoids platform-channel calls in tests.
class _FakeTrayService extends TrayService {
  @override
  void build() {}

  /// The bootstrap pushes the side-panel entry state on every build (UIA-SHL-09).
  /// The real method rebuilds the native tray menu, which has no plugin here.
  @override
  void setSidePanelAvailable(bool available) => sidePanelAvailable = available;

  /// The last state the bootstrap pushed; null until the first build.
  bool? sidePanelAvailable;
}

/// Capability notifier that only counts the recovery call — the recovery
/// itself talks to TCC and System Settings, neither of which exists here.
/// What these tests check is which of the two tray branches was taken.
class _RecoveryCountingCapabilityNotifier extends PasteCapabilityNotifier {
  int recoveryCalls = 0;

  @override
  PasteCapabilityState build() => const PasteCapabilityState();

  @override
  Future<void> runMissingPermissionRecovery({
    Future<bool> Function()? confirmReset,
  }) async {
    recoveryCalls++;
  }
}

/// No-op autostart service — avoids platform-channel calls in tests.
class _FakeAutostartService extends AutostartService {
  @override
  bool build() => false;
}

/// No-op floating button service.
class _FakeFloatingButtonService extends FloatingButtonService {
  @override
  FloatingButtonController? createController() => null;
}

/// No-op floating overlay service.
class _FakeFloatingOverlayService extends FloatingOverlayService {
  @override
  FloatingOverlayController? createController() => null;
}

/// No-op side panel service.
class _FakeSidePanelService extends SidePanelService {
  @override
  SidePanelController? createController() => null;
}

/// No-op clipboard-history monitor service: skips registering the real
/// MethodChannel handler entirely.
class _FakeClipboardHistoryMonitorService
    extends ClipboardHistoryMonitorService {
  @override
  void build() {}
}

/// Fake settings notifier that returns a fixed [AppSettings] synchronously
/// and exposes a [setPushToTalk] setter to flip the value at runtime.
///
/// `build()` is intentionally NOT marked async so the state transitions
/// from [AsyncLoading] to [AsyncData] within the same microtask, before
/// any caller in the bootstrap reads it.
class _FakeSettingsNotifier extends SettingsNotifier {
  _FakeSettingsNotifier({
    required this._pushToTalk,
    this._onboardingCompleted = true,
    this._sidePanelEnabled = false,
  });

  bool _pushToTalk;
  bool _onboardingCompleted;
  final bool _sidePanelEnabled;

  AppSettings get _settings => AppSettings(
    audioInput: AudioInputSettings(pushToTalk: _pushToTalk),
    onboarding: OnboardingSettings(onboardingCompleted: _onboardingCompleted),
    interface_: InterfaceSettings(sidePanelEnabled: _sidePanelEnabled),
  );

  @override
  Future<AppSettings> build() => Future.value(_settings);

  void setPushToTalk(bool value) {
    _pushToTalk = value;
    state = AsyncData(_settings);
  }

  void completeOnboarding() {
    _onboardingCompleted = true;
    state = AsyncData(_settings);
  }
}

// ---------------------------------------------------------------------------
// Harness — parent widget that can force a rebuild between events
// ---------------------------------------------------------------------------

/// Parent widget exposing a [GlobalKey] so tests can trigger a
/// `setState` on the parent and force [WpServiceBootstrap] to rebuild,
/// reproducing the production rebuild that happens when
/// [recordingPhaseProvider] fires.
class _RebuildHarness extends StatefulWidget {
  const _RebuildHarness({super.key});

  @override
  State<_RebuildHarness> createState() => _RebuildHarnessState();
}

class _RebuildHarnessState extends State<_RebuildHarness> {
  int _rebuildTick = 0;
  int _generation = 0;
  bool _shown = true;

  void forceRebuild() => setState(() => _rebuildTick++);

  /// Replaces the bootstrap with a fresh one, like the app shell does when
  /// its colour-set key changes (a settings import, #439).
  void remount() => setState(() => _generation++);

  /// Removes the bootstrap from the tree.
  void hide() => setState(() => _shown = false);

  @override
  Widget build(BuildContext context) {
    if (!_shown) return const SizedBox.shrink();
    return WpServiceBootstrap(
      key: ValueKey('bootstrap-$_generation'),
      // Use the tick in the subtree so Flutter does not optimize the rebuild
      // away — ensures the bootstrap widget's element rebuilds too.
      child: Text('tick=$_rebuildTick'),
    );
  }
}

/// Builds the full widget tree with all heavy providers overridden.
Widget _makeApp({
  required _FakeHotkeyService hotkeySvc,
  required _CounterOrchestrator orchestrator,
  required _FakeSettingsNotifier settings,
  GlobalKey<_RebuildHarnessState>? harnessKey,
  PasteCapabilityNotifier Function()? capabilityNotifier,
}) {
  return ProviderScope(
    overrides: [
      if (capabilityNotifier != null)
        pasteCapabilityNotifierProvider.overrideWith(capabilityNotifier),
      hotkeyServiceProvider.overrideWith(() => hotkeySvc),
      recordingOrchestratorProvider.overrideWith(() => orchestrator),
      trayServiceProvider.overrideWith(_FakeTrayService.new),
      autostartServiceProvider.overrideWith(_FakeAutostartService.new),
      floatingButtonServiceProvider.overrideWith(
        _FakeFloatingButtonService.new,
      ),
      floatingOverlayServiceProvider.overrideWith(
        _FakeFloatingOverlayService.new,
      ),
      sidePanelServiceProvider.overrideWith(_FakeSidePanelService.new),
      clipboardHistoryMonitorServiceProvider.overrideWith(
        _FakeClipboardHistoryMonitorService.new,
      ),
      settingsProvider.overrideWith(() => settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: _RebuildHarness(key: harnessKey),
    ),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WpServiceBootstrap — teardown (#439)', () {
    Future<GlobalKey<_RebuildHarnessState>> pumpBootstrap(
      WidgetTester tester,
      _FakeHotkeyService hotkeySvc,
      _CounterOrchestrator orchestrator,
    ) async {
      final harnessKey = GlobalKey<_RebuildHarnessState>();
      await tester.pumpWidget(
        _makeApp(
          hotkeySvc: hotkeySvc,
          orchestrator: orchestrator,
          settings: _FakeSettingsNotifier(pushToTalk: false),
          harnessKey: harnessKey,
        ),
      );
      await tester.pumpAndSettle();
      return harnessKey;
    }

    testWidgets('a remounted bootstrap keeps the hotkey and the stall heal '
        'wired to the new state', (tester) async {
      final hotkeySvc = _FakeHotkeyService();
      final orchestrator = _CounterOrchestrator();
      final harnessKey = await pumpBootstrap(tester, hotkeySvc, orchestrator);
      final oldPress = hotkeySvc.onHotkeyPressed;

      harnessKey.currentState!.remount();
      await tester.pumpAndSettle();

      expect(hotkeySvc.onHotkeyPressed, isNotNull);
      expect(identical(hotkeySvc.onHotkeyPressed, oldPress), isFalse);
      // The old state's dispose ran after the new initState; it must not
      // have taken the watchdog's heal hook from the new one.
      expect(UiThreadWatchdog.instance.onSevereStall, isNotNull);

      hotkeySvc.onHotkeyPressed!();
      await tester.pumpAndSettle();
      expect(orchestrator.toggleCalls, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a bootstrap remounted mid-dictation takes over the Escape '
        'cancel key', (tester) async {
      final hotkeySvc = _FakeHotkeyService();
      final orchestrator = _CounterOrchestrator();
      final harnessKey = await pumpBootstrap(tester, hotkeySvc, orchestrator);
      hotkeySvc.onHotkeyPressed!();
      await tester.pumpAndSettle();
      expect(hotkeySvc.registerCancelDictationCalls, 1);
      final oldCancel = hotkeySvc.capturedOnCancel;

      harnessKey.currentState!.remount();
      await tester.pumpAndSettle();

      expect(hotkeySvc.registerCancelDictationCalls, 2);
      expect(identical(hotkeySvc.capturedOnCancel, oldCancel), isFalse);
    });

    testWidgets('a removed bootstrap leaves no hotkey callback behind', (
      tester,
    ) async {
      final hotkeySvc = _FakeHotkeyService();
      final orchestrator = _CounterOrchestrator();
      final harnessKey = await pumpBootstrap(tester, hotkeySvc, orchestrator);

      harnessKey.currentState!.hide();
      await tester.pumpAndSettle();

      expect(hotkeySvc.onHotkeyPressed, isNull);
      expect(hotkeySvc.onHotkeyReleased, isNull);
      expect(hotkeySvc.onSmartModeHotkeyPressed, isNull);
      expect(UiThreadWatchdog.instance.onSevereStall, isNull);
    });
  });

  group('WpServiceBootstrap — trigger handler survives rebuilds', () {
    testWidgets(
      'Test 1: PTT keyDown → rebuild → keyUp still calls stopRecording',
      (tester) async {
        final hotkeySvc = _FakeHotkeyService(fakeSupportsKeyUp: true);
        final orchestrator = _CounterOrchestrator();
        final settings = _FakeSettingsNotifier(pushToTalk: true);
        final harnessKey = GlobalKey<_RebuildHarnessState>();

        await tester.pumpWidget(
          _makeApp(
            hotkeySvc: hotkeySvc,
            orchestrator: orchestrator,
            settings: settings,
            harnessKey: harnessKey,
          ),
        );
        // Let the post-frame callback + async settings build settle so the
        // closure-read of pushToTalk sees the overridden value.
        await tester.pumpAndSettle();

        // Force-initialise the settings provider so its async build resolves
        // before the trigger handler reads it. (In production, the settings
        // provider is read by many widgets long before the first hotkey.)
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        await container.read(settingsProvider.future);

        // Sanity: the bootstrap wired up both callbacks.
        expect(hotkeySvc.onHotkeyPressed, isNotNull);
        expect(hotkeySvc.onHotkeyReleased, isNotNull);

        // 1. keyDown → startRecording is invoked.
        hotkeySvc.onHotkeyPressed!.call();
        await tester.pump();
        expect(orchestrator.startCalls, equals(1));

        // 2. Force a parent rebuild — this mimics the production rebuild that
        //    happens when recordingPhaseProvider fires after startRecording.
        harnessKey.currentState!.forceRebuild();
        await tester.pump();

        // 3. Hold past the short-tap limit so the anti-glitch threshold
        //    permits stopRecording (#2113 raised it to 150 ms). The handler reads the time through
        //    `package:clock`, so the test's fake clock serves (#1491).
        await tester.pump(
          kShortTapMaxDuration + const Duration(milliseconds: 20),
        );

        // 4. keyUp must call stopRecording on the SAME handler that observed
        //    the keyDown — if the handler was re-instantiated on rebuild, its
        //    [_keyDownAt] is null and stopRecording is silently skipped.
        hotkeySvc.onHotkeyReleased!.call();
        await tester.pump();
        expect(
          orchestrator.stopCalls,
          equals(1),
          reason:
              'Handler must keep its _keyDownAt state across bootstrap rebuilds',
        );
      },
    );

    testWidgets('Test 2: hotkey callback identity is stable across rebuilds', (
      tester,
    ) async {
      final hotkeySvc = _FakeHotkeyService(fakeSupportsKeyUp: true);
      final orchestrator = _CounterOrchestrator();
      final settings = _FakeSettingsNotifier(pushToTalk: true);
      final harnessKey = GlobalKey<_RebuildHarnessState>();

      await tester.pumpWidget(
        _makeApp(
          hotkeySvc: hotkeySvc,
          orchestrator: orchestrator,
          settings: settings,
          harnessKey: harnessKey,
        ),
      );
      await tester.pumpAndSettle();

      // Capture the wired-up callback references.
      final onPressBefore = hotkeySvc.onHotkeyPressed;
      final onReleaseBefore = hotkeySvc.onHotkeyReleased;
      expect(onPressBefore, isNotNull);
      expect(onReleaseBefore, isNotNull);

      // Force a parent rebuild — the production bug recreated the handler
      // (and therefore the bound methods) on every rebuild.
      harnessKey.currentState!.forceRebuild();
      await tester.pump();

      // Same bound-method references → same underlying handler instance.
      expect(
        identical(hotkeySvc.onHotkeyPressed, onPressBefore),
        isTrue,
        reason:
            'onHotkeyPressed must point at the same handler method across rebuilds',
      );
      expect(
        identical(hotkeySvc.onHotkeyReleased, onReleaseBefore),
        isTrue,
        reason:
            'onHotkeyReleased must point at the same handler method across rebuilds',
      );
    });

    testWidgets(
      'Test 3: toggle-mode rebuild-safe — two keyDowns yield two toggleRecording calls',
      (tester) async {
        final hotkeySvc = _FakeHotkeyService(fakeSupportsKeyUp: true);
        final orchestrator = _CounterOrchestrator();
        final settings = _FakeSettingsNotifier(pushToTalk: false);
        final harnessKey = GlobalKey<_RebuildHarnessState>();

        await tester.pumpWidget(
          _makeApp(
            hotkeySvc: hotkeySvc,
            orchestrator: orchestrator,
            settings: settings,
            harnessKey: harnessKey,
          ),
        );
        await tester.pumpAndSettle();

        // Ensure settings are loaded so the closure reads pushToTalk=false.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        await container.read(settingsProvider.future);

        hotkeySvc.onHotkeyPressed!.call();
        await tester.pump();
        expect(orchestrator.toggleCalls, equals(1));

        // A real tap releases the key before the next press; a second
        // key-down without a release is auto-repeat and stays ignored.
        hotkeySvc.onHotkeyReleased!.call();
        await tester.pump();

        // Rebuild the bootstrap mid-stream.
        harnessKey.currentState!.forceRebuild();
        await tester.pump();

        hotkeySvc.onHotkeyPressed!.call();
        await tester.pump();
        expect(orchestrator.toggleCalls, equals(2));
        expect(orchestrator.startCalls, equals(0));
        expect(orchestrator.stopCalls, equals(0));
      },
    );

    testWidgets(
      'Test 4: settings change at runtime — closure reader picks up new pushToTalk value',
      (tester) async {
        final hotkeySvc = _FakeHotkeyService(fakeSupportsKeyUp: true);
        final orchestrator = _CounterOrchestrator();
        final settings = _FakeSettingsNotifier(pushToTalk: false);
        final harnessKey = GlobalKey<_RebuildHarnessState>();

        await tester.pumpWidget(
          _makeApp(
            hotkeySvc: hotkeySvc,
            orchestrator: orchestrator,
            settings: settings,
            harnessKey: harnessKey,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        await container.read(settingsProvider.future);

        // PTT off → keyDown goes through the toggle branch.
        hotkeySvc.onHotkeyPressed!.call();
        await tester.pump();
        expect(orchestrator.toggleCalls, equals(1));
        expect(orchestrator.startCalls, equals(0));

        // Flip the setting at runtime and force a parent rebuild.
        settings.setPushToTalk(true);
        harnessKey.currentState!.forceRebuild();
        await tester.pump();

        // The same handler now sees pushToTalk=true via its closure reader,
        // so the next keyDown calls startRecording instead of toggleRecording.
        hotkeySvc.onHotkeyPressed!.call();
        await tester.pump();
        expect(
          orchestrator.startCalls,
          equals(1),
          reason: 'Closure reader must see the new pushToTalk value live',
        );
        expect(orchestrator.toggleCalls, equals(1));
      },
    );
  });

  // =========================================================================
  // Tray "action needed" routing. The tray entry outlives the other two
  // paste-failure surfaces (the notification expires, the Dock bounce stops),
  // so for a blocked Auto-Paste permission it is usually the only one left
  // when the user gets around to acting — and it must fix the thing rather
  // than drop the user on a settings page to find the fix themselves.
  // =========================================================================
  group('WpServiceBootstrap — tray "action needed" routing', () {
    Future<(ProviderContainer, _RecoveryCountingCapabilityNotifier)> pumpApp(
      WidgetTester tester,
    ) async {
      final capability = _RecoveryCountingCapabilityNotifier();
      await tester.pumpWidget(
        _makeApp(
          hotkeySvc: _FakeHotkeyService(),
          orchestrator: _CounterOrchestrator(),
          settings: _FakeSettingsNotifier(pushToTalk: false),
          capabilityNotifier: () => capability,
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      await container.read(settingsProvider.future);
      return (container, capability);
    }

    testWidgets('the permission entry runs the recovery in place', (
      tester,
    ) async {
      final (container, capability) = await pumpApp(tester);

      container.read(trayServiceProvider.notifier).onActionNeededTap!(
        kTrayPastePermissionActionNeededKey,
      );
      await tester.pumpAndSettle();

      expect(capability.recoveryCalls, equals(1));
      expect(
        container.read(activePageProvider),
        isNot('settings'),
        reason:
            'Navigating to settings is exactly the hunt-for-it-yourself dead '
            'end this branch exists to remove.',
      );
    });

    testWidgets('other entries still jump to the Auto-Paste settings', (
      tester,
    ) async {
      final (container, capability) = await pumpApp(tester);

      container.read(trayServiceProvider.notifier).onActionNeededTap!(
        kTrayPasteActionNeededKey,
      );
      await tester.pumpAndSettle();

      expect(container.read(activePageProvider), 'settings');
      expect(
        container.read(settingsScrollTargetProvider),
        'text-after-dictation-action',
      );
      expect(
        capability.recoveryCalls,
        equals(0),
        reason:
            'A missing target app or an elevated window is not a permission '
            'problem — running the TCC recovery there would prompt for '
            'nothing.',
      );
    });
  });

  group('WpServiceBootstrap — edge side panel', () {
    testWidgets('stays off during onboarding and comes up once it is done', (
      tester,
    ) async {
      // The user has the panel on. A new install defaults to off since
      // 8d22544da (side_panel_default_migration_test.dart covers that).
      final settings = _FakeSettingsNotifier(
        pushToTalk: false,
        onboardingCompleted: false,
        sidePanelEnabled: true,
      );
      await tester.pumpWidget(
        _makeApp(
          hotkeySvc: _FakeHotkeyService(),
          orchestrator: _CounterOrchestrator(),
          settings: settings,
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      final tray =
          container.read(trayServiceProvider.notifier) as _FakeTrayService;

      expect(tray.sidePanelAvailable, isFalse);
      expect(container.exists(sidePanelServiceProvider), isFalse);

      settings.completeOnboarding();
      await tester.pumpAndSettle();

      expect(tray.sidePanelAvailable, isTrue);
      expect(container.exists(sidePanelServiceProvider), isTrue);
    });
  });

  group('WpServiceBootstrap — cancel-dictation Escape key (issue #145)', () {
    testWidgets(
      'recording phase registers the key; the captured callback calls '
      'cancelRecording(); leaving the phase unregisters it again',
      (tester) async {
        final hotkeySvc = _FakeHotkeyService();
        final orchestrator = _CounterOrchestrator();
        final settings = _FakeSettingsNotifier(pushToTalk: false);

        await tester.pumpWidget(
          _makeApp(
            hotkeySvc: hotkeySvc,
            orchestrator: orchestrator,
            settings: settings,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        await container.read(settingsProvider.future);

        expect(hotkeySvc.registerCancelDictationCalls, 0);

        container.read(recordingProvider.notifier).startRecording();
        await tester.pump();

        expect(hotkeySvc.registerCancelDictationCalls, 1);
        expect(hotkeySvc.unregisterCancelDictationCalls, 0);
        expect(hotkeySvc.capturedOnCancel, isNotNull);

        hotkeySvc.capturedOnCancel!.call();
        expect(orchestrator.cancelCalls, 1);

        container.read(recordingProvider.notifier).reset();
        await tester.pump();

        expect(hotkeySvc.unregisterCancelDictationCalls, 1);
      },
    );

    testWidgets(
      'transcribing keeps the key registered (no extra register/unregister '
      'churn on the recording → transcribing transition)',
      (tester) async {
        final hotkeySvc = _FakeHotkeyService();
        final orchestrator = _CounterOrchestrator();
        final settings = _FakeSettingsNotifier(pushToTalk: false);

        await tester.pumpWidget(
          _makeApp(
            hotkeySvc: hotkeySvc,
            orchestrator: orchestrator,
            settings: settings,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        await container.read(settingsProvider.future);

        final rec = container.read(recordingProvider.notifier);
        rec.startRecording();
        await tester.pump();
        expect(hotkeySvc.registerCancelDictationCalls, 1);

        rec.stopRecording(); // recording → transcribing
        await tester.pump();

        expect(
          hotkeySvc.registerCancelDictationCalls,
          1,
          reason: 'transcribing is still cancelable — no re-register needed',
        );
        expect(hotkeySvc.unregisterCancelDictationCalls, 0);
      },
    );
  });
  group('WpServiceBootstrap — CLI remote control (--toggle / --start / '
      '--stop / --cancel)', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('whispaste_remote_cmd_');
      SingleInstanceService.lockDirOverride = tmp.path;
    });

    tearDown(() async {
      await SingleInstanceService.release();
      SingleInstanceService.onRemoteCommand = null;
      SingleInstanceService.lockDirOverride = null;
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    /// Claims the lock with [signal] already waiting, so the startup
    /// catch-up queues it exactly like a command that reached the primary
    /// before the bootstrap was mounted.
    Future<void> queueRemoteCommand(WidgetTester tester, String signal) {
      return tester.runAsync(() async {
        final file = File(p.join(tmp.path, 'focus.signal'));
        await file.writeAsString('2026-10-07T10:00:00.000 $signal');
        file.setLastModifiedSync(
          DateTime.now().add(const Duration(seconds: 5)),
        );
        await SingleInstanceService.ensureSingleInstance();
      });
    }

    Future<void> mount(
      WidgetTester tester,
      _CounterOrchestrator orchestrator, {
      bool pushToTalk = false,
    }) async {
      await tester.pumpWidget(
        _makeApp(
          hotkeySvc: _FakeHotkeyService(),
          orchestrator: orchestrator,
          settings: _FakeSettingsNotifier(pushToTalk: pushToTalk),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a toggle from the desktop shortcut counts as a press on the '
        'onboarding hotkey page', (tester) async {
      await queueRemoteCommand(tester, 'toggle');
      await tester.pumpWidget(
        _makeApp(
          hotkeySvc: _FakeHotkeyService(),
          orchestrator: _CounterOrchestrator(),
          settings: _FakeSettingsNotifier(pushToTalk: false),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      await tester.pumpAndSettle();

      expect(container.read(dictationHotkeyActivityProvider).presses, 1);
      // No key-up on this way: the lit key goes out by itself.
      await tester.pump(const Duration(seconds: 1));
      expect(container.read(dictationHotkeyActivityProvider).held, isFalse);
    });

    testWidgets('a queued --toggle toggles the recording once mounted, even '
        'in Push-to-Talk mode', (tester) async {
      await queueRemoteCommand(tester, 'toggle');
      final orchestrator = _CounterOrchestrator();

      await mount(tester, orchestrator, pushToTalk: true);

      expect(orchestrator.toggleCalls, 1);
      expect(orchestrator.startCalls, 0);
    });

    testWidgets('--start starts only when idle, --stop stops only while '
        'recording (#1952)', (tester) async {
      await queueRemoteCommand(tester, 'start');
      final orchestrator = _CounterOrchestrator();

      await mount(tester, orchestrator);
      expect(orchestrator.toggleCalls, 1, reason: 'queued start, idle');

      // Each signal lands outside the per-command debounce window, so a
      // command that does nothing is ignored by the handler, not debounced.
      var now = DateTime(2026, 11, 19, 10);
      SingleInstanceService.clock = () => now;
      addTearDown(() => SingleInstanceService.clock = DateTime.now);
      Future<void> deliver(String signal, String at) =>
          tester.runAsync(() async {
            now = now.add(const Duration(seconds: 1));
            await File(
              p.join(tmp.path, 'focus.signal'),
            ).writeAsString('2026-11-19T10:00:0$at 1 $signal', flush: true);
            await SingleInstanceService.debugReadSignal(tmp.path);
          });

      // Recording now: a second start changes nothing.
      await deliver('start', '1.000');
      await tester.pump();
      expect(orchestrator.toggleCalls, 1);
      expect(orchestrator.stopCalls, 0);

      await deliver('stop', '2.000');
      await tester.pump();
      expect(orchestrator.stopCalls, 1);

      // Idle again: a further stop does nothing.
      await deliver('stop', '3.000');
      await tester.pump();
      expect(orchestrator.stopCalls, 1);
      expect(orchestrator.toggleCalls, 1);
    });

    testWidgets('a queued --cancel cancels the dictation', (tester) async {
      await queueRemoteCommand(tester, 'cancel');
      final orchestrator = _CounterOrchestrator();

      await mount(tester, orchestrator);

      expect(orchestrator.cancelCalls, 1);
      expect(orchestrator.toggleCalls, 0);
    });
  });
}
