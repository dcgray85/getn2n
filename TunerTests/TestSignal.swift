//
//  TestSignal.swift
//  TunerTests
//
//  Synthetic audio for testing the pitch detector without a microphone.
//

import Foundation
import Testing

/// Builds deterministic sample buffers: pure sines, string-like tones with
/// harmonics, silence, and noise.
enum TestSignal {

    /// Sample rate most iPhones run the mic at.
    static let defaultSampleRate = 48_000.0

    /// One overtone of a tone: `multiple` × the fundamental, at `amplitude`
    /// relative to full scale.
    struct Harmonic: Sendable {
        let multiple: Int
        let amplitude: Float
    }

    // MARK: Harmonic presets

    /// A plucked string: strong fundamental, overtones fading away.
    static let pluckedString: [Harmonic] = [
        Harmonic(multiple: 1, amplitude: 0.50),
        Harmonic(multiple: 2, amplitude: 0.25),
        Harmonic(multiple: 3, amplitude: 0.12),
        Harmonic(multiple: 4, amplitude: 0.06),
    ]

    /// A low string where the 2nd harmonic is LOUDER than the fundamental.
    /// Common on a real low E. A naive "biggest peak" detector reads this an
    /// octave too high; the harmonic product spectrum should not.
    static let weakFundamental: [Harmonic] = [
        Harmonic(multiple: 1, amplitude: 0.15),
        Harmonic(multiple: 2, amplitude: 0.45),
        Harmonic(multiple: 3, amplitude: 0.25),
        Harmonic(multiple: 4, amplitude: 0.10),
    ]

    // MARK: Generators

    /// A pure sine wave.
    ///
    /// - Parameters:
    ///   - frequency: Hz.
    ///   - amplitude: Peak level, 0...1 (default 0.5, a healthy but not clipping level).
    ///   - phase: Starting phase in radians. Vary it to make sure results don't
    ///     depend on where the window happens to start.
    static func sine(frequency: Double,
                     amplitude: Float = 0.5,
                     phase: Double = 0,
                     sampleRate: Double = defaultSampleRate,
                     count: Int) -> [Float] {
        tone(fundamental: frequency,
             harmonics: [Harmonic(multiple: 1, amplitude: amplitude)],
             phase: phase,
             sampleRate: sampleRate,
             count: count)
    }

    /// A tone made of a fundamental plus harmonics.
    ///
    /// Harmonics at or above Nyquist (sampleRate / 2) are skipped, since they
    /// can't be represented and would alias to a wrong frequency.
    static func tone(fundamental: Double,
                     harmonics: [Harmonic],
                     phase: Double = 0,
                     sampleRate: Double = defaultSampleRate,
                     count: Int) -> [Float] {
        let nyquist = sampleRate / 2
        let audible = harmonics.filter { fundamental * Double($0.multiple) < nyquist }

        return (0..<count).map { n in
            // Compute time in Double: with Float, phase error grows over
            // long windows and smears the frequency the test is checking.
            let t = Double(n) / sampleRate
            var sample = 0.0
            for h in audible {
                let f = fundamental * Double(h.multiple)
                sample += Double(h.amplitude) * sin(2 * .pi * f * t + phase * Double(h.multiple))
            }
            return Float(sample)
        }
    }

    /// All zeros.
    static func silence(count: Int) -> [Float] {
        [Float](repeating: 0, count: count)
    }

    /// Uniform white noise in -amplitude...amplitude.
    ///
    /// Seeded, so the same seed always gives the same samples and a failing
    /// test fails the same way every run.
    static func noise(amplitude: Float, seed: UInt64 = 42, count: Int) -> [Float] {
        var rng = SplitMix64(seed: seed)
        return (0..<count).map { _ in Float.random(in: -amplitude...amplitude, using: &rng) }
    }

    /// Adds two signals sample by sample (e.g. a tone plus background noise).
    static func mix(_ a: [Float], _ b: [Float]) -> [Float] {
        precondition(a.count == b.count, "Signals must be the same length to mix")
        return zip(a, b).map(+)
    }

    /// Root-mean-square level: the "loudness" the detector's quiet gate will use.
    static func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sumOfSquares = samples.reduce(0) { $0 + $1 * $1 }
        return (sumOfSquares / Float(samples.count)).squareRoot()
    }
}

/// Small, fast, seedable random number generator (Swift's default isn't seedable).
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Sanity checks for the generator itself
//
// If the generator were wrong, every detector test built on it would be
// misleading, so check it with methods that don't involve an FFT.

struct TestSignalTests {

    @Test("A sine's RMS is its amplitude ÷ √2")
    func sineRMS() {
        let samples = TestSignal.sine(frequency: 110, amplitude: 0.5, count: 48_000)
        let expected = Float(0.5 / 2.0.squareRoot())

        #expect(abs(TestSignal.rms(samples) - expected) < 0.001)
    }

    @Test("A sine crosses zero twice per cycle",
          arguments: [82.41, 110.0, 329.63])
    func zeroCrossings(_ frequency: Double) {
        // One second of signal, so crossings ≈ 2 × frequency.
        let samples = TestSignal.sine(frequency: frequency, phase: 0.1, count: 48_000)
        let crossings = zip(samples, samples.dropFirst())
            .filter { ($0 < 0) != ($1 < 0) }
            .count

        #expect(abs(Double(crossings) - 2 * frequency) <= 2)
    }

    @Test("Silence has zero RMS")
    func silenceRMS() {
        #expect(TestSignal.rms(TestSignal.silence(count: 1024)) == 0)
    }

    @Test("Noise is repeatable for the same seed and stays in range")
    func noiseIsDeterministic() {
        let a = TestSignal.noise(amplitude: 0.01, seed: 7, count: 1024)
        let b = TestSignal.noise(amplitude: 0.01, seed: 7, count: 1024)

        #expect(a == b)
        #expect(a.allSatisfy { abs($0) <= 0.01 })
    }

    @Test("Harmonics above Nyquist are dropped instead of aliasing")
    func nyquistGuard() {
        // 5 kHz × 5 = 25 kHz, above the 24 kHz Nyquist limit at 48 kHz.
        let withHigh = TestSignal.tone(fundamental: 5_000,
                                       harmonics: [Harmonic(multiple: 1, amplitude: 0.5),
                                                   Harmonic(multiple: 5, amplitude: 0.5)],
                                       count: 4_800)
        let fundamentalOnly = TestSignal.sine(frequency: 5_000, amplitude: 0.5, count: 4_800)

        #expect(withHigh == fundamentalOnly)
    }
}

private typealias Harmonic = TestSignal.Harmonic
