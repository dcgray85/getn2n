import SwiftUI

struct RootView: View {
    
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase
    
    var body: some View {
        Group {
            switch environment.micPermission {
            case .undetermined:
                MicPermissionView { await environment.requestMicPermission() }
            case .denied:
                MicDeniedView()
            case .granted:
                TunerView(source: environment.audioSource)
            }
        }
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment.preview())
}

