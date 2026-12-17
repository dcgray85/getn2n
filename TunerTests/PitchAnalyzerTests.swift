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

    @Test("With a tuning, a far-flat string reads as that string, not the chromatic neighbor")
    func tuningMode() async throws {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate, tuning: .standard)
        let played = 110.0 * pow(2, -80.0 / 1200)          // A2, 80 cents flat

        var readings: [PitchReading?] = []
        for chunk in chunked(pluck(played), size: Config.chunkSize) {
            readings += await analyzer.process(chunk)
        }

        let last = try #require(readings.last ?? nil)
        #expect(last.note == Note(midiNumber: 45))           // A2, not G#2
        #expect(abs(last.cents - (-80)) < Config.toleranceCents)
    }

    /// The picker changes the tuning while the microphone runs. A low D is
    /// the low E string 200 cents flat in standard, and in tune in Drop D.
    @Test("Changing the tuning mid-stream matches later readings to the new strings")
    func tuningChange() async throws {
        let lowD = Note(midiNumber: 38)
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate, tuning: .standard)
        let chunks = chunked(pluck(lowD.frequency), size: Config.chunkSize)
        let half = chunks.count / 2

        var before: [PitchReading?] = []
        for chunk in chunks[..<half] { before += await analyzer.process(chunk) }
        await analyzer.setTuning(.dropD)
        var after: [PitchReading?] = []
        for chunk in chunks[half...] { after += await analyzer.process(chunk) }

        let inStandard = try #require(before.last ?? nil)
        let inDropD = try #require(after.last ?? nil)
        #expect(inStandard.note == Note(midiNumber: 40))         // low E string...
        #expect(abs(inStandard.cents - (-200)) < Config.toleranceCents)   // ...a whole step flat
        #expect(inDropD.note == lowD)
        #expect(abs(inDropD.cents) < Config.toleranceCents)
    }

    /// Low D (73.4 Hz) is the lowest note so far, below standard low E.
    @Test("In Drop D, a plucked low D is detected accurately")
    func dropDLowString() async throws {
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate, tuning: .dropD)
        let lowD = Note(midiNumber: 38)

        var readings: [PitchReading?] = []
        for chunk in chunked(pluck(lowD.frequency), size: Config.chunkSize) {
            readings += await analyzer.process(chunk)
        }

        let last = try #require(readings.last ?? nil)
        #expect(last.note == lowD)
        #expect(abs(last.cents) < Config.toleranceCents)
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

// MARK: - Following a ringing string

/// A plucked string that rings down while its pitch moves, like turning the
/// peg after a pluck: starts `startCents` off `hz`, glides to `endCents`,
/// and decays from `startRMS` by `decayPerSecond` (natural-log rate).
private func ringing(_ hz: Double,
                     startCents: Double, endCents: Double,
                     seconds: Double, startRMS: Double, decayPerSecond: Double) -> [Float] {
    let sampleRate = Config.sampleRate
    let count = Int(sampleRate * seconds)
    let harmonics = TestSignal.pluckedString
    // pluckedString's RMS at full amplitude, to scale it to `startRMS`.
    let fullRMS = (harmonics.reduce(0) { $0 + Double($1.amplitude * $1.amplitude) } / 2).squareRoot()
    var phase = 0.0
    return (0..<count).map { n in
        let t = Double(n) / sampleRate
        let cents = startCents + (endCents - startCents) * t / seconds
        let gain = startRMS / fullRMS * exp(-decayPerSecond * t)
        let sample = harmonics.reduce(0.0) { $0 + Double($1.amplitude) * sin(phase * Double($1.multiple)) }
        phase += 2 * .pi * hz * pow(2, cents / 1200) / sampleRate
        return Float(gain * sample)
    }
}

struct FollowingTests {

    /// Feeds `samples` in mic-sized chunks; returns one entry per reading.
    private func readings(_ samples: [Float], analyzer: PitchAnalyzer) async -> [PitchReading?] {
        var readings: [PitchReading?] = []
        for chunk in chunked(samples, size: Config.chunkSize) {
            readings += await analyzer.process(chunk)
        }
        return readings
    }

    @Test("A pluck is followed as it rings down and the pitch is tuned up")
    func followsRingingString() async throws {
        // A real pluck through the phone mic: about RMS 0.01, fading below
        // 0.001 in under 3 seconds, while the peg brings it from -30 cents to 0.
        let samples = ringing(82.4069, startCents: -30, endCents: 0,
                              seconds: 3, startRMS: 0.01, decayPerSecond: 1)
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate, tuning: .standard)

        let all = await readings(samples, analyzer: analyzer)

        // Every reading, all the way down, is the low E, and none drop out.
        #expect(all.count == 27)
        let heard = all.compactMap { $0 }
        #expect(heard.count == all.count)
        #expect(heard.allSatisfy { $0.note == Note(midiNumber: 40) })

        // And the needle moved with the peg: from well flat to nearly in tune.
        let first = try #require(heard.first), last = try #require(heard.last)
        #expect(first.cents < -20)
        #expect(last.cents > -5)
    }

    @Test("A faint tone that was never plucked doesn't start a reading")
    func faintToneDoesNotStart() async {
        // Like a hum across the room: clear, but well under the start level.
        let samples = ringing(110, startCents: 0, endCents: 0,
                              seconds: 1, startRMS: 0.001, decayPerSecond: 0)
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)

        let all = await readings(samples, analyzer: analyzer)

        #expect(!all.isEmpty)
        #expect(all.allSatisfy { $0 == nil })
    }

    @Test("A quiet tone at a different pitch isn't mistaken for the ringing string")
    func quietJumpIsNotFollowed() async {
        // A loud A2, then a faint D3: five semitones away, too far to be the same string.
        let loud = ringing(110, startCents: 0, endCents: 0,
                           seconds: 1, startRMS: 0.02, decayPerSecond: 0)
        let faint = ringing(146.8324, startCents: 0, endCents: 0,
                            seconds: 1, startRMS: 0.001, decayPerSecond: 0)
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate)

        let all = await readings(loud + faint, analyzer: analyzer)

        // Once the window holds only the faint D3 (the last few readings), nothing is heard.
        #expect(all.suffix(5).allSatisfy { $0 == nil })
    }
}

struct FollowingThroughDropoutTests {

    @Test("A brief dropout while the string rings doesn't stop the following")
    func followsThroughDropout() async throws {
        // A pluck ringing down while being tuned up, with a 0.2 s burst of
        // noise in the middle (a peg creak, a brushed string) that hides it.
        var samples = ringing(82.4069, startCents: -30, endCents: 0,
                              seconds: 3, startRMS: 0.01, decayPerSecond: 1)
        let burst = TestSignal.noise(amplitude: 0.05, count: 9_600)
        let start = 72_000   // 1.5 s in
        for i in 0..<burst.count { samples[start + i] += burst[i] }

        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate, tuning: .standard)
        var all: [PitchReading?] = []
        for chunk in chunked(samples, size: Config.chunkSize) {
            all += await analyzer.process(chunk)
        }

        // Once the burst has left the window (16,384 samples ≈ 0.34 s after
        // it ends), the quiet ringing string is heard again, to the end.
        #expect(all.suffix(5).allSatisfy { $0 != nil })
    }
}

struct OutsideTheStringsTests {

    @Test("In string mode, a clear pitch far from every string gives no reading, not a chromatic one")
    func babyCryIsNotAString() async {
        // A loud, clear A4 (440 Hz), like a crying baby: 500 cents above the high E.
        let samples = TestSignal.tone(fundamental: 440, harmonics: TestSignal.pluckedString,
                                      count: Config.oneSecond)
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate, tuning: .standard)

        var all: [PitchReading?] = []
        for chunk in chunked(samples, size: Config.chunkSize) {
            all += await analyzer.process(chunk)
        }

        #expect(!all.isEmpty)
        #expect(all.allSatisfy { $0 == nil })
    }

    @Test("A soft pluck that fades fast is still picked up")
    func softFastPluck() async {
        // Like a high E heard from across the room: quiet, and gone in about a second.
        let samples = ringing(329.6276, startCents: 0, endCents: 0,
                              seconds: 1.5, startRMS: 0.004, decayPerSecond: 2.5)
        let analyzer = PitchAnalyzer(sampleRate: Config.sampleRate, tuning: .standard)

        var all: [PitchReading?] = []
        for chunk in chunked(samples, size: Config.chunkSize) {
            all += await analyzer.process(chunk)
        }

        let heard = all.compactMap { $0 }
        #expect(heard.count >= 3)
        #expect(heard.allSatisfy { $0.note == Note(midiNumber: 64) })
    }
}
