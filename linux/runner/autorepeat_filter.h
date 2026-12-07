#ifndef RUNNER_AUTOREPEAT_FILTER_H_
#define RUNNER_AUTOREPEAT_FILTER_H_

#include <cstdint>
#include <optional>

// X11 autorepeat filter for push-to-talk key-up (XInput2 raw events). Pure
// and free of X11/GLib so autorepeat_filter_test.cc can run on any host.
//
// In non-detectable autorepeat mode a held key emits release/press pairs
// back to back. A release of the watched key therefore only arms a short
// confirmation timer; a press of the same key before it fires was
// autorepeat and disarms it. Only a release that stays unanswered is the
// user letting go.

enum class RawKeyAction {
  kIgnore,
  kScheduleRelease,
  kCancelPendingRelease,
};

// [watched_keycode] 0 means no push-to-talk key is held.
inline RawKeyAction ClassifyRawKeyEvent(unsigned watched_keycode,
                                        unsigned keycode, bool is_release) {
  if (watched_keycode == 0 || keycode != watched_keycode) {
    return RawKeyAction::kIgnore;
  }
  return is_release ? RawKeyAction::kScheduleRelease
                    : RawKeyAction::kCancelPendingRelease;
}

// Longest press that is still reported with its length; a longer gap is not
// a tap and is passed on as unknown.
constexpr std::uint64_t kMaxPressMs = 60000;

// Press length in ms from two X server times (ms, 32-bit, wraps). Unsigned
// subtraction stays right across a wrap. Empty when the press start was not
// seen or the length is implausible.
inline std::optional<long> PressDurationMs(bool down_known,
                                           unsigned int down_ms,
                                           unsigned int up_ms) {
  if (!down_known) return std::nullopt;
  const auto elapsed = static_cast<std::uint64_t>(up_ms - down_ms);
  if (elapsed > kMaxPressMs) return std::nullopt;
  return static_cast<long>(elapsed);
}

// X server time (ms, 32-bit, wraps about every 49 days) as a growing 64-bit
// value, so the Dart side can subtract two stamps without knowing the wrap.
// Every step is a difference to the previous stamp, so a late-fed event is
// fine as long as it is less than half the range away; a step back of that
// size is a late event, not a wrap.
class UnwrappedServerTime {
 public:
  std::uint64_t Unwrap(std::uint32_t server_ms) {
    if (started_) {
      const auto step = static_cast<std::int32_t>(server_ms - last_);
      const auto next = static_cast<std::int64_t>(value_) + step;
      value_ = next < 0 ? 0 : static_cast<std::uint64_t>(next);
    } else {
      value_ = server_ms;
      started_ = true;
    }
    last_ = server_ms;
    return value_;
  }

 private:
  bool started_ = false;
  std::uint32_t last_ = 0;
  std::uint64_t value_ = 0;
};

// Press tracking for the XDG GlobalShortcuts portal (Wayland hotkey).
//
// Measured on Ubuntu 26.04 (GNOME Shell 50.1, xdg-desktop-portal-gnome 50,
// lab guest ubu, #2268): the Activated/Deactivated timestamps count
// milliseconds, and a held shortcut sends Activated again with the key
// autorepeat (first after the repeat delay, then about every 30 ms) before
// the single Deactivated. Taking every Activated as the press start and the
// stamps as microseconds turned a 3 s hold into 0 ms: the release counted as
// a short first tap and the dictation was discarded.
//
// Only an Activated that does not follow a held one within
// kPortalRepeatGapMs starts a press; the press length runs from that first
// stamp. A Deactivated that never came cannot swallow later presses for
// longer than that gap.
constexpr std::uint64_t kPortalRepeatGapMs = 1200;

class PortalPressTracker {
 public:
  // An Activated with its timestamp (0: the portal gave none). True for a
  // new press, false for an autorepeat of the press being held.
  bool Activated(std::uint64_t stamp_ms) {
    const bool repeat = held_ && stamp_ms != 0 && last_ms_ != 0 &&
                        stamp_ms >= last_ms_ &&
                        stamp_ms - last_ms_ <= kPortalRepeatGapMs;
    last_ms_ = stamp_ms;
    if (repeat) return false;
    held_ = true;
    down_ms_ = stamp_ms;
    return true;
  }

  // A Deactivated: the press length in ms, empty when the press start is not
  // known or the stamps are implausible. Ends the press either way.
  std::optional<long> Deactivated(std::uint64_t stamp_ms) {
    const bool known = held_ && down_ms_ != 0 && stamp_ms != 0;
    const std::uint64_t down = down_ms_;
    Reset();
    if (!known || stamp_ms < down) return std::nullopt;
    const std::uint64_t elapsed = stamp_ms - down;
    if (elapsed > kMaxPressMs) return std::nullopt;
    return static_cast<long>(elapsed);
  }

  // The portal session closed: no press is held any more.
  void Reset() {
    held_ = false;
    down_ms_ = 0;
    last_ms_ = 0;
  }

 private:
  bool held_ = false;
  std::uint64_t down_ms_ = 0;
  std::uint64_t last_ms_ = 0;
};

#endif  // RUNNER_AUTOREPEAT_FILTER_H_
