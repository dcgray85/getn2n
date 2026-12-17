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
            AllInTuneBanner(isShown: viewModel.allInTune)
            readout
            Spacer(minLength: 0)

            StringRow(tuning: tuning,
                      heard: heardNote,
                      inTune: viewModel.isInTune,
                      tuned: viewModel.tunedStrings,
                      celebrations: viewModel.celebrations)
        }
        .padding()
        .background { CelebrationGlow(trigger: viewModel.celebrations) }
        .sensoryFeedback(.success, trigger: viewModel.celebrations)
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

/// The tuning's strings, low to high: the one being heard picked out, and a
/// check on each one that has been held in tune. When they're all done, the
/// chips light up one after another, low to high.
struct StringRow: View {

    let tuning: Tuning
    let heard: Note?
    let inTune: Bool

    /// Positions in `tuning.strings` with a check.
    let tuned: Set<Int>

    /// Goes up once per "all in tune": starts the light-up.
    let celebrations: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Chips currently raised by the light-up.
    @State private var raised: Set<Int> = []

    private var strings: [Note] { tuning.strings }

    var body: some View {
        HStack(spacing: 8) {
            // By position: a tuning can repeat a name (DADGAD has three Ds).
            ForEach(strings.indices, id: \.self) { index in
                chip(index)
            }
        }
        .padding(6)
        .glassEffect()
        .animation(.easeInOut(duration: 0.2), value: heard)
        .animation(.easeInOut(duration: 0.2), value: inTune)
        .animation(.easeInOut(duration: 0.3), value: tuned)
        .task(id: celebrations) {
            guard celebrations > 0, !reduceMotion else { return }
            await lightUp()
        }
    }

    private func chip(_ index: Int) -> some View {
        let note = strings[index]
        let isHeard = note == heard
        let isTuned = tuned.contains(index)
        let name = tuning.name(of: note)

        return Text(name)
            .font(.headline)
            .frame(width: 40, height: 40)
            .foregroundStyle(isHeard ? .white : isTuned ? Color.inTune : .primary)
            .background {
                if isHeard {
                    Circle().fill(inTune ? Color.inTune : Color.outOfTune)
                } else if isTuned {
                    Circle().strokeBorder(Color.inTune, lineWidth: 2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isTuned {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.white, Color.inTune)
                        .offset(x: 4, y: -4)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .scaleEffect(raised.contains(index) ? 1.25 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name)\(note.octave)\(isTuned ? ", in tune" : "")\(isHeard ? ", playing" : "")")
    }

    /// Raises each chip in turn, low to high, then lets them all settle.
    private func lightUp() async {
        for index in strings.indices {
            withAnimation(.bouncy(duration: 0.3)) { _ = raised.insert(index) }
            try? await Task.sleep(for: .milliseconds(90))
        }
        try? await Task.sleep(for: .milliseconds(200))
        withAnimation(.bouncy(duration: 0.4)) { raised = [] }
    }
}

/// "All strings in tune", above the note. Always laid out, so showing it
/// doesn't move the note.
struct AllInTuneBanner: View {

    let isShown: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label("All strings in tune", systemImage: "checkmark.seal.fill")
            .font(.title3.bold())
            .foregroundStyle(Color.inTune)
            .opacity(isShown ? 1 : 0)
            .scaleEffect(isShown || reduceMotion ? 1 : 0.8)
            .animation(reduceMotion ? .easeInOut(duration: 0.3) : .bouncy, value: isShown)
            .accessibilityHidden(!isShown)
    }
}

/// A warm glow over the middle of the sunburst that brightens and fades
/// once per celebration. Invisible otherwise. A fade, so it's fine with
/// Reduce Motion.
struct CelebrationGlow: View {

    let trigger: Int

    var body: some View {
        RadialGradient(
            colors: [Color(red: 1, green: 0.95, blue: 0.82), .clear],
            center: .center,
            startRadius: 0,
            endRadius: 420
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .keyframeAnimator(initialValue: 0.0, trigger: trigger) { glow, opacity in
            glow.opacity(opacity)
        } keyframes: { _ in
            CubicKeyframe(0.8, duration: 0.3)
            CubicKeyframe(0, duration: 1.4)
        }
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
