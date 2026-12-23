# Plan: TunerKit, a shared Swift package for iOS apps and an Android app

## Status (2026-12-17)

| Step | State | Where |
|---|---|---|
| 1. Tuner logic out of the view model | Done | Tuner `fcc5328` |
| 2. Create TunerKit, move code | Done | TunerKit `7bdc997`, `47b6274`; Tuner `3a8af8e` |
| 3. Portable DSP | Done | TunerKit `2d8195c` |
| 4. Build for Android | Done, except CI (TunerKit has no GitHub remote yet) | TunerKit `f7f8b75` |
| 5. Kotlin bridge | Done | TunerKit `5817e19` |
| 6. Android repo skeleton | Done 2026-12-20: tested with a guitar, committed (`114251a`) | `../Tuner-Android` |

TunerKit is public at [github.com/dcgray85/TunerKit](https://github.com/dcgray85/TunerKit), with CI for macOS and Android (2026-12-20). The app uses it from GitHub (branch `main`, pinned in `Package.resolved`); the Android app checks out the same commit from GitHub (`tunerkit.revision` in its `gradle.properties`). Keep the two pins in step.

**Changed from the plan along the way:**
- **The bridge is its own package,** `TunerKit/AndroidBridge` (`TunerAndroidBridge`), not a target in TunerKit's own manifest. SwiftPM resolves every dependency a package declares, so keeping swift-java out of TunerKit's manifest means iOS apps never fetch it.
- **`AndroidTuner` gained `heardString`,** the index of the string being heard, or -1, for the string row. (Later replaced by `heardMask`, for 12-string support: strings tuned to the same note can't be told apart.) It also has a `stringNames` property for the current tuning.
- **`stateKind` has no "failed" value;** Android handles microphone errors in Kotlin.
- **TunerMicrophone builds everywhere,** as an empty module off Apple platforms, so the whole package builds for Android.

**Installed on this Mac for Android work:** see TunerKit's `CLAUDE.md`, "Android":
- swiftly with the Swift 6.4.4 toolchain;
- the `swift-6.4.4-RELEASE_android` SDK;
- NDK r30 at `~/Library/Android/sdk/ndk/30.0.16248370`;
- JDK 25, already there.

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
| **TunerAndroid** | The JNI bridge for Kotlin. *As built: in the separate `AndroidBridge/` package* | Android (and macOS, for testing) |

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

**Naming:** the app is **GetN2n** (its display name on iOS). The iOS bundle ID is `com.dcgray.getn2n`; use the same string as the Android `applicationId`, which becomes permanent once the app is on Google Play. The bridge's Java package, `com.dcgray.tunerkit`, is a library's and doesn't need to match.

**What steps 4 and 5 settled for this step:**
- **Build command:** for each architecture, run `~/.swiftly/bin/swiftly run swift build --swift-sdk swift-6.4.4-RELEASE_android --triple <arch>-unknown-linux-android28 -c release --product TunerAndroid +6.4.4` in `TunerKit/AndroidBridge`.
  - Set `JAVA_HOME` to JDK 25.
  - The output goes to `.build/out/Products/Release-android-<arch>/`.
  - swift-android-examples' `hello-swift-java/hashing-lib/build.gradle` does the same thing in Gradle, so it's a model to follow.
- **Generated Java:** `.build/plugins/outputs/androidbridge/TunerAndroid/destination/JExtractSwiftPlugin/src/generated/java`, package `com.dcgray.tunerkit`, Java 17.
- **Java runtime:** SwiftKitCore (`org.swift.swiftkit.core`) isn't on Maven Central. Either publish it with `./gradlew :SwiftKitCore:publishToMavenLocal` from the swift-java checkout, which needs JDK 25, or add its sources to the project.
- **jniLibs per architecture (15 files):**
  - `libTunerAndroid.so` and `libSwiftJava.so`;
  - from the SDK's `swift-resources/usr/lib/swift-<arch>/android/`: swiftCore, FoundationEssentials, swift_RegexParser, swift_Concurrency, swift_StringProcessing, dispatch, swiftObservation, swiftSynchronization, swiftAndroid, BlocksRuntime, swift_Builtin_float and swift_math;
  - the NDK's `libc++_shared.so`.

  `TunerKit/AndroidBridge/scripts/java-check.sh` holds the exact list, which a run on the emulator proved complete. (Its device folder holds 16 files: these plus the test's `classes.dex`.)
- **Size:** stripped, those libraries are about 19 MB per architecture once installed, and 6.6 MB compressed. Ship arm64 only at first; add x86_64 only if an Intel emulator needs it.
- **Usage from Kotlin:**
  - `AndroidTuner.init(48000, "Standard", arena)`, with a `SwiftArena.ofConfined()` that the ViewModel closes in `onCleared()`;
  - `process(floatArray)` with each 4,800-sample chunk, then read the getters (`getNoteName()`, `getCents()`, `getTunedMask()`, …) to build the UI state;
  - keep every call on the audio thread.
- **Release builds:** add R8 keep rules for `com.dcgray.tunerkit.**` (see swift-java's `Android.md`).

**The steps:**
- **Build the Swift side in Gradle:** a Gradle task runs `swift build` for each Android architecture. It copies `libTunerAndroid.so` and the Swift runtime libraries into `jniLibs`, and adds the generated Java to the source set.
- **Microphone, in Kotlin:**
  - `AudioRecord` at 48 kHz, mono, `ENCODING_PCM_FLOAT`, using the `UNPROCESSED` audio source if the device has it, otherwise `MIC`;
  - the `RECORD_AUDIO` runtime permission;
  - a read loop on one background coroutine that calls `process` with 4,800-sample chunks (0.1 s, as on iOS).
- **Threads:** all calls to the `AndroidTuner` object happen on that one audio thread. Tuning changes and "start over" from the UI are sent to it through a `Channel`. After each chunk, a `ViewModel` publishes a Kotlin `TunerUiState` through a `StateFlow`.
- **UI:** a bare-bones Compose screen showing the note, cents and checks, to prove the whole path works. The real design, including the dial and the sunburst, comes later.

### Step 6 as built (2026-12-19)

`../Tuner-Android` is a Git repo on `main`, with nothing committed yet. Its `CLAUDE.md` has the details.

- **Gradle:** the task `buildSwiftBridge` runs the Swift build and puts the 15 libraries and the generated Java (plus SwiftKitCore's sources) into the app's sources, through `androidComponents`. It reruns only when the Swift sources change.
  - SwiftKitCore uses two `jdk.jfr` annotations, which Android lacks; the copy drops them.
- **Kotlin:**
  - `Microphone` uses AudioRecord at 48 kHz float, with UNPROCESSED where supported, else VOICE_RECOGNITION rather than MIC, to avoid automatic gain.
  - `TunerEngine` owns `AndroidTuner` on one dedicated thread.
  - `TunerViewModel`, then a Compose permission gate and a plain tuner screen.
- **Microphone lifetime:** it runs only while the app is visible, as on iOS. Coming back from the background clears the checks; a configuration change keeps them.
- **Checked:**
  - JVM tests pass, and 5 instrumented tests pass on the emulator through the real Swift libraries: the bridge, plus the engine fed synthetic plucked strings.
  - The app runs on the emulator: permission screen, tuner, picker (with flats), the saved tuning, and five background cycles with the microphone recording.
  - A release build with R8 runs, signed locally with the debug key.
  - The libraries total 20 MB once stripped. The release APK is 22.7 MB.
- **Not yet checked:** a real guitar on a real phone. The emulator's microphone hears nothing.

## Risks
- **swift-java is young:** Java/Kotlin interop is still being worked on officially, and there's no Kotlin-specific layer yet. The small bridge in step 5 limits the risk, and handwritten JNI is the fallback.
- **App size:** each Android architecture ships the Swift runtime. Skipping Foundation keeps it smaller. *Measured in step 5:* about 19 MB installed and 6.6 MB compressed per architecture, stripped. swift-java brings in FoundationEssentials, but not the full Foundation or ICU.
- **Two FFTs:** they must agree. Step 3's parity tests guard this.

## Verification
- **Steps 1–2:**
  - `xcodebuild ... test` on Tuner passes with the same behavior. The simulator check shows the dial, the checks and the celebration as before.
  - `swift test` passes in TunerKit on macOS.
- **Step 3:**
  - parity tests in `TunerDSPTests`: spectra from the two backends agree within a tight tolerance, and detected pitches within 0.1 cent across the synthetic strings;
  - the full DSP suite also passes on the portable backend (`swift test -Xswiftc -DTUNERKIT_PORTABLE_FFT`).
- **Step 4:** the package builds with the Android Swift SDK. Its tests run on an Android emulator, if the SDK's test runner supports that by then. Otherwise this check waits for step 6's device test.
  - *Result:* they do. `scripts/android-test.sh --run` runs all of them on the emulator, and they pass.
- **Step 5 (result):**
  - the bridge's Swift tests pass;
  - `AndroidBridge/scripts/java-check.sh` calls it from Java through JNI, on the Mac's JVM and, with `--android`, on the emulator's ART, and passes on both.
- **Steps 5–6:**
  - an Android device test feeds the bridge a synthetic sine and expects the right note and cents;
  - a manual run on a phone with a guitar shows the note, the cents and the checks.
