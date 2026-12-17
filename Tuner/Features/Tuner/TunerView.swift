//
//  TunerView.swift
//  Tuner
//
//  Created by Daniel Gray on 12/1/26.
//

import SwiftUI

struct TunerView: View {
    
    @State private var viewModel: TunerViewModel

    /// The chosen tuning's name, saved so the app opens on it next time.
    @AppStorage("tuningName") private var tuningName = Tuning.standard.name

    private var tuning: Tuning { Tuning.named(tuningName) ?? .standard }
    
    init(source: any AudioSource) {
        _viewModel = State(initialValue: TunerViewModel(source: source))
    }
    
    var body: some View {
        VStack(spacing: 24) {
            TuningPicker(selection: $tuningName)

            Spacer(minLength: 0)
            readout
            Spacer(minLength: 0)

            StringRow(tuning: tuning,
                      heard: heardNote,
                      inTune: viewModel.isInTune)
        }
        .padding()
        .onChange(of: tuningName, initial: true) {
            viewModel.tuning = tuning
        }
        .task { await viewModel.run() }
    }

    /// The middle of the screen: what's being heard, or why nothing is.
    @ViewBuilder private var readout: some View {
        switch viewModel.state {
        case .idle:
            ProgressView()
            
        case .listening:
            Text("Play a string")
                .font(.title2)
                .foregroundStyle(.secondary)
            
        case .hearing(let note, let cents):
            NoteReadout(note: note, cents: cents, inTune: viewModel.isInTune, isFaded: false,
                        accidentals: tuning.accidentals)

        case .faded(let note, let cents):
            NoteReadout(note: note, cents: cents, inTune: viewModel.isInTune, isFaded: true,
                        accidentals: tuning.accidentals)
            
        case .failed(let message):
            ContentUnavailableView(
                "Microphone unavailable",
                systemImage: "mic.slash",
                description: Text(message)
            )
        }
    }

    /// The string being heard, live or faded; nil when there isn't one.
    private var heardNote: Note? {
        switch viewModel.state {
        case .hearing(let note, _), .faded(let note, _): note
        default: nil
        }
    }
}

/// A menu of the built-in tunings, showing the current one.
struct TuningPicker: View {

    @Binding var selection: String

    var body: some View {
        Menu {
            Picker("Tuning", selection: $selection) {
                ForEach(Tuning.all) { tuning in
                    Text(tuning.name).tag(tuning.name)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(selection)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.headline)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Tuning: \(selection)")
    }
}

/// The tuning's strings, low to high, with the one being heard picked out.
struct StringRow: View {

    let tuning: Tuning
    let heard: Note?

    private var strings: [Note] { tuning.strings }
    let inTune: Bool

    var body: some View {
        HStack(spacing: 8) {
            // By position: a tuning can repeat a name (DADGAD has three Ds).
            ForEach(strings.indices, id: \.self) { index in
                let note = strings[index]
                let isHeard = note == heard
                Text(tuning.name(of: note))
                    .font(.headline)
                    .frame(width: 40, height: 40)
                    .foregroundStyle(isHeard ? .white : .primary)
                    .background {
                        Circle()
                            .fill(isHeard ? (inTune ? Color.inTune : Color.outOfTune) : .clear)
                    }
                    .accessibilityLabel("\(tuning.name(of: note))\(note.octave)\(isHeard ? ", playing" : "")")
            }
        }
        .padding(6)
        .glassEffect()
        .animation(.easeInOut(duration: 0.2), value: heard)
        .animation(.easeInOut(duration: 0.2), value: inTune)
    }
}

/// A horizontal scale from -50 to +50 cents with a moving marker.
struct NeedleView: View {
    let cents: Double
    let inTune: Bool
    
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let clamped = min(max(cents, -50), 50)
            let x = width / 2 + width / 2 * clamped / 50
            
            ZStack {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: 6)
                Rectangle()
                    .fill(.secondary)
                    .frame(width: 2, height: 24)
                Capsule()
                    .fill(inTune ? Color.inTune : Color.outOfTune)
                    .frame(width: 6, height: 40)
                    .position(x: x, y: geometry.size.height / 2)
            }
        }
        .frame(height: 40)
        .animation(.linear(duration: 0.15), value: cents)
    }
}

/// The big note name, cents, and needle
struct NoteReadout: View {

    let note: Note
    let cents: Double
    let inTune: Bool

    /// The string has gone quiet: this is the last reading, not a live one.
    /// Dimmed, with a prompt to play again, so it doesn't look stuck.
    let isFaded: Bool

    /// Sharps or flats, as the current tuning spells its notes.
    var accidentals: Note.Accidentals = .sharps

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 24) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(note.name(accidentals))
                        .font(.system(size: 120, weight: .bold, design: .rounded))
                    Text("\(note.octave)")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(inTune ? Color.inTune : Color.primary)

                Text("\(cents, format: .number.precision(.fractionLength(0)).sign(strategy: .always())) cents")
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(.secondary)

                NeedleView(cents: cents, inTune: inTune)
            }
            .opacity(isFaded ? 0.3 : 1)

            // Always laid out, only shown when faded, so nothing jumps.
            Label("Play the string again", systemImage: "waveform.slash")
                .font(.headline)
                .foregroundStyle(.secondary)
                .opacity(isFaded ? 1 : 0)
                .accessibilityHidden(!isFaded)
        }
        .animation(.easeInOut(duration: 0.3), value: isFaded)
    }
}

#Preview("Readout: live vs. faded") {
    VStack(spacing: 48) {
        NoteReadout(note: Note(midiNumber: 40), cents: -12, inTune: false, isFaded: false)
        NoteReadout(note: Note(midiNumber: 40), cents: -12, inTune: false, isFaded: true)
    }
    .padding()
}

#Preview("Drifting A string") {
    TunerView(source: FakeAudioSource())
}

#Preview("Low E, barely moving") {
    TunerView(source: FakeAudioSource(note: Note(midiNumber: 40), driftCents: 3))
}

extension Color {
    /// A deep green that reads on the light maple middle of the sunburst
    /// (about 5.5:1 contrast), where the system green washes out.
    static let inTune = Color(red: 0.0, green: 0.33, blue: 0.12)
}

extension Color {
    /// The needle when out of tune: the dark oxblood of the sunburst's rim.
    /// It stays visible on the maple and on the amber and red at the sides.
    static let outOfTune = Color(red: 0.24, green: 0.04, blue: 0.03)
}
