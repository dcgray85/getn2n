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

        // The 4th chunk brings it to 19,200 samples: enough for two windows
        // (the second ends at 2,048 + 16,384 = 18,432), but only the newest
        // is analyzed, so there's one reading.
        let readings = await analyzer.process(chunks[3])
        #expect(readings.count == 1)
    }

    @Test("One second of a plucked A string gives one accurate A2 reading per chunk")
    func pluckedA() async throws {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)

        var readings: [PitchReading?] = []
        for chunk in chunked(pluck(110), size: Config.chunkSize) {
            readings += await analyzer.process(chunk)
        }

        // Ten 4,800-sample chunks. The first full window arrives with chunk 4,
        // and each chunk after that gives exactly one reading: chunks 4–10 = 7.
        #expect(readings.count == 7)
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

        #expect(readings.count == 7)                     // chunks 4–10, as above
        #expect(readings.allSatisfy { $0 == nil })
    }

    /// If analysis falls behind, a chunk can complete many windows at once.
    /// Only the newest is worth analyzing: a tuner shows what's playing now.
    @Test("When several windows are ready at once, only the newest is analyzed")
    func onlyNewestWindow() async throws {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)

        // One big chunk: 1 s of A2, then 0.5 s of E2. That completes 28 windows;
        // the newest lies entirely in the E2 part.
        let samples = pluck(110) + Array(pluck(82.4069).prefix(24_000))
        let readings = await analyzer.process(samples)

        #expect(readings.count == 1)
        let reading = try #require(readings.first ?? nil)
        #expect(reading.note == Note(midiNumber: 40))       // E2, not A2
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

        #expect(readings.count == 7)                     // one per chunk, from chunk 4 on
        for reading in readings {
            let reading = try #require(reading)
            #expect(reading.note == Note(midiNumber: 45))
            #expect(abs(reading.cents) < Config.toleranceCents)
        }
    }
}
