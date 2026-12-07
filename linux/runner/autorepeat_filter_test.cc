// Unit test for autorepeat_filter.h. Plain C++17, no X11/GLib, so it builds
// on any host: test/scripts/autorepeat_filter_test.sh compiles and runs it
// (also in the Linux CI job).
#include "autorepeat_filter.h"

#include <cstdint>
#include <cstdio>

namespace {

int failures = 0;

void Expect(bool ok, const char* what) {
  if (!ok) {
    std::fprintf(stderr, "FAIL: %s\n", what);
    ++failures;
  }
}

// Feeds raw events through the filter the way the host does: a release arms
// the confirmation timer, a press of the same key disarms it. Returns whether
// the timer is still armed afterwards, i.e. whether key-up would be reported.
struct Sim {
  unsigned watched;
  bool armed = false;
  void Feed(unsigned keycode, bool is_release) {
    switch (ClassifyRawKeyEvent(watched, keycode, is_release)) {
      case RawKeyAction::kScheduleRelease:
        armed = true;
        break;
      case RawKeyAction::kCancelPendingRelease:
        armed = false;
        break;
      case RawKeyAction::kIgnore:
        break;
    }
  }
};

}  // namespace

int main() {
  constexpr unsigned kKey = 65;
  constexpr unsigned kOther = 66;

  Expect(ClassifyRawKeyEvent(0, kKey, true) == RawKeyAction::kIgnore,
         "nothing watched: release ignored");
  Expect(ClassifyRawKeyEvent(kKey, kOther, true) == RawKeyAction::kIgnore,
         "other key release ignored");
  Expect(ClassifyRawKeyEvent(kKey, kOther, false) == RawKeyAction::kIgnore,
         "other key press ignored");
  Expect(ClassifyRawKeyEvent(kKey, kKey, true) ==
             RawKeyAction::kScheduleRelease,
         "watched release schedules key-up");
  Expect(ClassifyRawKeyEvent(kKey, kKey, false) ==
             RawKeyAction::kCancelPendingRelease,
         "watched press cancels pending key-up");

  Sim held{kKey};
  for (int i = 0; i < 5; ++i) {
    held.Feed(kKey, true);
    held.Feed(kKey, false);
  }
  Expect(!held.armed, "autorepeat release/press pairs never report key-up");

  Sim released{kKey};
  released.Feed(kKey, true);
  released.Feed(kKey, false);
  released.Feed(kKey, true);
  Expect(released.armed, "final release after autorepeat reports key-up");

  Sim chord{kKey};
  chord.Feed(kKey, true);
  chord.Feed(kOther, false);
  Expect(chord.armed, "pressing another key does not cancel key-up");

  // Press length: known start only, plausible length, wrap of the clock.
  Expect(!PressDurationMs(false, 100, 250).has_value(),
         "unknown press start gives no length");
  Expect(PressDurationMs(true, 100, 250) == 150L, "press length in ms");
  Expect(PressDurationMs(true, 0xFFFFFFF0u, 0x10u) == 32L,
         "press length across a 32-bit clock wrap");
  Expect(!PressDurationMs(true, 0, 60001).has_value(),
         "press longer than the cap gives no length");
  Expect(PressDurationMs(true, 0, 60000) == 60000L, "cap itself is kept");
  // GlobalShortcuts portal: millisecond stamps, autorepeat Activated while
  // held (sequence measured on GNOME 50, #2268).
  PortalPressTracker portal;
  Expect(portal.Activated(124112310), "first Activated starts the press");
  Expect(!portal.Activated(124112810),
         "Activated after the repeat delay is autorepeat");
  bool repeats_only = true;
  for (std::uint64_t t = 124112843; t <= 124115406; t += 30) {
    repeats_only = repeats_only && !portal.Activated(t);
  }
  Expect(repeats_only, "Activated every 30 ms while held is autorepeat");
  Expect(portal.Deactivated(124115408) == 3098L,
         "press length runs from the first Activated, in ms");
  Expect(portal.Activated(124120000), "after Deactivated a new press starts");
  Expect(portal.Deactivated(124120150) == 150L, "a short tap stays short");
  Expect(!portal.Deactivated(124120300).has_value(),
         "Deactivated without a held press gives no length");
  PortalPressTracker lost;
  lost.Activated(1000);
  Expect(lost.Activated(5000),
         "a press long after a lost Deactivated is a new press");
  Expect(lost.Deactivated(5200) == 200L, "and is timed from its own start");
  PortalPressTracker stampless;
  Expect(stampless.Activated(0), "a stampless Activated is a press");
  Expect(stampless.Activated(0), "stampless repeats are left to Dart");
  Expect(!stampless.Deactivated(0).has_value(),
         "stampless press gives no length");
  PortalPressTracker twisted;
  twisted.Activated(5000);
  Expect(!twisted.Deactivated(1000).has_value(),
         "portal release before press gives no length");
  PortalPressTracker capped;
  capped.Activated(1);
  Expect(!capped.Deactivated(60002).has_value(),
         "portal press longer than the cap gives no length");

  // Unwrapped server time: grows across the 32-bit wrap, tolerates a late one.
  UnwrappedServerTime unwrapped;
  Expect(unwrapped.Unwrap(100) == 100u, "first stamp is kept");
  Expect(unwrapped.Unwrap(250) == 250u, "stamps grow");
  UnwrappedServerTime wrap;
  wrap.Unwrap(0xFFFFFFF0u);
  Expect(wrap.Unwrap(0x10u) == 0xFFFFFFF0ull + 32u,
         "the 32-bit wrap keeps growing");
  Expect(wrap.Unwrap(0x08u) == 0xFFFFFFF0ull + 24u,
         "a slightly late event steps back, not a whole wrap");

  if (failures == 0) std::puts("autorepeat_filter_test: OK");
  return failures == 0 ? 0 : 1;
}
