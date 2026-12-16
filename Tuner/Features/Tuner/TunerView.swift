//
//  TunerView.swift
//  Tuner
//
//  Created by Daniel Gray on 12/1/26.
//

import SwiftUI
//import AVFoundation
//import Accelerate

struct TunerView: View {
    
    @State private var viewModel: TunerViewModel
    
    init(source: any AudioSource) {
        _viewModel = State(initialValue: TunerViewModel(source: source))
    }
    
    var body: some View {
        VStack(spacing: 24) {
            switch viewModel.state {
            case .idle:
                ProgressView()
                
            case .listening:
                Text("Play a string")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                
            case .hearing(let note, let cents):
                NoteReadout(note: note, cents: cents, inTune: viewModel.isInTune, isFaded: false)

            case .faded(let note, let cents):
                NoteReadout(note: note, cents: cents, inTune: viewModel.isInTune, isFaded: true)
                
            case .failed(let message):
                ContentUnavailableView(
                    "Microphone unavailable",
                    systemImage: "mic.slash",
                    description: Text(message)
                )
            }
        }
        .padding()
        .task { await viewModel.run() }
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

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 24) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(note.name)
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
