//
//  PitchDetector.swift
//  Tuner
//
//  Created by Daniel Gray on 12/2/26.
//

import Foundation
import Accelerate

nonisolated
struct PitchDetector {
    
    let sampleRate: Double
    let windowSize: Int
    let minimumRMS: Float
    
    /// How many harmonics HPS checks (1×, 2×, 3×).
    let harmonicCount: Int  // default is 3
    
    /// The bin HPS picks must have at least this fraction of the loudest bin's
    /// energy. 0.03 ≈ 15 dB quieter, which is about 17% of the amplitude.
    let fundamentalThreshold: Float        // default 0.03
    
    /// How far the pitch's bin must stand above the typical (median) bin, in energy.
    /// Measured: noise of any loudness scores 2–10; a string as quiet as the noise
    /// around it scores 750+. 100 (20 dB) sits between, so a quiet ringing string
    /// counts and hiss doesn't.
    let minimumClarity: Float              // default 100
    
    // `frequencyRange` limits the search to where guitar notes live.
    // 60 Hz sits just below low E, which also skips the 60 Hz hum from electrical wiring,
    // and 1,500 Hz covers the high frets.
    // Without it, low rumble or high hiss could win.
    let frequencyRange: ClosedRange<Double>
    
    private let window: [Float]
    
    /// The window's own RMS, to undo its fade in ``windowedLevel(of:)``.
    private let windowRMS: Float
    private let dft: vDSP.DiscreteFourierTransform<Float>
    
    /// How many Hz each FFT "bucket" covers.  48,000 / 16,384 = 2.93 Hz
    var binWidth: Double { sampleRate / Double(windowSize) }
    
    // The FFT sorts the sound into equally spaced frequency buckets (called bins).
    // With 16,384 samples at 48 kHz, each bucket is about 2.93 Hz wide.
    // Bucket 28 covers ~82 Hz, bucket 37 covers ~108 Hz, and so on.
    // The detector's job is to find the loudest bucket.
    
    /// Creates a pitch detector and precomputes the Hann window and FFT plan
    /// used for every call to ``detect(_:)``.
    ///
    /// Building the window and the discrete Fourier transform is relatively
    /// expensive, so create one detector up front and reuse it for each buffer
    /// of audio rather than constructing a new one per analysis.
    ///
    /// - Important: This initializer traps (via `precondition`) if `windowSize`
    ///   is not a positive power of two, or if the system can't create an FFT of
    ///   that size.
    ///
    /// - Parameters:
    ///   - sampleRate: The audio sample rate in Hz (for example, `48_000`).
    ///     Together with `windowSize` it determines the frequency resolution
    ///     ``binWidth``.
    ///   - windowSize: The number of samples analyzed per detection. Must be a
    ///     positive power of two (for example, `16_384`). Larger windows give
    ///     finer frequency resolution but require more audio per reading.
    ///   - minimumRMS: The silence floor. Buffers whose root-mean-square
    ///     level is below this value produce no pitch. Defaults to `0.0005`
    ///     (about -66 dBFS): low, so a decaying string is still heard. Noise
    ///     above it is rejected by `minimumClarity` instead.
    ///   - frequencyRange: The range of frequencies, in Hz, searched for the
    ///     pitch. Defaults to `60...1_500`, which covers guitar notes while
    ///     excluding low rumble, 60 Hz mains hum, and high-frequency hiss.
    init(
        sampleRate: Double,
        windowSize: Int,
        minimumRMS: Float = 0.0005,
        frequencyRange: ClosedRange<Double> = 60...1_500,
        harmonicCount: Int = 3,
        fundamentalThreshold: Float = 0.03,
        minimumClarity: Float = 100
    ) {
        precondition(windowSize > 0 && (windowSize & (windowSize - 1) == 0),
                     "windowSize must be a power of two for the FFT")
        // The power-of-two check uses a bit trick: a power of two has exactly one bit set,
        // so n & (n - 1) clears it and leaves 0. The FFT in step 3 needs this.
        
        self.sampleRate = sampleRate
        self.windowSize = windowSize
        self.minimumRMS = minimumRMS
        self.frequencyRange = frequencyRange
        self.harmonicCount = harmonicCount
        self.fundamentalThreshold = fundamentalThreshold
        self.minimumClarity = minimumClarity
        
        window = vDSP.window(
            ofType: Float.self,
            usingSequence: .hanningDenormalized,
            count: windowSize,
            isHalfWindow: false
        )
        windowRMS = vDSP.rootMeanSquare(window)
        
        do {
            dft = try vDSP.DiscreteFourierTransform(
                count: windowSize,
                direction: .forward,
                transformType: .complexReal,
                ofType: Float.self
            )
        } catch {
            preconditionFailure("Couldn't create a \(windowSize)-point FFT: \(error)")
        }
    }
    
    /// Estimates the dominant pitch in a buffer of audio samples.
    ///
    /// The buffer is first checked against the quiet gate (``minimumRMS``).
    /// If it is loud enough, a Hann window is applied, the FFT is computed,
    /// and the loudest frequency bin inside ``frequencyRange`` is converted
    /// to Hz. The result is quantized to ``binWidth``, so its resolution is
    /// limited by the sample rate and window size.
    ///
    /// - Important: This method traps (via `precondition`) if `samples.count`
    ///   doesn't equal ``windowSize``.
    ///
    /// - Parameter samples: Exactly ``windowSize`` mono audio samples,
    ///   typically in the range `-1...1`.
    /// - Returns: The detected frequency in Hz, or `nil` if the buffer is
    ///   too quiet, has no clear peak (``minimumClarity``, e.g. noise), or no
    ///   bin falls within ``frequencyRange``.
    func detect(_ samples: [Float]) -> Double? {
        detection(in: samples)?.frequency
    }
    
    /// A detected pitch and how loud that pitch alone is.
    struct Detection: Equatable {
        /// Hz.
        let frequency: Double
        /// RMS of the pitch and its overtones only: other sounds in the
        /// window (noise, the tail of an earlier note) don't count.
        let level: Float
    }
    
    /// Like ``detect(_:)``, but also reports the pitch's own loudness.
    func detection(in samples: [Float]) -> Detection? {
        precondition(samples.count == windowSize,
                     "Expected \(windowSize) samples, got \(samples.count)")
        guard isLoudEnough(samples) else { return nil }
        
        let spectrum = maginitudeSpectrum(of: samples)
        guard let loudest = peakBin(in: spectrum),
              let harmonic = harmonicPeakBin(in: spectrum) else {
            return nil
        }
        
        // HPS can land one bin beside the top of the hill; step onto the top,
        // so interpolation sees a proper hilltop.
        let candidate = [harmonic - 1, harmonic, harmonic + 1]
            .max { spectrum[$0] < spectrum[$1] }!
        
        
        // Sanity check: a real fundamental has real energy.  A nearby empty bin
        // means HPS made its "octave below" mistake, so trust the loudest bin.
        let peak = spectrum[candidate] >= fundamentalThreshold * spectrum[loudest] ? candidate : loudest
        
        // A real string is a sharp peak; noise is flat everywhere.
        guard isClear(peak, in: spectrum) else { return nil }
        
        let bin = refinedPeak(peak, in: spectrum)
        return Detection(frequency: bin * binWidth,   // bucket number -> Hz
                         level: pitchLevel(atBin: bin, in: spectrum, samples: samples))
    }
    
    /// How loud the pitch at fractional bin `bin` is, on its own.
    ///
    /// The spectrum's energy adds up to the window's energy, so the share
    /// that sits at the pitch and its overtones (each ±2 bins, the width of
    /// a Hann peak), times the window's loudness, is the pitch's loudness.
    func pitchLevel(atBin bin: Double, in spectrum: [Float], samples: [Float]) -> Float {
        let total = spectrum.reduce(0, +)
        guard total > 0 else { return 0 }
        var atPitch: Float = 0
        for harmonic in 1...8 {
            let centre = Int((bin * Double(harmonic)).rounded())
            guard centre - 2 >= 0 else { continue }      // too near bin 0 to measure
            guard centre + 2 < spectrum.count else { break }
            atPitch += spectrum[(centre - 2)...(centre + 2)].reduce(0, +)
        }
        return windowedLevel(of: samples) * min(1, atPitch / total).squareRoot()
    }
    
    func isLoudEnough(_ samples: [Float]) -> Bool {
        level(of: samples) >= minimumRMS
    }
    
    /// Root-mean-square loudness of `samples`.
    func level(of samples: [Float]) -> Float {
        vDSP.rootMeanSquare(samples)
    }
    
    /// Loudness as the detector hears it: through the Hann window, which
    /// weights the middle of the buffer and fades its edges. A steady tone
    /// gives the same value as ``level(of:)``. Sound at the very edges (the
    /// tail of an older note, say) barely counts, just as it barely
    /// counts in the spectrum.
    func windowedLevel(of samples: [Float]) -> Float {
        vDSP.rootMeanSquare(vDSP.multiply(samples, window)) / windowRMS
    }
    
    /// Whether bin `k` stands at least ``minimumClarity`` times above the median
    /// bin in ``frequencyRange``: a pitch, not noise.
    func isClear(_ k: Int, in spectrum: [Float]) -> Bool {
        guard let bins = searchBins(count: spectrum.count) else { return false }
        let sorted = bins.map { spectrum[$0] }.sorted()
        let median = sorted[sorted.count / 2]
        return spectrum[k] >= minimumClarity * median
    }
    
    /// Computes how much energy each frequency bin contains.
    ///
    /// A Hann window is applied to `samples` to avoid spectral leakage from
    /// the abrupt edges of the buffer, then a forward FFT is performed. Each
    /// returned value is the *squared* magnitude (`real² + imaginary²`) of the
    /// corresponding bin, which preserves which bin is loudest without the
    /// cost of a square root.
    ///
    /// Bin `i` corresponds to a frequency of `Double(i) * binWidth` Hz. Bin 0
    /// (the DC component) is set to `0` because it isn't a pitch.
    ///
    /// - Parameter samples: Exactly ``windowSize`` mono audio samples,
    ///   typically in the range `-1...1`.
    /// - Returns: An array of `windowSize / 2` squared magnitudes, one per
    ///   frequency bin, starting at 0 Hz.
    func maginitudeSpectrum(of samples: [Float]) -> [Float] {
        // Fade the edges to zero so the FFT doesn't see a jump at the seam.
        let windowed = vDSP.multiply(samples, window)
        
        // Accelerate's quirk: for real audio, it wants the samples split into
        // even-numbered and odd-numbered ones.
        let evens = stride(from: 0, to: windowSize, by: 2).map { windowed[$0] }
        let odds  = stride(from:1, to: windowSize, by: 2).map { windowed[$0] }
        
        let (real, imaginary) = dft.transform(real: evens, imaginary: odds)
        
        // Each bucket's loudness^2 = real^2 + imaginary^2
        // Squared is fine.  We only need to know which bucket is biggest, not how big.
        var spectrum = vDSP.add(vDSP.square(real), vDSP.square(imaginary))
        
        // Bucket 0 is the signal's average (not a pitch), and Accelerate also
        // packs an unrelated value into it.  Ignore it.
        spectrum[0] = 0
        
        return spectrum
    }
    
    /// Finds the loudest frequency bin within ``frequencyRange``.
    ///
    /// The search is limited to bins whose frequencies fall inside
    /// ``frequencyRange``, so low rumble and high-frequency hiss can't win.
    /// Bin 0 (DC) is always excluded. The lower bound is rounded up and the
    /// upper bound is rounded down, so only bins fully inside the range are
    /// considered.
    ///
    /// Multiply the returned index by ``binWidth`` to get its frequency in Hz.
    ///
    /// - Parameter spectrum: Squared magnitudes per frequency bin, as returned
    ///   by ``maginitudeSpectrum(of:)``.
    /// - Returns: The index of the bin with the greatest value, or `nil` if no
    ///   bin falls within ``frequencyRange``.
    func peakBin(in spectrum: [Float]) -> Int? {
        guard let bins = searchBins(count: spectrum.count) else { return nil }
        return bins.max { spectrum[$0] < spectrum[$1] }
    }
    
    /// Refines a peak bin index to a fractional bin position.
    ///
    /// The FFT only reports energy at discrete bins, so a pitch that falls
    /// between two bins gets quantized to ``binWidth``. This method fits a
    /// parabola through the log of the peak bin and its two neighbors
    /// (parabolic interpolation) and returns the position of the parabola's
    /// vertex, which is a much closer estimate of the true peak.
    ///
    /// The result normally lies within `k - 0.5 ... k + 0.5`. Multiply it by
    /// ``binWidth`` to get a frequency in Hz.
    ///
    /// If `k` is the first or last bin (so a neighbor is missing), or isn't a
    /// hilltop (at least as tall as both neighbors, and curving down), no
    /// refinement is possible and `Double(k)` is returned unchanged. On a
    /// slope the parabola's vertex can be tens of bins away: room noise on a
    /// real microphone produced exactly that, and a vertex near bin 0
    /// crashed ``pitchLevel(atBin:in:samples:)``.
    ///
    /// - Parameters:
    ///   - k: The index of the peak bin, typically from ``peakBin(in:)``.
    ///   - spectrum: Squared magnitudes per frequency bin, as returned by
    ///     ``maginitudeSpectrum(of:)``.
    /// - Returns: The refined peak position, in fractional bins.
    func refinedPeak(_ k: Int, in spectrum: [Float]) -> Double {
        // Need a neighbor on each side.
        guard k > 0, k < spectrum.count - 1 else { return Double(k) }
        
        // Log of each bar's height.  The tiny constant avoids log(0) = -infinity.
        let tiny: Float = 1e-30
        let left   = Double(log(spectrum[k-1] + tiny))
        let center = Double(log(spectrum[k]   + tiny))
        let right  = Double(log(spectrum[k+1] + tiny))
        
        // Only a hilltop can be refined: the middle at least as tall as both
        // neighbors, bending downward (<0). Then the vertex lies within half
        // a bin; the clamp only guards against rounding.
        let curvature = left - 2 * center + right
        guard center >= left, center >= right, curvature < 0 else { return Double(k) }
        
        let offset = 0.5 * (left - right) / curvature
        
        return Double(k) + min(0.5, max(-0.5, offset))
    }
    
    /// The range of bin indices to search: the guitar's frequency range,
    /// clipped to the spectrum.
    ///
    /// Converts the bounds of ``frequencyRange`` from Hz to bin indices using
    /// ``binWidth``. The lower bound is rounded up and the upper bound is
    /// rounded down, so every bin in the result lies inside the frequency
    /// range. Bin 0 (DC) is always excluded, and the upper bound is capped at
    /// the last bin of the spectrum.
    ///
    /// - Parameter count: The number of bins in the spectrum being searched.
    /// - Returns: The inclusive range of bin indices to search, or `nil` if
    ///   the frequency range doesn't contain any bin of the spectrum.
    func searchBins(count: Int) -> ClosedRange<Int>? {
        let low = max(1, Int((frequencyRange.lowerBound/binWidth).rounded(.up)))
        let high = min(count - 1, Int(frequencyRange.upperBound/binWidth))
        return low <= high ? low...high : nil
    }
    
    /// Finds the bin whose harmonics are collectively the loudest
    /// (a harmonic product spectrum search).
    ///
    /// A plucked string has energy at its fundamental and at integer multiples
    /// of it. For each candidate bin `k` within ``frequencyRange``, this scores
    /// the product of the magnitudes at bins `k`, `2k`, ... `harmonicCount * k`.
    /// The product is computed as a sum of logs, since
    /// `log(a * b * c) = log a + log b + log c`. A candidate wins only if all
    /// of its harmonics are loud, which stops a strong overtone from being
    /// mistaken for the fundamental.
    ///
    /// Candidates whose highest harmonic would fall beyond the end of the
    /// spectrum are skipped, so every harmonic is always present.
    ///
    /// Multiply the returned index by ``binWidth`` to get its frequency in Hz,
    /// or pass it to ``refinedPeak(_:in:)`` for a sub-bin estimate.
    ///
    /// - Parameter spectrum: Squared magnitudes per frequency bin, as returned
    ///   by ``maginitudeSpectrum(of:)``.
    /// - Returns: The index of the bin with the highest harmonic score, or
    ///   `nil` if no candidate bin falls within ``frequencyRange`` and has all
    ///   of its harmonics inside the spectrum.
    func harmonicPeakBin(in spectrum: [Float]) -> Int? {
        guard let bins = searchBins(count: spectrum.count) else {
            return nil
        }
        let logSpectrum = spectrum.map { log($0 + 1e-30) }
        
        func score(_ k: Int) -> Float {
            (1...harmonicCount).reduce(0) { total, h in total + logSpectrum[k*h] }
        }
        
        return bins
            .filter { $0 * harmonicCount < spectrum.count } // every harmonic must exist
            .max { score($0) < score($1) }
    }
}
