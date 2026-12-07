/// Checks whether Snap sandbox interfaces (`audio-record`, `uinput`) are
/// connected via `snapctl is-connected <plug>`, and builds the terminal
/// commands that connect or disconnect them (#3055).
///
/// Outside a Snap build ([LinuxPackageFormat.snap]) every check resolves
/// synchronously to [SnapPlugStatus.notSnap] without starting a process.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import '../desktop_paste/linux_package_format.dart';

final _log = AppLogger('SnapInterface');

/// Snap plugs that require manual connection in the Snap Store.
enum SnapPlug {
  audioRecord('audio-record'),
  uinput('uinput');

  const SnapPlug(this.plugName);

  /// Exact plug name in `packaging/snap/snapcraft.yaml`.
  final String plugName;
}

/// Connection state of a [SnapPlug] reported by `snapctl is-connected`.
enum SnapPlugStatus {
  /// Running outside a Snap package: Snap interfaces do not apply.
  notSnap,

  /// `snapctl is-connected <plug>` exited with 0.
  connected,

  /// `snapctl is-connected <plug>` exited with 1.
  disconnected,

  /// `snapctl` could not be run, timed out, or returned an unexpected code.
  /// Callers fail open (keep existing fallback heuristics) instead of claiming
  /// the interface is disconnected without proof.
  unknown,
}

final _safeSnapName = RegExp(r'^[a-z0-9][a-z0-9_-]*$');

/// Instance name of the running Snap (`SNAP_INSTANCE_NAME`, else `SNAP_NAME`,
/// else `'whispaste'`), validated so environment values cannot inject shell
/// syntax into displayed commands.
String snapInstanceName(Map<String, String> env) {
  for (final key in const ['SNAP_INSTANCE_NAME', 'SNAP_NAME']) {
    final raw = (env[key] ?? '').trim();
    if (raw.isNotEmpty && _safeSnapName.hasMatch(raw)) return raw;
  }
  return 'whispaste';
}

/// One-time terminal command that connects [plug] on this Snap instance.
String snapConnectCommand(SnapPlug plug, {Map<String, String>? env}) {
  final instance = snapInstanceName(env ?? Platform.environment);
  return 'sudo snap connect $instance:${plug.plugName}';
}

/// Terminal command that disconnects [plug] on this Snap instance.
String snapDisconnectCommand(SnapPlug plug, {Map<String, String>? env}) {
  final instance = snapInstanceName(env ?? Platform.environment);
  return 'sudo snap disconnect $instance:${plug.plugName}';
}

typedef SnapctlRunner = Future<ProcessResult> Function(List<String> arguments);

/// Queries `snapctl is-connected <plug>` inside a Snap package.
class SnapInterfaceService {
  SnapInterfaceService({
    LinuxPackageFormat? Function()? packageFormat,
    Map<String, String>? env,
    SnapctlRunner? run,
    this.timeout = const Duration(seconds: 2),
  }) : _packageFormat = packageFormat ?? currentLinuxPackageFormat,
       _env = env ?? Platform.environment,
       _run = run ?? _defaultRun;

  final LinuxPackageFormat? Function() _packageFormat;
  final Map<String, String> _env;
  final SnapctlRunner _run;
  final Duration timeout;

  static Future<ProcessResult> _defaultRun(List<String> arguments) =>
      Process.run('snapctl', arguments);

  /// Whether this process runs inside a Snap package.
  bool get isSnap => _packageFormat() == LinuxPackageFormat.snap;

  /// Terminal command to connect [plug] for this Snap instance.
  String connectCommand(SnapPlug plug) => snapConnectCommand(plug, env: _env);

  /// Terminal command to disconnect [plug] for this Snap instance.
  String disconnectCommand(SnapPlug plug) =>
      snapDisconnectCommand(plug, env: _env);

  /// Checks whether [plug] is connected right now.
  Future<SnapPlugStatus> check(SnapPlug plug) async {
    if (!isSnap) return SnapPlugStatus.notSnap;
    try {
      final result = await _run([
        'is-connected',
        plug.plugName,
      ]).timeout(timeout);
      return switch (result.exitCode) {
        0 => SnapPlugStatus.connected,
        1 => SnapPlugStatus.disconnected,
        final code => () {
          _log.debug('snapctl is-connected ${plug.plugName} exited with $code');
          return SnapPlugStatus.unknown;
        }(),
      };
    } on TimeoutException {
      _log.warning('snapctl is-connected ${plug.plugName} timed out');
      return SnapPlugStatus.unknown;
    } on ProcessException catch (e) {
      _log.warning('snapctl is-connected ${plug.plugName} unavailable: $e');
      return SnapPlugStatus.unknown;
    } on Object catch (e) {
      _log.warning('snapctl is-connected ${plug.plugName} failed: $e');
      return SnapPlugStatus.unknown;
    }
  }
}

/// Snapshot of both manual-connection Snap plugs.
@immutable
class SnapInterfaceStatuses {
  const SnapInterfaceStatuses({
    this.audioRecord = SnapPlugStatus.notSnap,
    this.uinput = SnapPlugStatus.notSnap,
  });

  final SnapPlugStatus audioRecord;
  final SnapPlugStatus uinput;

  bool get audioRecordDisconnected =>
      audioRecord == SnapPlugStatus.disconnected;

  bool get uinputDisconnected => uinput == SnapPlugStatus.disconnected;

  SnapInterfaceStatuses copyWith({
    SnapPlugStatus? audioRecord,
    SnapPlugStatus? uinput,
  }) => SnapInterfaceStatuses(
    audioRecord: audioRecord ?? this.audioRecord,
    uinput: uinput ?? this.uinput,
  );

  @override
  bool operator ==(Object other) =>
      other is SnapInterfaceStatuses &&
      other.audioRecord == audioRecord &&
      other.uinput == uinput;

  @override
  int get hashCode => Object.hash(audioRecord, uinput);
}

final snapInterfaceServiceProvider = Provider<SnapInterfaceService>(
  (ref) => SnapInterfaceService(),
);

/// Live state of the Snap's `audio-record` and `uinput` plugs.
///
/// Outside a Snap build the state stays [SnapPlugStatus.notSnap] synchronously
/// without spawning any process or timer.
class SnapInterfacesNotifier extends Notifier<SnapInterfaceStatuses> {
  SnapInterfaceStatuses? _logged;

  @override
  SnapInterfaceStatuses build() {
    final service = ref.watch(snapInterfaceServiceProvider);
    if (service.isSnap) {
      unawaited(refresh());
    }
    return const SnapInterfaceStatuses();
  }

  /// Re-queries both plugs via `snapctl is-connected` when running as a Snap.
  Future<SnapInterfaceStatuses> refresh() async {
    final service = ref.read(snapInterfaceServiceProvider);
    if (!service.isSnap) {
      const next = SnapInterfaceStatuses();
      if (ref.mounted && state != next) state = next;
      return next;
    }
    final results = await Future.wait([
      service.check(SnapPlug.audioRecord),
      service.check(SnapPlug.uinput),
    ]);
    final next = SnapInterfaceStatuses(
      audioRecord: results[0],
      uinput: results[1],
    );
    if (_logged != next) {
      _logged = next;
      _log.info(
        'Snap interfaces: audio-record=${next.audioRecord.name} '
        'uinput=${next.uinput.name}',
      );
    }
    if (ref.mounted && state != next) {
      state = next;
    }
    return next;
  }

  /// Updates a single plug status already observed by another check (e.g.
  /// recording start or paste capability check) so all surfaces stay in sync.
  void notePlugStatus(SnapPlug plug, SnapPlugStatus status) {
    final next = switch (plug) {
      SnapPlug.audioRecord => state.copyWith(audioRecord: status),
      SnapPlug.uinput => state.copyWith(uinput: status),
    };
    if (next != state) {
      state = next;
    }
  }
}

final snapInterfacesProvider =
    NotifierProvider<SnapInterfacesNotifier, SnapInterfaceStatuses>(
      SnapInterfacesNotifier.new,
    );
