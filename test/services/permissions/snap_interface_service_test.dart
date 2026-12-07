import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:whispaste/services/desktop_paste/linux_package_format.dart';
import 'package:whispaste/services/permissions/snap_interface_service.dart';

void main() {
  group('snapInstanceName and commands', () {
    test(
      'prefers SNAP_INSTANCE_NAME over SNAP_NAME, defaults to whispaste',
      () {
        expect(snapInstanceName(const {}), 'whispaste');
        expect(snapInstanceName(const {'SNAP_NAME': 'whispaste'}), 'whispaste');
        expect(
          snapInstanceName(const {
            'SNAP_NAME': 'whispaste',
            'SNAP_INSTANCE_NAME': 'whispaste_edge',
          }),
          'whispaste_edge',
        );
      },
    );

    test('rejects unsafe characters in SNAP_INSTANCE_NAME', () {
      expect(
        snapInstanceName(const {'SNAP_INSTANCE_NAME': 'bad; rm -rf /'}),
        'whispaste',
      );
      expect(snapInstanceName(const {'SNAP_NAME': '../evil'}), 'whispaste');
    });

    test('builds sudo snap connect and disconnect commands', () {
      const env = {'SNAP_INSTANCE_NAME': 'whispaste_beta'};
      expect(
        snapConnectCommand(SnapPlug.audioRecord, env: env),
        'sudo snap connect whispaste_beta:audio-record',
      );
      expect(
        snapConnectCommand(SnapPlug.uinput, env: env),
        'sudo snap connect whispaste_beta:uinput',
      );
      expect(
        snapDisconnectCommand(SnapPlug.uinput, env: env),
        'sudo snap disconnect whispaste_beta:uinput',
      );
    });
  });

  group('SnapInterfaceService.check', () {
    test(
      'returns notSnap without running snapctl outside a Snap package',
      () async {
        var calls = 0;
        for (final format in [
          null,
          LinuxPackageFormat.native,
          LinuxPackageFormat.appimage,
          LinuxPackageFormat.flatpak,
        ]) {
          final service = SnapInterfaceService(
            packageFormat: () => format,
            run: (_) async {
              calls++;
              return ProcessResult(1, 0, '', '');
            },
          );
          expect(
            await service.check(SnapPlug.audioRecord),
            SnapPlugStatus.notSnap,
          );
          expect(await service.check(SnapPlug.uinput), SnapPlugStatus.notSnap);
        }
        expect(calls, 0);
      },
    );

    test('maps exit 0 to connected and exit 1 to disconnected', () async {
      final seen = <List<String>>[];
      final service = SnapInterfaceService(
        packageFormat: () => LinuxPackageFormat.snap,
        run: (args) async {
          seen.add(args);
          final code = args.last == 'audio-record' ? 0 : 1;
          return ProcessResult(1, code, '', '');
        },
      );

      expect(
        await service.check(SnapPlug.audioRecord),
        SnapPlugStatus.connected,
      );
      expect(await service.check(SnapPlug.uinput), SnapPlugStatus.disconnected);
      expect(seen, [
        ['is-connected', 'audio-record'],
        ['is-connected', 'uinput'],
      ]);
    });

    test(
      'maps unexpected exit codes, process errors and timeouts to unknown',
      () async {
        final unexpected = SnapInterfaceService(
          packageFormat: () => LinuxPackageFormat.snap,
          run: (_) async => ProcessResult(1, 10, '', 'not a snap'),
        );
        expect(
          await unexpected.check(SnapPlug.audioRecord),
          SnapPlugStatus.unknown,
        );

        final missing = SnapInterfaceService(
          packageFormat: () => LinuxPackageFormat.snap,
          run: (_) async =>
              throw const ProcessException('snapctl', ['is-connected']),
        );
        expect(await missing.check(SnapPlug.uinput), SnapPlugStatus.unknown);

        final hung = Completer<ProcessResult>();
        final timedOut = SnapInterfaceService(
          packageFormat: () => LinuxPackageFormat.snap,
          timeout: const Duration(milliseconds: 10),
          run: (_) => hung.future,
        );
        expect(
          await timedOut.check(SnapPlug.audioRecord),
          SnapPlugStatus.unknown,
        );
      },
    );
  });

  group('SnapInterfacesNotifier', () {
    test(
      'stays notSnap outside a Snap package and refreshes inside one',
      () async {
        var audioCode = 1;
        const uinputCode = 1;
        final container = ProviderContainer(
          overrides: [
            snapInterfaceServiceProvider.overrideWithValue(
              SnapInterfaceService(
                packageFormat: () => LinuxPackageFormat.snap,
                run: (args) async => ProcessResult(
                  1,
                  args.last == 'audio-record' ? audioCode : uinputCode,
                  '',
                  '',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        // Initial synchronous read before async probe completes.
        expect(
          container.read(snapInterfacesProvider),
          const SnapInterfaceStatuses(),
        );

        final first = await container
            .read(snapInterfacesProvider.notifier)
            .refresh();
        expect(first.audioRecordDisconnected, isTrue);
        expect(first.uinputDisconnected, isTrue);

        audioCode = 0;
        final second = await container
            .read(snapInterfacesProvider.notifier)
            .refresh();
        expect(second.audioRecord, SnapPlugStatus.connected);
        expect(second.uinputDisconnected, isTrue);
      },
    );
  });
}
