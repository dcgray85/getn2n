//
//  AppEnvironment.swift
//  Tuner
//
//  Created by Daniel Gray on 12/1/26.
//

import Foundation
import AVFoundation

@Observable
final class AppEnvironment {
    
    enum MicPermission {
        case undetermined
        case denied
        case granted
    }
    
    let audioSource: any AudioSource
    private(set) var micPermission: MicPermission
    private let needsMicPermission: Bool
    
    init(
        audioSource: any AudioSource = FakeAudioSource(),
        needsMicPermission: Bool = true
    ) {
        self.audioSource = audioSource
        self.needsMicPermission = needsMicPermission
        micPermission = needsMicPermission ? Self.systemPermission() : .granted
    }
    
    /// The real app: the microphone, which needs permission.
    static func live() -> AppEnvironment {
        AppEnvironment(audioSource: MicrophoneSource(), needsMicPermission: true)
    }
    
    /// Previews: the fake string, no permission needed.
    static func preview() -> AppEnvironment {
        AppEnvironment(audioSource: FakeAudioSource(), needsMicPermission: false)
    }
    
    /// Shows the system alert (first time only), then records the answer.
    func requestMicPermission() async {
        _ = await AVAudioApplication.requestRecordPermission()
        refreshMicPermission()
    }
    
    /// Re-reads the current setting, e.g. after the user visits Settings.
    func refreshMicPermission() {
        guard needsMicPermission else { return }
        micPermission = Self.systemPermission()
    }
    
    private static func systemPermission() -> MicPermission {
        switch AVAudioApplication.shared.recordPermission {
        case .denied:   .denied
        case .granted:  .granted
        default:        .undetermined
        }
    }
}
