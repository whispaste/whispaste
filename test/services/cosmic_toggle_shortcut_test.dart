/// The hotkey fallback through COSMIC's custom shortcuts file, for COSMIC
/// sessions without the GlobalShortcuts portal.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:whispaste/services/cosmic_shortcuts_file.dart';
import 'package:whispaste/services/linux_desktop_shortcut.dart';

/// A file with what people and COSMIC's own settings app put in there.
const _others = r'''
// my shortcuts: { not a map }
{
    (modifiers: [Super], key: "t"): Spawn("sh -c 'echo \"}, {\"'"),
    /* nested /* comment */ : , */
    (
        modifiers: [
            Super,
            Shift,
        ],
        key: "s",
        description: Some("Shot: a, b"),
    ): System(Screenshot), // keep me
    (modifiers: [Super]): Disable,
    (modifiers: [Alt], key: "r"): Spawn(r#"echo "raw" )"#)
}
''';

void main() {
  group('desktopShortcutFallbackFor on COSMIC', () {
    const cosmic = {
      'XDG_SESSION_TYPE': 'wayland',
      'WAYLAND_DISPLAY': 'wayland-1',
      'XDG_CURRENT_DESKTOP': 'COSMIC',
    };

    test('without the portal WhisPaste adds the shortcut', () {
      expect(
        desktopShortcutFallbackFor(cosmic, portalAvailable: false),
        DesktopShortcutFallback.cosmic,
      );
    });

    test('a COSMIC with the portal needs nothing', () {
      expect(
        desktopShortcutFallbackFor(cosmic, portalAvailable: true),
        DesktopShortcutFallback.notNeeded,
      );
    });

    test('Flatpak and Snap cannot reach the file', () {
      for (final sandbox in [
        {'FLATPAK_ID': 'de.whispaste.app'},
        {'SNAP': '/snap/whispaste/x1'},
      ]) {
        expect(
          desktopShortcutFallbackFor({
            ...cosmic,
            ...sandbox,
          }, portalAvailable: false),
          DesktopShortcutFallback.manual,
        );
      }
    });
  });

  test('cosmicShortcutsPath honours XDG_CONFIG_HOME', () {
    const tail = 'cosmic/com.system76.CosmicSettings.Shortcuts/v1/custom';
    expect(cosmicShortcutsPath({'HOME': '/home/u'}), '/home/u/.config/$tail');
    expect(
      cosmicShortcutsPath({'HOME': '/home/u', 'XDG_CONFIG_HOME': '/cfg'}),
      '/cfg/$tail',
    );
  }, skip: Platform.isLinux ? false : 'POSIX paths');

  group('shortcuts file', () {
    test('reads entries around comments, strings and brackets', () {
      final entries = parseCosmicShortcuts(_others);
      expect(entries.map((e) => e.combination), [
        'super+t',
        'shift+super+s',
        'super+',
        'alt+r',
      ]);
      expect(entries.map((e) => e.command), [
        'sh -c \'echo "}, {"\'',
        null,
        null,
        'echo "raw" )',
      ]);
    });

    test('add then remove leaves every other entry as it was', () {
      final added = addCosmicShortcut(
        _others,
        accelerator: '<Control><Shift>d',
        name: 'WhisPaste',
        command: "sh '/x/t.sh'",
      );
      final entries = parseCosmicShortcuts(added);
      expect(entries, hasLength(5));
      expect(entries.last.combination, 'ctrl+shift+d');
      expect(entries.last.command, "sh '/x/t.sh'");

      final removed = removeCosmicShortcuts(
        added,
        (e) => e.command == "sh '/x/t.sh'",
      );
      // The comma the insert needed behind the last entry may stay.
      expect(removed.replaceFirst(')"#),', ')"#)'), _others);
    });

    test('an empty file and an empty map both take an entry', () {
      for (final text in ['', '{}', '{\n}\n']) {
        final added = addCosmicShortcut(
          text,
          accelerator: 'F9',
          name: 'n',
          command: r'a "b" \c',
        );
        expect(parseCosmicShortcuts(added).single.command, r'a "b" \c');
        expect(parseCosmicShortcuts(added).single.combination, 'f9');
      }
    });

    test('reads the escapes COSMIC writes', () {
      final entry = parseCosmicShortcuts(
        r'''{(modifiers:[],key:"F9"):Spawn("sh \'/h/\u{fc}\' \\ \x41"),}''',
      ).single;
      expect(entry.command, "sh '/h/ü' \\ A");
    });

    test('a combination in use is refused, whatever the order', () {
      expect(
        () => addCosmicShortcut(
          _others,
          accelerator: '<Shift><Super>s',
          name: 'n',
          command: 'c',
        ),
        throwsStateError,
      );
    });

    test('anything that is not such a map is refused', () {
      for (final text in [
        '[1]',
        '{(a: 1): B',
        '{(a: 1) B}',
        '{(a: ]): B}',
        '{"open: B}',
        '{} {}',
        '{/* }',
      ]) {
        expect(
          () => parseCosmicShortcuts(text),
          throwsFormatException,
          reason: text,
        );
      }
    });
  });

  group('CosmicToggleShortcut', () {
    late Directory dir;
    late File custom;
    late CosmicToggleShortcut shortcut;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('wp_cosmic_shortcut_');
      custom = File(p.join(dir.path, 'cosmic', 'v1', 'custom'));
      shortcut = CosmicToggleShortcut(
        shortcutsPath: custom.path,
        launcherPath: p.join(dir.path, "it's", 'toggle.sh'),
        signalFile: '/s/focus.signal',
        executable: '/opt/whispaste/whispaste',
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    List<CosmicShortcutEntry> entries() =>
        parseCosmicShortcuts(custom.readAsStringSync());

    test('installs without an existing file, launcher included', () async {
      expect(await shortcut.isInstalled(), isFalse);

      await shortcut.install('<Control><Shift>d');

      expect(await shortcut.isInstalled(), isTrue);
      expect(entries().single.combination, 'ctrl+shift+d');
      expect(
        File(shortcut.launcherPath).readAsStringSync(),
        contains("exec '/opt/whispaste/whispaste' --toggle"),
      );
      expect(custom.parent.listSync(), hasLength(1), reason: 'no temp file');
    });

    test('a changed hotkey replaces the entry, others stay', () async {
      custom
        ..createSync(recursive: true)
        ..writeAsStringSync(_others);
      await shortcut.install('<Control><Shift>d');
      await shortcut.sync('<Alt>F9');

      expect(entries().map((e) => e.combination), [
        'super+t',
        'shift+super+s',
        'super+',
        'alt+r',
        'alt+f9',
      ]);
      expect(custom.readAsStringSync(), contains('// keep me'));
    });

    test('sync does nothing before the user added the shortcut', () async {
      await shortcut.sync('<Alt>F9');
      expect(custom.existsSync(), isFalse);
      expect(File(shortcut.launcherPath).existsSync(), isFalse);
    });

    test('a hotkey switched off comes back when switched on', () async {
      await shortcut.install('<Control><Shift>d');
      await shortcut.sync('');
      expect(entries(), isEmpty);
      expect(await shortcut.isInstalled(), isTrue);

      await shortcut.sync('<Control><Shift>d');
      expect(entries(), hasLength(1));

      // Taken out in COSMIC's settings now means gone, not switched off.
      custom.writeAsStringSync('{}');
      expect(await shortcut.isInstalled(), isFalse);
    });

    test('remove and the factory reset leave no trace', () async {
      await shortcut.install('<Control><Shift>d');
      await shortcut.sync('');
      await removeDesktopShortcutForReset(shortcut, isLinux: true);

      expect(await shortcut.isInstalled(), isFalse);
      expect(Directory(p.dirname(shortcut.launcherPath)).listSync(), isEmpty);
    });

    test('a file it cannot read, or a taken combination, stays', () async {
      custom.createSync(recursive: true);
      for (final (text, error) in [
        ('{ broken', isA<FormatException>()),
        ('{(modifiers: [Shift, Ctrl], key: "D"): Close}', isA<StateError>()),
      ]) {
        custom.writeAsStringSync(text);
        await expectLater(
          shortcut.install('<Control><Shift>d'),
          throwsA(error),
        );
        expect(custom.readAsStringSync(), text);
      }
    });

    test('a symlinked file stays a symlink', () async {
      final target = File(p.join(dir.path, 'dotfiles'))
        ..writeAsStringSync('{}');
      custom.parent.createSync(recursive: true);
      Link(custom.path).createSync(target.path);

      await shortcut.install('<Control><Shift>d');

      expect(FileSystemEntity.isLinkSync(custom.path), isTrue);
      expect(target.readAsStringSync(), contains('Spawn('));
    }, skip: Platform.isWindows ? 'symlinks need a privilege' : false);
  });
}
