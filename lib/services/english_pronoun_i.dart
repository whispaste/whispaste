import 'text_transforms.dart' show writtenFormSpan;

/// Spans the pronoun step leaves alone: written forms (e-mail, URL, host,
/// clock time), file paths and inline code.
final _protectedSpan = RegExp(
  '${writtenFormSpan.pattern}'
  r'|`[^`\n]*`'
  r'|\S*[/\\]\S*',
  caseSensitive: false,
  unicode: true,
);

/// A free-standing "i" or one of its contractions (i'm, i've, i'll, i'd,
/// straight or typographic apostrophe). Not part of a word, number, path-like
/// token or hyphenated compound.
final _pronoun = RegExp(
  r"(?<![\p{L}\p{N}_'’.@\-])i((?:['’](?:m|ve|ll|d))?)(?![\p{L}\p{N}_@\-]|['’]\p{L}|\.\p{L})",
  unicode: true,
);

/// Capitalises the English pronoun "i" ("i am happy" → "I am happy"), because
/// the engines often emit it in lower case (#2753). Only for language codes
/// `en*`; other languages come back unchanged. "i.e.", "(i)" and list markers
/// like "i." at the start of a line (roman numerals) stay.
String capitalizeEnglishPronounI(String text, {required String languageCode}) {
  final lang = languageCode.toLowerCase();
  if (lang != 'en' && !lang.startsWith('en-') && !lang.startsWith('en_')) {
    return text;
  }
  if (!text.contains(RegExp('i', caseSensitive: false))) return text;
  return text.splitMapJoin(
    _protectedSpan,
    onMatch: (m) => m[0]!,
    onNonMatch: (plain) => plain.replaceAllMapped(_pronoun, (m) {
      final before = plain.substring(0, m.start);
      final after = plain.substring(m.end);
      // "(i)" and "i)" / "i." as an enumeration marker at a line start.
      final atLineStart = RegExp(r'(^|\n)[ \t]*[(\-*•]?\s*$').hasMatch(before);
      if (before.endsWith('(') && after.startsWith(')')) return m[0]!;
      if (m[1]!.isEmpty &&
          atLineStart &&
          (after.startsWith('.') || after.startsWith(')'))) {
        return m[0]!;
      }
      return 'I${m[1]}';
    }),
  );
}
