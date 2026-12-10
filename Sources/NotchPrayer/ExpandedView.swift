import SwiftUI

/// Open state, kept deliberately quiet: where you are and the madhab beside the notch,
/// one big prayer name with a progress bar, and the sun's path.
struct ExpandedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.colorSchemeContrast) private var contrast
    let palette: Palette

    var body: some View {
        let high = contrast == .increased
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: "location.fill").font(.system(size: 8.5, weight: .semibold))
                    Text(store.placeName).lineLimit(1).truncationMode(.tail)
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(high ? 0.95 : 0.6))
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: state.notchSize.width)

                MadhabFlip(accent: palette.accentColor)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: state.notchSize.height)
            .padding(.horizontal, 16)

            if let today = store.today {
                hero
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                SkyScene(schedule: today, palette: palette)
                    .frame(height: 104)
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
            } else {
                EmptyLocationView().frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var hero: some View {
        let t = scrub.time ?? store.now
        let window = store.window(at: t)
        let accent = palette.accentColor
        let title: String
        let symbol: String
        if scrub.snapped == .lastThird {
            title = "Last third"; symbol = "sparkles"
        } else {
            title = window?.kind.title ?? ""; symbol = window?.kind.symbol ?? "sun.max"
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                    .shadow(color: accent.opacity(0.9), radius: 6)
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: palette.glowColor.opacity(0.5), radius: 10)
                    .contentTransition(.opacity)
                Spacer(minLength: 8)
                Text(trailing(t))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(contrast == .increased ? 0.95 : 0.62))
                    .contentTransition(.numericText())
            }
            .animation(.snappy, value: title)

            GlowBar(progress: window?.progress ?? 0, color: accent, height: 3, trackOpacity: 0.2)
        }
    }

    private func trailing(_ t: Date) -> String {
        if scrub.isActive {
            let s = Int(t.timeIntervalSince(store.now)), a = abs(s)
            if a < 60 { return "now" }
            let h = a / 3600, m = (a % 3600) / 60
            let body = h > 0 ? "\(h) hr \(m) min" : "\(m) min"
            return s > 0 ? "in \(body)" : "\(body) ago"
        }
        guard let next = store.nextPrayer else { return "" }
        if let a = store.arrival { return "\(a.title) has begun" }
        return "\(next.kind.title) in \(store.countdown(to: next.time, compact: false))"
    }
}

struct EmptyLocationView: View {
    @EnvironmentObject var store: PrayerStore

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: store.locationDenied ? "location.slash" : "location.circle")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.7))
                .symbolEffect(.pulse, isActive: !store.locationDenied)
            Text(store.locationDenied ? "Location is off" : "Finding your location…")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("Set a city from the moon icon in the menu bar.")
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}
