//
//  SongListView.swift
//  Tuner
//
//  Pick a song, and the tuner switches to its tuning.
//

import SwiftUI
import TunerDSP

/// The songs, grouped by tuning with the current one first, and a search
/// field. Shown in a sheet; tapping a song hands it to `onSelect` and closes.
struct SongListView: View {

    var songs = Song.all

    /// The name of the tuning in use.
    let currentTuning: String

    /// The song picked earlier, if it's still in use: gets a check mark.
    let selected: Song?

    let onSelect: (Song) -> Void

    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var sections: [SongSection] {
        SongSection.sections(of: songs, current: currentTuning, matching: search)
    }

    var body: some View {
        NavigationStack {
            List(sections) { section in
                Section(section.tuning.name) {
                    ForEach(section.songs) { song in
                        row(song)
                    }
                }
            }
            .overlay {
                if sections.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, prompt: "Song or artist")
            .autocorrectionDisabled()
            .navigationTitle("Songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
    }

    private func row(_ song: Song) -> some View {
        Button {
            onSelect(song)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title)
                        .foregroundStyle(Color.primary)
                    Text(song.details)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                }
                Spacer(minLength: 0)
                if song == selected {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(song == selected ? .isSelected : [])
    }
}

/// Opens the song list. The same glass circle as `HelpButton`.
struct SongsButton: View {

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "music.note.list")
                .font(.headline)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Songs")
    }
}

/// The song picked from the list, with its capo and other details. One line
/// each, and its text stops growing at a point, so it stays clear of the
/// "All strings in tune" banner below it.
struct SongLabel: View {

    let song: Song

    var body: some View {
        VStack(spacing: 2) {
            Text(song.title)
                .font(.subheadline.bold())
            Text(song.details)
                .font(.caption)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .fixedSize(horizontal: false, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .glassEffect()
        .accessibilityElement(children: .combine)
    }
}

#Preview("Songs") {
    SongListView(currentTuning: "Drop D", selected: Song.all[5]) { _ in }
}
