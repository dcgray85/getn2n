import SwiftUI

struct RootView: View {
    var body: some View {
        TunerView()
    }
}

#Preview {
    RootView()
        .environment(AppEnvironment())
}

