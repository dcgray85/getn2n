//
//  SongSectionTests.swift
//  TunerTests
//
//  The song list's grouping, search and details. The songs themselves are
//  checked in TunerKit's SongTests.
//

import Testing
@testable import Tuner
import TunerDSP

@MainActor
struct SongSectionTests {

    private let lithium = Song(title: "Lithium", artist: "Nirvana", tuning: .wholeStepDown)
    private let sweetChild = Song(title: "Sweet Child O' Mine", artist: "Guns N' Roses", tuning: .halfStepDown)
    private let bothSides = Song(title: "Both Sides, Now", artist: "Joni Mitchell", tuning: .openD, capo: 4)
    private let everlong = Song(title: "Everlong", artist: "Foo Fighters", tuning: .dropD)
    private let deja = Song(title: "Déjà Vu", artist: "Someone", tuning: .dropD)

    private var songs: [Song] { [lithium, sweetChild, bothSides, everlong, deja] }

    private func found(_ search: String) -> [Song] {
        songs.filter { $0.matches(search) }
    }

    // MARK: Grouping

    @Test("The current tuning comes first, then the picker's order")
    func currentTuningFirst() {
        let sections = SongSection.sections(of: songs, current: "Open D")

        #expect(sections.map(\.tuning) == [.openD, .dropD, .halfStepDown, .wholeStepDown])
        #expect(sections[1].songs == [everlong, deja])
    }

    @Test("A current tuning with no songs isn't shown")
    func emptyTuning() {
        let sections = SongSection.sections(of: songs, current: "DADGAD")

        #expect(sections.map(\.tuning) == [.dropD, .halfStepDown, .wholeStepDown, .openD])
    }

    @Test("Searching keeps only the tunings with a match")
    func searchedSections() {
        let sections = SongSection.sections(of: songs, current: "Drop D", matching: "lithium")

        #expect(sections == [SongSection(tuning: .wholeStepDown, songs: [lithium])])
    }

    @Test("Every built-in song is in the list")
    func allSongs() {
        let listed = SongSection.sections(of: Song.all, current: "Standard").flatMap(\.songs)

        #expect(Set(listed) == Set(Song.all))
        #expect(listed.count == Song.all.count)
    }

    // MARK: Search

    @Test("Finds a song by title or artist, whatever the capitals", arguments: ["lith", "NIRVANA", "nirvana lith"])
    func titleOrArtist(_ search: String) {
        #expect(found(search) == [lithium])
    }

    @Test("Apostrophes can be straight, curly or left out",
          arguments: ["o' mine", "O’ Mine", "o mine", "guns n’ roses", "guns n roses"])
    func apostrophes(_ search: String) {
        #expect(found(search) == [sweetChild])
    }

    @Test("Accents and punctuation can be left out")
    func accents() {
        #expect(found("deja vu") == [deja])
        #expect(found("both sides now") == [bothSides])
    }

    @Test("An empty search, or only spaces, finds everything", arguments: ["", "  "])
    func emptySearch(_ search: String) {
        #expect(found(search) == songs)
    }

    @Test("Nothing matches: no sections")
    func noMatch() {
        #expect(SongSection.sections(of: songs, current: "Drop D", matching: "zzz").isEmpty)
        #expect(found("nirvana everlong").isEmpty)
    }

    // MARK: Details

    @Test("Details list the artist, then only what applies")
    func details() {
        #expect(everlong.details == "Foo Fighters")
        #expect(bothSides.details == "Joni Mitchell · Capo 4")

        let full = Song(title: "T", artist: "A", tuning: .standard, capo: 7, isTwelveString: true, note: "Live")
        #expect(full.details == "A · Capo 7 · 12-string on the recording · Live")
    }
}
