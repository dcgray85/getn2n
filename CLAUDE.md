# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Product goal

This is an app to tune a guitar. It should allow the user to select from several types of popular guitar tunings and then allow the user to use this app to tune each string on their guitar. It should also handle 12 string guitars.

## Build and test

SwiftUI iOS app (iPhone and iPad), Xcode 27, iOS 27 deployment target, Swift 6. No package dependencies. One scheme: `Tuner`. Tests use **Swift Testing** (`import Testing`, `@Test`, `#expect`), not XCTest.

```sh
# Build
xcodebuild -project Tuner.xcodeproj -scheme Tuner -destination 'platform=iOS Simulator,name=iPhone 17' build

# All tests
xcodebuild -project Tuner.xcodeproj -scheme Tuner -destination 'platform=iOS Simulator,name=iPhone 17' test

# One suite, or one test (Target/Suite/testMethod)
xcodebuild ... test -only-testing:TunerTests/PitchDetectorTests
xcodebuild ... test -only-testing:TunerTests/TunerSessionTests/startsIdle
```

The project file is the JSON-format `Tuner.xcodeproj/project.xcproj`. The `Tuner/` and `TunerTests/` folders are synced, so a new `.swift` file in them joins its target automatically. You don't need to edit the project file.

## Concurrency model (read before editing)

- Build settings set `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and approachable concurrency. **Every type is MainActor unless it says otherwise.** The DSP and audio value types (`Note`, `PitchDetector`, `SlidingWindow`, `Tuning`, `PitchReading`, `AudioStream`) and the tuner logic (`TunerSession`) are marked `nonisolated` so they can run off the main thread. Keep that marking on new types of this kind. Use `@concurrent` for work that must run in the background (see `FakeAudioSource.play` and `setAudioSessionActive`).
- Test suites that touch MainActor types (for example, the view model) are marked `@MainActor`.

## Architecture: audio → readings → UI

The pipeline uses `AsyncStream`s, from the microphone to the screen:

1. **`AudioSource`** (`Core/Audio`) is a protocol with `start() -> AudioStream` (sample rate plus `AsyncStream<[Float]>` of mono chunks) and `stop()`. There are two implementations:
   - `MicrophoneSource` uses an AVAudioEngine input tap and a `.record`/`.measurement` session.
   - `FakeAudioSource` generates a synthetic plucked string whose pitch drifts, for SwiftUI previews and the simulator.
   Both streams use `.bufferingNewest(8)`: a tuner should drop old audio, not catch up on it.
2. **`PitchAnalyzer`** (actor) feeds chunks into a `SlidingWindow` (16,384 samples, hop of 2,048). It analyzes **only the newest** complete window so it never falls behind real time. It returns `PitchReading?`, where `nil` means silence. `PitchAnalyzer.readings(from:tuning:)` wraps this as a stream that cancels its work when the reader stops listening.
3. **`PitchDetector`** (`Core/DSP`, Accelerate/vDSP) works in this order:
   1. RMS silence floor (`minimumRMS`, deliberately low so a decaying string is still heard).
   2. Hann window, then FFT to get the squared-magnitude spectrum.
   3. Harmonic product spectrum, which avoids octave errors on low strings with a weak fundamental.
   4. Fallback to the loudest bin if the HPS pick lacks energy (`fundamentalThreshold`).
   5. Clarity check (`minimumClarity`): the pitch bin must stand far above the median bin. This, not loudness, is what rejects noise.
   6. Parabolic interpolation for sub-bin accuracy.
   The search is limited to 60–1500 Hz.

   The analyzer adds a second, higher level (`startRMS`, judged on the detected pitch's own level, `Detection.level`: its share of the spectrum's energy times the window's level, so other sounds in the window don't count) for starting a new note. Quieter windows only count while they stay within `followCents` of the note already being followed, so the needle keeps moving as a plucked string rings down. The followed note survives `followGrace` missed windows (~1 s), so a brief dropout doesn't end it.
4. **Note matching**: with a `Tuning`, `Tuning.nearestString(to:)` picks the closest string by **cents** (not Hz) and reports that distance. Pitches more than `maxCents` (300) from every string give no match, and no chromatic fallback: they're a voice or other sound, not a string. Between strings this cap never applies; it only rejects pitches above the top string or below the bottom one. With `tuning == nil` it is chromatic mode (`Note.nearest(to:)`). `Note` is MIDI-number based (A4 = 69 = 440 Hz).
5. **`TunerSession`** (`Core/Engine`, a `nonisolated` value type with no UI or audio, so it can be shared with Android) turns readings into a `State`:
   - `idle`, `listening`, `hearing`, `faded`, or `failed`.
   - Smoothing: exponential blend of cents for the same note.
   - Silence hold: after `silenceWindows` quiet readings, `hearing` becomes `faded`, so the last note stays on screen.
   - `isInTune`: within `inTuneCents`.
   - Per-string checks (`tunedStrings`, by position in the tuning): earned by holding within `inTuneCents` for `holdReadings` readings in a row, lost by staying past `outOfTuneCents` that long (judged on the smoothed cents). `allInTune` when every string has one; `celebrations` goes up once each time that becomes true and drives the view's haptic, glow and chip light-up. Checks clear on a tuning change and aren't saved. Design notes: `docs/plans/all-strings-in-tune.md`.
   **`TunerViewModel`** (`@Observable`, MainActor) is a thin wrapper: it holds the session, forwards to it, and owns the audio. `run()` runs for the lifetime of the view's `.task`, feeds the analyzer's readings to the session, and stops the source when cancelled. A tuning change also goes to the running `PitchAnalyzer`.

**App shell**: `TunerApp` builds `AppEnvironment.live()` (microphone). `AppEnvironment.preview()` uses `FakeAudioSource` and skips the permission check. `RootView` switches on microphone permission: `MicPermissionView`, `MicDeniedView`, or `TunerView`. `AppEnvironment` is injected with `.environment(...)`.

## Tunings

`Tuning` (`Core/DSP/Tuning.swift`) is a name plus its strings as `Note`s, low to high, built from MIDI numbers. `Tuning.all` is the list the picker shows (six-string only); a tuning's `name` is its id and is what's saved (`@AppStorage("tuningName")` in `TunerView`), so names must stay unique and stable. `TunerViewModel.tuning` can change while running: the view model owns the `PitchAnalyzer` and calls `setTuning(_:)` on it, so the microphone isn't restarted, and readings of strings not in the new tuning are dropped. There is no 12-string support yet. For 12-string, keep in mind that paired octave strings are 1200 cents apart. `nearestString` will match a reading to whichever course member is closer, so the octave pair needs deliberate handling.

## Testing approach

- `TunerTests/TestSignal.swift` builds deterministic synthetic audio: sines, `pluckedString` and `weakFundamental` harmonic presets, seeded noise (`SplitMix64`), and mixes. Use it instead of recorded audio. The generator has its own sanity tests in the same file.
- Session tests (`TunerSessionTests`, `TunedStringsTests`) call `handle(_:)` directly with handmade `PitchReading`s, so no audio or timing is involved. `TunerViewModelTests` only checks that the view model forwards to its session, with an unused `AudioSource`.
