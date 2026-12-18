//
//  AppEnvironment.swift
//  Tuner
//
//  Created by Daniel Gray on 12/1/26.
//

import Foundation
import TunerDSP
import TunerMicrophone

@Observable
final class AppEnvironment {
    
    typealias MicPermission = MicrophonePermission
    
    let audioSource: any AudioSource
    private(set) var micPermission: MicPermission
    private let needsMicPermission: Bool
    
    init(
        audioSource: any AudioSource = FakeAudioSource(),
        needsMicPermission: Bool = true
    ) {
        self.audioSource = audioSource
        self.needsMicPermission = needsMicPermission
        micPermission = needsMicPermission ? MicrophonePermission.current : .granted
    }
    
    /// The real app: the microphone, which needs permission.
    static func live() -> AppEnvironment {
        #if DEBUG
        // Screenshot mode: a scripted fake string, no mic, no permission prompt.
        if let fake = ScreenshotMode.audioSource() {
            return AppEnvironment(audioSource: fake, needsMicPermission: false)
        }
        #endif
        return AppEnvironment(audioSource: MicrophoneSource(), needsMicPermission: true)
    }
    
    /// Previews: the fake string, no permission needed.
    static func preview() -> AppEnvironment {
        AppEnvironment(audioSource: FakeAudioSource(), needsMicPermission: false)
    }
    
    /// Shows the system alert (first time only), then records the answer.
    func requestMicPermission() async {
        _ = await MicrophonePermission.request()
        refreshMicPermission()
    }
    
    /// Re-reads the current setting, e.g. after the user visits Settings.
    func refreshMicPermission() {
        guard needsMicPermission else { return }
        micPermission = MicrophonePermission.current
    }
}
