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

// MARK: - Checks per string, and "all strings in tune"

/// Standard tuning's strings, low to high: E2 A2 D3 G3 B3 E4.
private let standardStrings = Tuning.standard.strings

@MainActor
struct TunedStringsTests {

    /// No smoothing (each reading shown as-is), so the counts below are
    /// readings, not blends. Earn at ±2 held for 5 readings; lose past ±5.
    private func makeViewModel(tuning: Tuning? = .standard) -> TunerViewModel {
        TunerViewModel(source: UnusedAudioSource(),
                       tuning: tuning,
                       smoothing: 1,
                       silenceWindows: 6,
                       inTuneCents: 2,
                       outOfTuneCents: 5,
                       holdReadings: 5)
    }

    /// Hands the view model `count` readings of `note` at `cents`.
    private func play(_ viewModel: TunerViewModel, _ note: Note, cents: Double, times count: Int) {
        for _ in 0..<count { viewModel.handle(reading(note, cents: cents)) }
    }

    /// Holds every string in tune, low to high.
    private func tuneAll(_ viewModel: TunerViewModel) {
        for string in standardStrings { play(viewModel, string, cents: 0, times: 5) }
    }

    @Test("Held in tune for 5 readings, a string earns its check")
    func earnsCheck() {
        let viewModel = makeViewModel()

        play(viewModel, a2, cents: 1, times: 5)

        #expect(viewModel.tunedStrings == [1])     // A is the second string
    }

    @Test("4 readings isn't long enough")
    func fourIsNotEnough() {
        let viewModel = makeViewModel()

        play(viewModel, a2, cents: 0, times: 4)

        #expect(viewModel.tunedStrings.isEmpty)
    }

    @Test("Sweeping through zero while turning the peg doesn't count")
    func sweepDoesNotCount() {
        let viewModel = makeViewModel()

        play(viewModel, a2, cents: 0, times: 4)
        play(viewModel, a2, cents: 3, times: 1)     // run broken
        play(viewModel, a2, cents: 0, times: 4)

        #expect(viewModel.tunedStrings.isEmpty)
    }

    @Test("Between 2 and 5 cents out, a string keeps its check")
    func closeKeepsCheck() {
        let viewModel = makeViewModel()
        play(viewModel, a2, cents: 0, times: 5)

        play(viewModel, a2, cents: 4, times: 20)
        play(viewModel, a2, cents: -4.5, times: 20)

        #expect(viewModel.tunedStrings == [1])
    }

    @Test("More than 5 cents out for 5 readings loses the check")
    func losesCheck() {
        let viewModel = makeViewModel()
        play(viewModel, a2, cents: 0, times: 5)

        play(viewModel, a2, cents: -10, times: 4)
        #expect(viewModel.tunedStrings == [1])      // not yet: a fresh pluck's sharpness passes

        play(viewModel, a2, cents: -10, times: 1)
        #expect(viewModel.tunedStrings.isEmpty)
    }

    @Test("Silence breaks a run, and faded readings don't count")
    func silenceBreaksRun() {
        let viewModel = makeViewModel()
        play(viewModel, a2, cents: 0, times: 4)

        for _ in 0..<10 { viewModel.handle(nil) }   // fades the note
        play(viewModel, a2, cents: 0, times: 1)

        #expect(viewModel.tunedStrings.isEmpty)
    }

    @Test("Switching strings starts a new run")
    func otherStringBreaksRun() {
        let viewModel = makeViewModel()

        play(viewModel, a2, cents: 0, times: 3)
        play(viewModel, e2, cents: 0, times: 3)
        play(viewModel, a2, cents: 0, times: 2)

        #expect(viewModel.tunedStrings.isEmpty)
    }

    @Test("Every string checked: all in tune, celebrated exactly once")
    func allInTuneCelebratesOnce() {
        let viewModel = makeViewModel()

        for string in standardStrings.dropLast() { play(viewModel, string, cents: 0, times: 5) }
        #expect(viewModel.allInTune == false)
        #expect(viewModel.celebrations == 0)

        play(viewModel, standardStrings.last!, cents: 0, times: 5)
        #expect(viewModel.allInTune == true)
        #expect(viewModel.celebrations == 1)

        play(viewModel, a2, cents: 0, times: 20)    // still in tune: no repeat
        #expect(viewModel.celebrations == 1)
    }

    @Test("Losing a string and fixing it celebrates again")
    func celebratesAgain() {
        let viewModel = makeViewModel()
        tuneAll(viewModel)

        play(viewModel, a2, cents: 15, times: 5)
        #expect(viewModel.allInTune == false)

        play(viewModel, a2, cents: 0, times: 5)
        #expect(viewModel.allInTune == true)
        #expect(viewModel.celebrations == 2)
    }

    @Test("Changing the tuning clears every check")
    func tuningChangeClearsChecks() {
        let viewModel = makeViewModel()
        tuneAll(viewModel)

        viewModel.tuning = .dropD

        #expect(viewModel.tunedStrings.isEmpty)
        #expect(viewModel.allInTune == false)
    }

    @Test("Starting over clears every check and the note, and keeps the tuning")
    func startOverClears() {
        let viewModel = makeViewModel()
        tuneAll(viewModel)

        viewModel.startOver()

        #expect(viewModel.tunedStrings.isEmpty)
        #expect(viewModel.allInTune == false)
        #expect(viewModel.state == .listening)
        #expect(viewModel.tuning == .standard)
        #expect(viewModel.celebrations == 1)        // clearing isn't a celebration
    }

    @Test("After starting over, a string needs the full hold again")
    func startOverResetsRun() {
        let viewModel = makeViewModel()
        play(viewModel, a2, cents: 0, times: 4)

        viewModel.startOver()
        play(viewModel, a2, cents: 0, times: 1)

        #expect(viewModel.tunedStrings.isEmpty)
    }

    @Test("Before it starts, starting over leaves it idle")
    func startOverWhileIdle() {
        let viewModel = makeViewModel()

        viewModel.startOver()

        #expect(viewModel.state == .idle)
    }

    @Test("Chromatic mode never tracks checks")
    func chromaticHasNoChecks() {
        let viewModel = makeViewModel(tuning: nil)

        play(viewModel, a2, cents: 0, times: 20)

        #expect(viewModel.tunedStrings.isEmpty)
        #expect(viewModel.allInTune == false)
        #expect(viewModel.celebrations == 0)
    }

    /// The default 0.3 smoothing: the check is judged on the value the
    /// needle shows, so a string tuned up from 30 cents flat earns its check
    /// only once the needle has settled, not on the first in-tune reading.
    @Test("Checks are judged on the smoothed value the needle shows")
    func usesSmoothedCents() {
        let viewModel = TunerViewModel(source: UnusedAudioSource(), holdReadings: 5)
        viewModel.handle(reading(a2, cents: -30))

        play(viewModel, a2, cents: 0, times: 5)    // needle: -21, -14.7, -10.3, -7.2, -5.0

        #expect(viewModel.tunedStrings.isEmpty)
    }
}
