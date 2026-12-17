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
    
    /// Strings to match readings to; nil is chromatic mode (nearest note).
    /// Changing it takes effect at once, without restarting the microphone.
    /// What's on screen belonged to the old tuning, so it's cleared.
    var tuning: Tuning? {
        didSet {
            guard tuning != oldValue else { return }
            quietCount = 0
            if state != .idle, !isFailed { state = .listening }
            if let analyzer {
                // Read the tuning when the task runs, not now: if the picker
                // changes twice quickly, the analyzer still ends on the latest.
                Task { [weak self] in
                    guard let self else { return }
                    await analyzer.setTuning(self.tuning)
                }
            }
        }
    }

    private var isFailed: Bool {
        if case .failed = state { true } else { false }
    }

    private let source: any AudioSource

    /// The running analyzer, kept so a tuning change can reach it.
    @ObservationIgnored private var analyzer: PitchAnalyzer?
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
            let analyzer = PitchAnalyzer(sampleRate: audio.sampleRate, tuning: tuning)
            self.analyzer = analyzer
            defer { self.analyzer = nil }
            for await reading in analyzer.readings(from: audio) {
                handle(reading)
            }
        } catch {
            state = .failed("Couldn't start the microphone: \(error.localizedDescription)")
        }
    }
    
    /// Updates the state for one reading, or nil for a quiet window.
    func handle(_ reading: PitchReading?) {
        // A reading analyzed just before a tuning change can still arrive
        // after it. Its string isn't in the new tuning, so don't show it.
        if let reading, let tuning, !tuning.strings.contains(reading.note) {
            return
        }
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
