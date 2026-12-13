import AppIntents
import SwiftUI

/// Everything the desktop widget shows, worked out ahead of time so its views need no stores.
struct WidgetSnapshot {
    struct Card: Identifiable {
        let id: String
        let group, detail, symbol: String
        let done, started, counts: Bool
    }

    var palette: Palette
    var dateLine: String
    var city: City?
    var waterfront: Bool
    var cards: [Card]
    var week: [(letter: String, part: Double)]
    /// The prayer day the cards belong to, so a tick always lands on the day shown.
    var day: String

    var total: Int { cards.filter(\.counts).count }
    var done: Int { cards.filter { $0.counts && $0.done }.count }
    /// The earliest one whose time has come and isn't ticked yet.
    var next: Card? { cards.first { $0.counts && $0.started && !$0.done } }
    var count: String { done == total ? "All done" : "\(done) of \(total)" }
}

/// The sunnah tracker as a desktop widget: the open notch's sky, skyline, title, glowing line
/// and cards, composed for each macOS widget size.
struct HaloWidget: View {
    enum Size: String, CaseIterable {
        case small, medium, large

        /// The sizes the design was drawn at. macOS decides the real ones.
        var designed: CGSize {
            switch self {
            case .small: CGSize(width: 170, height: 170)
            case .medium: CGSize(width: 364, height: 170)
            case .large: CGSize(width: 364, height: 382)
            }
        }
    }

    let size: Size
    let data: WidgetSnapshot
    let points: CGSize
    private var accent: Color { data.palette.accentColor }
    /// Taraweeh makes nine cards, in three shorter rows.
    private var ramadan: Bool { data.cards.count == 9 }

    var body: some View {
        Group {
            switch size {
            case .small: small
            case .medium: medium
            case .large: large
            }
        }
        .frame(width: points.width, height: points.height, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    /// The scene behind the content, filling the widget.
    @ViewBuilder var background: some View {
        switch size {
        case .small: scene(horizon: points.height - 58)
        // The city stands beside the cards, not behind their text.
        case .medium: scene(horizon: points.height - 32, cityEnd: 126)
        case .large: scene(horizon: 76 + gap)
        }
    }

    /// The stretch of skyline above the cards; it gives way first when the widget is short.
    private var gap: CGFloat { max(48, (ramadan ? 62 : 92) - max(0, 382 - points.height) * 0.6) }

    // MARK: Sizes

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            title(19)
            Text(data.count).modifier(Quiet(size: 12)).contentTransition(.numericText(value: Double(data.done)))
                .padding(.top, 2)
            WidgetLine(value: Double(data.done) / Double(max(1, data.total)), color: accent)
                .padding(.top, 8)
            Spacer(minLength: 0)
            if let next = data.next { tick(next) { nextCard(ticked: $0) } } else { nextCard(ticked: false) }
        }
        .padding([.horizontal, .top], 16)
        .padding(.bottom, 12)
    }

    /// One wide card with whatever is next to pray.
    private func nextCard(ticked: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: ticked ? "checkmark.circle.fill" : data.next?.symbol ?? "checkmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent)
            Text(data.next.map { $0.group + " · " + $0.detail } ?? "Nothing due")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .modifier(CardBody(accent: ticked ? accent : nil))
        .padding(.horizontal, -4)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                title(19)
                Text(data.count).modifier(Quiet(size: 12)).contentTransition(.numericText(value: Double(data.done)))
                    .padding(.top, 2)
                WidgetLine(value: Double(data.done) / Double(max(1, data.total)), color: accent)
                    .padding(.top, 8)
            }
            .padding(.top, 4)
            .frame(width: 100)
            grid.frame(maxHeight: .infinity)
        }
        .padding(.leading, 16)
        .padding([.trailing, .vertical], 12)
    }

    private var large: some View {
        VStack(spacing: 0) {
            HStack {
                Text(data.dateLine).modifier(Quiet(size: 11))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            HStack(alignment: .firstTextBaseline) {
                title(23)
                Spacer(minLength: 8)
                Text(data.count).modifier(Quiet(size: 12)).contentTransition(.numericText(value: Double(data.done)))
            }
            .padding(.horizontal, 10)
            .padding(.top, 9)
            WidgetLine(value: Double(data.done) / Double(max(1, data.total)), color: accent)
                .padding(.horizontal, 10)
                .padding(.top, 9)
            Color.clear.frame(height: gap)
            grid.frame(maxHeight: .infinity)
            week.padding(.top, 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    // MARK: Parts

    private func title(_ points: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: points * 0.33) {
            Image(systemName: data.done == data.total ? "checkmark.seal.fill" : "moon.stars.fill")
                .font(.system(size: points * 0.65, weight: .semibold))
                .foregroundStyle(accent)
            Text("Sunnah")
                .font(.system(size: points, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .fixedSize()
        }
    }

    private var grid: some View {
        let columns = ramadan ? 3 : 4
        return VStack(spacing: 4) {
            ForEach(Array(stride(from: 0, to: data.cards.count, by: columns)), id: \.self) { from in
                HStack(spacing: 4) {
                    ForEach(data.cards[from..<min(from + columns, data.cards.count)]) { c in tick(c) { card(c, done: $0) } }
                }
            }
        }
    }

    /// Makes a card tick its prayer when clicked. A toggle, because WidgetKit draws both of its
    /// states ahead of time and flips between them at once, before the widget reloads.
    private func tick<V: View>(_ c: WidgetSnapshot.Card, @ViewBuilder label: @escaping (Bool) -> V) -> some View {
        Toggle(SunnahItem(rawValue: c.id)?.title ?? c.detail, isOn: c.done, intent: ToggleSunnah(item: c.id, day: data.day))
            .toggleStyle(CardToggle(card: label))
    }

    private func card(_ c: WidgetSnapshot.Card, done: Bool) -> some View {
        // In the short rows the icon sits beside the name instead of above it.
        let short = ramadan && size == .medium
        let top = short ? AnyLayout(HStackLayout(spacing: 3)) : AnyLayout(VStackLayout(spacing: 3))
        return VStack(spacing: 3) {
          top {
            Image(systemName: done ? "checkmark.circle.fill" : c.symbol)
                .font(.system(size: done ? 11 : 9, weight: .semibold))
                .foregroundStyle(done ? accent : .white.opacity(0.65))
                .frame(height: 12)
            Text(c.group)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(done ? 1 : 0.75))
          }
            Text(c.detail)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, short ? 5 : 2)
        .opacity(c.started || done ? 1 : 0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(CardBody(accent: done ? accent : nil))
    }

    private var week: some View {
        HStack(spacing: 10) {
            ForEach(Array(data.week.enumerated()), id: \.offset) { i, d in
                let isToday = i == data.week.count - 1
                VStack(spacing: 5) {
                    Text(d.letter)
                        .font(.system(size: 9.5, weight: isToday ? .bold : .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(isToday ? 1 : 0.65))
                    Capsule().fill(.white.opacity(0.16))
                        .overlay(alignment: .leading) {
                            GeometryReader { g in Capsule().fill(accent).frame(width: g.size.width * d.part) }
                        }
                        .clipShape(Capsule())
                        .frame(height: 3)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .modifier(CardBody(accent: nil))
    }

    /// The notch's sky with the city on the horizon. The ground below settles into the soft
    /// tone the notch's glass has, since a widget can't see through to the desktop.
    private func scene(horizon: CGFloat, cityEnd: CGFloat? = nil) -> some View {
        let p = data.palette, full = points, rise: CGFloat = 62
        let ground = p.hills[1].mix(p.skyBottom, 0.45).mix(RGB(0x8A8A96), 0.22).color
        return ZStack(alignment: .topLeading) {
            SkyBackground(palette: p, notchHeight: 14, reduceTransparency: false, highContrast: false, still: true)
            Landscape(palette: p, seed: 1, horizon: rise, city: data.city, waterfront: data.waterfront, still: true)
                // Beside cards the whole city fits the open part, so its landmark isn't behind them.
                .frame(width: cityEnd.map { $0 + 20 } ?? full.width + 40, height: rise + full.height - horizon)
                .mask(alignment: .leading) {
                    if let cityEnd {
                        HStack(spacing: 0) {
                            Color.white.frame(width: cityEnd - 14)   // the drawing starts 20 pt off the left edge
                            LinearGradient(colors: [.white, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 34)
                        }
                    } else {
                        Color.white
                    }
                }
                .offset(x: -20, y: horizon - rise)
            LinearGradient(stops: [.init(color: ground.opacity(0), location: 0),
                                   .init(color: ground.opacity(0.75), location: 0.4),
                                   .init(color: ground.opacity(0.95), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: full.width, height: full.height - horizon)
                .offset(y: horizon)
        }
        .frame(width: full.width, height: full.height, alignment: .topLeading)
        .clipped()
    }
}

private struct CardToggle<V: View>: ToggleStyle {
    let card: (Bool) -> V
    // Only the look: WidgetKit makes it clickable and flips it. A button in here would take the
    // click itself, and the card would wait for the whole widget to be redrawn.
    func makeBody(configuration: Configuration) -> some View {
        card(configuration.isOn).contentShape(Rectangle())
    }
}

/// Secondary text, as beside the notch.
private struct Quiet: ViewModifier {
    let size: CGFloat
    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.7))
            .lineLimit(1)
    }
}

/// The notch's glass card, painted: widgets can't use live glass inside themselves.
private struct CardBody: ViewModifier {
    let accent: Color?
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        content
            .background {
                shape.fill(.black.opacity(0.3))
                shape.fill(LinearGradient(colors: [.white.opacity(0.1), .white.opacity(0.05)],
                                          startPoint: .top, endPoint: .bottom))
                if let accent { shape.fill(accent.opacity(0.38)) }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.07)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                if let accent { shape.strokeBorder(accent.opacity(0.65), lineWidth: 1) }
            }
    }
}

/// The notch's glowing line.
private struct WidgetLine: View {
    let value: Double
    let color: Color

    var body: some View {
        GeometryReader { g in
            let w = g.size.width * value
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                if value > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: [color.opacity(0.6), color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: w)
                        .shadow(color: color.opacity(0.6), radius: 4)
                    Circle().fill(.white).frame(width: 6, height: 6)
                        .shadow(color: color.opacity(0.9), radius: 4)
                        .offset(x: min(w - 3, g.size.width - 6))
                }
            }
            .frame(height: 3)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 6)
    }
}

extension SunnahItem {
    var widgetDetail: String {
        switch self {
        case .fajrBefore: "2 before"
        case .dhuhrBefore: "4 before"
        case .dhuhrAfter, .maghribAfter, .ishaAfter: "2 after"
        case .duha, .witr, .taraweeh, .qiyam: title
        }
    }

    var widgetSymbol: String {
        switch self {
        case .fajrBefore: PrayerKind.fajr.symbol
        case .duha: PrayerKind.sunrise.symbol
        case .dhuhrBefore, .dhuhrAfter: PrayerKind.dhuhr.symbol
        case .maghribAfter: PrayerKind.maghrib.symbol
        case .ishaAfter, .witr, .taraweeh, .qiyam: PrayerKind.isha.symbol
        }
    }
}
