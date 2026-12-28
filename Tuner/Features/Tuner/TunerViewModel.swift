//
//  TunerViewModel.swift
//  Tuner
//
//  Created by Daniel Gray on 12/6/26.
//

import Foundation
import TunerDSP
import TunerEngine

/// Drives the tuner screen: runs the audio and feeds its readings to a
/// `TunerSession`, which holds all the tuner's logic. This class only adds
/// what's specific to iOS: observation for SwiftUI, and the audio pipeline.
@Observable
final class TunerViewModel {

    typealias State = TunerSession.State

    /// Everything the screen shows. Mutated only through this class.
    private(set) var session: TunerSession

    var state: State { session.state }
    var isInTune: Bool { session.isInTune }
    var tunedStrings: Set<Int> { session.tunedStrings }
    var allInTune: Bool { session.allInTune }
    var celebrations: Int { session.celebrations }

    /// Strings to match readings to; nil is chromatic mode (nearest note).
    /// Changing it takes effect at once, without restarting the microphone.
    var tuning: Tuning? {
        get { session.tuning }
        set {
            guard newValue != session.tuning else { return }
            session.tuning = newValue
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

    private let source: any AudioSource

    /// The running analyzer, kept so a tuning change can reach it.
    @ObservationIgnored private var analyzer: PitchAnalyzer?

    /// Sounds for a check earned; nil makes none.
    private let cue: (any CheckCue)?

    /// The cue being played. The session is paused until it ends.
    @ObservationIgnored private var cueTask: Task<Void, Never>?

    /// How long `run()` waits before restarting audio that was cut off.
    private let restartDelay: Duration

    /// - Parameters:
    ///   - source: Where the audio comes from.
    ///   - session: The tuner's logic and its settings.
    ///   - cue: Makes a sound when a string earns its check.
    ///   - restartDelay: The pause before restarting audio that was cut off.
    init(
        source: any AudioSource,
        session: TunerSession = TunerSession(),
        cue: (any CheckCue)? = nil,
        restartDelay: Duration = .milliseconds(300)
    ) {
        self.source = source
        self.session = session
        self.cue = cue
        self.restartDelay = restartDelay
    }

    /// Runs the audio until the calling task is cancelled (the app goes to
    /// the background, or the view disappears). If the audio is cut off
    /// along the way (an interruption ends, the route changes), it starts
    /// again. If starting fails, it shows why and returns; the view runs it
    /// again the next time the app comes back.
    func run() async {
        while await listen(), !Task.isCancelled {
            // Cut off: give the audio system a moment to settle, then restart.
            try? await Task.sleep(for: restartDelay)
        }
    }

    /// One start-to-stop run of the audio. Returns false if it couldn't start.
    private func listen() async -> Bool {
        defer {
            source.stop()
            endCue()
        }
        do {
            let audio = try await source.start()
            session.begin()
            let analyzer = PitchAnalyzer(sampleRate: audio.sampleRate, tuning: tuning)
            self.analyzer = analyzer
            defer { self.analyzer = nil }
            for await reading in analyzer.readings(from: audio) {
                handle(reading)
            }
            return true
        } catch {
            session.fail("Couldn't start the microphone: \(error.localizedDescription)")
            return false
        }
    }

    /// Updates the state for one reading, or nil for a quiet window.
    func handle(_ reading: PitchReading?) {
        let checks = session.checksEarned
        session.handle(reading)
        if session.checksEarned > checks { playCue() }
    }

    /// Chimes and speaks for the check just earned. The microphone would
    /// hear that, so the session ignores it until it's over.
    private func playCue() {
        guard let cue, cue.makesSound, let text = session.checkAnnouncement else { return }
        session.isPaused = true
        cueTask = Task { [weak self] in
            await cue.play(announcing: text)
            guard !Task.isCancelled else { return }     // `endCue()` has resumed it
            self?.session.isPaused = false
        }
    }

    /// Stops waiting for the cue: the audio has stopped.
    private func endCue() {
        cueTask?.cancel()
        cueTask = nil
        session.isPaused = false
    }

    /// Clears every check and the note on screen; see `TunerSession.startOver()`.
    func startOver() {
        session.startOver()
    }
}
