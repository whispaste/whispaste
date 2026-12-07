/// Key resolver helpers — single source of truth for hotkey label ↔
/// [LogicalKeyboardKey] and modifier conversions.
///
/// Extracted from [HotkeyService] so both the service and the recorder widget
/// share the same mapping table. Prevents silent fallback bugs caused by
/// diverging look-up tables.
library;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';

// ---------------------------------------------------------------------------
// Key resolution
// ---------------------------------------------------------------------------

/// Flutter's key id of F1; the ids of F2 and up follow in order.
const int _functionKeyBase = 0x00100000801;

/// Storage accepts F1–F24. macOS registration is limited to the keys its
/// native key map exposes (currently F1–F20).
const int _lastFunctionKey = 24;

/// Numpad digits have their own virtual keys on Windows (VK_NUMPAD0–9).
const _numpadDigits = [
  LogicalKeyboardKey.numpad0,
  LogicalKeyboardKey.numpad1,
  LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3,
  LogicalKeyboardKey.numpad4,
  LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6,
  LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
];

// Apply the same platform rule when recording and restoring named keys.
bool _supportsNamedKey(LogicalKeyboardKey key) =>
    defaultTargetPlatform == TargetPlatform.windows ||
    !_numpadDigits.contains(key);

/// Lookup table for arrow-key resolution.  Keyed on the upper-cased storage
/// token (symbol or word form).
const Map<String, LogicalKeyboardKey> _arrowKeyMap = {
  '←': LogicalKeyboardKey.arrowLeft,
  'ARROWLEFT': LogicalKeyboardKey.arrowLeft,
  'LEFT': LogicalKeyboardKey.arrowLeft,
  '↑': LogicalKeyboardKey.arrowUp,
  'ARROWUP': LogicalKeyboardKey.arrowUp,
  'UP': LogicalKeyboardKey.arrowUp,
  '↓': LogicalKeyboardKey.arrowDown,
  'ARROWDOWN': LogicalKeyboardKey.arrowDown,
  'DOWN': LogicalKeyboardKey.arrowDown,
  '→': LogicalKeyboardKey.arrowRight,
  'ARROWRIGHT': LogicalKeyboardKey.arrowRight,
  'RIGHT': LogicalKeyboardKey.arrowRight,
};

/// Lookup table for named-key resolution.  Keyed on the upper-cased storage
/// token.
final Map<String, LogicalKeyboardKey> _namedKeyMap = {
  'SPACE': LogicalKeyboardKey.space,
  'ENTER': LogicalKeyboardKey.enter,
  'TAB': LogicalKeyboardKey.tab,
  'ESCAPE': LogicalKeyboardKey.escape,
  'ESC': LogicalKeyboardKey.escape,
  'BACKSPACE': LogicalKeyboardKey.backspace,
  'DELETE': LogicalKeyboardKey.delete,
  'INSERT': LogicalKeyboardKey.insert,
  'HOME': LogicalKeyboardKey.home,
  'END': LogicalKeyboardKey.end,
  'PAGEUP': LogicalKeyboardKey.pageUp,
  'PAGEDOWN': LogicalKeyboardKey.pageDown,
  for (final (digit, key) in _numpadDigits.indexed) 'NUMPAD $digit': key,
};

/// Maps a stored key label (e.g. `'D'`, `'F1'`, `'←'`) to a
/// [LogicalKeyboardKey].
///
/// Accepted inputs (case-insensitive unless indicated):
/// - Single letter: `'A'`–`'Z'`
/// - Digit (top row, not numpad): `'0'`–`'9'`
/// - Windows numpad digit: `'Numpad 0'`–`'Numpad 9'`
/// - Function keys: `'F1'`–`'F24'`
/// - Arrow keys: `'←'`/`'ARROWLEFT'`/`'LEFT'`,
///   `'↑'`/`'ARROWUP'`/`'UP'`,
///   `'↓'`/`'ARROWDOWN'`/`'DOWN'`,
///   `'→'`/`'ARROWRIGHT'`/`'RIGHT'`
/// - Named keys: `'SPACE'`, `'ENTER'`, `'TAB'`, `'ESCAPE'`/`'ESC'`,
///   `'BACKSPACE'`, `'DELETE'`, `'INSERT'`, `'HOME'`, `'END'`,
///   `'PAGEUP'`, `'PAGEDOWN'`
/// - Punctuation keys (US-layout canonical token; physical position is
///   independent of the user's keyboard layout): `';'`, `"'"`, `` '`' ``,
///   `','`, `'-'`, `'.'`, `'/'`, `'='`, `'['`, `']'`, `'\\'`. These are the
///   storage tokens written by the recorder for keys whose `LogicalKeyboardKey`
///   has no canonical Flutter identifier (e.g. `Ö`, `Ä`, `Ü` on a DE layout —
///   physically the `;`, `'`, `[` positions). The display label may differ
///   from the storage token; see `HotkeySettings.hotkeyKeyDisplay`.
///
/// Throws [ArgumentError] if [label] is not a recognised key.
LogicalKeyboardKey resolveKey(String label) {
  final upper = label.toUpperCase().trim();

  // Arrow keys (symbol and word forms) — map lookup replaces switch.
  final arrow = _arrowKeyMap[upper];
  if (arrow != null) return arrow;

  // Single letter A–Z
  if (upper.length == 1 &&
      upper.codeUnitAt(0) >= 65 &&
      upper.codeUnitAt(0) <= 90) {
    final offset = upper.codeUnitAt(0) - 65;
    return LogicalKeyboardKey(0x00000000061 + offset); // keyA = 0x61
  }

  // Single digit 0–9 (top row — deterministic KeyCodes cross-platform).
  if (upper.length == 1 &&
      upper.codeUnitAt(0) >= 0x30 &&
      upper.codeUnitAt(0) <= 0x39) {
    final offset = upper.codeUnitAt(0) - 0x30;
    return LogicalKeyboardKey(0x00000000030 + offset); // digit0 = 0x30
  }

  // Function keys F1–F24
  final fnMatch = RegExp(r'^F(\d+)$').firstMatch(upper);
  if (fnMatch != null) {
    final n = int.parse(fnMatch.group(1)!);
    if (n >= 1 && n <= _lastFunctionKey) {
      return LogicalKeyboardKey(_functionKeyBase + n - 1);
    }
  }

  // Named keys — map lookup replaces switch expression.
  final named = _namedKeyMap[upper];
  if (named != null && _supportsNamedKey(named)) return named;

  // Punctuation tokens (US-layout canonical). The `uni_platform` keymap that
  // hotkey_manager uses to translate Logical→Physical includes exactly these.
  // For non-Latin layouts the recorder stores the canonical token here while
  // displaying the user-visible character separately.
  final punctuation = _punctuationToken(label.trim());
  if (punctuation != null) return punctuation;

  throw ArgumentError.value(label, 'label', 'Unknown key label');
}

/// Storage tokens for the punctuation keys present in `uni_platform`'s
/// Logical↔Physical keymap. Index = display character (US-layout) stored in
/// settings; value = canonical [LogicalKeyboardKey].
const Map<String, LogicalKeyboardKey> _punctuationKeys = {
  ';': LogicalKeyboardKey.semicolon,
  "'": LogicalKeyboardKey.quote,
  '`': LogicalKeyboardKey.backquote,
  ',': LogicalKeyboardKey.comma,
  '-': LogicalKeyboardKey.minus,
  '.': LogicalKeyboardKey.period,
  '/': LogicalKeyboardKey.slash,
  '=': LogicalKeyboardKey.equal,
  '[': LogicalKeyboardKey.bracketLeft,
  ']': LogicalKeyboardKey.bracketRight,
  '\\': LogicalKeyboardKey.backslash,
};

LogicalKeyboardKey? _punctuationToken(String token) => _punctuationKeys[token];

// ---------------------------------------------------------------------------
// Reverse mapping
// ---------------------------------------------------------------------------

/// Reverse lookup: [LogicalKeyboardKey] → arrow-symbol label.
/// `final` (not `const`) because [LogicalKeyboardKey] does not have primitive
/// equality and cannot be a key in a `const` map.
final Map<LogicalKeyboardKey, String> _arrowKeyLabels = {
  LogicalKeyboardKey.arrowLeft: '←',
  LogicalKeyboardKey.arrowUp: '↑',
  LogicalKeyboardKey.arrowDown: '↓',
  LogicalKeyboardKey.arrowRight: '→',
};

/// Reverse lookup: [LogicalKeyboardKey] → named-key display label.
/// `final` for the same reason as [_arrowKeyLabels].
final Map<LogicalKeyboardKey, String> _namedKeyLabels = {
  LogicalKeyboardKey.space: 'Space',
  LogicalKeyboardKey.enter: 'Enter',
  LogicalKeyboardKey.tab: 'Tab',
  LogicalKeyboardKey.escape: 'Esc',
  LogicalKeyboardKey.backspace: 'Backspace',
  LogicalKeyboardKey.delete: 'Delete',
  LogicalKeyboardKey.insert: 'Insert',
  LogicalKeyboardKey.home: 'Home',
  LogicalKeyboardKey.end: 'End',
  LogicalKeyboardKey.pageUp: 'PageUp',
  LogicalKeyboardKey.pageDown: 'PageDown',
  for (final (digit, key) in _numpadDigits.indexed) key: 'Numpad $digit',
};

/// Precomputed F1–F24 reverse lookup. Uses the same keyId arithmetic as
/// [resolveKey] so the two tables stay in sync.
final Map<LogicalKeyboardKey, String> _fnKeyLabels = {
  for (var n = 1; n <= _lastFunctionKey; n++)
    LogicalKeyboardKey(_functionKeyBase + n - 1): 'F$n',
};

/// Reverse lookup built from [_punctuationKeys] so there is a single source of
/// truth for the token↔key mapping.
final Map<LogicalKeyboardKey, String> _reversePunctuationKeys = {
  for (final e in _punctuationKeys.entries) e.value: e.key,
};

/// Returns the storage/display label for a [LogicalKeyboardKey].
///
/// Arrow keys are returned as Unicode symbols (`'←'`, `'↑'`, `'↓'`, `'→'`)
/// to match the display format used by the hotkey recorder dialog.
///
/// Returns `null` for keys that have no known label in the resolver's table
/// (e.g. media keys).
String? labelForKey(LogicalKeyboardKey key) {
  // Arrow keys — map lookup replaces if-chain.
  final arrow = _arrowKeyLabels[key];
  if (arrow != null) return arrow;

  // Named keys — map lookup replaces if-chain.
  final named = _namedKeyLabels[key];
  if (named != null && _supportsNamedKey(key)) return named;

  // Function keys — map lookup replaces for-loop.
  final fn = _fnKeyLabels[key];
  if (fn != null) return fn;

  // Single letter A–Z
  final keyId = key.keyId;
  if (keyId >= 0x61 && keyId <= 0x7a) {
    return String.fromCharCode(keyId - 0x61 + 65); // A–Z upper
  }

  // Digit 0–9 (top row — keyId range 0x30..0x39).
  if (keyId >= 0x30 && keyId <= 0x39) {
    return String.fromCharCode(keyId);
  }

  // Punctuation keys — reverse-map lookup replaces for-loop.
  return _reversePunctuationKeys[key];
}

// ---------------------------------------------------------------------------
// Recordable-key validation
// ---------------------------------------------------------------------------

/// Whether [key] is a non-modifier key that the recorder may persist as a
/// hotkey binding.
///
/// Returns `true` for keys the [resolveKey] reader can later parse back from
/// storage, **plus** the small set of keys accepted without a modifier
/// (selected media keys) that don't appear in [labelForKey]'s table.
///
/// This is the **single source of truth** that guards the recorder's
/// write path. If [isRecordableKey] returns `false`, the recorder must not
/// update its state — preventing the user from saving a key that the global
/// hotkey registrar would later reject with [ArgumentError]. The asymmetric
/// write/read pair prevents the bug class where the UI accepts a key
/// (e.g. `Ö`, `Ä`, `;`, `+`) that the resolver later cannot register.
bool isRecordableKey(LogicalKeyboardKey key) {
  // Anything labelForKey produces a string for is round-trippable through
  // resolveKey — letters, digits, F-keys, arrow keys, named keys, punctuation.
  if (labelForKey(key) != null) return true;

  // No-modifier whitelist members that don't have a labelForKey entry,
  // notably media keys. These are safe to bind without a modifier and
  // hotkey_manager knows how to register them.
  return _recordableNoLabelKeys.contains(key);
}

/// Maps a [KeyEvent] to the canonical [LogicalKeyboardKey] that should be
/// persisted as the storage key, or `null` if no recordable key can be
/// derived.
///
/// Tries the **physical position** first via [_physicalToLogical]: the
/// registrar (`hotkey_manager`) always converts a stored [LogicalKeyboardKey]
/// back to Flutter's fixed, layout-independent `.physicalKey` before handing
/// it to the OS, so the physical position is what actually ends up
/// registered — not the character the active layout happens to produce
/// there. This matters even when the logical key is itself independently
/// recordable: on a DE (QWERTZ) keyboard, the key labelled `Y` reports
/// `LogicalKeyboardKey.keyY` (Flutter's logical key IS layout-aware and
/// follows the label) but sits at the physical position US-QWERTY calls `Z`
/// — storing `keyY` would register the *other* physical key. Falls back to
/// [event.logicalKey] only for keys [_physicalToLogical] does not cover
/// (arrows, named keys, F-keys, media keys — layout-invariant, so no
/// correction is needed there).
///
/// Windows Flutter reports numpad digits by scan code, including when Windows
/// emits navigation keys. [windowsVirtualKey] must confirm a digit that the
/// global registrar can bind to the same virtual key.
LogicalKeyboardKey? canonicalRecordableKey(
  KeyEvent event, {
  int? windowsVirtualKey,
}) {
  if (_numpadDigits.contains(event.logicalKey) &&
      kWindowsToLogicalKey[windowsVirtualKey] != event.logicalKey) {
    return null;
  }
  final mapped = _physicalToLogical[event.physicalKey];
  if (mapped != null && isRecordableKey(mapped)) {
    return mapped;
  }
  if (isRecordableKey(event.logicalKey)) {
    return event.logicalKey;
  }
  return null;
}

/// Canonical [LogicalKeyboardKey] for a given [physicalKey], per
/// [_physicalToLogical]. Used to re-derive the storage key after
/// `resolveWindowsKey` (win_layout_label.dart) corrects which physical
/// position the active Windows keyboard layout actually registers (#108).
LogicalKeyboardKey? logicalForPhysicalKey(PhysicalKeyboardKey physicalKey) =>
    _physicalToLogical[physicalKey];

/// PhysicalKeyboardKey → canonical LogicalKeyboardKey for keys whose logical
/// representation may differ across keyboard layouts but whose physical
/// position is stable. Keys here must be recordable per [isRecordableKey] —
/// covers the punctuation keys plus the always-recordable Latin letter and
/// digit positions (used when a non-Latin layout reports a non-ASCII
/// logical key for the same physical position).
final Map<PhysicalKeyboardKey, LogicalKeyboardKey> _physicalToLogical = {
  // X11 may report XF86Tools for the physical F13 key. Persist the F-key,
  // which the Linux registrar resolves against the active X11 key map.
  for (var n = 13; n <= 24; n++)
    PhysicalKeyboardKey(0x00070068 + n - 13): LogicalKeyboardKey(
      _functionKeyBase + n - 1,
    ),
  PhysicalKeyboardKey.semicolon: LogicalKeyboardKey.semicolon,
  PhysicalKeyboardKey.quote: LogicalKeyboardKey.quote,
  PhysicalKeyboardKey.backquote: LogicalKeyboardKey.backquote,
  PhysicalKeyboardKey.comma: LogicalKeyboardKey.comma,
  PhysicalKeyboardKey.minus: LogicalKeyboardKey.minus,
  PhysicalKeyboardKey.period: LogicalKeyboardKey.period,
  PhysicalKeyboardKey.slash: LogicalKeyboardKey.slash,
  PhysicalKeyboardKey.equal: LogicalKeyboardKey.equal,
  PhysicalKeyboardKey.bracketLeft: LogicalKeyboardKey.bracketLeft,
  PhysicalKeyboardKey.bracketRight: LogicalKeyboardKey.bracketRight,
  PhysicalKeyboardKey.backslash: LogicalKeyboardKey.backslash,
  PhysicalKeyboardKey.keyA: LogicalKeyboardKey.keyA,
  PhysicalKeyboardKey.keyB: LogicalKeyboardKey.keyB,
  PhysicalKeyboardKey.keyC: LogicalKeyboardKey.keyC,
  PhysicalKeyboardKey.keyD: LogicalKeyboardKey.keyD,
  PhysicalKeyboardKey.keyE: LogicalKeyboardKey.keyE,
  PhysicalKeyboardKey.keyF: LogicalKeyboardKey.keyF,
  PhysicalKeyboardKey.keyG: LogicalKeyboardKey.keyG,
  PhysicalKeyboardKey.keyH: LogicalKeyboardKey.keyH,
  PhysicalKeyboardKey.keyI: LogicalKeyboardKey.keyI,
  PhysicalKeyboardKey.keyJ: LogicalKeyboardKey.keyJ,
  PhysicalKeyboardKey.keyK: LogicalKeyboardKey.keyK,
  PhysicalKeyboardKey.keyL: LogicalKeyboardKey.keyL,
  PhysicalKeyboardKey.keyM: LogicalKeyboardKey.keyM,
  PhysicalKeyboardKey.keyN: LogicalKeyboardKey.keyN,
  PhysicalKeyboardKey.keyO: LogicalKeyboardKey.keyO,
  PhysicalKeyboardKey.keyP: LogicalKeyboardKey.keyP,
  PhysicalKeyboardKey.keyQ: LogicalKeyboardKey.keyQ,
  PhysicalKeyboardKey.keyR: LogicalKeyboardKey.keyR,
  PhysicalKeyboardKey.keyS: LogicalKeyboardKey.keyS,
  PhysicalKeyboardKey.keyT: LogicalKeyboardKey.keyT,
  PhysicalKeyboardKey.keyU: LogicalKeyboardKey.keyU,
  PhysicalKeyboardKey.keyV: LogicalKeyboardKey.keyV,
  PhysicalKeyboardKey.keyW: LogicalKeyboardKey.keyW,
  PhysicalKeyboardKey.keyX: LogicalKeyboardKey.keyX,
  PhysicalKeyboardKey.keyY: LogicalKeyboardKey.keyY,
  PhysicalKeyboardKey.keyZ: LogicalKeyboardKey.keyZ,
  PhysicalKeyboardKey.digit0: LogicalKeyboardKey.digit0,
  PhysicalKeyboardKey.digit1: LogicalKeyboardKey.digit1,
  PhysicalKeyboardKey.digit2: LogicalKeyboardKey.digit2,
  PhysicalKeyboardKey.digit3: LogicalKeyboardKey.digit3,
  PhysicalKeyboardKey.digit4: LogicalKeyboardKey.digit4,
  PhysicalKeyboardKey.digit5: LogicalKeyboardKey.digit5,
  PhysicalKeyboardKey.digit6: LogicalKeyboardKey.digit6,
  PhysicalKeyboardKey.digit7: LogicalKeyboardKey.digit7,
  PhysicalKeyboardKey.digit8: LogicalKeyboardKey.digit8,
  PhysicalKeyboardKey.digit9: LogicalKeyboardKey.digit9,
};

/// Keys that are recordable without a [labelForKey] entry: the media keys the
/// recorder whitelists as no-modifier keys.
final Set<LogicalKeyboardKey> _recordableNoLabelKeys = {
  LogicalKeyboardKey.mediaPlayPause,
  LogicalKeyboardKey.mediaStop,
  LogicalKeyboardKey.audioVolumeMute,
};

// ---------------------------------------------------------------------------
// Modifier serialization (storage format)
// ---------------------------------------------------------------------------

/// Serializes a set of held modifier keys to the canonical storage string.
///
/// Returns tokens in a deterministic order (`ctrl → shift → alt → meta`) so
/// roundtrips with [resolveModifiers] are stable. Left/Right variants are
/// treated as equivalent.
///
/// This is the **single source of truth** for the modifier storage format —
/// the recorder writes via this function and the registrar reads via
/// [resolveModifiers]. The two share their token vocabulary so display labels
/// (e.g. macOS `Option`, German `Strg`) never leak into persisted settings.
String serializeModifiers(Set<LogicalKeyboardKey> heldModifiers) {
  final parts = <String>[];
  if (heldModifiers.contains(LogicalKeyboardKey.controlLeft) ||
      heldModifiers.contains(LogicalKeyboardKey.controlRight)) {
    parts.add('ctrl');
  }
  if (heldModifiers.contains(LogicalKeyboardKey.shiftLeft) ||
      heldModifiers.contains(LogicalKeyboardKey.shiftRight)) {
    parts.add('shift');
  }
  if (heldModifiers.contains(LogicalKeyboardKey.altLeft) ||
      heldModifiers.contains(LogicalKeyboardKey.altRight)) {
    parts.add('alt');
  }
  if (heldModifiers.contains(LogicalKeyboardKey.metaLeft) ||
      heldModifiers.contains(LogicalKeyboardKey.metaRight)) {
    parts.add('meta');
  }
  return parts.join('+');
}

// ---------------------------------------------------------------------------
// Modifier resolution
// ---------------------------------------------------------------------------

/// Maps a stored modifier string (e.g. `'ctrl+shift'`) to a list of
/// [HotKeyModifier] values.
///
/// Unrecognised parts are silently skipped (e.g. the empty string `''` when
/// the user has no modifier set).
List<HotKeyModifier> resolveModifiers(String modifiers) {
  final parts = modifiers.toLowerCase().split('+');
  final result = <HotKeyModifier>[];
  for (final part in parts) {
    switch (part.trim()) {
      // Canonical storage tokens produced by serializeModifiers.
      case 'ctrl' || 'control':
        result.add(HotKeyModifier.control);
      case 'shift':
        result.add(HotKeyModifier.shift);
      case 'alt':
        result.add(HotKeyModifier.alt);
      case 'meta' || 'win' || 'super' || 'cmd':
        result.add(HotKeyModifier.meta);
      // AltGr is physically Ctrl+Alt (Windows). Registering it as Ctrl+Alt is
      // what makes an AltGr+key hotkey actually fire — a plain Alt registration
      // never matches because AltGr also holds the (left) Ctrl (#39).
      case 'altgr':
        result.add(HotKeyModifier.control);
        result.add(HotKeyModifier.alt);
      // Self-healing aliases for DBs corrupted by the pre-fix recorder, which
      // persisted localized display labels (Option/Strg/Umschalt/Befehl) as
      // storage strings. Accept them once so existing users don't have to
      // rebind; the next save writes the canonical token back.
      case 'option' || 'wahltaste':
        result.add(HotKeyModifier.alt);
      case 'strg':
        result.add(HotKeyModifier.control);
      case 'umschalt':
        result.add(HotKeyModifier.shift);
      case 'befehl':
        result.add(HotKeyModifier.meta);
    }
  }
  return result;
}
