import SwiftUI

@main struct TunerApp: App {
    
    @State private var appEnvironment = AppEnvironment()
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appEnvironment)
        }
    }
}
