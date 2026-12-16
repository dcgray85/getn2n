import SwiftUI

/// A sunburst like a cherry-burst guitar finish: bare maple in the middle,
/// going amber, then red, to a deep oxblood at the edges.
struct SunburstBackground: View {

    var body: some View {
        EllipticalGradient(
            stops: [
                .init(color: Color(red: 0.94, green: 0.77, blue: 0.55), location: 0.00), // maple
                .init(color: Color(red: 0.89, green: 0.65, blue: 0.40), location: 0.30), // honey
                .init(color: Color(red: 0.80, green: 0.42, blue: 0.22), location: 0.52), // amber
                .init(color: Color(red: 0.62, green: 0.17, blue: 0.10), location: 0.72), // red
                .init(color: Color(red: 0.36, green: 0.06, blue: 0.05), location: 0.88), // deep red
                .init(color: Color(red: 0.18, green: 0.03, blue: 0.03), location: 1.00), // oxblood
            ],
            center: .center,
            startRadiusFraction: 0,
            endRadiusFraction: 0.75
        )
        .ignoresSafeArea()
    }
}

#Preview {
    SunburstBackground()
}
