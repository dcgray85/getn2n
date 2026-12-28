# Plan: "All strings in tune"

Let the player know when every string of the current tuning is in tune.
This builds on the string row (`StringRow` in `TunerView.swift`). Almost
all the logic goes in `TunerViewModel`, where it can be tested by feeding
readings to `handle(_:)`, as the existing view model tests do.

## When a string counts as tuned

- **Earning the check.** A string counts as tuned once it has been held
  within ±2 cents (the current in-tune range, `inTuneCents`) for about half a
  second. That's about 5 readings in a row, judged on the same smoothed
  value the needle shows. A needle sweeping through zero while the peg turns
  doesn't count.
- **Losing it.** A string loses its check if it's played again and stays
  more than 5 cents out for about half a second. The gap between 2 and 5
  cents stops a string sitting right at the edge from flickering on and
  off. It also matters because a freshly plucked string starts a few cents
  sharp and then settles, and that shouldn't cost the check.
- **What doesn't count.** Readings from a string that has gone quiet (the
  faded note) neither earn nor lose a check. Neither do readings ignored
  after a tuning switch.
- **When checks clear.** Switching tunings clears every check, and so does
  relaunching the app. Checks aren't saved, because strings drift between
  sessions.
- **Chromatic mode.** With no tuning (`tuning == nil`), the feature is off.

## What the player sees

- **Each string.** A chip turns dark green (`Color.inTune`) with a small
  check mark when its string is done. The string being played still gets
  the filled circle on top of that.
- **All strings done:**
  - a success vibration (`.sensoryFeedback(.success, trigger:)`);
  - the chips light up one after another, low to high;
  - the middle of the sunburst glows briefly;
  - "All strings in tune" appears where "Play a string" usually is.
- **Reduce Motion.** With it on, the effects fade in instead of moving.
- **No sound,** since the app is listening through the microphone. *(Changed
  later: each check now chimes, and the tuner ignores the microphone
  meanwhile. See "Chime and speech" in `CLAUDE.md`.)*
- **Only once.** The celebration happens once each time all strings are
  done. If a string goes out and is fixed again, it happens again;
  otherwise it doesn't repeat.

## How it's built

- **New view model state:**
  - the set of tuned strings;
  - a run-length count of in-tune or out-of-tune readings for the string
    being heard;
  - an `allInTune` flag;
  - a celebration counter that goes up once per celebration and drives
    the vibration and animation.
- **Strings are tracked by position, not by note.** For six-string
  tunings the two are the same, but a 12-string has pairs of strings tuned
  to the same note (the B and E pairs), and its checks will need to be per
  pair.
- **The view** reads that state. `StringRow` gets a "done" look, and the
  celebration goes in an overlay.
- **Hold lengths and the 5-cent limit** are init parameters, like
  `silenceWindows` and `inTuneCents` today, so tests can pin them.

## Tests (view model, hand-made readings)

- Five in-tune readings in a row earn the check; four don't.
- Readings between 2 and 5 cents neither earn nor lose a check.
- Staying more than 5 cents out for the hold length loses the check.
- Faded readings don't count either way.
- All strings done sets `allInTune`, and the celebration counter goes up
  exactly once.
- Losing one string and earning it back celebrates again.
- Switching tunings clears all checks and `allInTune`.
- Chromatic mode never tracks checks.

## Decisions (implemented with the defaults)

1. **The hold** is half a second: `holdReadings = 5`.
2. **Checks don't expire.** They clear only on a tuning change or relaunch.
3. **The full celebration**: vibration, chips lighting up in turn, glow,
   and the message.
