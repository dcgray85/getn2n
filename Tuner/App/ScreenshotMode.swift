//
//  ScreenshotMode.swift
//  Tuner
//
//  Debug builds only: launch with a script of pitches instead of the
//  microphone, so App Store screenshots show exact, repeatable states.
//

#if DEBUG
import Foundation
import TunerDSP

/// Launch arguments (they land in UserDefaults automatically):
///
///     -screenshot "45:0"                          A2 in tune
///     -screenshot "40:0,45:0,50:-18"              E and A tuned, D 18 cents flat
///     -screenshot "40:0,45:0,50:0,55:0,59:0,64:0" every string tuned
///     -tuningName "Drop D"                        start in that tuning
///     -twelveString YES                           on a 12-string guitar
///
/// Each step is `<MIDI note>:<cents>`, played for 1.5 s; the last one holds.
/// With `-screenshot`, the app skips the microphone and its permission prompt.
enum ScreenshotMode {

    static func audioSource(from defaults: UserDefaults = .standard) -> FakeAudioSource? {
        guard let script = defaults.string(forKey: "screenshot") else { return nil }
        let steps = script.split(separator: ",").compactMap(step(from:))
        return steps.isEmpty ? nil : FakeAudioSource(steps: steps)
    }

    /// Parses one `<MIDI note>:<cents>` step; cents may be omitted (0).
    static func step(from text: Substring) -> FakeAudioSource.Step? {
        let parts = text.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = parts.first, let midi = Int(first) else { return nil }
        let cents = parts.count > 1 ? Double(parts[1]) ?? 0 : 0
        return FakeAudioSource.Step(note: Note(midiNumber: midi), cents: cents)
    }
}
#endif
