import SwiftUI

/// Closed state: next prayer on the left wing, countdown on the right, and a glowing
/// progress line in a thin strip under the notch.
struct CollapsedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    let palette: Palette

    var body: some View {
        // The current prayer, the time left in it, and a bar that empties as it runs out.
        let window = store.window(at: store.now)
        let accent = palette.accentColor
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: window?.kind.symbol ?? "location")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                        .shadow(color: accent.opacity(0.7), radius: 3)
                    Text(window?.kind.windowTitle ?? "Locating")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .frame(width: NotchState.wing)

                Color.clear.frame(width: state.notchSize.width)

                Text(window.map { store.countdown(to: $0.end, compact: true) } ?? "")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.92))
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Motion.snappy, value: store.now)
                    .frame(width: NotchState.wing)
            }
            .frame(height: state.notchSize.height)

            // Sits low in the strip and glows downward, so none of its light is lost
            // behind the hardware notch above it.
            GlowBar(progress: 1 - (window?.progress ?? 0), color: accent, height: 2, drop: 1.5, bloom: 0.85)
                .padding(.horizontal, 18)
                .padding(.bottom, 1)
                .frame(height: NotchState.chin, alignment: .bottom)
        }
    }
}

/// A thin progress line with a bright head. Glides a second at a time; jumps (a new prayer,
/// scrubbing) are applied without animation so it never swings wildly.
struct GlowBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 3
    var trackOpacity: Double = 0.12
    var animated = true
    /// Pushes the glow below the line instead of evenly around it.
    var drop: CGFloat = 0
    /// Strength of the wide outer glow (0 = none).
    var bloom: Double = 0
    @ViewState private var shown: Double = -1

    var body: some View {
        GeometryReader { g in
            let value = shown < 0 ? progress : shown
            let w = max(height, g.size.width * value)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(trackOpacity))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.6), color],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: w)
                    .shadow(color: color.opacity(0.6), radius: drop > 0 ? 3 : 4, y: drop)
                    // A wider, softer bloom so the line reads as lit, not just coloured.
                    .shadow(color: color.opacity(bloom), radius: 9, y: drop * 2)
                Circle()
                    .fill(.white)
                    .frame(width: height * 2, height: height * 2)
                    .shadow(color: color.opacity(0.9), radius: drop > 0 ? 3 : 4, y: drop)
                    .offset(x: w - height)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: height * 2)
        .onAppear { shown = progress }
        .onChange(of: progress) { old, new in
            if animated && abs(new - old) < 0.02 {
                withAnimation(.linear(duration: 1)) { shown = new }
            } else {
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { shown = new }
            }
        }
    }
}

/// Minimal closed state: no text, no time. Just a line that traces the notch's outline and
/// drains, from both top ends toward the bottom centre, as the current prayer's time runs out.
struct MinimalCollapsedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    let palette: Palette
    @ViewState private var shown: Double = -1

    var body: some View {
        let window = store.window(at: store.now)
        let remaining = 1 - (window?.progress ?? 0)
        let value = shown < 0 ? remaining : shown
        let accent = palette.accentColor
        let inset = NotchState.band / 2
        ZStack {
            ForEach([false, true], id: \.self) { mirrored in
                NotchTrace(bottomRadius: 10, mirrored: mirrored)
                    .stroke(.white.opacity(0.1), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                NotchTrace(bottomRadius: 10, mirrored: mirrored)
                    .trim(from: 0, to: value)
                    .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .shadow(color: accent.opacity(store.isApproaching ? 0.95 : 0.75), radius: 3, y: 1)
                    .shadow(color: accent.opacity(0.85), radius: 9, y: 3)
            }
        }
        .padding(.horizontal, inset)
        .padding(.bottom, inset)
        .onAppear { shown = remaining }
        .onChange(of: remaining) { old, new in
            if abs(new - old) < 0.02 {
                withAnimation(.linear(duration: 1)) { shown = new }
            } else {
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { shown = new }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Half of the notch outline, from the bottom centre round the corner and up the side to the
/// top. Trimmed from 0, the remaining line stays anchored at the bottom centre.
struct NotchTrace: Shape {
    var bottomRadius: CGFloat
    var mirrored: Bool

    func path(in rect: CGRect) -> Path {
        let r = min(bottomRadius, rect.height, rect.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r),
                       control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        guard mirrored else { return p }
        let flip = CGAffineTransform(translationX: rect.midX * 2, y: 0).scaledBy(x: -1, y: 1)
        return p.applying(flip)
    }
}
