//
//  PitchAnalyzer.swift
//  Tuner
//
//  Created by Daniel Gray on 12/6/26.
//

import Foundation

/// Turns chunks of audio into pitch readings, off the main thread.
/// Owns its detector and sliding window; only readings leave.
actor PitchAnalyzer {
    
    private let detector: PitchDetector
    private var window: SlidingWindow
    
    init(
        sampleRate: Double,
        windowSize: Int = 16_384,
        hopSize: Int = 2_048
    ) {
        detector = PitchDetector(
            sampleRate: sampleRate,
            windowSize: windowSize
        )
        window = SlidingWindow(
            windowSize: windowSize,
            hopSize: hopSize
        )
    }
    
    /// Feeds one chunk of audio.  If it completes any windows, analyzes only the newest:
    /// older ones are stale, and analyzing them all can fall behind real time.
    /// Returns at most one entry: a reading, or nil for "heard nothing".
    func process(_ chunk: [Float]) -> [PitchReading?] {
        guard let newest = window.append(chunk).last else { return [] }
        
        guard let hz = detector.detect(newest),
              let nearest = Note.nearest(to: hz) else { return [nil] }
        
        return [PitchReading(frequency: hz, note: nearest.note, cents: nearest.cents)]
    }
    
    /// Analyzes an audio stream, producing a stream of readings that ends
    /// when the audio ends (or when the reader stop listening).
    nonisolated
    static func readings(
        from audio: AudioStream,
        windowsize: Int = 16_384,
        hopSize: Int = 2_048
    ) -> AsyncStream<PitchReading?> {
        
        let analyzer = PitchAnalyzer(
            sampleRate: audio.sampleRate,
            windowSize: windowsize,
            hopSize: hopSize
        )
        let (readings, continuation) = AsyncStream.makeStream(of: PitchReading?.self)
        
        let task = Task {
            for await chunk in audio.chunks {
                for reading in await analyzer.process(chunk) {
                    continuation.yield(reading)
                }
            }
            continuation.finish()   // audio ended, so readings end too.
        }
        // If the reader stop listening (eg, the screen goes away), stop analyzing.
        continuation.onTermination = { _ in task.cancel() }
        return readings
    }
}
