//
//  TuningTests.swift
//  TunerTests
//
//  Guitar-string mode: always match one of the tuning's strings,
//  even when the string is far out of tune.
//

import Foundation
import Testing
@testable import Tuner

private let e2 = Note(midiNumber: 40)
private let a2 = Note(midiNumber: 45)
private let d3 = Note(midiNumber: 50)
private let e4 = Note(midiNumber: 64)

/// The frequency `cents` away from `note`.
private func frequency(_ note: Note, offsetBy cents: Double) -> Double {
    note.frequency * pow(2, cents / 1200)
}

struct TuningTests {

    @Test("Standard tuning is E2 A2 D3 G3 B3 E4, low to high")
    func standardStrings() {
        let names = Tuning.standard.strings.map { "\($0.name)\($0.octave)" }

        #expect(names == ["E2", "A2", "D3", "G3", "B3", "E4"])
    }

    @Test("Each string in tune matches itself with 0 cents",
          arguments: Tuning.standard.strings)
    func inTune(_ string: Note) throws {
        let match = try #require(Tuning.standard.nearestString(to: string.frequency))

        #expect(match.note == string)
        #expect(abs(match.cents) < 0.001)
    }

    /// The reason this mode exists: chromatically, 80 cents flat of A2 is
    /// closer to G#2, but while tuning the A string you want to see "A, −80".
    @Test("A very flat A string still reads as the A string")
    func veryFlatA() throws {
        let played = frequency(a2, offsetBy: -80)

        let match = try #require(Tuning.standard.nearestString(to: played))

        #expect(match.note == a2)
        #expect(abs(match.cents - (-80)) < 0.001)
        #expect(Note.nearest(to: played)?.note == Note(midiNumber: 44))   // chromatic says G#2
    }

    @Test("A very sharp low E still reads as the low E string")
    func verySharpLowE() throws {
        let played = frequency(e2, offsetBy: 150)

        let match = try #require(Tuning.standard.nearestString(to: played))

        #expect(match.note == e2)
        #expect(abs(match.cents - 150) < 0.001)
    }

    /// E2 to A2 is 500 cents, so the switch-over point is 250 cents above E2.
    @Test("Between two strings, the closer one wins", arguments: [
        (240.0, 40), (260.0, 45),
    ] as [(Double, Int)])
    func betweenStrings(_ centsAboveE2: Double, _ expectedMidi: Int) throws {
        let match = try #require(Tuning.standard.nearestString(to: frequency(e2, offsetBy: centsAboveE2)))

        #expect(match.note.midiNumber == expectedMidi)
    }

    @Test("Low E and high E are told apart by octave")
    func octaves() throws {
        #expect(Tuning.standard.nearestString(to: e2.frequency)?.note == e2)
        #expect(Tuning.standard.nearestString(to: e4.frequency)?.note == e4)
    }

    @Test("Just above the highest string, it matches the highest string")
    func aboveHighestString() throws {
        let match = try #require(Tuning.standard.nearestString(to: frequency(e4, offsetBy: 250)))

        #expect(match.note == e4)
        #expect(abs(match.cents - 250) < 0.001)
    }

    /// A crying baby around A4 (440 Hz) is 500 cents above the high E:
    /// not a string, so no match rather than "E4, +500".
    @Test("Far outside the strings, nothing matches", arguments: [400.0, 500.0, 1200.0])
    func farAboveHighestString(_ cents: Double) {
        #expect(Tuning.standard.nearestString(to: frequency(e4, offsetBy: cents)) == nil)
    }

    @Test("Far below the lowest string, nothing matches")
    func farBelowLowestString() {
        #expect(Tuning.standard.nearestString(to: frequency(e2, offsetBy: -400)) == nil)
    }

    // MARK: Drop D

    @Test("Drop D is D2 A2 D3 G3 B3 E4, low to high")
    func dropDStrings() {
        let names = Tuning.dropD.strings.map { "\($0.name)\($0.octave)" }

        #expect(names == ["D2", "A2", "D3", "G3", "B3", "E4"])
    }

    @Test("Drop D only changes the lowest string")
    func dropDChangesOnlyLowString() {
        #expect(Tuning.dropD.strings.dropFirst() == Tuning.standard.strings.dropFirst())
        #expect(Tuning.standard.strings[0].midiNumber - Tuning.dropD.strings[0].midiNumber == 2)   // a whole step
    }

    /// The usual situation: retuning from standard. The low string still sits
    /// at E2, 200 cents above its new D2 target, and should read as "D, +200".
    @Test("In Drop D, a low string still at E reads as the D string, 200 cents sharp")
    func lowStringStillAtE() throws {
        let match = try #require(Tuning.dropD.nearestString(to: e2.frequency))

        #expect(match.note == Note(midiNumber: 38))          // D2
        #expect(abs(match.cents - 200) < 0.001)
    }

    @Test("In Drop D, a low D matches the low string, not the D an octave up")
    func lowDNotHighD() throws {
        let lowD = Note(midiNumber: 38)

        let match = try #require(Tuning.dropD.nearestString(to: lowD.frequency))

        #expect(match.note == lowD)
        #expect(match.note != d3)
    }

    @Test("All built-in tunings are listed, standard first")
    func allTunings() {
        #expect(Tuning.all.map(\.name) == [
            "Standard", "Drop D", "Half Step Down", "Whole Step Down",
            "DADGAD", "Open D", "Open G", "Open E",
        ])
    }

    /// The name is what's saved, so two tunings with one name would be a bug.
    @Test("Built-in tuning names are unique")
    func uniqueNames() {
        #expect(Set(Tuning.all.map(\.name)).count == Tuning.all.count)
    }

    @Test("Every built-in tuning has six strings, low to high",
          arguments: Tuning.all)
    func sixStringsAscending(_ tuning: Tuning) {
        let midi = tuning.strings.map(\.midiNumber)
        #expect(midi.count == 6)
        #expect(midi == midi.sorted())
    }

    @Test("Each tuning has the expected strings", arguments: [
        (Tuning.halfStepDown, "Eb2 Ab2 Db3 Gb3 Bb3 Eb4"),   // flats, as guitarists say it
        (Tuning.wholeStepDown, "D2 G2 C3 F3 A3 D4"),
        (Tuning.dadgad, "D2 A2 D3 G3 A3 D4"),
        (Tuning.openD, "D2 A2 D3 F#3 A3 D4"),
        (Tuning.openG, "D2 G2 D3 G3 B3 D4"),
        (Tuning.openE, "E2 B2 E3 G#3 B3 E4"),
    ] as [(Tuning, String)])
    func tuningStrings(_ tuning: Tuning, _ expected: String) {
        let names = tuning.strings.map { "\(tuning.name(of: $0))\($0.octave)" }.joined(separator: " ")
        #expect(names == expected)
    }

    /// Open D's F# and Open E's G# are sharps, as in the keys of D and E.
    @Test("Only half step down is spelled with flats")
    func flatTunings() {
        #expect(Tuning.all.filter { $0.accidentals == .flats }.map(\.name) == ["Half Step Down"])
    }

    @Test("A saved name finds its tuning; an unknown one finds nothing")
    func named() {
        #expect(Tuning.named("Open G") == .openG)
        #expect(Tuning.named("Nashville") == nil)
    }

    @Test("No match for silence or invalid input",
          arguments: [0, -110, .nan, .infinity] as [Double])
    func invalidInput(_ hz: Double) {
        #expect(Tuning.standard.nearestString(to: hz) == nil)
    }
}
