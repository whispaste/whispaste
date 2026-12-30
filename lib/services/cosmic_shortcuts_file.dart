/// Linux only: reads and edits COSMIC's custom keyboard shortcuts
/// (`com.system76.CosmicSettings.Shortcuts/v1/custom`), a RON map of
/// `(modifiers: [Ctrl], key: "d"): Spawn("command")` entries.
///
/// The file belongs to the user, so edits cut or add single entries and leave
/// every other byte alone. Text this scanner does not understand is a
/// [FormatException], never a reason to rewrite the file.
library;

/// One `binding: action` entry; offsets are into the scanned text.
class CosmicShortcutEntry {
  const CosmicShortcutEntry({
    required this.start,
    required this.end,
    required this.binding,
    required this.action,
    this.commaEnd,
  });

  final int start;

  /// End of the action, before a comma.
  final int end;

  /// End of the comma behind the entry, or null without one.
  final int? commaEnd;

  final String binding;
  final String action;

  /// The command of a `Spawn("…")` action, or null for any other action.
  String? get command {
    if (!RegExp(r'^Spawn\s*\(').hasMatch(action)) return null;
    final open = action.indexOf('(') + 1;
    for (var i = open; i < action.length; i++) {
      final end = _skipAtom(action, i);
      if (action[i] == '"' || (action[i] == 'r' && end > i + 1)) {
        return _decodeString(action.substring(i, end));
      }
    }
    return null;
  }

  /// Modifiers and key in a comparable form, e.g. `ctrl+shift+d`.
  String get combination {
    final mods = RegExp(
      r'\bmodifiers\s*:\s*\[([^\]]*)\]',
    ).firstMatch(binding)?.group(1);
    final key = RegExp(
      r'\bkey\s*:\s*(?:Some\s*\(\s*)?"([^"]*)"',
    ).firstMatch(binding)?.group(1);
    return _combination(
      (mods ?? '').split(',').map((m) => m.trim()).where((m) => m.isNotEmpty),
      key ?? '',
    );
  }
}

String _combination(Iterable<String> modifiers, String key) => [
  ...modifiers.map((m) => m.toLowerCase()).toList()..sort(),
  key,
].join('+').toLowerCase();

/// The entries of [text]; an empty file has none.
List<CosmicShortcutEntry> parseCosmicShortcuts(String text) =>
    _scan(text).entries;

/// [text] without the entries [ours] matches.
String removeCosmicShortcuts(
  String text,
  bool Function(CosmicShortcutEntry entry) ours,
) {
  var result = text;
  for (final e in parseCosmicShortcuts(text).reversed.where(ours)) {
    var start = e.start;
    while (start > 0 && ' \t'.contains(text[start - 1])) {
      start--;
    }
    if (start > 0 && text[start - 1] == '\n') start--;
    result = result.replaceRange(start, e.commaEnd ?? e.end, '');
  }
  return result;
}

/// [text] with a shortcut that runs [command] on [accelerator] (GNOME
/// syntax, `<Control><Shift>d`). A combination another entry already uses is
/// a [StateError]: the map would keep only one of the two.
String addCosmicShortcut(
  String text, {
  required String accelerator,
  required String name,
  required String command,
}) {
  final source = text.trim().isEmpty ? '{}' : text;
  final modifiers = [
    for (final m in RegExp('<([^>]+)>').allMatches(accelerator))
      switch (m.group(1)) {
        'Control' => 'Ctrl',
        final other => other!,
      },
  ];
  final key = accelerator.substring(accelerator.lastIndexOf('>') + 1);
  final scan = _scan(source);
  final wanted = _combination(modifiers, key);
  if (scan.entries.any((e) => e.combination == wanted)) {
    throw StateError('COSMIC already has a custom shortcut on $wanted');
  }
  final entry =
      '    (\n'
      '        modifiers: [${modifiers.join(', ')}],\n'
      '        key: ${_encodeString(key)},\n'
      '        description: Some(${_encodeString(name)}),\n'
      '    ): Spawn(${_encodeString(command)}),\n';
  final head = source.substring(0, scan.close);
  final gap = head.endsWith('\n') ? '' : '\n';
  var result = source.replaceRange(scan.close, scan.close, '$gap$entry');
  final last = scan.entries.lastOrNull;
  if (last != null && last.commaEnd == null) {
    result = result.replaceRange(last.end, last.end, ',');
  }
  return result;
}

({List<CosmicShortcutEntry> entries, int close}) _scan(String text) {
  if (text.trim().isEmpty) return (entries: const [], close: 0);
  var i = _skipBlank(text, 0);
  if (i >= text.length || text[i] != '{') {
    throw const FormatException('COSMIC shortcuts: no map');
  }
  i++;
  final entries = <CosmicShortcutEntry>[];
  while (true) {
    i = _skipBlank(text, i);
    if (i >= text.length) break;
    if (text[i] == '}') {
      if (_skipBlank(text, i + 1) != text.length) {
        throw const FormatException('COSMIC shortcuts: text behind the map');
      }
      return (entries: entries, close: i);
    }
    final start = i;
    final binding = _skipValue(text, i);
    i = _skipBlank(text, binding);
    if (binding == start || i >= text.length || text[i] != ':') break;
    final valueStart = _skipBlank(text, i + 1);
    final end = _skipValue(text, valueStart);
    if (end == valueStart) break;
    i = _skipBlank(text, end);
    final comma = i < text.length && text[i] == ',';
    if (!comma && (i >= text.length || text[i] != '}')) break;
    if (comma) i++;
    entries.add(
      CosmicShortcutEntry(
        start: start,
        end: end,
        commaEnd: comma ? i : null,
        binding: text.substring(start, binding),
        action: text.substring(valueStart, end),
      ),
    );
  }
  throw const FormatException('COSMIC shortcuts: not a RON map');
}

/// End of the value at [from]: up to the `:`, `,` or `}` that ends it
/// outside brackets, without trailing blanks and comments.
int _skipValue(String text, int from) {
  final open = <String>[];
  var i = from;
  var end = from;
  while (i < text.length) {
    final blank = _skipBlank(text, i);
    if (blank != i) {
      i = blank;
      continue;
    }
    final c = text[i];
    if (open.isEmpty && ':,}'.contains(c)) return end;
    final closer = const {'(': ')', '[': ']', '{': '}'}[c];
    if (closer != null) {
      open.add(closer);
    } else if (')]}'.contains(c)) {
      if (open.isEmpty || open.removeLast() != c) {
        throw const FormatException('COSMIC shortcuts: unbalanced brackets');
      }
    }
    i = end = _skipAtom(text, i);
  }
  throw const FormatException('COSMIC shortcuts: unexpected end');
}

/// Skips whitespace, `//` comments and (nested) `/* */` comments.
int _skipBlank(String text, int from) {
  var i = from;
  while (i < text.length) {
    if (text[i].trim().isEmpty) {
      i++;
    } else if (text.startsWith('//', i)) {
      final newline = text.indexOf('\n', i);
      i = newline < 0 ? text.length : newline + 1;
    } else if (text.startsWith('/*', i)) {
      var depth = 0;
      do {
        if (i >= text.length) {
          throw const FormatException('COSMIC shortcuts: open comment');
        }
        if (text.startsWith('/*', i)) {
          depth++;
          i += 2;
        } else if (text.startsWith('*/', i)) {
          depth--;
          i += 2;
        } else {
          i++;
        }
      } while (depth > 0);
    } else {
      break;
    }
  }
  return i;
}

final _string = RegExp(r'"(?:[^"\\]|\\[\s\S])*"');
final _rawString = RegExp(r'r(#*)"[\s\S]*?"\1');

/// End of the string at [i], or of the single character there.
int _skipAtom(String text, int i) {
  if (text[i] == '"') {
    final match = _string.matchAsPrefix(text, i);
    if (match == null) {
      throw const FormatException('COSMIC shortcuts: open string');
    }
    return match.end;
  }
  return _rawString.matchAsPrefix(text, i)?.end ?? i + 1;
}

String _encodeString(String value) =>
    '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

String _decodeString(String literal) {
  if (literal.startsWith('r')) {
    final hashes = literal.indexOf('"') - 1;
    return literal.substring(hashes + 2, literal.length - hashes - 1);
  }
  return literal.substring(1, literal.length - 1).replaceAllMapped(
    RegExp(r'\\(?:u\{([0-9a-fA-F]+)\}|x([0-9a-fA-F]{2})|([\s\S]))'),
    (m) {
      final code = m.group(1) ?? m.group(2);
      if (code != null) {
        return String.fromCharCode(int.parse(code, radix: 16));
      }
      return switch (m.group(3)!) {
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        '0' => '\x00',
        final c => c,
      };
    },
  );
}
