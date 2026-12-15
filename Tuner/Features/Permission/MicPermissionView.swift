//
//  MicPermissionView.swift
//  Tuner
//
//  Created by Daniel Gray on 12/7/26.
//

import SwiftUI

/// Shown before the app has asked for the microphone.
struct MicPermissionView: View {
    
    let onAllow: () async -> Void
    
    var body: some View {
        ContentUnavailableView {
            Label("Microphone needed", systemImage: "mic")
        } description: {
            Text("Tuner listens to your guitar through the microphone. Nothing is recorded or saved.")
        } actions: {
            Button("Allow Microphone") {
                Task { await onAllow() }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

/// Shown when the user has said no.  Only the Settings app can change that.
struct MicDeniedView: View {
    
    @Environment(\.openURL) private var openURL
    
    var body: some View {
        ContentUnavailableView {
            Label("Microphone is off", systemImage: "mic.slash")
        } description: {
            Text("To tune, turn on Microphone for Tuner in Settings.")
        } actions: {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

#Preview("Asking") {
    MicPermissionView(onAllow: {})
}

#Preview("Denied") {
    MicDeniedView()
}
