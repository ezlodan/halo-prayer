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
                    Text(window?.kind.title ?? "Locating")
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

            GlowBar(progress: 1 - (window?.progress ?? 0), color: accent, height: 2)
                .padding(.horizontal, 16)
                .frame(height: NotchState.chin, alignment: .top)
        }
    }
}

/// A thin progress line with a bright, blooming head.
struct GlowBar: View {
    let progress: Double
    let color: Color
    var height: CGFloat = 3
    var trackOpacity: Double = 0.12

    var body: some View {
        GeometryReader { g in
            let w = max(height, g.size.width * progress)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(trackOpacity))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.55), color, .white],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: w)
                    .shadow(color: color.opacity(0.9), radius: 3)
                    .shadow(color: color.opacity(0.6), radius: 8)
                Circle()
                    .fill(.white)
                    .frame(width: height * 2, height: height * 2)
                    .shadow(color: .white, radius: 2)
                    .shadow(color: color, radius: 6)
                    .offset(x: w - height)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .center)
            .animation(.easeInOut(duration: 0.8), value: progress)
        }
        .frame(height: height * 2)
    }
}
