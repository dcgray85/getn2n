import SwiftUI

/// A sunburst like a cherry-burst guitar finish: bare maple in the middle,
/// going amber, then red, to a deep oxblood at the edges, with faint wood
/// grain showing through.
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
        .overlay {
            // Multiplied in, so the grain darkens what's under it: plain on
            // the light maple, nearly lost in the dark red, like grain under
            // a tinted finish.
            WoodGrain()
                .blendMode(.multiply)
                .opacity(0.09)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Lengthwise wood grain: wavy, nearly parallel lines with uneven spacing
/// and weight. Neighboring lines share most of their wave, as real grain
/// does. Drawn from a fixed seed, so it looks the same every launch.
struct WoodGrain: View {

    /// The darker lines of the grain: a warm brown.
    private static let grainColor = Color(red: 0.36, green: 0.20, blue: 0.09)

    var body: some View {
        Canvas { context, size in
            var random = SeededRandom(seed: 0x6D61_706C_65)    // "maple"
            var x: CGFloat = -24

            while x < size.width + 24 {
                let weight = random.next(in: 0.4...1.8)
                let strength = random.next(in: 0.2...1.0)
                let phase = random.next(in: 0...(2 * .pi))
                let wobble = random.next(in: 0.2...1.0)

                // Now and then a broad, faint band, like a growth ring.
                let band: (width: CGFloat, strength: CGFloat)? =
                    random.next(in: 0...1) < 0.18
                    ? (random.next(in: 5...14), random.next(in: 0.15...0.35))
                    : nil

                var path = Path()
                var y: CGFloat = -12
                path.move(to: CGPoint(x: x + Self.drift(x: x, y: y, phase: phase, wobble: wobble), y: y))
                while y < size.height + 12 {
                    y += 8
                    path.addLine(to: CGPoint(x: x + Self.drift(x: x, y: y, phase: phase, wobble: wobble), y: y))
                }
                if let band {
                    context.stroke(path,
                                   with: .color(Self.grainColor.opacity(band.strength)),
                                   lineWidth: band.width)
                }
                context.stroke(path,
                               with: .color(Self.grainColor.opacity(strength)),
                               lineWidth: weight)

                // Tight lines in places, open in others.
                x += random.next(in: 2.5...12)
            }
        }
        .blur(radius: 0.7)      // soft, like grain under a finish, not ink
        .allowsHitTesting(false)
    }

    /// How far a grain line at `x` has wandered sideways at height `y`.
    /// The first wave is shared by neighbors (it changes slowly with `x`);
    /// the second is each line's own wiggle, kept small and slow so lines
    /// don't cross, as real grain never does.
    private static func drift(x: CGFloat, y: CGFloat, phase: CGFloat, wobble: CGFloat) -> CGFloat {
        let shared = 9 * sin(y / 170 + x / 110) + 4 * sin(y / 61 + x / 47)
        let own = wobble * sin(y / 95 + phase)
        return shared + own
    }
}

/// A small seeded random generator (SplitMix64), so the grain is the same
/// on every draw and every launch.
nonisolated struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A value spread evenly over `range`.
    mutating func next(in range: ClosedRange<CGFloat>) -> CGFloat {
        let unit = CGFloat(next() >> 11) / CGFloat(1 << 53)
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }
}

#Preview {
    SunburstBackground()
}

#Preview("Grain alone") {
    WoodGrain()
        .background(.white)
        .ignoresSafeArea()
}
