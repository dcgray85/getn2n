//
//  CheckCue.swift
//  Tuner
//
//  The sounds the app makes when a string earns its check: a chime, and for
//  VoiceOver, a sentence saying which string.
//

import AVFoundation
import SwiftUI

/// Makes a sound when a string earns its check.
protocol CheckCue: AnyObject {
    /// Whether `play(announcing:)` would make a sound now.
    var makesSound: Bool { get }

    /// Plays the cue. Returns once the microphone has stopped hearing it.
    /// - Parameter text: What a screen reader should say. It starts with
    ///   the note's letter.
    func play(announcing text: String) async
}

/// The app's cue: a chime, if it's on, then an announcement if VoiceOver is.
final class ChimeCue: CheckCue {

    /// The chime is on. VoiceOver's announcement doesn't depend on it.
    var isChimeOn = true

    var makesSound: Bool { isChimeOn || UIAccessibility.isVoiceOverRunning }

    /// The chime's length, before anything is said.
    static let chimeLength = Duration.milliseconds(350)

    /// How long the tuner still hears a sound after it ends: the analyzer's
    /// window (a third of a second), and a little for the speaker's delay.
    private static let tail = Duration.milliseconds(400)

    /// The longest to wait for VoiceOver to finish. It doesn't say when an
    /// announcement is dropped, and the tuner mustn't stay deaf.
    private static let longestSpeech = Duration.seconds(8)

    private(set) lazy var player: AVAudioPlayer? = {
        guard let url = Bundle.main.url(forResource: "chime", withExtension: "wav") else { return nil }
        return try? AVAudioPlayer(contentsOf: url)
    }()

    func play(announcing text: String) async {
        if isChimeOn, let player {
            player.currentTime = 0
            player.play()
            try? await Task.sleep(for: Self.chimeLength)
        }
        if UIAccessibility.isVoiceOverRunning, !Task.isCancelled {
            await announce(text)
        }
        try? await Task.sleep(for: Self.tail)
    }

    /// Has VoiceOver say `text`, and waits until it has.
    private func announce(_ text: String) async {
        var announcement = AttributedString(text)
        // Ahead of whatever VoiceOver was reading.
        announcement.accessibilitySpeechAnnouncementPriority = .high
        // The note is a letter: "A on the fifth string" isn't the word "a".
        if !text.isEmpty {
            let second = announcement.index(afterCharacter: announcement.startIndex)
            announcement[announcement.startIndex..<second].accessibilitySpeechSpellsOutCharacters = true
        }

        // Sleeps until VoiceOver says it has finished, or for the longest wait.
        let speech = Task { _ = try? await Task.sleep(for: Self.longestSpeech) }
        let observer = NotificationCenter.default.addObserver(
            forName: UIAccessibility.announcementDidFinishNotification, object: nil, queue: .main
        ) { _ in speech.cancel() }
        defer { NotificationCenter.default.removeObserver(observer) }

        AccessibilityNotification.Announcement(announcement).post()
        await withTaskCancellationHandler {
            await speech.value
        } onCancel: {
            speech.cancel()
        }
    }
}
