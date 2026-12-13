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

/// The week as seven rings, as Fitness shows one, then today's sunnah prayers as a list. No
/// streaks: the point is the prayer, not the count.
struct SunnahSection: View {
    @EnvironmentObject var sunnah: SunnahStore
    let moment: SunnahDay
    let accent: Color

    var body: some View {
        let day = moment.day
        let items = SunnahDay.items(on: day)
        let done = sunnah.log.done(on: day)
        let counted = items.filter(\.counts)
        let doneCount = counted.filter(done.contains).count
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 18) {
            week(today: day)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element) { i, item in
                    row(item, done: done.contains(item), started: moment.hasStarted(item)) {
                        let was = done.contains(item)
                        withAnimation(Motion.standard) { sunnah.toggle(item, on: day) }
                        if !was && item.counts && doneCount + 1 == counted.count { Haptics.confirm() } else { Haptics.tick() }
                    }
                    if i < items.count - 1 {
                        Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 56)
                    }
                }
            }
            .clipShape(shape)
            .background(GlassSurface(shape: shape))
        }
    }

    private func row(_ item: SunnahItem, done: Bool, started: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: item.referenceSymbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(done ? accent : .white.opacity(0.6))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(item.moment)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 25, weight: .regular))
                    .foregroundStyle(done ? accent : .white.opacity(0.35))
                    .contentTransition(.symbolEffect(.replace))
            }
            .opacity(started || done ? 1 : 0.5)
            .padding(.horizontal, 16)
            .frame(height: 61)
            .background(accent.opacity(done ? 0.12 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDim())
        .contextMenu {
            Button(done ? "Mark as not prayed" : "Mark as prayed", systemImage: done ? "circle" : "checkmark.circle", action: tap)
        } preview: {
            SunnahReasonCard(item: item, accent: accent)
                .frame(width: 320)
                .padding(4)
                .background(Color.black)
                .environment(\.colorScheme, .dark)
        }
        .accessibilityAddTraits(done ? .isSelected : [])
    }

    private func week(today: Date) -> some View {
        let cal = Calendar.current
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        let letters = cal.veryShortStandaloneWeekdaySymbols
        return HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                let isToday = i == days.count - 1
                VStack(spacing: 7) {
                    Text(letters[cal.component(.weekday, from: d) - 1])
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(isToday ? 1 : 0.5))
                    ZStack {
                        Circle().stroke(.white.opacity(0.14), lineWidth: 4)
                        Circle().trim(from: 0, to: sunnah.part(d))
                            .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 30, height: 30)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week")
    }
}

private extension SunnahItem {
    /// When it's prayed, in a few words.
    var moment: String {
        switch self {
        case .fajrBefore, .dhuhrBefore: "Between the adhan and the prayer"
        case .duha: "After sunrise, until just before Dhuhr"
        case .dhuhrAfter, .maghribAfter, .ishaAfter: "After the obligatory prayer"
        case .witr: "An odd number, to close the night"
        case .taraweeh: "The night prayer of Ramadan"
        case .qiyam: "An extra, best in the last third of the night"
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
            Text("The halo sits around the Dynamic Island on every screen, and in the Live Activity while a prayer's time runs.")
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
