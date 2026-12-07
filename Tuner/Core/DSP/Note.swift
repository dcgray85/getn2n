//
//  Note.swift
//  Tuner
//
//  Created by Daniel Gray on 12/1/26.
//

import Foundation

nonisolated
struct Note: Hashable, Sendable {
    
    let midiNumber: Int
    
    // "A" - from midiNumber % 12
    var name: String {
        Self.names[((midiNumber % 12) + 12) % 12]
    }
    
    // 2 - from midiNumber / 12 - 1
    var octave: Int {
        Int((Double(midiNumber) / 12).rounded(.down)) - 1
    }
    
    // 110.0 - from the 440 formula
    var frequency: Double {
        440 * pow(2, Double(midiNumber - 69) / 12)
    }
    
    private static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    
    init(midiNumber: Int) {
        self.midiNumber = midiNumber
    }
}

nonisolated
extension Note {
    /// Nearest chromatic note to `frequency`, plus how far off it is in cents.
    ///
    /// Returns `nil` when there is no pitch to name: zero (silence), negative,
    /// NaN or infinite input. Any of those would make `log2` produce a
    /// non-finite value, and converting that to `Int` traps at runtime.
    static func nearest(to frequency: Double) -> (note: Note, cents: Double)? {
        guard frequency > 0, frequency.isFinite else { return nil }

        // Fractional MIDI number, where A4 = 69 = 440 Hz.
        let exactMidi = 69 + 12 * log2(frequency / 440)
        let midi = Int(exactMidi.rounded())
        let cents = (exactMidi - Double(midi)) * 100

        let note = Note(midiNumber: midi)
        return (note, cents)
    }
}
