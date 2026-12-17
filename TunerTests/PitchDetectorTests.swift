//
//  PitchDetectorTests.swift
//  TunerTests
//

import Foundation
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

    // The loudness gate is now just a silence floor, low enough for a
    // decaying string. Noise above it is turned away by the clarity check.
    @Test("Background noise is not a pitch, however loud",
          arguments: [0.005, 0.05, 0.5] as [Float])
    func noiseIsNotAPitch(_ amplitude: Float) {
        let detector = makeDetector()
        for seed: UInt64 in 1...5 {
            let samples = TestSignal.noise(amplitude: amplitude, seed: seed, count: Config.windowSize)

            #expect(detector.isLoudEnough(samples))
            #expect(detector.detect(samples) == nil)
        }
    }

    @Test("A string ringing down near the noise floor is still found", arguments: guitarStringHz)
    func quietString(_ hz: Double) throws {
        let detector = makeDetector()
        let tone = TestSignal.tone(fundamental: hz,
                                   harmonics: TestSignal.pluckedString,
                                   count: Config.windowSize).map { $0 * 0.003 }   // RMS ≈ 0.0012
        let noise = TestSignal.noise(amplitude: 0.001, count: Config.windowSize)   // RMS ≈ 0.0006
        let samples = TestSignal.mix(tone, noise)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: hz)) < 3)
    }

    @Test("A plucked string is loud enough", arguments: guitarStringHz)
    func pluckedString(_ hz: Double) {
        let detector = makeDetector()
        let samples = TestSignal.tone(fundamental: hz,
                                      harmonics: TestSignal.pluckedString,
                                      count: Config.windowSize)

        #expect(detector.isLoudEnough(samples))
    }

    /// A sine's RMS is amplitude ÷ √2, so with the default 0.0005 threshold:
    /// amplitude 0.001 → RMS ≈ 0.0007 (open), amplitude 0.0005 → RMS ≈ 0.00035 (closed).
    @Test("The gate opens just above the threshold and stays closed just below",
          arguments: [(0.001, true), (0.0005, false)] as [(Float, Bool)])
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

    /// The 2nd harmonic is the biggest peak here, so a plain "pick the biggest
    /// bin" detector reads an octave high. This was a known issue until HPS (step 5).
    @Test("A low E with a weak fundamental reads its fundamental, not the octave above")
    func weakFundamental() throws {
        let detector = makeDetector()
        let lowE = guitarStringHz[0]
        let samples = TestSignal.tone(fundamental: lowE,
                                      harmonics: TestSignal.weakFundamental,
                                      count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(detected - lowE) <= detector.binWidth)
    }
}

// MARK: - Interpolation (step 4)
//
// With parabolic interpolation on log magnitudes, the detector should land
// within about 1 cent at 16,384 samples and about 2 cents at 8,192
// (measured in a numerical simulation of the same algorithm). The tolerances
// below leave a little headroom for Float rounding.

/// How far `detected` is from `actual`, in cents (positive = reads sharp).
private func centsError(_ detected: Double, from actual: Double) -> Double {
    1200 * log2(detected / actual)
}

/// Out-of-tune amounts to test, in cents: in tune, a little off, nearly a semitone off.
private let centsOffsets: [Double] = [-49, -20, 0, 20, 49]

/// Awkward frequencies that fall at different spots between FFT bins.
private let inBetweenHz: [Double] = [80.0, 83.0, 97.3, 111.3, 150.7, 201.1, 260.0, 333.3]

struct InterpolationTests {

    static let toleranceCents = 1.5

    @Test("Each string, in tune or out, is measured within 1.5 cents",
          arguments: guitarStringHz, centsOffsets)
    func strings(_ hz: Double, _ offset: Double) throws {
        let played = hz * pow(2, offset / 1200)
        let detector = makeDetector()
        let samples = TestSignal.sine(frequency: played, count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: played)) < Self.toleranceCents)
    }

    @Test("Frequencies that fall between bins are measured within 1.5 cents",
          arguments: inBetweenHz)
    func betweenBins(_ hz: Double) throws {
        let detector = makeDetector()
        let samples = TestSignal.sine(frequency: hz, phase: 0.4, count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: hz)) < Self.toleranceCents)
    }

    @Test("A plucked string with harmonics is measured within 1.5 cents",
          arguments: guitarStringHz)
    func pluckedString(_ hz: Double) throws {
        let detector = makeDetector()
        let samples = TestSignal.tone(fundamental: hz,
                                      harmonics: TestSignal.pluckedString,
                                      count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: hz)) < Self.toleranceCents)
    }

    /// The trade-off in action: half the window = half the lag, about double the error.
    @Test("A half-size window (8,192 samples, ~0.17 s) is still within 2.5 cents",
          arguments: guitarStringHz + inBetweenHz)
    func smallerWindow(_ hz: Double) throws {
        let windowSize = 8_192
        let detector = PitchDetector(sampleRate: Config.sampleRate, windowSize: windowSize)
        let samples = TestSignal.sine(frequency: hz, phase: 0.4, count: windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: hz)) < 2.5)
    }
}

// MARK: - Harmonic product spectrum (step 5)
//
// Tolerances come from a numerical simulation of the same algorithm
// (3 harmonics, 0.03 fundamental check): worst case ~1.15 cents at 16,384
// samples with noise, ~2.4 cents at 8,192.

struct HarmonicProductSpectrumTests {

    static let toleranceCents = 1.5

    @Test("A weak fundamental is found on every string, in tune or out",
          arguments: guitarStringHz, centsOffsets)
    func weakFundamental(_ hz: Double, _ offset: Double) throws {
        let played = hz * pow(2, offset / 1200)
        let detector = makeDetector()
        let samples = TestSignal.tone(fundamental: played,
                                      harmonics: TestSignal.weakFundamental,
                                      count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: played)) < Self.toleranceCents)
    }

    /// HPS's classic mistake: on a tone with no harmonics, the bin an octave
    /// BELOW can score higher. The fundamental check must catch that.
    @Test("A pure tone is not mistaken for the octave below",
          arguments: guitarStringHz + inBetweenHz)
    func pureToneNotOctaveBelow(_ hz: Double) throws {
        let detector = makeDetector()
        let samples = TestSignal.sine(frequency: hz, phase: 2.0, count: Config.windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: hz)) < Self.toleranceCents)
    }

    @Test("A weak fundamental is still found with background noise",
          arguments: guitarStringHz)
    func weakFundamentalWithNoise(_ hz: Double) throws {
        let detector = makeDetector()
        let tone = TestSignal.tone(fundamental: hz,
                                   harmonics: TestSignal.weakFundamental,
                                   count: Config.windowSize)
        let noise = TestSignal.noise(amplitude: 0.03, count: Config.windowSize)
        let samples = TestSignal.mix(tone, noise)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: hz)) < Self.toleranceCents)
    }

    @Test("A weak fundamental is found with a half-size window within 2.5 cents",
          arguments: guitarStringHz)
    func weakFundamentalSmallerWindow(_ hz: Double) throws {
        let windowSize = 8_192
        let detector = PitchDetector(sampleRate: Config.sampleRate, windowSize: windowSize)
        let samples = TestSignal.tone(fundamental: hz,
                                      harmonics: TestSignal.weakFundamental,
                                      count: windowSize)

        let detected = try #require(detector.detect(samples))

        #expect(abs(centsError(detected, from: hz)) < 2.5)
    }
}

// MARK: - Peaks that aren't hilltops (crash on device)
//
// On an iPhone, room noise or hum can leave the chosen bin on a slope (for
// example at the edge of the 60 Hz search, with a bigger neighbor just below
// it). A parabola through a gently curving slope has its vertex tens of bins
// away: the "refined" pitch was nonsense, and a vertex near bin 0 crashed
// `pitchLevel` with a negative array index.

struct NonPeakTests {

    /// A spectrum of `count` bins, all 1, except the given values.
    private func spectrum(count: Int = 64, _ values: [Int: Float]) -> [Float] {
        var spectrum = [Float](repeating: 1, count: count)
        for (bin, value) in values { spectrum[bin] = value }
        return spectrum
    }

    /// Falling from left to right, curving slightly: logs 0.69, 0, -0.71.
    /// The parabola's vertex would be ~35 bins to the left, below bin 0.
    @Test("A bin on a downhill slope is not moved")
    func downhillSlope() {
        let detector = makeDetector()
        let slope = spectrum([19: 2.0, 20: 1.0, 21: 0.49])

        #expect(detector.refinedPeak(20, in: slope) == 20)
    }

    @Test("A bin on an uphill slope is not moved")
    func uphillSlope() {
        let detector = makeDetector()
        let slope = spectrum([19: 0.49, 20: 1.0, 21: 2.0])

        #expect(detector.refinedPeak(20, in: slope) == 20)
    }

    @Test("A true hilltop is still refined, within half a bin")
    func hilltopStillRefined() {
        let detector = makeDetector()
        let hill = spectrum([19: 4, 20: 10, 21: 8])

        let refined = detector.refinedPeak(20, in: hill)

        #expect(refined > 20 && refined <= 20.5)    // leans toward the taller neighbor
    }

    @Test("The pitch's level near bin 0 is measured, not a crash",
          arguments: [0.0, 0.6, 1.4, 2.0])
    func levelNearBinZero(_ bin: Double) {
        let detector = makeDetector()
        let samples = TestSignal.sine(frequency: 110, count: Config.windowSize)
        let spectrum = detector.maginitudeSpectrum(of: samples)

        let level = detector.pitchLevel(atBin: bin, in: spectrum, samples: samples)

        #expect(level >= 0 && level.isFinite)
    }
}
