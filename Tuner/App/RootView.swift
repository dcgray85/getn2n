import SwiftUI
import TunerMicrophone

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
        // The sunburst is the same in light and dark mode, and its middle is
        // light maple, so the content always uses dark text.  The status bar
        // isn't changed: it sits on the dark edge and stays light.
        .environment(\.colorScheme, .light)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SunburstBackground() }
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment.preview())
}

