//
//  TunerViewModelTests.swift
//  TunerTests
//
//  The view model only wraps a TunerSession (tested in TunerSessionTests)
//  for SwiftUI. These check that it passes things through.
//

import Testing
@testable import Tuner
import TunerDSP
import TunerEngine

/// The view model needs an AudioSource, but these tests never start it.
private struct UnusedAudioSource: AudioSource {
    func start() async throws -> AudioStream { throw CancellationError() }
    func stop() {}
}

/// A stand-in for the microphone: counts starts and stops, can fail to
/// start, and lets a test end the current stream, as an interruption would.
@MainActor
private final class TestAudioSource: AudioSource {
    var failsToStart = false
    private(set) var starts = 0
    private(set) var stops = 0
    private var continuation: AsyncStream<[Float]>.Continuation?

    func start() async throws -> AudioStream {
        starts += 1
        if failsToStart { throw TestError.noInput }
        let (stream, continuation) = AsyncStream.makeStream(of: [Float].self)
        self.continuation = continuation
        return AudioStream(sampleRate: 48_000, chunks: stream)
    }

    func stop() {
        stops += 1
        continuation?.finish()
        continuation = nil
    }

    /// Ends the stream without `stop()`: the audio was cut off.
    func cutOff() { continuation?.finish() }

    enum TestError: Error { case noInput }
}

/// Lets the main actor run other work until `condition` holds (or 2 s pass).
@MainActor
private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<200 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

/// The view model runs on the main actor, so its tests do too.
@MainActor
struct TunerViewModelTests {

    private let a2 = Note(midiNumber: 45)

    @Test("Readings reach the session, and its state shows through")
    func forwardsReadings() {
        let viewModel = TunerViewModel(source: UnusedAudioSource(),
                                       session: TunerSession(smoothing: 1, holdReadings: 5))

        for _ in 0..<5 {
            viewModel.handle(PitchReading(frequency: a2.frequency, note: a2, cents: 0))
        }

        #expect(viewModel.state == .hearing(note: a2, cents: 0))
        #expect(viewModel.isInTune)
        #expect(viewModel.tunedStrings == [1])
        #expect(viewModel.session.tunedStrings == [1])
    }

    @Test("Changing the tuning changes the session's, and starts over")
    func forwardsTuning() {
        let viewModel = TunerViewModel(source: UnusedAudioSource())
        viewModel.handle(PitchReading(frequency: a2.frequency, note: a2, cents: 10))

        viewModel.tuning = .dropD

        #expect(viewModel.session.tuning == .dropD)
        #expect(viewModel.state == .listening)
    }

    @Test("Starting over reaches the session")
    func forwardsStartOver() {
        let viewModel = TunerViewModel(source: UnusedAudioSource())
        viewModel.handle(PitchReading(frequency: a2.frequency, note: a2, cents: 10))

        viewModel.startOver()

        #expect(viewModel.state == .listening)
    }

    // MARK: Running the audio

    @Test("Audio that's cut off starts again, keeping the checks")
    func restartsWhenCutOff() async {
        let source = TestAudioSource()
        let viewModel = TunerViewModel(source: source, session: TunerSession(smoothing: 1),
                                       restartDelay: .zero)
        let run = Task { await viewModel.run() }
        await waitUntil { source.starts == 1 }
        for _ in 0..<5 { viewModel.handle(PitchReading(frequency: a2.frequency, note: a2, cents: 0)) }

        source.cutOff()
        await waitUntil { source.starts == 2 }

        #expect(source.starts == 2)
        #expect(source.stops == 1)
        #expect(viewModel.state == .listening)
        #expect(viewModel.tunedStrings == [1])
        run.cancel()
        await run.value
    }

    @Test("Cancelling stops the audio and doesn't restart it")
    func cancelStops() async {
        let source = TestAudioSource()
        let viewModel = TunerViewModel(source: source, restartDelay: .zero)
        let run = Task { await viewModel.run() }
        await waitUntil { source.starts == 1 }

        run.cancel()
        await run.value

        #expect(source.starts == 1)
        #expect(source.stops == 1)
    }

    @Test("A failed start shows the error and gives up until run again")
    func failedStart() async {
        let source = TestAudioSource()
        source.failsToStart = true
        let viewModel = TunerViewModel(source: source, restartDelay: .zero)

        await viewModel.run()

        #expect(source.starts == 1)
        guard case .failed(let message) = viewModel.state else {
            Issue.record("expected failed, got \(viewModel.state)")
            return
        }
        #expect(message.hasPrefix("Couldn't start the microphone"))

        // Back from the background, the view runs it again; this time it starts.
        source.failsToStart = false
        let run = Task { await viewModel.run() }
        await waitUntil { source.starts == 2 }
        #expect(viewModel.state == .listening)
        run.cancel()
        await run.value
    }
}

@MainActor
struct CentsTextTests {
    @Test func neverShowsMinusZero() {
        #expect(centsText(-0.3) == "0 cents")
        #expect(centsText(0.4) == "0 cents")
        #expect(centsText(11.6) == "+12 cents")
        #expect(centsText(-18.2) == "-18 cents")
    }
}
