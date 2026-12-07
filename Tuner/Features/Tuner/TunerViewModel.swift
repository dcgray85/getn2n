//
//  TunerViewModel.swift
//  Tuner
//
//  Created by Daniel Gray on 12/6/26.
//

import Foundation

/// Drives the tuner screen: runs the audio, turns readings into what to show
@Observable
final class TunerViewModel {
    
    enum State: Equatable {
        case idle               // not started yet
        case listening          // running, nothing heard
        case hearing(note: Note, cents: Double)  // showing a note
        case failed(String)     // couldn't start audio
    }
    
    private(set) var state: State = .idle
    
    /// True when the displayed note is within `inTuneCents` of perfect.
    var isInTune: Bool {
        guard case .hearing(_, let cents) = state else {
            return false
        }
        return abs(cents) <= inTuneCents
    }
    
    private let source: any AudioSource
    private let smoothing: Double
    private let silenceWindows: Int
    private let inTuneCents: Double
    
    /// How many quiet windows in a row we've seen.
    private var quietCount = 0
    
    init(source: any AudioSource,
         smoothing: Double = 0.3,
         silenceWindows: Int = 6,
         inTuneCents: Double = 2
    ) {
        self.source = source
        self.smoothing = smoothing
        self.silenceWindows = silenceWindows
        self.inTuneCents = inTuneCents
    }
    
    /// Runs until the calling task is cancelled, (eg, the view disappears).
    func run() async {
        defer {
            source.stop()
        }
        do {
            let audio = try await source.start()
            state = .listening
            for await reading in PitchAnalyzer.readings(from: audio) {
                handle(reading)
            }
        } catch {
            state = .failed("Couldn't start the microphone: \(error.localizedDescription)")
        }
    }
    
    /// Updates the state for one reading, or nil for a quiet window.
    func handle(_ reading: PitchReading?) {
        if let reading { print(String(format: "%+.2f", reading.cents)) }
        guard let reading else {
            quietCount += 1
            if quietCount >= silenceWindows,
                case .hearing = state {
                state = .listening
            }
            return
        }
        quietCount = 0
        
        // Same note as on screen: blend toward the new value.
        // New note, or coming out of silence: show it as-is
        if case .hearing(let note, let cents) = state, note == reading.note {
            let smoothed = cents + smoothing * (reading.cents - cents)
            state = .hearing(note: note, cents: smoothed)
        } else {
            state = .hearing(note: reading.note, cents: reading.cents)
        }
    }
}
