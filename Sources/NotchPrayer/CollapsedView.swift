import SwiftUI

/// Closed state: small wings either side of the notch. Next prayer on the left, countdown on the right.
struct CollapsedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    let palette: Palette

    var body: some View {
        let next = store.nextPrayer
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                PhaseOrb(color: palette.accent, pulsing: store.isApproaching, size: 8)
                Text(next?.kind.title ?? (store.hasLocation ? "—" : "Locating"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .contentTransition(.opacity)
            }
            .frame(width: NotchState.wing, alignment: .center)

            Color.clear.frame(width: state.notchSize.width)

            Text(next.map { store.countdown(to: $0.time, compact: true) } ?? "")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.accent)
                .contentTransition(.numericText(countsDown: true))
                .animation(.snappy, value: store.now)
                .frame(width: NotchState.wing, alignment: .center)
        }
        .frame(height: state.notchSize.height)
        .animation(.easeInOut(duration: 1.2), value: palette)
    }
}

/// A glowing dot tinted by the time of day. Breathes in the last ten minutes before a prayer.
struct PhaseOrb: View {
    let color: Color
    let pulsing: Bool
    var size: CGFloat = 8

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .stroke(color.opacity(0.7), lineWidth: 1)
                    .frame(width: size, height: size)
                    .phaseAnimator([false, true]) { v, on in
                        v.scaleEffect(on ? 2.4 : 1).opacity(on ? 0 : 0.9)
                    } animation: { on in on ? .easeOut(duration: 1.4) : .linear(duration: 0.01) }
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .shadow(color: color.opacity(0.9), radius: 4)
                .shadow(color: color.opacity(0.5), radius: 9)
        }
        .frame(width: size * 2.6, height: size * 2.6)
    }
}
