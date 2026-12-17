//
//  Tuning.swift
//  Tuner
//

import Foundation

/// A set of strings to tune to. In string mode, every reading is matched to
/// the nearest string, however far out of tune it is.
nonisolated struct Tuning: Hashable, Identifiable, Sendable {
    let name: String
    let strings: [Note]

    /// How guitarists spell this tuning's notes: half step down is
    /// "Eb Ab Db Gb Bb Eb", never "D# G# C# F# A# D#". Sharps unless said.
    var accidentals: Note.Accidentals = .sharps

    /// `note`'s name as this tuning spells it.
    func name(of note: Note) -> String {
        note.name(accidentals)
    }

    /// Names are unique among the built-in tunings, and are what gets saved.
    var id: String { name }

    /// E2 A2 D3 G3 B3 E4, low to high.
    static let standard = Tuning(name: "Standard",
                                 strings: [40, 45, 50, 55, 59, 64].map(Note.init(midiNumber:)))

    /// D2 A2 D3 G3 B3 E4: standard with the low E dropped a whole step to D.
    static let dropD = Tuning(name: "Drop D",
                              strings: [38, 45, 50, 55, 59, 64].map(Note.init(midiNumber:)))

    /// Eb2 Ab2 Db3 Gb3 Bb3 Eb4: every string a half step below standard.
    static let halfStepDown = Tuning(name: "Half Step Down",
                                     strings: [39, 44, 49, 54, 58, 63].map(Note.init(midiNumber:)),
                                     accidentals: .flats)

    /// D2 G2 C3 F3 A3 D4: every string a whole step below standard.
    static let wholeStepDown = Tuning(name: "Whole Step Down",
                                      strings: [38, 43, 48, 53, 57, 62].map(Note.init(midiNumber:)))

    /// D2 A2 D3 G3 A3 D4.
    static let dadgad = Tuning(name: "DADGAD",
                               strings: [38, 45, 50, 55, 57, 62].map(Note.init(midiNumber:)))

    /// D2 A2 D3 F#3 A3 D4: a D major chord when strummed open. Sharps, as in
    /// the key of D (likewise Open E's G#, as in the key of E).
    static let openD = Tuning(name: "Open D",
                              strings: [38, 45, 50, 54, 57, 62].map(Note.init(midiNumber:)))

    /// D2 G2 D3 G3 B3 D4: a G major chord when strummed open.
    static let openG = Tuning(name: "Open G",
                              strings: [38, 43, 50, 55, 59, 62].map(Note.init(midiNumber:)))

    /// E2 B2 E3 G#3 B3 E4: an E major chord when strummed open.
    static let openE = Tuning(name: "Open E",
                              strings: [40, 47, 52, 56, 59, 64].map(Note.init(midiNumber:)))

    /// Every built-in tuning, in the order a picker shows them.
    static let all: [Tuning] = [
        standard, dropD, halfStepDown, wholeStepDown, dadgad, openD, openG, openE,
    ]

    /// The built-in tuning with this name, e.g. one saved earlier.
    static func named(_ name: String) -> Tuning? {
        all.first { $0.name == name }
    }

    /// The string closest to `frequency`, and how far off it is in cents.
    ///
    /// Distance is compared in cents, not Hz: low strings are much closer
    /// together in Hz than high ones, so "nearest in Hz" would be unfair.
    ///
    /// Between two strings the nearest is never more than half their gap
    /// away (250 cents for 500-cent gaps), so `maxCents` only matters above
    /// the highest string and below the lowest: pitches there are something
    /// else (a voice, a crying baby), not a string being tuned.
    ///
    /// - Returns: `nil` for silence or invalid input (zero, negative, NaN,
    ///   infinite), or when no string is within `maxCents`.
    func nearestString(to frequency: Double,
                       within maxCents: Double = 300) -> (note: Note, cents: Double)? {
        guard frequency > 0, frequency.isFinite else { return nil }
        return strings
            .map { string in (note: string, cents: 1200 * log2(frequency / string.frequency)) }
            .min { abs($0.cents) < abs($1.cents) }
            .flatMap { abs($0.cents) <= maxCents ? $0 : nil }
    }
}
