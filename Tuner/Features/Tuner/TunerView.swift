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
    var body: some View {
        Text("Tuner")
            .padding()
//            .task {
//                guard await AVAudioApplication.requestRecordPermission() else {
//                    print("Microphone permission denied")
//                    return
//                }
//                let mic = MicrophoneSource()
//                do {
//                    let audio = try await mic.start()
//                    print("Sample rate:", audio.sampleRate)
//                    for await chunk in audio.chunks.prefix(20) {
//                        print("chunk:", chunk.count, "samples, level:", vDSP.rootMeanSquare(chunk))
//                    }
//                    mic.stop()
//                } catch {
//                    print("Mic error: ", error)
//                }
//            }
    }
}

#Preview {
    TunerView()
}
