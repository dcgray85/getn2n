//
//  TunerSessionTests.swift
//  TunerTests
//
//  The tuner's logic, tested by handing it readings directly:
//  no audio, no microphone, no timing.
//

import Testing
@testable import Tuner

private let a2 = Note(midiNumber: 45)
private let e2 = Note(midiNumber: 40)

/// A reading of `note`, `cents` away from in tune.
private func reading(_ note: Note, cents: Double) -> PitchReading {
    PitchReading(frequency: note.frequency, note: note, cents: cents)
}

struct TunerSessionTests {

    private func makeSession() -> TunerSession {
        // Explicit values, so the expected numbers below are easy to check.
        TunerSession(smoothing: 0.3,
                       silenceWindows: 6,
                       inTuneCents: 2)
    }

    @Test("Starts idle")
    func startsIdle() {
        #expect(makeSession().state == .idle)
    }

    @Test("The first reading is shown as-is")
    func firstReading() {
        var session = makeSession()

        session.handle(reading(a2, cents: 10))

        #expect(session.state == .hearing(note: a2, cents: 10))
    }

    /// Smoothing moves 30% of the way toward each new value:
    /// 10 + 0.3 × (20 − 10) = 13.
    @Test("Later readings on the same note are smoothed")
    func smoothing() {
        var session = makeSession()

        session.handle(reading(a2, cents: 10))
        session.handle(reading(a2, cents: 20))

        guard case .hearing(let note, let cents) = session.state else {
            Issue.record("Expected .hearing, got \(session.state)")
            return
        }
        #expect(note == a2)
        #expect(abs(cents - 13) < 0.0001)
    }

    @Test("A different note starts fresh instead of blending")
    func noteChangeResetsSmoothing() {
        var session = makeSession()

        session.handle(reading(a2, cents: 10))
        session.handle(reading(e2, cents: -5))

        #expect(session.state == .hearing(note: e2, cents: -5))
    }

    @Test("A brief gap keeps showing the last note")
    func briefSilence() {
        var session = makeSession()
        session.handle(reading(a2, cents: 10))

        for _ in 0..<5 { session.handle(nil) }   // 5 quiet windows, under the limit of 6

        #expect(session.state == .hearing(note: a2, cents: 10))
    }

    @Test("Quiet windows before any note don't change what's shown")
    func quietBeforeFirstNote() {
        var session = makeSession()

        for _ in 0..<10 { session.handle(nil) }

        #expect(session.state == .idle)
    }

    @Test("Sustained silence after a note keeps that note on screen, faded")
    func sustainedSilenceFades() {
        var session = makeSession()
        session.handle(reading(a2, cents: 10))

        for _ in 0..<6 { session.handle(nil) }

        #expect(session.state == .faded(note: a2, cents: 10))
    }

    @Test("Long silence still shows the faded note, never 'Play a string' again")
    func longSilenceStaysFaded() {
        var session = makeSession()
        session.handle(reading(a2, cents: 10))

        for _ in 0..<100 { session.handle(nil) }

        #expect(session.state == .faded(note: a2, cents: 10))
    }

    @Test("A faded note keeps its in-tune status, so the screen doesn't change")
    func fadedKeepsInTune() {
        var inTune = makeSession()
        inTune.handle(reading(a2, cents: 0))
        for _ in 0..<6 { inTune.handle(nil) }

        var outOfTune = makeSession()
        outOfTune.handle(reading(a2, cents: 20))
        for _ in 0..<6 { outOfTune.handle(nil) }

        #expect(inTune.isInTune == true)
        #expect(outOfTune.isInTune == false)
    }

    @Test("After silence, the next note starts fresh instead of blending")
    func silenceResetsSmoothing() {
        var session = makeSession()
        session.handle(reading(a2, cents: 40))
        for _ in 0..<6 { session.handle(nil) }

        session.handle(reading(a2, cents: 0))

        #expect(session.state == .hearing(note: a2, cents: 0))
    }

    @Test("In tune within ±2 cents", arguments: [
        (0.0, true), (1.9, true), (-1.9, true), (2.5, false), (-10.0, false),
    ] as [(Double, Bool)])
    func inTune(_ cents: Double, _ expected: Bool) {
        var session = makeSession()

        session.handle(reading(a2, cents: cents))

        #expect(session.isInTune == expected)
    }

    @Test("Changing the tuning clears the old tuning's note")
    func tuningChangeClears() {
        var session = makeSession()
        session.handle(reading(a2, cents: 10))

        session.tuning = .dropD

        #expect(session.state == .listening)
    }

    @Test("Choosing the same tuning again changes nothing")
    func sameTuningKeepsNote() {
        var session = makeSession()
        session.handle(reading(a2, cents: 10))

        session.tuning = .standard

        #expect(session.state == .hearing(note: a2, cents: 10))
    }

    @Test("Before it starts, changing the tuning leaves it idle")
    func tuningChangeWhileIdle() {
        var session = makeSession()

        session.tuning = .openG

        #expect(session.state == .idle)
    }

    /// A reading analyzed just before the switch can arrive just after it.
    @Test("A late reading of a string the new tuning doesn't have is ignored")
    func staleReadingIgnored() {
        var session = makeSession()
        session.tuning = .dropD

        session.handle(reading(e2, cents: -200))   // standard's low E

        #expect(session.state == .idle)
    }

    @Test("Chromatic mode shows any note")
    func chromaticShowsAnyNote() {
        var session = makeSession()
        session.tuning = nil
        let cSharp4 = Note(midiNumber: 61)

        session.handle(reading(cSharp4, cents: 3))

        #expect(session.state == .hearing(note: cSharp4, cents: 3))
    }

    @Test("Not in tune when nothing is being heard")
    func notInTuneWhenSilent() {
        #expect(makeSession().isInTune == false)
    }
}

// MARK: - Checks per string, and "all strings in tune"

/// Standard tuning's strings, low to high: E2 A2 D3 G3 B3 E4.
private let standardStrings = Tuning.standard.strings

struct TunedStringsTests {

    /// No smoothing (each reading shown as-is), so the counts below are
    /// readings, not blends. Earn at ±2 held for 5 readings; lose past ±5.
    private func makeSession(tuning: Tuning? = .standard) -> TunerSession {
        TunerSession(tuning: tuning,
                       smoothing: 1,
                       silenceWindows: 6,
                       inTuneCents: 2,
                       outOfTuneCents: 5,
                       holdReadings: 5)
    }

    /// Hands the view model `count` readings of `note` at `cents`.
    private func play(_ session: inout TunerSession, _ note: Note, cents: Double, times count: Int) {
        for _ in 0..<count { session.handle(reading(note, cents: cents)) }
    }

    /// Holds every string in tune, low to high.
    private func tuneAll(_ session: inout TunerSession) {
        for string in standardStrings { play(&session, string, cents: 0, times: 5) }
    }

    @Test("Held in tune for 5 readings, a string earns its check")
    func earnsCheck() {
        var session = makeSession()

        play(&session, a2, cents: 1, times: 5)

        #expect(session.tunedStrings == [1])     // A is the second string
    }

    @Test("4 readings isn't long enough")
    func fourIsNotEnough() {
        var session = makeSession()

        play(&session, a2, cents: 0, times: 4)

        #expect(session.tunedStrings.isEmpty)
    }

    @Test("Sweeping through zero while turning the peg doesn't count")
    func sweepDoesNotCount() {
        var session = makeSession()

        play(&session, a2, cents: 0, times: 4)
        play(&session, a2, cents: 3, times: 1)     // run broken
        play(&session, a2, cents: 0, times: 4)

        #expect(session.tunedStrings.isEmpty)
    }

    @Test("Between 2 and 5 cents out, a string keeps its check")
    func closeKeepsCheck() {
        var session = makeSession()
        play(&session, a2, cents: 0, times: 5)

        play(&session, a2, cents: 4, times: 20)
        play(&session, a2, cents: -4.5, times: 20)

        #expect(session.tunedStrings == [1])
    }

    @Test("More than 5 cents out for 5 readings loses the check")
    func losesCheck() {
        var session = makeSession()
        play(&session, a2, cents: 0, times: 5)

        play(&session, a2, cents: -10, times: 4)
        #expect(session.tunedStrings == [1])      // not yet: a fresh pluck's sharpness passes

        play(&session, a2, cents: -10, times: 1)
        #expect(session.tunedStrings.isEmpty)
    }

    @Test("Silence breaks a run, and faded readings don't count")
    func silenceBreaksRun() {
        var session = makeSession()
        play(&session, a2, cents: 0, times: 4)

        for _ in 0..<10 { session.handle(nil) }   // fades the note
        play(&session, a2, cents: 0, times: 1)

        #expect(session.tunedStrings.isEmpty)
    }

    @Test("Switching strings starts a new run")
    func otherStringBreaksRun() {
        var session = makeSession()

        play(&session, a2, cents: 0, times: 3)
        play(&session, e2, cents: 0, times: 3)
        play(&session, a2, cents: 0, times: 2)

        #expect(session.tunedStrings.isEmpty)
    }

    @Test("Every string checked: all in tune, celebrated exactly once")
    func allInTuneCelebratesOnce() {
        var session = makeSession()

        for string in standardStrings.dropLast() { play(&session, string, cents: 0, times: 5) }
        #expect(session.allInTune == false)
        #expect(session.celebrations == 0)

        play(&session, standardStrings.last!, cents: 0, times: 5)
        #expect(session.allInTune == true)
        #expect(session.celebrations == 1)

        play(&session, a2, cents: 0, times: 20)    // still in tune: no repeat
        #expect(session.celebrations == 1)
    }

    @Test("Losing a string and fixing it celebrates again")
    func celebratesAgain() {
        var session = makeSession()
        tuneAll(&session)

        play(&session, a2, cents: 15, times: 5)
        #expect(session.allInTune == false)

        play(&session, a2, cents: 0, times: 5)
        #expect(session.allInTune == true)
        #expect(session.celebrations == 2)
    }

    @Test("Changing the tuning clears every check")
    func tuningChangeClearsChecks() {
        var session = makeSession()
        tuneAll(&session)

        session.tuning = .dropD

        #expect(session.tunedStrings.isEmpty)
        #expect(session.allInTune == false)
    }

    @Test("Starting over clears every check and the note, and keeps the tuning")
    func startOverClears() {
        var session = makeSession()
        tuneAll(&session)

        session.startOver()

        #expect(session.tunedStrings.isEmpty)
        #expect(session.allInTune == false)
        #expect(session.state == .listening)
        #expect(session.tuning == .standard)
        #expect(session.celebrations == 1)        // clearing isn't a celebration
    }

    @Test("After starting over, a string needs the full hold again")
    func startOverResetsRun() {
        var session = makeSession()
        play(&session, a2, cents: 0, times: 4)

        session.startOver()
        play(&session, a2, cents: 0, times: 1)

        #expect(session.tunedStrings.isEmpty)
    }

    @Test("Before it starts, starting over leaves it idle")
    func startOverWhileIdle() {
        var session = makeSession()

        session.startOver()

        #expect(session.state == .idle)
    }

    @Test("Chromatic mode never tracks checks")
    func chromaticHasNoChecks() {
        var session = makeSession(tuning: nil)

        play(&session, a2, cents: 0, times: 20)

        #expect(session.tunedStrings.isEmpty)
        #expect(session.allInTune == false)
        #expect(session.celebrations == 0)
    }

    /// The default 0.3 smoothing: the check is judged on the value the
    /// needle shows, so a string tuned up from 30 cents flat earns its check
    /// only once the needle has settled, not on the first in-tune reading.
    @Test("Checks are judged on the smoothed value the needle shows")
    func usesSmoothedCents() {
        var session = TunerSession(holdReadings: 5)
        session.handle(reading(a2, cents: -30))

        play(&session, a2, cents: 0, times: 5)    // needle: -21, -14.7, -10.3, -7.2, -5.0

        #expect(session.tunedStrings.isEmpty)
    }
}
