//
//  AppEnvironment.swift
//  Tuner
//
//  Created by Daniel Gray on 12/1/26.
//

import Foundation

@Observable
final class AppEnvironment {
    
    let audioSource: any AudioSource
    
    init(audioSource: any AudioSource = FakeAudioSource()) {
        self.audioSource = audioSource
    }
}
