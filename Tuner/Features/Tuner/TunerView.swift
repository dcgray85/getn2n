//
//  TunerView.swift
//  Tuner
//
//  Created by Daniel Gray on 12/1/26.
//

import SwiftUI
import TunerDSP
import TunerEngine

struct TunerView: View {
    
    @State private var viewModel: TunerViewModel

    @Environment(\.scenePhase) private var scenePhase

    /// The app went to the background since it was last active.
    @State private var wasInBackground = false

    /// The chosen tuning's name, saved so the app opens on it next time.
    @AppStorage("tuningName") private var tuningName = Tuning.standard.name

    /// Tuning a 12-string guitar: saved too.
    @AppStorage("twelveString") private var twelveString = false

    /// Chime when a string comes into tune: saved too.
    @AppStorage("chime") private var isChimeOn = true

    /// Makes the sounds. The view model plays it.
    @State private var cue: ChimeCue

    /// The song picked from the list, until the tuning changes to another.
    /// Not saved: the next launch keeps its tuning, but not the song.
    @State private var song: Song?

    @State private var isShowingSongs = false

    private var tuning: Tuning {
        Tuning.named(tuningName, twelveString: twelveString)
            ?? (twelveString ? Tuning.standard.twelveString : .standard)
    }
    
    init(source: any AudioSource) {
        // The state's view model and its cue are made once and kept; a later
        // init's are thrown away, so the view must use the kept pair.
        let cue = ChimeCue()
        _cue = State(initialValue: cue)
        _viewModel = State(initialValue: TunerViewModel(source: source, cue: cue))
    }
    
    var body: some View {
        VStack(spacing: 24) {
            // The buttons are the same size, so the picker stays centered.
            HStack {
                SongsButton { isShowingSongs = true }
                Spacer(minLength: 0)
                TuningPicker(selection: $tuningName, twelveString: $twelveString, isChimeOn: $isChimeOn)
                Spacer(minLength: 0)
                HelpButton()
            }
            // Hangs below the picker without taking up layout space, which
            // would shrink the dial (to nothing on a small phone with large text).
            .overlay(alignment: .bottom) {
                if let song {
                    SongLabel(song: song)
                        .visualEffect { label, geometry in
                            label.offset(y: geometry.size.height + 4)
                        }
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: song)

            Spacer(minLength: 0)
            AllInTuneBanner(isShown: viewModel.allInTune)
                // Clear of the song label above it, which matters with large text.
                // An offset, so the dial doesn't move.
                .offset(y: song == nil ? 0 : 14)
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
        // Back from the background, the strings may have drifted: clear the
        // checks. Only becoming inactive (Control Center, a notification)
        // keeps them.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                wasInBackground = true
            case .active where wasInBackground:
                wasInBackground = false
                viewModel.startOver()
            default:
                break
            }
        }
        .sheet(isPresented: $isShowingSongs) {
            SongListView(currentTuning: tuning.name, selected: song) { picked in
                song = picked
                tuningName = picked.tuning.name
            }
        }
        // Another tuning, picked from the menu: no longer tuning for the song.
        .onChange(of: tuningName) {
            if song?.tuning.name != tuningName { song = nil }
        }
        .onChange(of: tuning, initial: true) {
            viewModel.tuning = tuning
        }
        .onChange(of: isChimeOn, initial: true) {
            cue.isChimeOn = isChimeOn
        }
        // The microphone runs only while the app isn't in the background:
        // iOS cuts a recording app's input off there, so coming back starts
        // it fresh. That also retries a failed start, and keeps it off if
        // iOS prelaunches the app in the background.
        .task(id: scenePhase != .background) {
            guard scenePhase != .background else { return }
            await viewModel.run()
        }
    }

    /// The middle of the screen: the note and dial. With no note, the dial
    /// rests and a status line shows where the note would be.
    private var readout: some View {
        NoteReadout(note: heardNote,
                    cents: heardCents,
                    inTune: viewModel.isInTune,
                    isFaded: isFaded,
                    accidentals: tuning.accidentals) {
            switch viewModel.state {
            case .idle:
                ProgressView()
            case .failed(let message):
                VStack(spacing: 8) {
                    Label("Microphone unavailable", systemImage: "mic.slash")
                        .font(.headline)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            default:
                Text("Play a string")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var heardCents: Double {
        switch viewModel.state {
        case .hearing(_, let cents), .faded(_, let cents): cents
        default: 0
        }
    }

    private var isFaded: Bool {
        if case .faded = viewModel.state { true } else { false }
    }

    /// The string being heard, live or faded; nil when there isn't one.
    private var heardNote: Note? {
        switch viewModel.state {
        case .hearing(let note, _), .faded(let note, _): note
        default: nil
        }
    }
}

/// A menu of the built-in tunings, showing the current one, with a
/// switch for 12-string guitars below them, and one for the chime.
struct TuningPicker: View {

    @Binding var selection: String
    @Binding var twelveString: Bool
    @Binding var isChimeOn: Bool

    var body: some View {
        Menu {
            Picker("Tuning", selection: $selection) {
                ForEach(Tuning.all) { tuning in
                    Text(tuning.name).tag(tuning.name)
                }
            }
            Section {
                Toggle("12-String", isOn: $twelveString)
            }
            Section {
                Toggle("Chime When in Tune", isOn: $isChimeOn)
            }
        } label: {
            HStack(spacing: 6) {
                Text(selection)
                if twelveString {
                    Text("12")
                        .font(.caption.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .overlay(Capsule().strokeBorder(lineWidth: 1.5))
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.headline)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Tuning: \(selection)\(twelveString ? ", 12-string" : "")")
    }
}

/// Opens the support page in the browser. A glass circle the same height
/// as the tuning picker beside it.
struct HelpButton: View {

    static let supportURL = URL(string: "https://dcgrayllc.com/support/")!

    var body: some View {
        Link(destination: Self.supportURL) {
            Image(systemName: "questionmark")
                .font(.headline)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Help")
    }
}

/// The tuning's strings, low to high: the one being heard picked out, and a
/// check on each one that has been held in tune. When they're all done, the
/// chips light up one after another, low to high.
///
/// A 12-string's pairs are stacked, the thinner string on top. Strings
/// tuned to the same note can't be told apart, so all of them are picked
/// out when that note is heard.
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
            ForEach(tuning.courses, id: \.lowerBound) { course in
                VStack(spacing: 8) {
                    ForEach(course.reversed(), id: \.self) { index in
                        chip(index)
                    }
                }
            }
        }
        .padding(6)
        // Corners that follow the chips' curve: a capsule's round ends
        // would crowd the corner chips of a 12-string's two rows.
        .glassEffect(in: .rect(cornerRadius: 26))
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

/// The big note name, cents, and the dial. The dial is always shown: with
/// no note it rests at 0 and `status` takes the note's place. The note's
/// space is kept either way, so the dial never moves.
struct NoteReadout<Status: View>: View {

    /// The note to show; nil when nothing is being heard.
    let note: Note?
    let cents: Double
    let inTune: Bool

    /// The string has gone quiet: this is the last reading, not a live one.
    /// Dimmed, with a prompt to play again, so it doesn't look stuck.
    let isFaded: Bool

    /// Sharps or flats, as the current tuning spells its notes.
    var accidentals: Note.Accidentals = .sharps

    /// Shown in the note's place when there's no note.
    @ViewBuilder var status: Status

    /// Lays out the note's space when there's no note to show.
    private static var placeholder: Note { Note(midiNumber: 45) }

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                header(note ?? Self.placeholder)
                    .opacity(note == nil ? 0 : 1)
                    .accessibilityHidden(note == nil)
                if note == nil {
                    status
                }
            }
            .opacity(isFaded ? 0.3 : 1)

            NeedleView(cents: note == nil ? 0 : cents,
                       inTune: note != nil && inTune,
                       isResting: note == nil)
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

    private func header(_ note: Note) -> some View {
        VStack(spacing: 24) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(note.name(accidentals))
                    .font(.system(size: 120, weight: .bold, design: .rounded))
                Text("\(note.octave)")
                    .font(.title)
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(inTune ? Color.inTune : Color.primary)

            Text(centsText(cents))
                .font(.title3.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

extension NoteReadout where Status == EmptyView {
    /// A readout that always has a note, e.g. for previews.
    init(note: Note, cents: Double, inTune: Bool, isFaded: Bool,
         accidentals: Note.Accidentals = .sharps) {
        self.init(note: note, cents: cents, inTune: inTune, isFaded: isFaded,
                  accidentals: accidentals) { EmptyView() }
    }
}

#Preview("Readout: live vs. faded") {
    VStack(spacing: 48) {
        NoteReadout(note: Note(midiNumber: 40), cents: -12, inTune: false, isFaded: false)
        NoteReadout(note: Note(midiNumber: 40), cents: -12, inTune: false, isFaded: true)
    }
    .padding()
}

#Preview("Readout: nothing heard") {
    NoteReadout(note: nil, cents: 0, inTune: false, isFaded: false) {
        Text("Play a string").font(.title2).foregroundStyle(.secondary)
    }
    .padding()
}

#Preview("Drifting A string") {
    TunerView(source: FakeAudioSource())
}

#Preview("12-string strings") {
    StringRow(tuning: Tuning.standard.twelveString,
              heard: Note(midiNumber: 59),
              inTune: true,
              tuned: [0, 1, 2, 8],
              celebrations: 0)
        .padding()
}

#Preview("Low E, barely moving") {
    TunerView(source: FakeAudioSource(note: Note(midiNumber: 40), driftCents: 3))
}

/// "+12 cents", "-12 cents", "0 cents": whole cents, signed, and never
/// "-0" (formatting -0.3 directly would show it).
func centsText(_ cents: Double) -> String {
    let whole = Int(cents.rounded())
    return "\(whole.formatted(.number.sign(strategy: .always(includingZero: false)))) cents"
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
