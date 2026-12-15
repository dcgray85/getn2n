//
//  Tuning.swift
//  Tuner
//

import Foundation

/// A set of strings to tune to. In string mode, every reading is matched to
/// the nearest string, however far out of tune it is.
nonisolated struct Tuning: Sendable {
    let name: String
    let strings: [Note]

    /// E2 A2 D3 G3 B3 E4, low to high.
    static let standard = Tuning(name: "Standard",
                                 strings: [40, 45, 50, 55, 59, 64].map(Note.init(midiNumber:)))

    /// D2 A2 D3 G3 B3 E4: standard with the low E dropped a whole step to D.
    static let dropD = Tuning(name: "Drop D",
                              strings: [38, 45, 50, 55, 59, 64].map(Note.init(midiNumber:)))

    /// Every built-in tuning, e.g. for a picker.
    static let all: [Tuning] = [standard, dropD]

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
