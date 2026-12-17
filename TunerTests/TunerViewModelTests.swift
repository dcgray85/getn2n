//
//  TunerViewModelTests.swift
//  TunerTests
//
//  The view model's logic, tested by handing it readings directly:
//  no audio, no microphone, no timing.
//

import Testing
@testable import Tuner

/// The view model needs an AudioSource, but these tests never start it.
private struct UnusedAudioSource: AudioSource {
    func start() async throws -> AudioStream { throw CancellationError() }
    func stop() {}
}

private let a2 = Note(midiNumber: 45)
private let e2 = Note(midiNumber: 40)

/// A reading of `note`, `cents` away from in tune.
private func reading(_ note: Note, cents: Double) -> PitchReading {
    PitchReading(frequency: note.frequency, note: note, cents: cents)
}

/// The view model runs on the main actor, so its tests do too.
@MainActor
struct TunerViewModelTests {

    private func makeViewModel() -> TunerViewModel {
        // Explicit values, so the expected numbers below are easy to check.
        TunerViewModel(source: UnusedAudioSource(),
                       smoothing: 0.3,
                       silenceWindows: 6,
                       inTuneCents: 2)
    }

    @Test("Starts idle")
    func startsIdle() {
        #expect(makeViewModel().state == .idle)
    }

    @Test("The first reading is shown as-is")
    func firstReading() {
        let viewModel = makeViewModel()

        viewModel.handle(reading(a2, cents: 10))

        #expect(viewModel.state == .hearing(note: a2, cents: 10))
    }

    /// Smoothing moves 30% of the way toward each new value:
    /// 10 + 0.3 × (20 − 10) = 13.
    @Test("Later readings on the same note are smoothed")
    func smoothing() {
        let viewModel = makeViewModel()

        viewModel.handle(reading(a2, cents: 10))
        viewModel.handle(reading(a2, cents: 20))

        guard case .hearing(let note, let cents) = viewModel.state else {
            Issue.record("Expected .hearing, got \(viewModel.state)")
            return
        }
        #expect(note == a2)
        #expect(abs(cents - 13) < 0.0001)
    }

    @Test("A different note starts fresh instead of blending")
    func noteChangeResetsSmoothing() {
        let viewModel = makeViewModel()

        viewModel.handle(reading(a2, cents: 10))
        viewModel.handle(reading(e2, cents: -5))

        #expect(viewModel.state == .hearing(note: e2, cents: -5))
    }

    @Test("A brief gap keeps showing the last note")
    func briefSilence() {
        let viewModel = makeViewModel()
        viewModel.handle(reading(a2, cents: 10))

        for _ in 0..<5 { viewModel.handle(nil) }   // 5 quiet windows, under the limit of 6

        #expect(viewModel.state == .hearing(note: a2, cents: 10))
    }

    @Test("Quiet windows before any note don't change what's shown")
    func quietBeforeFirstNote() {
        let viewModel = makeViewModel()

        for _ in 0..<10 { viewModel.handle(nil) }

        #expect(viewModel.state == .idle)
    }

    @Test("Sustained silence after a note keeps that note on screen, faded")
    func sustainedSilenceFades() {
        let viewModel = makeViewModel()
        viewModel.handle(reading(a2, cents: 10))

        for _ in 0..<6 { viewModel.handle(nil) }

        #expect(viewModel.state == .faded(note: a2, cents: 10))
    }

    @Test("Long silence still shows the faded note, never 'Play a string' again")
    func longSilenceStaysFaded() {
        let viewModel = makeViewModel()
        viewModel.handle(reading(a2, cents: 10))

        for _ in 0..<100 { viewModel.handle(nil) }

        #expect(viewModel.state == .faded(note: a2, cents: 10))
    }

    @Test("A faded note keeps its in-tune status, so the screen doesn't change")
    func fadedKeepsInTune() {
        let inTune = makeViewModel()
        inTune.handle(reading(a2, cents: 0))
        for _ in 0..<6 { inTune.handle(nil) }

        let outOfTune = makeViewModel()
        outOfTune.handle(reading(a2, cents: 20))
        for _ in 0..<6 { outOfTune.handle(nil) }

        #expect(inTune.isInTune == true)
        #expect(outOfTune.isInTune == false)
    }

    @Test("After silence, the next note starts fresh instead of blending")
    func silenceResetsSmoothing() {
        let viewModel = makeViewModel()
        viewModel.handle(reading(a2, cents: 40))
        for _ in 0..<6 { viewModel.handle(nil) }

        viewModel.handle(reading(a2, cents: 0))

        #expect(viewModel.state == .hearing(note: a2, cents: 0))
    }

    @Test("In tune within ±2 cents", arguments: [
        (0.0, true), (1.9, true), (-1.9, true), (2.5, false), (-10.0, false),
    ] as [(Double, Bool)])
    func inTune(_ cents: Double, _ expected: Bool) {
        let viewModel = makeViewModel()

        viewModel.handle(reading(a2, cents: cents))

        #expect(viewModel.isInTune == expected)
    }

    @Test("Changing the tuning clears the old tuning's note")
    func tuningChangeClears() {
        let viewModel = makeViewModel()
        viewModel.handle(reading(a2, cents: 10))

        viewModel.tuning = .dropD

        #expect(viewModel.state == .listening)
    }

    @Test("Choosing the same tuning again changes nothing")
    func sameTuningKeepsNote() {
        let viewModel = makeViewModel()
        viewModel.handle(reading(a2, cents: 10))

        viewModel.tuning = .standard

        #expect(viewModel.state == .hearing(note: a2, cents: 10))
    }

    @Test("Before it starts, changing the tuning leaves it idle")
    func tuningChangeWhileIdle() {
        let viewModel = makeViewModel()

        viewModel.tuning = .openG

        #expect(viewModel.state == .idle)
    }

    /// A reading analyzed just before the switch can arrive just after it.
    @Test("A late reading of a string the new tuning doesn't have is ignored")
    func staleReadingIgnored() {
        let viewModel = makeViewModel()
        viewModel.tuning = .dropD

        viewModel.handle(reading(e2, cents: -200))   // standard's low E

        #expect(viewModel.state == .idle)
    }

    @Test("Chromatic mode shows any note")
    func chromaticShowsAnyNote() {
        let viewModel = makeViewModel()
        viewModel.tuning = nil
        let cSharp4 = Note(midiNumber: 61)

        viewModel.handle(reading(cSharp4, cents: 3))

        #expect(viewModel.state == .hearing(note: cSharp4, cents: 3))
    }

    @Test("Not in tune when nothing is being heard")
    func notInTuneWhenSilent() {
        #expect(makeViewModel().isInTune == false)
    }
}
