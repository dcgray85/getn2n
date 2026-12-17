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

    /// Strings to match readings to; nil means chromatic (nearest note).
    /// Can change while running: see `setTuning(_:)`.
    private var tuning: Tuning?
    
    /// How loud a window must be to start a new note. Quieter windows only
    /// continue a note already being followed, so a faint hum in the room
    /// can't start a reading, but a string ringing down while you turn the
    /// peg keeps moving the needle.
    private let startRMS: Float
    
    /// How far (cents) a quiet window may be from the last reading and still
    /// count as the same ringing string. Turning a peg moves far less than
    /// this between windows; a jump this big is something else.
    private let followCents: Double
    
    /// How many windows in a row may miss before the followed note is
    /// forgotten. A creak or a brushed string can hide a ringing string for a
    /// moment; ~1 s of grace (at ~10 readings a second) rides that out.
    private let followGrace: Int
    
    /// The last pitch heard, while following a note; nil when not.
    private var lastHz: Double?
    
    /// Windows in a row with no pitch since `lastHz` was heard.
    private var misses = 0
    
    init(
        sampleRate: Double,
        windowSize: Int = 16_384,
        hopSize: Int = 2_048,
        tuning: Tuning? = nil,
        startRMS: Float = 0.002,
        followCents: Double = 100,
        followGrace: Int = 10
    ) {
        detector = PitchDetector(
            sampleRate: sampleRate,
            windowSize: windowSize
        )
        window = SlidingWindow(
            windowSize: windowSize,
            hopSize: hopSize
        )
        self.tuning = tuning
        self.startRMS = startRMS
        self.followCents = followCents
        self.followGrace = followGrace
    }
    
    /// Matches readings from now on to `tuning`'s strings (nil: chromatic).
    /// The note being followed is kept: following is by pitch, not by string,
    /// so a ringing string keeps its needle across the switch.
    func setTuning(_ tuning: Tuning?) {
        self.tuning = tuning
    }

    /// Feeds one chunk of audio.  If it completes any windows, analyzes only the newest:
    /// older ones are stale, and analyzing them all can fall behind real time.
    /// Returns at most one entry: a reading, or nil for "heard nothing".
    func process(_ chunk: [Float]) -> [PitchReading?] {
        guard let newest = window.append(chunk).last else { return [] }
        
        // With a tuning, match the nearest string; otherwise the nearest chromatic
        // note. A pitch too far from every string (a voice, say) is no reading,
        // and doesn't fall back to chromatic.
        let reading = pitch(of: newest).flatMap { hz -> PitchReading? in
            let match = if let tuning { tuning.nearestString(to: hz) } else { Note.nearest(to: hz) }
            return match.map { PitchReading(frequency: hz, note: $0.note, cents: $0.cents) }
        }
        
        if let reading {
            lastHz = reading.frequency
            misses = 0
        } else {
            misses += 1
            if misses >= followGrace { lastHz = nil }
        }
        return [reading]
    }
    
    /// The window's pitch, or nil. Loud windows are always analyzed; quiet
    /// ones only count if they continue the note already being followed.
    private func pitch(of samples: [Float]) -> Double? {
        guard let detection = detector.detection(in: samples) else { return nil }
        let hz = detection.frequency

        // Judge "loud" by the pitch itself, not the whole window: a pluck
        // that's already fading by the time the window fills still counts,
        // but the tail of an older, louder note doesn't lend its loudness
        // to a faint new pitch.
        if detection.level >= startRMS { return hz }
        
        guard let lastHz, abs(1200 * log2(hz / lastHz)) <= followCents else { return nil }
        return hz
    }
    
    /// Analyzes an audio stream, producing a stream of readings that ends
    /// when the audio ends (or when the reader stop listening).
    nonisolated
    static func readings(
        from audio: AudioStream,
        tuning: Tuning? = nil,
        windowSize: Int = 16_384,
        hopSize: Int = 2_048
    ) -> AsyncStream<PitchReading?> {
        
        PitchAnalyzer(
            sampleRate: audio.sampleRate,
            windowSize: windowSize,
            hopSize: hopSize,
            tuning: tuning
        ).readings(from: audio)
    }

    /// Like `readings(from:tuning:...)`, but with an analyzer you keep, so you
    /// can change its tuning while it runs. `audio` must be at the sample
    /// rate the analyzer was made for.
    nonisolated
    func readings(from audio: AudioStream) -> AsyncStream<PitchReading?> {
        let analyzer = self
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
