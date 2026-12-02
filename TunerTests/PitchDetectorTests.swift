//
//  PitchDetectorTests.swift
//  TunerTests
//

import Testing
@testable import Tuner

/// Shared settings for detector tests.
private enum Config {
    static let sampleRate = TestSignal.defaultSampleRate   // 48 kHz
    static let windowSize = 16_384                          // ~0.34 s at 48 kHz
}

/// Standard tuning frequencies, low E to high E.
private let guitarStringHz: [Double] = [82.4069, 110.0, 146.8324, 195.9977, 246.9417, 329.6276]

private func makeDetector() -> PitchDetector {
    PitchDetector(sampleRate: Config.sampleRate, windowSize: Config.windowSize)
}

// MARK: - Quiet gate

struct QuietGateTests {

    @Test("Silence is not loud enough")
    func silence() {
        let detector = makeDetector()
        let samples = TestSignal.silence(count: Config.windowSize)

        #expect(!detector.isLoudEnough(samples))
        #expect(detector.detect(samples) == nil)
    }

    @Test("Faint background noise is not loud enough")
    func faintNoise() {
        let detector = makeDetector()
        let samples = TestSignal.noise(amplitude: 0.005, count: Config.windowSize)   // RMS ≈ 0.003

        #expect(!detector.isLoudEnough(samples))
        #expect(detector.detect(samples) == nil)
    }

    @Test("A plucked string is loud enough", arguments: guitarStringHz)
    func pluckedString(_ hz: Double) {
        let detector = makeDetector()
        let samples = TestSignal.tone(fundamental: hz,
                                      harmonics: TestSignal.pluckedString,
                                      count: Config.windowSize)

        #expect(detector.isLoudEnough(samples))
    }

    /// A sine's RMS is amplitude ÷ √2, so with the default 0.01 threshold:
    /// amplitude 0.02 → RMS ≈ 0.0141 (open), amplitude 0.01 → RMS ≈ 0.0071 (closed).
    @Test("The gate opens just above the threshold and stays closed just below",
          arguments: [(0.02, true), (0.01, false)] as [(Float, Bool)])
    func threshold(_ amplitude: Float, _ shouldOpen: Bool) {
        let detector = makeDetector()
        let samples = TestSignal.sine(frequency: 110, amplitude: amplitude, count: Config.windowSize)

        #expect(detector.isLoudEnough(samples) == shouldOpen)
    }

    @Test("The threshold is configurable")
    func customThreshold() {
        let strict = PitchDetector(sampleRate: Config.sampleRate,
                                   windowSize: Config.windowSize,
                                   minimumRMS: 0.5)
        let samples = TestSignal.sine(frequency: 110, amplitude: 0.5, count: Config.windowSize)  // RMS ≈ 0.354

        #expect(!strict.isLoudEnough(samples))
    }
}

// MARK: - Coarse FFT peak (step 3)
//
// Without interpolation, the detector can only answer in whole FFT bins, so
// these tests allow one bin of error (~2.9 Hz at 48 kHz / 16,384 samples).
// Step 4 (interpolation) tightens this to cents.

struct FFTPeakTests {

    @Test("A pure sine on each string is found within one FFT bin",
          arguments: guitarStringHz)
    func pureSine(_ hz: Double) throws {
        let detector = makeDetector()
        let samples = TestSignal.sine(frequency: hz, count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(detected - hz) <= detector.binWidth)
    }

    @Test("The result doesn't depend on where in the wave the window starts",
          arguments: [0.0, 0.7, 1.9, 3.0])
    func phaseDoesNotMatter(_ phase: Double) throws {
        let detector = makeDetector()
        let samples = TestSignal.sine(frequency: 110, phase: phase, count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(detected - 110) <= detector.binWidth)
    }

    @Test("A plucked string with fading harmonics reads its fundamental",
          arguments: guitarStringHz)
    func pluckedString(_ hz: Double) throws {
        let detector = makeDetector()
        let samples = TestSignal.tone(fundamental: hz,
                                      harmonics: TestSignal.pluckedString,
                                      count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(detected - hz) <= detector.binWidth)
    }

    /// Expected to FAIL for now: the 2nd harmonic is the biggest peak, so a
    /// "pick the biggest bin" detector reads an octave high. `withKnownIssue`
    /// records that as an expected failure. When HPS fixes it in step 5, this
    /// test will flag that the known issue went away, and you delete the wrapper.
    @Test("A low E with a weak fundamental reads its fundamental (fixed by HPS in step 5)")
    func weakFundamental() throws {
        let detector = makeDetector()
        let lowE = guitarStringHz[0]
        let samples = TestSignal.tone(fundamental: lowE,
                                      harmonics: TestSignal.weakFundamental,
                                      count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        withKnownIssue("Biggest-bin picks the louder 2nd harmonic until HPS is added") {
            #expect(abs(detected - lowE) <= detector.binWidth)
        }
    }
}
