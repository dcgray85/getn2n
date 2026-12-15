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
        case faded(note: Note, cents: Double)    // last note heard; string is now silent
        case failed(String)     // couldn't start audio
    }
    
    private(set) var state: State = .idle
    
    /// True when the displayed note is within `inTuneCents` of perfect.
    var isInTune: Bool {
        switch state {
        case .hearing(_, let cents), .faded(_, let cents):
            abs(cents) <= inTuneCents
        default:
            false
        }
    }
    
    private let source: any AudioSource
    private let tuning: Tuning?
    private let smoothing: Double
    private let silenceWindows: Int
    private let inTuneCents: Double
    
    /// How many quiet windows in a row we've seen.
    private var quietCount = 0
    
    /// - Parameters:
    ///   - tuning: Strings to match readings to (guitar mode).
    ///     Pass nil for chromatic mode (nearest note).
    ///   - silenceWindows: Quiet readings in a row before the display fades.
    ///     At ~10 readings a second, 20 is ~2 s: long enough to keep turning
    ///     the peg after the string goes quiet, without dimming mid-tune.
    init(source: any AudioSource,
         tuning: Tuning? = .standard,
         smoothing: Double = 0.3,
         silenceWindows: Int = 20,
         inTuneCents: Double = 2
    ) {
        self.source = source
        self.tuning = tuning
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
            for await reading in PitchAnalyzer.readings(from: audio, tuning: tuning) {
                handle(reading)
            }
        } catch {
            state = .failed("Couldn't start the microphone: \(error.localizedDescription)")
        }
    }
    
    /// Updates the state for one reading, or nil for a quiet window.
    func handle(_ reading: PitchReading?) {
        guard let reading else {
            quietCount += 1
            if quietCount >= silenceWindows,
                case .hearing(let note, let cents) = state {
                state = .faded(note: note, cents: cents)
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
