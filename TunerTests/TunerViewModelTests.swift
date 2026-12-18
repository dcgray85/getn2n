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
}
