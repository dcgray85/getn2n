import SwiftUI

struct RootView: View {
    
    @Environment(AppEnvironment.self) private var environment
    
    var body: some View {
        TunerView(source: environment.audioSource)
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment())
}

