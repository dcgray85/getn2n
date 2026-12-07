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
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(note.name)
                        .font(.system(size: 120, weight: .bold, design: .rounded))
                    Text("\(note.octave)")
                        .font(.title)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(viewModel.isInTune ? .green : .primary)
                
                Text("\(cents, format: .number.precision(.fractionLength(1)).sign(strategy: .always())) cents")
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(.secondary)
                
                NeedleView(cents: cents, inTune: viewModel.isInTune)
                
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
                        .fill(inTune ? Color.green : Color.orange)
                        .frame(width: 6, height: 40)
                        .position(x: x, y: geometry.size.height / 2)
                }
            }
            .frame(height: 40)
            .animation(.easeOut(duration: 0.1), value: cents)
        }
    }
}

#Preview("Drifting A string") {
    TunerView(source: FakeAudioSource())
}

#Preview("Low E, barely moving") {
    TunerView(source: FakeAudioSource(note: Note(midiNumber: 40), driftCents: 3))
}
