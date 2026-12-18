//
//  TunerSession.swift
//  Tuner
//
//  The tuner's logic, free of any UI framework or audio: readings in, what
//  to show out. Shared by the iOS view model and, later, the Android app.
//

import Foundation

/// What the tuner shows, from one reading to the next: the note and its
/// smoothed cents, fading after silence, and a check on each string that has
/// been held in tune, with a celebration when they all have.
///
/// A value type with no clock: feed it readings with `handle(_:)`, about ten
/// a second, and read its properties.
nonisolated struct TunerSession: Sendable {

    nonisolated enum State: Equatable, Sendable {
        case idle               // not started yet
        case listening          // running, nothing heard
        case hearing(note: Note, cents: Double)  // showing a note
        case faded(note: Note, cents: Double)    // last note heard; string is now silent
        case failed(String)     // couldn't start audio
    }

    private(set) var state: State = .idle

    /// True when the displayed note is within `inTuneCents` of perfect.
    var isInTune: Bool {
        switch state {
        case .hearing(_, let cents), .faded(_, let cents):
            abs(cents) <= inTuneCents
        default:
            false
        }
    }

    /// Strings to match readings to; nil is chromatic mode (nearest note).
    /// What's shown belonged to the old tuning, so changing it starts over.
    var tuning: Tuning? {
        didSet {
            guard tuning != oldValue else { return }
            startOver()             // checks and note were for the old tuning's strings
        }
    }

    /// Positions in `tuning.strings` that have been held in tune: each one
    /// gets a check mark. Cleared when the tuning changes; never saved,
    /// since strings drift between sessions.
    private(set) var tunedStrings: Set<Int> = []

    /// Every string of the tuning has its check. Off in chromatic mode.
    var allInTune: Bool {
        guard let tuning, !tuning.strings.isEmpty else { return false }
        return tunedStrings.count == tuning.strings.count
    }

    /// Goes up by one each time `allInTune` becomes true: the UI's cue to
    /// celebrate, once per achievement.
    private(set) var celebrations = 0

    private var isFailed: Bool {
        if case .failed = state { true } else { false }
    }

    private let smoothing: Double
    private let silenceWindows: Int
    private let inTuneCents: Double
    private let outOfTuneCents: Double
    private let holdReadings: Int

    /// How many quiet windows in a row we've seen.
    private var quietCount = 0

    /// The string being heard (its position) and how many readings in a row
    /// it has been in tune, or clearly out of tune.
    private var runString: Int?
    private var inTuneRun = 0
    private var outOfTuneRun = 0

    /// - Parameters:
    ///   - tuning: Strings to match readings to (guitar mode).
    ///     Pass nil for chromatic mode (nearest note).
    ///   - smoothing: How far each reading moves the shown cents toward
    ///     itself, for the same note: 0.3 is 30% of the way.
    ///   - silenceWindows: Quiet readings in a row before the display fades.
    ///     At ~10 readings a second, 20 is ~2 s: long enough to keep turning
    ///     the peg after the string goes quiet, without dimming mid-tune.
    ///   - inTuneCents: Within this, a note is in tune.
    ///   - outOfTuneCents: How far out a string must be to lose its check.
    ///     Wider than `inTuneCents`, so a string sitting at the edge doesn't
    ///     flicker, and a fresh pluck's few cents of sharpness don't count.
    ///   - holdReadings: Readings in a row needed to earn or lose a check.
    ///     5 is ~0.5 s: a needle sweeping through zero doesn't count.
    init(tuning: Tuning? = .standard,
         smoothing: Double = 0.3,
         silenceWindows: Int = 20,
         inTuneCents: Double = 2,
         outOfTuneCents: Double = 5,
         holdReadings: Int = 5
    ) {
        self.tuning = tuning
        self.smoothing = smoothing
        self.silenceWindows = silenceWindows
        self.inTuneCents = inTuneCents
        self.outOfTuneCents = outOfTuneCents
        self.holdReadings = holdReadings
    }

    /// The audio has started: nothing heard yet.
    mutating func begin() {
        state = .listening
    }

    /// The audio couldn't start.
    mutating func fail(_ message: String) {
        state = .failed(message)
    }

    /// Updates the state for one reading, or nil for a quiet window.
    mutating func handle(_ reading: PitchReading?) {
        // A reading analyzed just before a tuning change can still arrive
        // after it. Its string isn't in the new tuning, so don't show it.
        if let reading, let tuning, !tuning.strings.contains(reading.note) {
            return
        }
        guard let reading else {
            resetRun()              // a gap breaks a run; faded readings don't count
            quietCount += 1
            if quietCount >= silenceWindows,
                case .hearing(let note, let cents) = state {
                state = .faded(note: note, cents: cents)
            }
            return
        }
        quietCount = 0

        // Same note as on screen: blend toward the new value.
        // New note, or coming out of silence: show it as-is
        if case .hearing(let note, let cents) = state, note == reading.note {
            let smoothed = cents + smoothing * (reading.cents - cents)
            state = .hearing(note: note, cents: smoothed)
        } else {
            state = .hearing(note: reading.note, cents: reading.cents)
        }

        if case .hearing(let note, let cents) = state {
            track(note, cents: cents)
        }
    }

    /// Clears every check and the note on screen, keeping the tuning. For a
    /// fresh start: a new tuning, or coming back to the app after a while,
    /// when the strings may have drifted. Doesn't celebrate.
    mutating func startOver() {
        quietCount = 0
        tunedStrings = []
        resetRun()
        if state != .idle, !isFailed { state = .listening }
    }

    /// Earns or loses the heard string's check. Judged on the smoothed
    /// cents, the same value the needle shows.
    private mutating func track(_ note: Note, cents: Double) {
        // By position. Six-string tunings never repeat a note; a 12-string's
        // unison pairs will need checks per pair.
        guard let index = tuning?.strings.firstIndex(of: note) else { return }
        if index != runString {
            resetRun()
            runString = index
        }

        if abs(cents) <= inTuneCents {
            inTuneRun += 1
            outOfTuneRun = 0
        } else if abs(cents) > outOfTuneCents {
            outOfTuneRun += 1
            inTuneRun = 0
        } else {
            // Close, but not in tune: neither earns nor loses the check.
            inTuneRun = 0
            outOfTuneRun = 0
        }

        let wasAllInTune = allInTune
        if inTuneRun >= holdReadings {
            tunedStrings.insert(index)
        } else if outOfTuneRun >= holdReadings {
            tunedStrings.remove(index)
        }
        if allInTune, !wasAllInTune {
            celebrations += 1
        }
    }

    private mutating func resetRun() {
        runString = nil
        inTuneRun = 0
        outOfTuneRun = 0
    }
}
