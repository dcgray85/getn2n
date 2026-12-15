//
//  FakeAudioSource.swift
//  Tuner
//
//  Created by Daniel Gray on 12/6/26.
//

import Foundation

/// Plays a synthetic guitar string instead of the microphone, for previews
/// and the simulator.  The pitch drifts slowly around `note` so the needle moves.
final class FakeAudioSource: AudioSource {
    
    /// Everything the generator needs, bundled as a Sendable value
    /// so it can be handed to background work.
    private struct Settings: Sendable {
        let frequency: Double       // Hz when in tune
        let driftCents: Double      // How far it wanders, +/- cents
        let driftPeriod: Double     // seconds per full wander cycle
        let sampleRate = 48_000.0
        let chunkSize = 4_000       // 0.1 s, same as the real mic delivered
    }
    
    private let settings: Settings
    private var task: Task<Void, Never>?
    
    init(
        note: Note = Note(midiNumber: 45),
        driftCents: Double = 15,
        driftPeriod: Double = 6
    ) {
        settings = Settings(
            frequency: note.frequency,
            driftCents: driftCents,
            driftPeriod: driftPeriod
        )
    }
    
    func start() async throws -> AudioStream {
        let (stream, continuation) = AsyncStream.makeStream(
            of: [Float].self,
            bufferingPolicy: .bufferingNewest(8)
        )
        let settings = settings
        let task = Task { await Self.play(settings, into: continuation) }
        self.task = task
        continuation.onTermination = { _ in task.cancel() }
        return AudioStream(
            sampleRate: settings.sampleRate,
            chunks: stream
        )
    }
    
    func stop() {
        task?.cancel()
        task = nil
    }
    
    /// Generates 0.1 s chunks at real-time speed until cancelled.
    /// @concurrent: run on a background thread, not the main actor.
    @concurrent
    nonisolated
    private static func play(
        _ s: Settings,
        into continuation: AsyncStream<[Float]>.Continuation
    ) async {
        let harmonics: [(multiple: Double, amplitude: Float)] = [(1, 0.5), (2, 0.25), (3, 0.12), (4, 0.06)]
        var phase = 0.0     // where we are in the wave, carried across chunks
        var time = 0.0      // seconds since start
        
        while !Task.isCancelled {
            // This chunk's pitch: drifting +/- driftCents along a slow sine.
            let cents = s.driftCents * sin(2 * .pi * time / s.driftPeriod)
            let frequency = s.frequency * pow(2, cents / 1200)
            let phaseStep = 2 * .pi * frequency / s.sampleRate
            
            var chunk = [Float](repeating: 0, count: s.chunkSize)
            for i in 0..<s.chunkSize {
                chunk[i] = harmonics.reduce(0) { sum, h in
                    sum + h.amplitude * Float(sin(phase * h.multiple))
                }
                phase += phaseStep
            }
            phase = phase.truncatingRemainder(dividingBy: 2 * .pi)
            time += Double(s.chunkSize) / s.sampleRate
            
            continuation.yield(chunk)
            try? await Task.sleep(for: .milliseconds(100))  // real-time pacing
        }
        continuation.finish()
    }
}
