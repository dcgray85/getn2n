//
//  PitchAnalyzerTests.swift
//  TunerTests
//
//  The whole pipeline without a microphone: test-signal chunks in,
//  pitch readings out.
//

import Foundation
import Testing
@testable import Tuner

private enum Config {
    static let sampleRate = TestSignal.defaultSampleRate   // 48 kHz
    static let chunkSize = 4_800                            // what the mic actually delivered (0.1 s)
    static let oneSecond = 48_000
    static let toleranceCents = 1.5
}

/// Splits samples into mic-sized chunks.
private func chunked(_ samples: [Float], size: Int) -> [[Float]] {
    stride(from: 0, to: samples.count, by: size).map {
        Array(samples[$0..<min($0 + size, samples.count)])
    }
}

/// A finished AudioStream that delivers `samples` in chunks, like a short recording.
private func recording(of samples: [Float],
                       sampleRate: Double = Config.sampleRate,
                       chunkSize: Int = Config.chunkSize) -> AudioStream {
    let (stream, continuation) = AsyncStream.makeStream(of: [Float].self)
    for chunk in chunked(samples, size: chunkSize) {
        continuation.yield(chunk)
    }
    continuation.finish()
    return AudioStream(sampleRate: sampleRate, chunks: stream)
}

/// One second of a plucked string.
private func pluck(_ hz: Double, sampleRate: Double = Config.sampleRate) -> [Float] {
    TestSignal.tone(fundamental: hz,
                    harmonics: TestSignal.pluckedString,
                    sampleRate: sampleRate,
                    count: Int(sampleRate))
}

// MARK: - Processing chunks

struct PitchAnalyzerTests {

    @Test("No reading until the first full window has arrived")
    func waitsForFullWindow() async {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)
        let chunks = chunked(pluck(110), size: Config.chunkSize)

        // 3 chunks = 14,400 samples: not yet 16,384.
        for chunk in chunks.prefix(3) {
            let readings = await analyzer.process(chunk)
            #expect(readings.isEmpty)
        }

        // The 4th chunk brings it to 19,200 samples. That's enough for the
        // first window (0..<16,384) AND the second, which starts one hop later
        // and ends at 2,048 + 16,384 = 18,432. So two windows are ready at once.
        let readings = await analyzer.process(chunks[3])
        #expect(readings.count == 2)
    }

    @Test("One second of a plucked A string gives 16 accurate A2 readings")
    func pluckedA() async throws {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)

        var readings: [PitchReading?] = []
        for chunk in chunked(pluck(110), size: Config.chunkSize) {
            readings += await analyzer.process(chunk)
        }

        // First window at 16,384 samples, then one every 2,048 hop:
        // 1 + (48,000 − 16,384) / 2,048 = 16.
        #expect(readings.count == 16)
        for reading in readings {
            let reading = try #require(reading)
            #expect(reading.note == Note(midiNumber: 45))   // A2
            #expect(abs(reading.cents) < Config.toleranceCents)
        }
    }

    @Test("A flat string reads the right note with negative cents")
    func flatString() async throws {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)
        let played = 107.0
        let expectedCents = 1200 * log2(played / 110.0)   // ≈ −47.87

        var readings: [PitchReading?] = []
        for chunk in chunked(pluck(played), size: Config.chunkSize) {
            readings += await analyzer.process(chunk)
        }

        let last = try #require(readings.last ?? nil)
        #expect(last.note == Note(midiNumber: 45))
        #expect(last.cents < 0)
        #expect(abs(last.cents - expectedCents) < Config.toleranceCents)
    }

    @Test("Silence produces 'no reading' for every window")
    func silence() async {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)

        var readings: [PitchReading?] = []
        for chunk in chunked(TestSignal.silence(count: Config.oneSecond), size: Config.chunkSize) {
            readings += await analyzer.process(chunk)
        }

        #expect(readings.count == 16)
        #expect(readings.allSatisfy { $0 == nil })
    }

    /// Guards against the tutorial's bug of assuming 48 kHz.
    @Test("Works at 44.1 kHz when told the real sample rate")
    func otherSampleRate() async throws {
        let rate = 44_100.0
        let analyzer = PitchAnalyzer(sampleRate: rate)

        var readings: [PitchReading?] = []
        for chunk in chunked(pluck(82.4069, sampleRate: rate), size: 4_410) {
            readings += await analyzer.process(chunk)
        }

        #expect(!readings.isEmpty)
        for reading in readings {
            let reading = try #require(reading)
            #expect(reading.note == Note(midiNumber: 40))   // E2
            #expect(abs(reading.cents) < Config.toleranceCents)
        }
    }
}

// MARK: - The stream

struct PitchAnalyzerStreamTests {

    @Test("An audio stream in gives a stream of readings out, which ends when the audio ends")
    func endToEnd() async throws {
        let audio = recording(of: pluck(110))

        var readings: [PitchReading?] = []
        for await reading in PitchAnalyzer.readings(from: audio) {
            readings.append(reading)
        }
        // Reaching this line at all proves the readings stream finished
        // when the audio stream finished.

        #expect(readings.count == 16)
        for reading in readings {
            let reading = try #require(reading)
            #expect(reading.note == Note(midiNumber: 45))
            #expect(abs(reading.cents) < Config.toleranceCents)
        }
    }
}
