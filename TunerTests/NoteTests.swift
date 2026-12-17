//
//  NoteTests.swift
//  TunerTests
//

import Foundation
import Testing
@testable import Tuner

// MARK: - Reference values

/// Known pitches in standard (equal-tempered) tuning, A4 = 440 Hz.
/// Values other than A4 are the published frequencies rounded to 4 decimals,
/// so they're an independent check on Note's 440 × 2^(n/12) formula.
private enum Pitch {
    static let a4      = 440.0      // concert A
    static let a2      = a4 / 4     // two octaves below A4 = 110 Hz (guitar A string)
    static let gSharp2 = 103.8262   // one semitone below A2
}

/// MIDI note numbers: A4 = 69, each semitone +1, each octave +12.
private enum Midi {
    static let a4      = 69
    static let a2      = a4 - 24    // two octaves down
    static let gSharp2 = a2 - 1     // one semitone down
}

/// Comparison tolerances.
private enum Tolerance {
    static let hz = 0.001           // published values are rounded to 4 decimals
    static let cents = 0.01
}

/// Cents from `reference` to `frequency`, straight from the definition
/// (1200 × log2 of the frequency ratio). This deliberately takes a different
/// path than `Note.nearest(to:)`, which goes through a fractional MIDI number,
/// so the tests cross-check the implementation instead of copying it.
private func expectedCents(_ frequency: Double, from reference: Double) -> Double {
    1200 * log2(frequency / reference)
}

/// The frequency that is `cents` away from `reference`.
private func frequency(_ reference: Double, offsetBy cents: Double) -> Double {
    reference * pow(2, cents / 1200)
}

// MARK: - Test cases

/// One row of the "what should this MIDI number be?" table.
struct NoteCase: Sendable, CustomTestStringConvertible {
    let midi: Int
    let name: String
    let octave: Int
    let hz: Double

    var testDescription: String { "\(name)\(octave) (MIDI \(midi))" }
}

/// Standard guitar tuning, low to high.
private let guitarStrings: [NoteCase] = [
    NoteCase(midi: 40, name: "E", octave: 2, hz:  82.4069),
    NoteCase(midi: 45, name: "A", octave: 2, hz: 110.0000),
    NoteCase(midi: 50, name: "D", octave: 3, hz: 146.8324),
    NoteCase(midi: 55, name: "G", octave: 3, hz: 195.9977),
    NoteCase(midi: 59, name: "B", octave: 3, hz: 246.9417),
    NoteCase(midi: 64, name: "E", octave: 4, hz: 329.6276),
]

/// Concert A, the tuning reference.
private let concertA = NoteCase(midi: 69, name: "A", octave: 4, hz: 440.0000)

/// Notes that exercise the tricky parts of the name/octave math.
private let edgeCaseNotes: [NoteCase] = [
    NoteCase(midi: 60,  name: "C",  octave: 4,  hz: 261.6256),   // middle C: octave number changes at C, not A
    NoteCase(midi: 61,  name: "C#", octave: 4,  hz: 277.1826),   // a sharp
    NoteCase(midi: 44,  name: "G#", octave: 2,  hz: 103.8262),   // a sharp in a low octave
    concertA,
    NoteCase(midi: 0,   name: "C",  octave: -1, hz:   8.1758),   // bottom of the MIDI range
    NoteCase(midi: 127, name: "G",  octave: 9,  hz: 12543.8540), // top of the MIDI range
    NoteCase(midi: -1,  name: "B",  octave: -2, hz:   7.7169),   // below MIDI 0: floor-mod and floor-divide
]

/// How far out of tune a string might be, in cents.
/// ±49 sits just inside the ±50 boundary where the reading flips to the next semitone.
private let tuningOffsets: [Double] = [-49, -40, -20, -5, 5, 20, 40, 49]

// MARK: - Note properties

struct NoteTests {

    @Test("Name, octave and frequency are derived from the MIDI number",
          arguments: guitarStrings + edgeCaseNotes)
    func properties(_ expected: NoteCase) {
        let note = Note(midiNumber: expected.midi)

        #expect(note.name == expected.name)
        #expect(note.octave == expected.octave)
        #expect(abs(note.frequency - expected.hz) < Tolerance.hz)
    }

    @Test("Notes with the same MIDI number are equal and hash the same")
    func equality() throws {
        let a = Note(midiNumber: Midi.a4)
        let b = try #require(Note.nearest(to: Pitch.a4)).note

        #expect(a == b)
        #expect(Set([a, b]).count == 1)
    }
}

// MARK: - Nearest note

struct NearestNoteTests {

    @Test("An in-tune note reads itself with zero cents",
          arguments: guitarStrings + [concertA])
    func inTune(_ string: NoteCase) throws {
        let result = try #require(Note.nearest(to: string.hz))

        #expect(result.note.midiNumber == string.midi)
        #expect(abs(result.cents) < Tolerance.cents)
    }

    /// Two argument lists run every combination: 6 strings × 8 offsets = 48 cases.
    @Test("An out-of-tune string still reads its own note, with the right cents",
          arguments: guitarStrings, tuningOffsets)
    func outOfTune(_ string: NoteCase, _ offset: Double) throws {
        let played = frequency(string.hz, offsetBy: offset)
        let result = try #require(Note.nearest(to: played))

        #expect(result.note.midiNumber == string.midi)
        #expect(result.cents.sign == offset.sign)   // sharp is +, flat is −
        #expect(abs(result.cents - offset) < Tolerance.cents)
    }

    @Test("No note for silence or invalid input",
          arguments: [0, -110, .nan, .infinity] as [Double])
    func noPitch(_ frequency: Double) {
        #expect(Note.nearest(to: frequency) == nil)
    }

    @Test("More than 50 cents flat snaps to the semitone below")
    func pastHalfway() throws {
        let played = 106.0                         // ~64 cents below A2
        let result = try #require(Note.nearest(to: played))

        #expect(result.note.midiNumber == Midi.gSharp2)
        #expect(result.note.name == "G#")
        #expect(result.cents > 0)                  // now *sharp* of G#2
        #expect(abs(result.cents - expectedCents(played, from: Pitch.gSharp2)) < Tolerance.cents)
    }

    @Test("Octaves apart reads the same note name, different octave")
    func octaves() throws {
        let low  = try #require(Note.nearest(to: Pitch.a2)).note
        let high = try #require(Note.nearest(to: Pitch.a4)).note

        #expect(low.name == high.name)
        #expect(high.octave - low.octave == 2)
        #expect(high.midiNumber - low.midiNumber == 24)
    }

    @Test("Black keys can be spelled with flats; white keys are the same either way",
          arguments: [
              (61, "C#", "Db"), (63, "D#", "Eb"), (66, "F#", "Gb"), (68, "G#", "Ab"), (70, "A#", "Bb"),
              (60, "C", "C"), (64, "E", "E"), (-1, "B", "B"),
          ] as [(Int, String, String)])
    func flatSpelling(_ midi: Int, _ sharp: String, _ flat: String) {
        let note = Note(midiNumber: midi)
        #expect(note.name == sharp)
        #expect(note.name(.sharps) == sharp)
        #expect(note.name(.flats) == flat)
    }
}
