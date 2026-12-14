import SwiftUI

// What the Sunnah tab and its widget share: the symbols, the words, the week and the tick.

extension SunnahItem {
    /// The sign of the prayer it belongs to.
    var prayerSymbol: String {
        switch self {
        case .fajrBefore: PrayerKind.fajr.symbol
        case .duha: PrayerKind.sunrise.symbol
        case .dhuhrBefore, .dhuhrAfter: PrayerKind.dhuhr.symbol
        case .maghribAfter: PrayerKind.maghrib.symbol
        case .ishaAfter, .witr, .taraweeh, .qiyam: PrayerKind.isha.symbol
        }
    }

    /// Its name alone, where there's room to say how many beneath.
    var name: String {
        switch self {
        case .fajrBefore: "Before Fajr"
        case .dhuhrBefore: "Before Dhuhr"
        case .dhuhrAfter: "After Dhuhr"
        case .maghribAfter: "After Maghrib"
        case .ishaAfter: "After Isha"
        default: title
        }
    }
}

/// One day as a ring that closes as its prayers are prayed.
struct DayRing: View {
    let part: Double
    let accent: Color
    var size: CGFloat = 30
    var width: CGFloat = 4

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.14), lineWidth: width)
            Circle().trim(from: 0, to: part)
                .stroke(accent, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(width / 2)
        .frame(width: size, height: size)
    }
}

/// The last seven days, each a ring under its letter; today is the last.
struct WeekRings: View {
    let days: [(letter: String, part: Double)]
    let accent: Color
    var font: Font
    var size: CGFloat = 32

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days.indices, id: \.self) { i in
                VStack(spacing: 5) {
                    Text(days[i].letter)
                        .font(font)
                        .foregroundStyle(.white.opacity(i == days.count - 1 ? 1 : 0.6))
                    DayRing(part: days[i].part, accent: accent, size: size, width: size / 8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week")
    }
}

/// The mark at the end of a row.
struct Tick: View {
    let done: Bool
    let accent: Color
    let font: Font

    var body: some View {
        Image(systemName: done ? "checkmark.circle.fill" : "circle")
            .font(font)
            .foregroundStyle(done ? accent : .white.opacity(0.4))
            .contentTransition(.symbolEffect(.replace))
    }
}
