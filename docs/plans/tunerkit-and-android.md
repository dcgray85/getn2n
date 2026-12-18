# Plan: TunerKit, a shared Swift package for iOS apps and an Android app

## Context

You plan to build an Android version with a Kotlin Compose UI and Android-specific microphone code. You want it to reuse this app's Swift code, especially the DSP, and you want to reuse the DSP and microphone code in other iOS apps. Today all of that lives inside the Tuner app target.

**Recommendation:** move the reusable code into a Swift package, **TunerKit**, in its own Git repo. The Android app builds that same package with the **Swift SDK for Android**, which became an official release in Swift 6.3. Kotlin calls it through a small bridge that **swift-java's JNI mode** generates.

**Decisions made with you:**
- TunerKit gets its own repo.
- The DSP *and* the tuner logic are shared.
- The Android app gets its own repo.

### What's portable today (from the imports)

| Code | Depends on | Runs on Android? |
|---|---|---|
| `Note`, `Tuning`, `PitchReading`, `SlidingWindow`, `PitchAnalyzer`, `AudioStream`, `AudioSource`, `FakeAudioSource` | Foundation, for math only | Yes |
| `PitchDetector` | **Accelerate**: Hann window, RMS, multiply, add, square, one real FFT | Needs a portable fallback |
| `TunerViewModel` logic: smoothing, fading, checks, celebrations | Foundation, except `localizedDescription` in `run()` | Yes, once moved out of the `@Observable` class |
| `MicrophoneSource`, the permission code in `AppEnvironment` | AVFoundation | No. Apple only, as expected |

The shared code uses only `sin`, `log2`, `pow` and similar, so the package can import the platform's C math library instead of Foundation. That keeps the Android app small, because Foundation's libraries are large.

## TunerKit layout

New repo `TunerKit` with `Package.swift` at the root (Swift tools 6.x, platforms iOS 27 and macOS):

| Product | Contents | Platforms |
|---|---|---|
| **TunerDSP** | `Note`, `Tuning`, `PitchReading`, `PitchDetector` (+ FFT backends), `SlidingWindow`, `PitchTracker` (new, see step 3), `PitchAnalyzer`, `AudioStream`, `AudioSource`, `FakeAudioSource` | All |
| **TunerEngine** | `TunerSession` (new): the tuner logic from `TunerViewModel` | All |
| **TunerMicrophone** | `MicrophoneSource`, `MicrophonePermission` (from `AppEnvironment`) | Apple only |
| **TunerAndroid** | The JNI bridge for Kotlin | Android only |

**Tests:** `TunerDSPTests` and `TunerEngineTests`, moved from `TunerTests/` along with `TestSignal.swift`.

**Isolation:** package targets default to `nonisolated`, which matches how the DSP types are already marked. Types that become public need `public` and `Sendable` added. The app keeps its main-actor default.

## Steps

Each step leaves both the app and its tests green, and is its own commit.

### 1. Move the tuner logic out of the view model (in this repo, before the move)
- **New `TunerSession`:** a `nonisolated struct` that holds `state`, `tuning`, `tunedStrings`, `allInTune`, `celebrations` and `isInTune`. It has `mutating handle(_:)`, `startOver()` and a tuning setter. Everything except `run()` comes from `Tuner/Features/Tuner/TunerViewModel.swift`.
- **`TunerViewModel` becomes a thin `@Observable` wrapper:**
  - it holds `private(set) var session` and forwards to it;
  - it keeps `run()`, owns the `PitchAnalyzer`, and calls `setTuning(_:)` on it;
  - it keeps the error message.
- **Tests:** the existing `TunerViewModelTests` and `TunedStringsTests` move to target `TunerSession` directly. One small test stays to check that the view model forwards.

### 2. Create TunerKit and move code
- **Create the repo** and move the step 1 code into it: `Tuner/Core/DSP/*`, `Tuner/Core/Audio/*` except the microphone, and `TunerSession`. Add `public` to the API the app and Android use.
- **Move the microphone code:** `MicrophoneSource.swift` and the permission check from `Tuner/App/AppEnvironment.swift` go into TunerMicrophone.
- **Move the tests:** the DSP, analyzer, tuning, note and sliding-window tests go to `TunerDSPTests`, with `TestSignal.swift`. The session tests go to `TunerEngineTests`.
- **Connect the app:** the Tuner app adds TunerKit by Git URL. While you work on both at once, Xcode can use your local checkout of TunerKit in place of the URL; drag the folder into the project. Delete the moved files from `Tuner/`.
- **Docs:** TunerKit gets its own `CLAUDE.md` (concurrency, pipeline, testing). This repo's `CLAUDE.md` points to it.

### 3. Make the DSP portable
- **FFT backends:** `PitchDetector` calls a small internal `SpectrumBackend`:
  - `AccelerateBackend` wraps the current vDSP code, under `#if canImport(Accelerate)`;
  - `PortableBackend` is a pure-Swift radix-2 real FFT plus a Hann window and RMS. A 16,384-point real FFT about 10 times a second is cheap on a phone.
  - `PitchDetector` picks Accelerate when available, otherwise the portable one. Tests can choose either backend directly.
- **Math only:** replace `import Foundation` in TunerDSP and TunerEngine with the platform's math library: `Darwin` on Apple, `Android` on Android.
- **New `PitchTracker`:** a synchronous `nonisolated struct` with the detector, the sliding window and the follow state (`startRMS`, `followCents`, `followGrace`), and a `mutating process(_:)`.
  - `PitchAnalyzer` becomes a thin actor around it, so iOS behaves the same.
  - Android calls `PitchTracker` synchronously on its audio thread; async calls don't cross the JNI bridge easily.

### 4. Build for Android
- **Toolchain:** install the open-source Swift toolchain and the matching Swift SDK for Android with `swiftly`; the SDK's version must match the toolchain's.
- **Build:** `swift build --swift-sdk aarch64-unknown-linux-android<api>` for TunerDSP and TunerEngine. Fix anything that's Apple-only.
- **CI:** add Swift's official GitHub workflow for Android to TunerKit, so Apple-only code can't creep back in.

### 5. The Kotlin bridge (TunerAndroid target)
- **One class with simple values:** `AndroidTuner` exposes only types the bridge handles well: numbers, strings, `Bool`, `[Float]` (a `FloatArray` in Kotlin) and `[String]`. If jextract has gaps, a surface this small can easily be written by hand with swift-java's JNI macros.
  - `init(sampleRate: Int32, tuningName: String)`
  - `process(samples: [Float])`: feeds `PitchTracker` and `TunerSession`
  - `setTuning(name:)` and `startOver()`
  - The current state, read as separate values: `stateKind`, `noteName`, `octave`, `cents`, `isInTune`, `tunedMask` (one bit per string), `allInTune`, `celebrations`
  - The tuning list: `tuningNames()`, and `stringNames(tuning:)` spelled with that tuning's sharps or flats
- **Generate the Java wrappers:** jextract in JNI mode, configured by `swift-java.config` with `"mode": "jni"`.

### 6. Android repo (a starting skeleton, not the full app)
- **Build the Swift side in Gradle:** a Gradle task runs `swift build` for each Android architecture. It copies `libTunerAndroid.so` and the Swift runtime libraries into `jniLibs`, and adds the generated Java to the source set.
- **Microphone, in Kotlin:**
  - `AudioRecord` at 48 kHz, mono, `ENCODING_PCM_FLOAT`, using the `UNPROCESSED` audio source if the device has it, otherwise `MIC`;
  - the `RECORD_AUDIO` runtime permission;
  - a read loop on one background coroutine that calls `process` with 4,800-sample chunks (0.1 s, as on iOS).
- **Threads:** all calls to the `AndroidTuner` object happen on that one audio thread. Tuning changes and "start over" from the UI are sent to it through a `Channel`. After each chunk, a `ViewModel` publishes a Kotlin `TunerUiState` through a `StateFlow`.
- **UI:** a bare-bones Compose screen showing the note, cents and checks, to prove the whole path works. The real design, including the dial and the sunburst, comes later.

## Risks
- **swift-java is young:** Java/Kotlin interop is still being worked on officially, and there's no Kotlin-specific layer yet. The small bridge in step 5 limits the risk, and handwritten JNI is the fallback.
- **App size:** each Android architecture ships the Swift runtime. Skipping Foundation keeps it smaller; I'll measure it in step 6.
- **Two FFTs:** they must agree. Step 3's parity tests guard this.

## Verification
- **Steps 1–2:**
  - `xcodebuild ... test` on Tuner passes with the same behavior. The simulator check shows the dial, the checks and the celebration as before.
  - `swift test` passes in TunerKit on macOS.
- **Step 3:**
  - parity tests in `TunerDSPTests`: spectra from the two backends agree within a tight tolerance, and detected pitches within 0.1 cent across the synthetic strings;
  - the full DSP suite also passes on the portable backend (`swift test -Xswiftc -DTUNERKIT_PORTABLE_FFT`).
- **Step 4:** the package builds with the Android Swift SDK. Its tests run on an Android emulator, if the SDK's test runner supports that by then. Otherwise this check waits for step 6's device test.
- **Steps 5–6:**
  - an Android device test feeds the bridge a synthetic sine and expects the right note and cents;
  - a manual run on a phone with a guitar shows the note, the cents and the checks.
