import SwiftUI
import Adhan

/// Open state: header, live sky with the sun's path, and the five prayers.
struct ExpandedView: View {
    @EnvironmentObject var store: PrayerStore
    @EnvironmentObject var state: NotchState
    let palette: Palette
    @ViewState private var hovered: PrayerKind?

    var body: some View {
        VStack(spacing: 0) {
            // Band beside the notch: Gregorian date left, Hijri date right.
            HStack(spacing: 0) {
                Text(store.gregorianLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: state.notchSize.width)
                Text(store.hijriLabel)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.5))
            .frame(height: state.notchSize.height)
            .padding(.horizontal, 26)

            if let today = store.today {
                VStack(spacing: 12) {
                    header
                    SkyScene(schedule: today, now: store.now, palette: palette,
                             next: store.nextPrayer?.kind, hovered: $hovered)
                        .frame(height: 122)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.white.opacity(0.08), lineWidth: 1))
                    chips(today)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            } else {
                EmptyLocationView()
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headline)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy, value: headline)
                Text(subline)
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            MadhabToggle(accent: palette.accent)
        }
    }

    private var headline: String {
        if let a = store.arrival { return "It’s time for \(a.title)" }
        guard let n = store.nextPrayer else { return "Prayer times" }
        return "\(n.kind.title) in \(store.countdown(to: n.time, compact: false))"
    }

    private var subline: String {
        var parts: [String] = []
        if let n = store.nextPrayer { parts.append(store.timeString(n.time)) }
        parts.append(store.placeName)
        parts.append(MethodChoice.shortLabel(store.resolvedMethod))
        return parts.joined(separator: "  ·  ")
    }

    // MARK: Prayer chips

    private func chips(_ today: DaySchedule) -> some View {
        HStack(spacing: 6) {
            ForEach(PrayerKind.prayers) { kind in
                PrayerChip(kind: kind,
                           time: store.timeString(today[kind]),
                           isNext: store.nextPrayer?.kind == kind,
                           isPast: today[kind] <= store.now && store.nextPrayer?.kind != kind,
                           isHovered: hovered == kind,
                           accent: palette.accent)
                    .pointerHover { inside in
                        withAnimation(Motion.snappy) {
                            if inside { hovered = kind } else if hovered == kind { hovered = nil }
                        }
                    }
            }
        }
    }
}

struct PrayerChip: View {
    let kind: PrayerKind
    let time: String
    let isNext: Bool
    let isPast: Bool
    let isHovered: Bool
    let accent: Color

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: kind.symbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isNext ? accent : .white.opacity(0.6))
                    .symbolEffect(.bounce, value: isHovered)
                Text(kind.title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
            Text(time)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(.white.opacity(isPast ? 0.4 : 0.95))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isNext ? accent.opacity(0.17) : .white.opacity(isHovered ? 0.1 : 0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isNext ? accent.opacity(0.55) : .white.opacity(isHovered ? 0.14 : 0), lineWidth: 1)
        )
        .scaleEffect(isHovered ? 1.05 : 1)
        .offset(y: isHovered ? -2 : 0)
    }
}

/// Shafiʿi / Hanafi Asr switch with a sliding pill.
struct MadhabToggle: View {
    @EnvironmentObject var store: PrayerStore
    let accent: Color
    @Namespace private var ns
    @ViewState private var hovered: Madhab?

    var body: some View {
        HStack(spacing: 6) {
            Text("ASR")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.35))
            HStack(spacing: 0) {
                ForEach([Madhab.shafi, Madhab.hanafi], id: \.self) { m in
                    let selected = store.madhab == m
                    Text(m == .shafi ? "Shafiʿi" : "Hanafi")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? Color.black.opacity(0.85) : .white.opacity(hovered == m ? 0.95 : 0.55))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background {
                            if selected {
                                Capsule().fill(accent)
                                    .shadow(color: accent.opacity(0.6), radius: 6)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            } else if hovered == m {
                                Capsule().fill(.white.opacity(0.08))
                            }
                        }
                        .contentShape(Capsule())
                        .pointerHover { inside in
                            withAnimation(Motion.snappy) {
                                if inside { hovered = m } else if hovered == m { hovered = nil }
                            }
                        }
                        .onTapGesture {
                            withAnimation(Motion.snappy) { store.madhab = m }
                        }
                }
            }
            .padding(3)
            .background(Capsule().fill(.white.opacity(0.07)))
        }
        .help("Shafiʿi, Maliki and Hanbali time Asr at a shadow of 1×; Hanafi at 2×.")
    }
}

struct EmptyLocationView: View {
    @EnvironmentObject var store: PrayerStore

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: store.locationDenied ? "location.slash" : "location.circle")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.6))
                .symbolEffect(.pulse, isActive: !store.locationDenied)
            Text(store.locationDenied ? "Location is off" : "Finding your location…")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("Set a city from the moon icon in the menu bar.")
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}
