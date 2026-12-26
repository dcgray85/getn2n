//
//  SongSection.swift
//  Tuner
//
//  What the song list shows: songs grouped by tuning, and searched.
//

import Foundation
import TunerDSP

/// The songs in one tuning, as a section of the song list.
struct SongSection: Identifiable, Equatable {

    let tuning: Tuning
    let songs: [Song]

    var id: String { tuning.name }

    /// `songs` that match `search`, grouped by tuning: `current` first (what
    /// can be played without retuning), then the picker's order. Tunings
    /// with no matching songs are left out.
    static func sections(of songs: [Song], current: String, matching search: String = "") -> [SongSection] {
        let found = Dictionary(grouping: songs.filter { $0.matches(search) }, by: \.tuning)
        let tunings = Tuning.all.filter { $0.name == current } + Tuning.all.filter { $0.name != current }
        return tunings.compactMap { tuning in
            found[tuning].map { SongSection(tuning: tuning, songs: $0) }
        }
    }
}

extension Song {

    /// Every word of `search` is somewhere in the title or artist, in any
    /// order: "nirvana lith" finds Lithium. An empty search matches.
    func matches(_ search: String) -> Bool {
        let text = Self.searchable("\(title) \(artist)")
        return Self.searchable(search).split(whereSeparator: \.isWhitespace).allSatisfy { text.contains($0) }
    }

    /// `text` without what people type differently: capitals, accents and
    /// apostrophes (the iOS keyboard types a curly one; the list has straight).
    private static func searchable(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { !"'’‘ʼ`".contains($0) }
    }

    /// The artist, then what to know before playing along:
    /// "Eagles · Capo 7 · 12-string on the recording".
    var details: String {
        var parts = [artist]
        if capo > 0 { parts.append("Capo \(capo)") }
        if isTwelveString { parts.append("12-string on the recording") }
        if let note { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}
