# GetN2n architecture: from microphone to screen

GetN2n is two native apps around one shared Swift core. Each app captures audio and draws the screen with its platform's own tools. Everything in between (finding the pitch, matching it to a string, deciding what counts as in tune) is the same Swift code on both.

| Repo | Contains | Language |
|---|---|---|
| [TunerKit](https://github.com/dcgray85/TunerKit) | DSP, tuner logic, the tunings, the Apple microphone code, and the Android bridge | Swift |
| [getn2n](https://github.com/dcgray85/getn2n) (this repo) | The iPhone and iPad app | SwiftUI |
| [getn2n-android](https://github.com/dcgray85/getn2n-android) | The Android app, including its microphone code | Kotlin, Jetpack Compose |

## Overview

```mermaid
flowchart TD
    subgraph ios1["iOS: capture"]
        A1["MicrophoneSource<br/>AVAudioEngine tap"]
    end
    subgraph and1["Android: capture"]
        B1["Microphone<br/>AudioRecord"]
    end
    subgraph core["TunerKit: shared Swift"]
        C1["PitchTracker<br/>sliding window, follow rules"]
        C2["PitchDetector<br/>FFT, pitch in Hz"]
        C3["Tuning<br/>nearest string, cents"]
        C4["TunerSession<br/>smoothing, fading, checks"]
        C1 --> C2 --> C3 --> C4
    end
    subgraph and2["Android: screen"]
        B2["TunerEngine and TunerViewModel"] --> B3["TunerScreen (Compose)"]
    end
    subgraph ios2["iOS: screen"]
        A2["TunerViewModel"] --> A3["TunerView (SwiftUI)"]
    end
    A1 -->|"PitchAnalyzer actor"| C1
    B1 -->|"AndroidTuner over JNI"| C1
    C4 --> B2
    C4 --> A2
```

The data gets smaller at each stage:

| Stage | Output | Rate |
|---|---|---|
| Capture | Chunks of mono `Float` samples, -1 to 1 | About 10 chunks a second |
| `PitchTracker` | `PitchReading?`: frequency, note, cents, level; `nil` means nothing heard | At most one per chunk |
| `TunerSession` | State: the note, smoothed cents, checked strings, celebration count | Updated per reading |
| UI | The dial, note name and string row | Redrawn when the state changes |

## 1. Capture

Both apps turn off as much of the system's audio processing as they can. Automatic gain or noise suppression would distort a decaying string.

| | iOS | Android |
|---|---|---|
| Code | [`MicrophoneSource`](https://github.com/dcgray85/TunerKit/blob/main/Sources/TunerMicrophone/MicrophoneSource.swift) (in TunerKit) | [`Microphone`](https://github.com/dcgray85/getn2n-android/blob/main/app/src/main/java/com/dcgray/getn2n/audio/Microphone.kt) (in the app) |
| API | `AVAudioEngine` input tap | `AudioRecord`, blocking reads |
| Unprocessed input | Audio session category `.playAndRecord` (so the app can chime while listening), mode `.measurement` | `UNPROCESSED` source if supported, otherwise `VOICE_RECOGNITION` |
| Sample rate | Whatever the hardware reports | 48 kHz requested; the record's reported rate is used |
| Chunk | 4,096 frames requested; the system decides the actual size | 0.1 s (4,800 samples at 48 kHz) |
| If processing falls behind | The stream keeps the newest 8 chunks and drops older ones | The recording buffer holds at least 0.4 s |
| Delivery | `AsyncStream<[Float]>`, inside an `AudioStream` | `read(FloatArray)` on the audio thread |

Each platform puts capture behind an interface, so a synthetic string can replace the microphone in previews, tests and screenshot mode:
- **iOS:** `AudioSource`, implemented by `MicrophoneSource` and `FakeAudioSource`.
- **Android:** `AudioInput`, implemented by the microphone, `ScriptedInput` and a synthetic input in the tests.

## 2. DSP: from samples to a pitch

This is the `TunerDSP` product of TunerKit.

### Windowing: `PitchTracker`

[`PitchTracker`](https://github.com/dcgray85/TunerKit/blob/main/Sources/TunerDSP/PitchTracker.swift) collects chunks in a `SlidingWindow` of 16,384 samples that advances 2,048 at a time. At 48 kHz, that's a 341 ms window moving in 43 ms steps.

When a chunk completes several windows, only the newest is analyzed. A tuner should show what's playing now, not catch up on the past.

### Detection: `PitchDetector`

[`PitchDetector`](https://github.com/dcgray85/TunerKit/blob/main/Sources/TunerDSP/PitchDetector.swift) takes one window through these steps. Any gate that fails means "no pitch".

1. **Loudness gate.** A window with an RMS below 0.0005 is silence.
2. **Hann window and FFT.** The window's edges are faded, then a real FFT gives the energy in each frequency bin. At 48 kHz, a bin is 2.93 Hz wide.
3. **Harmonic product spectrum.** Each candidate from 60 to 1,500 Hz is scored on its own energy and that of its 2nd and 3rd harmonics together. This finds the fundamental even when an overtone is louder.
4. **Octave-error check.** If the winner has less than 3% of the loudest bin's energy, the loudest bin is used instead.
5. **Clarity gate.** The peak must have at least 100 times the energy of the median bin. Strings pass and noise doesn't.
6. **Refinement.** A parabola through the peak and its neighbors finds the pitch between bins. This step is essential: at the low E (82.4 Hz), one bin is about 60 cents wide, and "in tune" means within 2 cents.
7. **Level.** The loudness of the pitch and its overtones alone is measured, leaving out other sounds in the window.

### Following a ringing string

`PitchTracker` then decides whether to believe the pitch:
- **Loud enough to start a note:** a level of at least 0.002 is always accepted.
- **Quieter than that:** it's accepted only within 100 cents of the last reading. A fading string keeps moving the needle, but a faint hum can't start a note.
- **Grace period:** the followed note is forgotten after 10 missed windows in a row, about a second.

### Matching to a string

[`Tuning.nearestString(to:)`](https://github.com/dcgray85/TunerKit/blob/main/Sources/TunerDSP/Tuning.swift) picks the closest string of the chosen tuning, measured in cents. A pitch more than 300 cents from every string (a voice, for example) counts as nothing heard. With no tuning, `Note.nearest(to:)` matches the nearest chromatic note; neither app's UI uses that mode.

### The one platform difference: the FFT

[`Spectrum.swift`](https://github.com/dcgray85/TunerKit/blob/main/Sources/TunerDSP/Spectrum.swift) uses Apple's Accelerate where it exists and a pure-Swift FFT elsewhere, including Android. Both return the same scale, and tests require the detected pitches to agree within 0.1 cent.

`TunerDSP` and `TunerEngine` don't import Foundation, which keeps them portable and the Android app smaller.

## 3. Tuner logic: `TunerSession`

[`TunerSession`](https://github.com/dcgray85/TunerKit/blob/main/Sources/TunerEngine/TunerSession.swift) (the `TunerEngine` product) turns readings into what the screen shows. It's a value type with no clock, threads or UI code: it counts readings, so its timings below assume about 10 a second.

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> listening: audio starts
    idle --> failed: audio can't start
    listening --> hearing: a reading
    hearing --> hearing: more readings
    hearing --> faded: 20 quiet readings (about 2 s)
    faded --> hearing: a reading
    hearing --> listening: start over
    faded --> listening: start over
    failed --> listening: audio starts
```

Two transitions aren't drawn. On iOS, restarting the audio after it was cut off returns to `listening` from any state (keeping the checks), or goes to `failed` if the restart fails. On Android, the session never enters `failed`, because Kotlin handles microphone errors.

- **Smoothing:** each reading of the same note moves the shown cents 30% of the way toward it. A new note, or one after a fade, shows as is.
- **In tune:** within 2 cents, judged on the smoothed value the needle shows.
- **Checks:** a string earns its check after 5 readings in a row in tune (about 0.5 s). It loses it after 5 in a row more than 5 cents out. The gap between 2 and 5 cents stops a check from flickering.
- **Celebration:** `celebrations` goes up by one each time every string is checked. The UI animates when the number changes.
- **Starting over:** a tuning change, or a return from the background, clears the note and checks.

**12-string guitars.** Strings tuned to the same note can't be told apart by ear, so each pluck can check only one of them. A new pluck is a different note, a quiet reading, or a sudden rise to 3 times the pluck's quietest level so far. The design is explained in [all-strings-in-tune.md](plans/all-strings-in-tune.md) and TunerKit's `CLAUDE.md`.

## 4. The iOS app

```mermaid
flowchart LR
    M["MicrophoneSource"] -->|"AudioStream"| P["PitchAnalyzer (actor)"]
    P -->|"AsyncStream of readings"| V["TunerViewModel (MainActor)"]
    V --> S["TunerSession"]
    S -->|"@Observable"| U["TunerView"]
    U -->|"tuning, start over"| V
```

- **[`PitchAnalyzer`](https://github.com/dcgray85/TunerKit/blob/main/Sources/TunerDSP/PitchAnalyzer.swift)** is a thin actor around `PitchTracker`. It keeps the FFT work off the main thread.
- **[`TunerViewModel`](../Tuner/Features/Tuner/TunerViewModel.swift)** owns the audio and holds the `TunerSession`. `run()` starts the source, feeds readings to the session, and stops the source when cancelled.
- **[`TunerView`](../Tuner/Features/Tuner/TunerView.swift)** draws the state: the tuning picker, note, dial ([`NeedleView`](../Tuner/Features/Tuner/NeedleView.swift)) and string row. It saves the tuning with `@AppStorage`.
- **[`SongListView`](../Tuner/Features/Songs/SongListView.swift)** lists TunerKit's songs by tuning, with search. Picking one switches to its tuning.
- **[`RootView`](../Tuner/App/RootView.swift)** shows the permission screens until the microphone is allowed. **[`AppEnvironment`](../Tuner/App/AppEnvironment.swift)** chooses the real microphone or the fake string.

**Threads.** App types are on the main actor by default. The audio tap runs on the system's audio thread and only copies samples into the stream. `TunerSession` runs on the main actor, which is fine because it does so little.

**Changing the tuning** updates the session at once and the analyzer a moment later, without restarting the microphone. A reading already on its way for the old tuning is ignored if its note isn't in the new one.

## 5. The Android app

```mermaid
flowchart LR
    subgraph thread["One thread: TunerAudio"]
        M["AudioRecord"] -->|"FloatArray"| E["TunerEngine"]
        E -->|"JNI"| T["AndroidTuner (Swift)"]
    end
    E -->|"StateFlow of TunerUiState"| V["TunerViewModel"]
    V --> U["TunerScreen"]
    U -->|"tuning"| V
    V -->|"Channel of commands"| E
```

### The bridge

[`AndroidTuner`](https://github.com/dcgray85/TunerKit/blob/main/AndroidBridge/Sources/TunerAndroid/AndroidTuner.swift) wraps `PitchTracker` and `TunerSession` in one Swift class. It has no tuner logic of its own.

- **Simple types only.** Its API uses numbers, `Bool`, `String` and arrays, which cross JNI easily. Sets of strings travel as bit masks: in `heardMask` and `tunedMask`, bit *n* is string *n*.
- **Generated wrapper.** swift-java generates the Java class `com.dcgray.tunerkit.AndroidTuner` at build time.
- **No Swift concurrency.** It uses the synchronous `PitchTracker`, not `PitchAnalyzer`, because async calls don't cross JNI easily.
- **Its own package.** `AndroidBridge` is separate from TunerKit's main package, so the iOS app never downloads swift-java.

### The app

- **[`TunerEngine`](https://github.com/dcgray85/getn2n-android/blob/main/app/src/main/java/com/dcgray/getn2n/tuner/TunerEngine.kt)** owns the Swift tuner and runs the loop: read a chunk, apply queued commands, process, publish a snapshot. `AndroidTuner` isn't thread-safe and its memory is tied to the thread that made it, so everything touching it stays on that one thread.
- **[`TunerUiState`](https://github.com/dcgray85/getn2n-android/blob/main/app/src/main/java/com/dcgray/getn2n/tuner/TunerUiState.kt)** is an immutable snapshot of everything on screen. It adds `Starting` and `Failed` states, since Kotlin handles the microphone and its errors.
- **[`TunerViewModel`](https://github.com/dcgray85/getn2n-android/blob/main/app/src/main/java/com/dcgray/getn2n/tuner/TunerViewModel.kt)** starts and stops the engine's audio, and saves the tuning in `SharedPreferences`.
- **[`TunerScreen`](https://github.com/dcgray85/getn2n-android/blob/main/app/src/main/java/com/dcgray/getn2n/ui/TunerScreen.kt)** is the Compose version of `TunerView`, with `Dial` in place of `NeedleView`. `MicrophonePermissionGate` comes before it.

## 6. The two apps compared

| | iOS | Android |
|---|---|---|
| Entry to the shared code | `PitchAnalyzer` and `TunerSession` | `AndroidTuner`, over JNI |
| DSP runs on | The `PitchAnalyzer` actor | The `TunerAudio` thread |
| `TunerSession` runs on | The main actor | The `TunerAudio` thread |
| State reaches the UI by | `@Observable` | `StateFlow` |
| Tuning changes travel by | Direct call, plus a task to the actor | Command queue, applied with the next chunk |
| Microphone runs | While the app isn't in the background | While the screen is started (visible) |
| Back from the background | Checks clear | Checks clear, but not after a configuration change |
| Audio cut off while running | Restarts by itself after 300 ms | Shows an error; tries again next time the app returns |
| Audio can't start | Shows why; tries again next time the app returns | Same |

The UI code is written twice on purpose, and matched by hand: colors, dial scale, animations and most of the wording. A visual change has to be made in both apps.

## 7. How TunerKit gets into each app

Both apps build TunerKit from source at a pinned commit. **Keep the two pins the same,** or the apps may behave differently.

| | iOS | Android |
|---|---|---|
| Pin | `Package.resolved` in the Xcode project | `tunerkit.revision` in `gradle.properties` |
| Build | Xcode, through Swift Package Manager | Gradle's `buildSwiftBridge` task, using the Swift SDK for Android |
| Result | Compiled into the app | `libTunerAndroid.so`, the Swift runtime libraries, and the generated Java |

## 8. Where to make a change

| To change | Edit |
|---|---|
| Pitch accuracy, sensitivity or noise rejection | `PitchDetector` or `PitchTracker` in TunerKit |
| The tunings, or how notes are spelled | `Tuning` in TunerKit; both pickers update. Names are saved as ids, so don't rename one |
| The songs | `Song` in TunerKit |
| Smoothing, fading, checks or the in-tune range | `TunerSession` in TunerKit. The dials' green bands (±2 cents) are set separately in each app |
| What Kotlin can see | `AndroidTuner` in TunerKit, then `TunerUiState` and `TunerEngine.publish` |
| Microphone setup | `MicrophoneSource` in TunerKit (iOS), `Microphone` in the Android app |
| Layout, colors or animation | Both apps |

After a TunerKit change, push it and update both pins.

## 9. Tests

| Layer | Where | Input |
|---|---|---|
| DSP and both FFTs | TunerKit, `TunerDSPTests` | Synthetic plucked strings and noise |
| Tuner logic | TunerKit, `TunerEngineTests` | Handmade readings; no audio or timing |
| Bridge | TunerKit, `AndroidBridge`: Swift tests, and a check from Java over JNI | Synthetic audio |
| iOS view model | This repo, `TunerTests` | Fake audio sources |
| Android engine and bridge | Android repo, `androidTest`, on a device or emulator | Synthetic plucked strings, through the real Swift libraries |
| Android state mapping | Android repo, `test`, on the JVM | Plain values |

TunerKit's CI runs its tests on macOS with both FFTs, and on an Android emulator.
