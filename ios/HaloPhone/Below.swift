import Adhan
import SwiftUI
import WidgetKit

/// The sunnah log, shared with the widgets through the App Group.
@MainActor
final class SunnahStore: ObservableObject {
    @Published private(set) var log: SunnahLog
    private let defaults = HaloShared.defaults ?? .standard

    init() { log = SunnahLog(from: HaloShared.defaults ?? .standard) }

    func reload() { log = SunnahLog(from: defaults) }

    func toggle(_ item: SunnahItem, on day: Date) {
        log.toggle(item, day: SunnahLog.key(day))
        log.save(to: defaults)
        WidgetCenter.shared.reloadTimelines(ofKind: "SunnahWidget")
    }

    func part(_ day: Date) -> Double {
        let counted = SunnahDay.items(on: day).filter(\.counts)
        return Double(counted.filter(log.done(on: day).contains).count) / Double(max(1, counted.count))
    }
}

/// Everything under the notch, on black: today's sunnah, the tasbih, the Qibla, and how the
/// island looks. Each is one card in the notch's own card style; only the current moment and
/// what you've done take the accent.
struct BelowNotch: View {
    @EnvironmentObject var store: PhoneStore
    @Binding var showPlace: Bool

    var body: some View {
        LazyVStack(spacing: 14) {
            if store.today != nil { SunnahSection().id("sunnah") }
            TasbihCard().id("tasbih")
            QiblaCard().id("qibla")
            IslandSection().id("halo")
            SettingsSection(showPlace: $showPlace)
            Footer()
        }
    }
}

/// A card's title, as on the Mac widget: a filled symbol in the accent, the name, and a quiet
/// note or a control on the right.
struct SectionTitle<Accessory: View>: View {
    let symbol: String
    let title: String
    let trailing: String?
    let accent: Color
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(accent)
            Text(title)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(HaloType.body)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .contentTransition(.numericText())
            }
            accessory()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension SectionTitle where Accessory == EmptyView {
    init(symbol: String, title: String, trailing: String?, accent: Color) {
        self.init(symbol: symbol, title: title, trailing: trailing, accent: accent) { EmptyView() }
    }
}

// MARK: - Sunnah

/// Today's sunnah prayers as the Mac widget's cards: tap one when it's prayed. The week sits
/// underneath as seven quiet lines. No streaks: the point is the prayer, not the count.
struct SunnahSection: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var sunnah: SunnahStore
    @State private var showReasons = false

    var body: some View {
        let accent = store.steadyPalette.accentColor
        if let moment = store.sunnahDay {
            let day = moment.day
            let items = SunnahDay.items(on: day)
            let done = sunnah.log.done(on: day)
            let counted = items.filter(\.counts)
            let doneCount = counted.filter(done.contains).count
            let columns = items.count == 9 ? 3 : 4
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle(symbol: doneCount == counted.count ? "checkmark.seal.fill" : "moon.stars.fill", title: "Sunnah",
                             trailing: doneCount == counted.count ? "All done" : "\(doneCount) of \(counted.count)",
                             accent: accent) {
                    Button {
                        Haptics.flip()
                        showReasons = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(width: 28, height: 28)
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressDim())
                    .accessibilityLabel("Why the sunnah")
                }
                GlowBar(progress: Double(doneCount) / Double(max(1, counted.count)), color: accent, height: 3)
                    .padding(.top, 10)
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { from in
                        GridRow {
                            ForEach(items[from..<min(from + columns, items.count)]) { item in
                                card(item, done: done.contains(item), started: moment.hasStarted(item), accent: accent) {
                                    let was = done.contains(item)
                                    withAnimation(Motion.standard) { sunnah.toggle(item, on: day) }
                                    if !was && item.counts && doneCount + 1 == counted.count { Haptics.confirm() }
                                    else { Haptics.tick() }
                                }
                            }
                        }
                    }
                }
                .padding(.top, 14)
                week(today: day, accent: accent)
                    .padding(.top, 12)
            }
            .padding(16)
            .card()
            .sheet(isPresented: $showReasons) { SunnahReferenceSheet(items: items) }
        }
    }

    private func card(_ item: SunnahItem, done: Bool, started: Bool, accent: Color, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 3) {
                Image(systemName: done ? "checkmark.circle.fill" : item.symbol)
                    .font(.system(size: done ? 12 : 10, weight: .semibold))
                    .foregroundStyle(done ? accent : .white.opacity(0.65))
                    .frame(height: 13)
                    .contentTransition(.symbolEffect(.replace))
                Text(item.group)
                    .font(HaloType.caption)
                    .foregroundStyle(.white.opacity(done ? 1 : 0.75))
                Text(item.detail)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .opacity(started || done ? 1 : 0.55)
            .card(accent: done ? accent : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        // Touch and hold: why this one matters, without leaving the page.
        .contextMenu {
            Button(done ? "Mark as not prayed" : "Mark as prayed", systemImage: done ? "circle" : "checkmark.circle", action: tap)
        } preview: {
            SunnahReasonCard(item: item, accent: accent)
                .frame(width: 320)
                .padding(4)
                .background(Color.black)
                .environment(\.colorScheme, .dark)
        }
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(done ? .isSelected : [])
    }

    private func week(today: Date, accent: Color) -> some View {
        let cal = Calendar.current
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        let letters = cal.veryShortStandaloneWeekdaySymbols
        return HStack(spacing: 10) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                let isToday = i == days.count - 1
                VStack(spacing: 5) {
                    Text(letters[cal.component(.weekday, from: d) - 1])
                        .font(.system(size: 9.5, weight: isToday ? .bold : .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(isToday ? 1 : 0.6))
                    Capsule().fill(.white.opacity(0.14))
                        .overlay(alignment: .leading) {
                            GeometryReader { g in
                                Capsule().fill(accent).frame(width: g.size.width * sunnah.part(d))
                                    .shadow(color: accent.opacity(0.6), radius: 3)
                            }
                        }
                        .clipShape(Capsule())
                        .frame(height: 3)
                }
            }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week")
    }
}

private extension SunnahItem {
    var detail: String {
        switch self {
        case .fajrBefore: "2 before"
        case .dhuhrBefore: "4 before"
        case .dhuhrAfter, .maghribAfter, .ishaAfter: "2 after"
        case .duha, .witr, .taraweeh, .qiyam: title
        }
    }

    var symbol: String {
        switch self {
        case .fajrBefore: PrayerKind.fajr.symbol
        case .duha: PrayerKind.sunrise.symbol
        case .dhuhrBefore, .dhuhrAfter: PrayerKind.dhuhr.symbol
        case .maghribAfter: PrayerKind.maghrib.symbol
        case .ishaAfter, .witr, .taraweeh, .qiyam: PrayerKind.isha.symbol
        }
    }
}

// MARK: - The island

/// How the halo sits around the island when the notch is closed: Detailed, Minimal or Tiny,
/// each drawn as it looks, in today's light.
struct IslandSection: View {
    @EnvironmentObject var store: PhoneStore

    var body: some View {
        let palette = store.steadyPalette
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(symbol: "circle.dashed", title: "Halo", trailing: nil, accent: palette.accentColor)
            HStack(spacing: 6) {
                ForEach(IslandStyle.allCases) { style in
                    let on = store.islandStyle == style
                    Button {
                        guard !on else { return }
                        Haptics.flip()
                        withAnimation(Motion.standard) { store.islandStyle = style }
                    } label: {
                        VStack(spacing: 8) {
                            IslandPreview(style: style, palette: palette)
                                .frame(height: 30)
                            Text(style.title)
                                .font(HaloType.segment)
                                .foregroundStyle(.white.opacity(on ? 1 : 0.65))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .card(accent: on ? palette.accentColor : nil)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressDim())
                    .accessibilityLabel(style.title)
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
            Text("Tap the island or swipe the notch up to close it. Pull down to open it again.")
                .font(HaloType.caption)
                .foregroundStyle(.white.opacity(0.5))
                .padding(.horizontal, 2)
        }
        .padding(16)
        .card()
    }
}

/// A small island in each closed style, two thirds of the way through a prayer.
struct IslandPreview: View {
    let style: IslandStyle
    let palette: Palette
    private let progress = 0.66

    var body: some View {
        let accent = palette.accentColor
        let w: CGFloat = 40, h: CGFloat = 12
        ZStack {
            switch style {
            case .detailed:
                ZStack {
                    NotchShape(topRadius: 3, bottomRadius: h / 2 + 2).fill(.black)
                        .frame(width: w + 40, height: h + 6)
                        .overlay(NotchShape(topRadius: 3, bottomRadius: h / 2 + 2)
                            .stroke(.white.opacity(0.12), lineWidth: 0.5))
                    HStack(spacing: w) {
                        Text("Asr").frame(width: 17)
                        Text("56m").frame(width: 17)
                    }
                    .font(.system(size: 6, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .offset(y: -1.5)
                    Capsule().fill(.white.opacity(0.12)).frame(width: w + 22, height: 1)
                        .overlay(alignment: .leading) {
                            Capsule().fill(accent).frame(width: (w + 22) * progress, height: 1)
                                .shadow(color: accent, radius: 2)
                        }
                        .offset(y: h / 2 + 1)
                }
                .frame(height: h + 6, alignment: .top)
                .offset(y: -3)
            case .minimal:
                Capsule().fill(.black).frame(width: w, height: h)
                IslandTrace().trim(from: 0, to: progress)
                    .stroke(accent, style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    .shadow(color: palette.haloColor.opacity(0.9), radius: 1.5)
                    .shadow(color: palette.haloColor.opacity(0.6), radius: 4)
                    .frame(width: w + 3, height: h + 3)
            case .tiny:
                Capsule().fill(.black).frame(width: w, height: h)
                Capsule().fill(.white.opacity(0.3)).frame(width: 2, height: h * 2 / 3)
                    .overlay(alignment: .bottom) {
                        Capsule().fill(accent).frame(height: h * 2 / 3 * progress)
                            .shadow(color: accent.opacity(0.8), radius: 2)
                    }
                    .offset(x: w / 2 + 4)
            }
        }
        .frame(width: w + 40, height: 30)
        .background(alignment: .top) {
            // The screen's top edge, so the island reads as an island.
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.04))
                .frame(width: w + 56, height: 30)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Settings

struct SettingsSection: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var reminders: Reminders
    @Binding var showPlace: Bool
    @AppStorage("liveCountdown") private var live = true

    var body: some View {
        let accent = store.steadyPalette.accentColor
        VStack(spacing: 0) {
            row("Halo reminders", detail: "A soft signal 10 and 5 minutes before a prayer's time ends.",
                isOn: $reminders.endingSoon, accent: accent)
            divider
            row("When a prayer begins", detail: "A quiet note as each prayer's time comes in.",
                isOn: $reminders.begins, accent: accent)
            divider
            row("Live Activity", detail: "The prayer around the Dynamic Island and on the Lock Screen.",
                isOn: Binding(get: { live }, set: { live = $0; NextPrayerActivity.enabled = $0; NextPrayerActivity.refresh(store) }),
                accent: accent)
            divider
            row("Waterfront", detail: "Stands the city on calm water that mirrors it.", isOn: $store.waterfront, accent: accent)
            divider
            Button {
                Haptics.flip()
                showPlace = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Place and method").font(HaloType.title).foregroundStyle(.white)
                        Text("\(store.placeName) · \(MethodChoice.shortLabel(store.resolvedMethod)) · \(store.madhab == .hanafi ? "Hanafi" : "Standard") Asr")
                            .font(HaloType.body).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.4))
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDim())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .card()
    }

    private var divider: some View { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5) }

    private func row(_ title: String, detail: String, isOn: Binding<Bool>, accent: Color) -> some View {
        Toggle(isOn: Binding(get: { isOn.wrappedValue }, set: { isOn.wrappedValue = $0; Haptics.flip() })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(HaloType.title).foregroundStyle(.white)
                Text(detail).font(HaloType.body).foregroundStyle(.white.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(accent)
        .padding(.vertical, 12)
    }
}

struct Footer: View {
    @EnvironmentObject var store: PhoneStore

    var body: some View {
        VStack(spacing: 4) {
            Text(store.hijriLabel)
                .font(HaloType.body)
                .foregroundStyle(.white.opacity(0.55))
            Text("HALO")
                .font(HaloType.eyebrow)
                .tracking(2.4)
                .foregroundStyle(.white.opacity(0.3))
        }
        .padding(.top, 10)
    }
}
