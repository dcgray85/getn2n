# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Product goal

This is an app to tune a guitar. It should allow the user to select from several types of popular guitar tunings and then allow the user to use this app to tune each string on their guitar. It should also handle 12 string guitars.

## Build and test

SwiftUI iOS app (iPhone and iPad), Xcode 27, iOS 27 deployment target, Swift 6. One scheme: `Tuner`. Tests use **Swift Testing** (`import Testing`, `@Test`, `#expect`), not XCTest.

**Pitch detection and the tuner logic live in the TunerKit package** (its own repo, [github.com/dcgray85/TunerKit](https://github.com/dcgray85/TunerKit), checked out at `../TunerKit`). The app uses its TunerDSP, TunerEngine and TunerMicrophone products. TunerKit has its own `CLAUDE.md`, tests (`swift test` there) and portability rules, because it's also built for Android. Change DSP or session logic there, not here.

**Android:** the Android app (`../Tuner-Android`) uses the same TunerKit code through a Kotlin bridge in `../TunerKit/AndroidBridge`. The plan, its status and the next step are in `docs/plans/tunerkit-and-android.md`.

```sh
# Build
xcodebuild -project Tuner.xcodeproj -scheme Tuner -destination 'platform=iOS Simulator,name=iPhone 17' build

# All tests (the app's own; TunerKit's run with `swift test` in ../TunerKit)
xcodebuild -project Tuner.xcodeproj -scheme Tuner -destination 'platform=iOS Simulator,name=iPhone 17' test

# One suite, or one test (Target/Suite/testMethod)
xcodebuild ... test -only-testing:TunerTests/TunerViewModelTests
xcodebuild ... test -only-testing:TunerTests/TunerViewModelTests/forwardsReadings
```

The project file is the JSON-format `Tuner.xcodeproj/project.xcproj`. Its `packages` entry is TunerKit from GitHub, on branch `main`; `Tuner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` pins the exact commit, so commit that file too. Check a hand edit of the project file with `xcrun xcprojformatter --update Tuner.xcodeproj`: it rejects unknown required keys but silently drops unknown optional ones, so compare the result. The `Tuner/` and `TunerTests/` folders are synced, so a new `.swift` file in them joins its target automatically. You don't need to edit the project file.

## Changing TunerKit and the app together

The app builds the TunerKit commit pinned in `Package.resolved`, not your local checkout. So:
- **To try TunerKit changes in the app before pushing them:** drag the `../TunerKit` folder into Xcode's Project Navigator. A local package with the same name overrides the GitHub one. Remove it before committing the app, since it changes the project file.
- **After pushing TunerKit:** in Xcode, choose File > Packages > Update to Latest Package Versions (or delete the pin and run `xcodebuild -resolvePackageDependencies`), then commit the updated `Package.resolved`.

## Concurrency model (read before editing)

- Build settings set `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and approachable concurrency. **Every type in the app is MainActor unless it says otherwise.** (TunerKit is the opposite: `nonisolated` by default.)
- Member import visibility is on: a file that uses a TunerKit type, *or switches on its enum cases*, must import that module itself (e.g. `TunerView` imports `TunerEngine` for `TunerSession.State`).
- Test suites that touch MainActor types (for example, the view model) are marked `@MainActor`.

## Architecture

TunerKit does audio → readings → what to show; see its `CLAUDE.md`. In brief, an `AudioSource` (`MicrophoneSource`, or `FakeAudioSource` for previews) streams chunks to the `PitchAnalyzer` actor, which yields `PitchReading?`s. `TunerSession` turns those into the state the screen shows: the note, its smoothed cents, fading, per-string checks and celebrations. Design notes on the checks: `docs/plans/all-strings-in-tune.md`.

The app adds:
- **`TunerViewModel`** (`@Observable`, MainActor) is a thin wrapper. It holds a `TunerSession`, forwards to it, and owns the audio. `run()` feeds the analyzer's readings to the session and stops the source when cancelled. If the stream ends by itself (the audio was cut off: an interruption ended or the route changed), it starts the source again; if a start fails, it shows the error and returns. `TunerView` runs it in `.task(id:)` only while the app isn't in the background, so coming back always restarts the microphone (iOS cuts a recording app's input off in the background) and retries a failed start. A tuning change also goes to the running `PitchAnalyzer` (`setTuning(_:)`), so the microphone isn't restarted. Back from the background, `TunerView` calls `startOver()`.
- **App shell**: `TunerApp` builds `AppEnvironment.live()` (microphone). `AppEnvironment.preview()` uses `FakeAudioSource` and skips the permission check. `RootView` switches on `MicrophonePermission`: `MicPermissionView`, `MicDeniedView`, or `TunerView`. `AppEnvironment` is injected with `.environment(...)`.
- **Songs** (`Features/Songs`): `SongsButton` opens `SongListView`, a searchable sheet of TunerKit's `Song.all`. `SongSection` does the grouping (current tuning first) and `Song.matches(_:)` the search. Picking a song sets the saved tuning, never the 12-String switch. The song itself is `@State` in `TunerView`: gone on relaunch or when another tuning is picked. `SongLabel` floats below the picker as an overlay, because reserving layout space for it shrinks the dial.
- **Chime and speech** (`CheckCue.swift`): when a string earns its check (`TunerSession.checksEarned` goes up), the view model plays its `CheckCue`. `ChimeCue` plays `chime.wav` if the menu's Chime When in Tune is on (`@AppStorage("chime")`, on by default), then has VoiceOver, if it's running, say the session's `checkAnnouncement`. The microphone hears both, and a voice falls in the guitar's range, so the view model sets `session.isPaused` until the sound is over. If you change the chime's length (`scripts/make-chime.py` makes both apps' files), change `ChimeCue`'s times in both apps.
- **UI**: `TunerView` (songs button, tuning picker, readout, string row, celebration), `NeedleView` (the dial), `SunburstBackground` (gradient and wood grain).

## Tunings

`Tuning` (in TunerKit) is a name plus its strings, low to high. `Tuning.all` is the list the picker shows (six-string only). A tuning's `name` is its id and is what's saved (`@AppStorage("tuningName")` in `TunerView`), so names must stay unique and stable.

**12-string:** the picker's menu has a 12-String toggle (`@AppStorage("twelveString")`), and `TunerView` uses `Tuning.named(name, twelveString:)`, the tuning's `twelveString` version from TunerKit: the four low strings paired an octave up, the top two in unison. Its `strings` lists all 12, each pair together, thicker string first, and `courses` gives each pair's positions; `StringRow` stacks each pair, thinner string on top. Strings that share a note can't be told apart by ear, so every chip with the heard note lights up, and `TunerSession` checks them one pluck at a time (see TunerKit's `CLAUDE.md`).

## Testing approach

- The DSP and session tests live in TunerKit.
- The app's `TunerViewModelTests` only checks that the view model forwards to its session, with an unused `AudioSource`.
- `SongSectionTests` covers the song list's grouping, search and details. The songs themselves are checked in TunerKit's `SongTests`.
