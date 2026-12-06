//
//  AudioSource.swift
//  Tuner
//
//  Created by Daniel Gray on 12/2/26.
//

import Foundation

/// A running audio capture:  where the samples come from and how fast.
nonisolated
struct AudioStream: Sendable {
    /// Samples per second, read from the actual hardware.  never assumed.
    let sampleRate: Double
    
    /// Chunks of mono samples, in order, as they arrive.
    let chunks: AsyncStream<[Float]>
}

/// Anything that can supply audio:  the real microphone, or a fake for tests and previews
protocol AudioSource {
    func start() async throws -> AudioStream
    func stop()
}
