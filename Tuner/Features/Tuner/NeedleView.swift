import SwiftUI

/// A tuner's dial: an arc from -50 to +50 cents with a needle that pivots
/// from the bottom. Flat swings left, sharp swings right, and a green band
/// at the top marks in tune.
struct NeedleView: View {

    let cents: Double
    let inTune: Bool

    /// Nothing is being heard: the needle rests at 0, faint, so the dial
    /// is there but doesn't claim a reading (or look in tune).
    var isResting = false

    /// Half-width of the green band at 0. Matches the view model's
    /// default `inTuneCents`.
    var inTuneCents: Double = 2

    var body: some View {
        GeometryReader { geometry in
            let dial = Dial(size: geometry.size)

            ZStack {
                DialTicks(dial: dial)
                    .stroke(.primary.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

                InTuneBand(dial: dial, halfWidthCents: inTuneCents)
                    .stroke(Color.inTune, style: StrokeStyle(lineWidth: 6, lineCap: .round))

                labels(dial)

                needle(dial)

                Circle()
                    .fill(Color.outOfTune)
                    .frame(width: 16, height: 16)
                    .position(dial.pivot)
            }
        }
        .aspectRatio(2, contentMode: .fit)
        .frame(maxWidth: 420)
        .accessibilityHidden(true)      // the cents text says the same thing
    }

    private func needle(_ dial: Dial) -> some View {
        let length = dial.radius - 6
        return Capsule()
            .fill(isResting ? Color.primary.opacity(0.2) : inTune ? Color.inTune : Color.outOfTune)
            .frame(width: 4, height: length)
            .rotationEffect(DialScale.angle(for: cents), anchor: .bottom)
            .position(x: dial.pivot.x, y: dial.pivot.y - length / 2)
            .animation(.smooth(duration: 0.2), value: cents)
            .animation(.easeInOut(duration: 0.2), value: inTune)
            .animation(.easeInOut(duration: 0.3), value: isResting)
    }

    @ViewBuilder private func labels(_ dial: Dial) -> some View {
        ForEach([-50, -25, 0, 25, 50], id: \.self) { mark in
            Text(mark == 0 ? "0" : mark.formatted(.number.sign(strategy: .always())))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .position(dial.point(cents: Double(mark), radius: dial.radius + 14))
        }
        Text("♭")
            .font(.title2)
            .foregroundStyle(.secondary)
            .position(dial.point(cents: -DialScale.range, radius: dial.radius * 0.55))
        Text("♯")
            .font(.title2)
            .foregroundStyle(.secondary)
            .position(dial.point(cents: DialScale.range, radius: dial.radius * 0.55))
    }
}

/// The dial's scale: how cents map to angles. Nonisolated because shapes
/// draw off the main actor.
nonisolated enum DialScale {
    /// Cents at each end of the dial.
    static let range = 50.0

    /// Degrees from straight up to either end of the dial.
    static let sweep = 60.0

    /// The needle's angle from straight up, clockwise: flat is negative.
    /// Pinned at the ends beyond ±50 cents.
    static func angle(for cents: Double) -> Angle {
        .degrees(min(max(cents, -range), range) / range * sweep)
    }
}

/// Where the dial sits in its frame: pivot at the bottom middle, arc
/// radius as big as fits with room for the labels above it.
nonisolated private struct Dial {
    let pivot: CGPoint
    let radius: CGFloat

    init(size: CGSize) {
        pivot = CGPoint(x: size.width / 2, y: size.height - 8)
        let labelRoom: CGFloat = 30
        let fitsHeight = pivot.y - labelRoom
        let fitsWidth = (size.width / 2 - labelRoom) / sin(DialScale.sweep * .pi / 180)
        radius = max(0, min(fitsHeight, fitsWidth))
    }

    /// The point `radius` from the pivot, in the direction of `cents`.
    func point(cents: Double, radius: CGFloat) -> CGPoint {
        let radians = DialScale.angle(for: cents).radians
        return CGPoint(x: pivot.x + radius * sin(radians),
                       y: pivot.y - radius * cos(radians))
    }
}

/// Ticks every 5 cents; longer at every 25, longest at 0.
nonisolated private struct DialTicks: Shape {
    let dial: Dial

    func path(in rect: CGRect) -> Path {
        Path { path in
            for cents in stride(from: -50, through: 50, by: 5) {
                let length: CGFloat = cents == 0 ? 20 : cents % 25 == 0 ? 14 : 7
                path.move(to: dial.point(cents: Double(cents), radius: dial.radius))
                path.addLine(to: dial.point(cents: Double(cents), radius: dial.radius - length))
            }
        }
    }
}

/// The in-tune zone: a short arc either side of 0, just outside the ticks.
nonisolated private struct InTuneBand: Shape {
    let dial: Dial
    let halfWidthCents: Double

    func path(in rect: CGRect) -> Path {
        // Angles here are measured from 3 o'clock; the dial's from 12.
        let up = Angle.degrees(-90)
        let half = DialScale.angle(for: halfWidthCents)
        return Path { path in
            path.addArc(center: dial.pivot, radius: dial.radius + 3,
                        startAngle: up - half, endAngle: up + half, clockwise: false)
        }
    }
}

#Preview("Dial") {
    VStack(spacing: 32) {
        NeedleView(cents: -18, inTune: false)
        NeedleView(cents: 1, inTune: true)
        NeedleView(cents: 70, inTune: false)
        NeedleView(cents: 0, inTune: false, isResting: true)
    }
    .padding()
    .background { SunburstBackground() }
}
