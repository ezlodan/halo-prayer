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
        let shape = RoundedRectangle(cornerRadius: HaloCorner.large, style: .continuous)
        VStack(spacing: 18) {
            week(today: day)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element) { i, item in
                    row(item, done: done.contains(item)) {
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

    private func row(_ item: SunnahItem, done: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: item.prayerSymbol)
                    .font(.fit(16, .semibold))
                    .foregroundStyle(done ? accent : .white.opacity(0.6))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.fit(17, .semibold))
                        .foregroundStyle(.white)
                    Text(item.moment)
                        .font(.fit(13, .regular))
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Tick(done: done, accent: accent, font: .fit(24, .regular))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 61)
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
        return WeekRings(days: days.map { (letters[cal.component(.weekday, from: $0) - 1], sunnah.part($0)) },
                         accent: accent, font: .fit(12, .semibold))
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
        case .qiyam: "Best in the last third of the night"
        }
    }
}

// MARK: - The island

/// How the halo sits around the island, each style drawn as it looks with an intention running.
struct IslandSection: View {
    @EnvironmentObject var store: PhoneStore

    var body: some View {
        let palette = store.steadyPalette
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Island style").font(HaloType.title).foregroundStyle(.white)
                Text("The prayer in its own light, an intention in amber.")
                    .font(HaloType.body).foregroundStyle(.white.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
            }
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
                                .font(.fit(13, .semibold))
                                .foregroundStyle(.white.opacity(on ? 1 : 0.65))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .card(accent: on ? palette.accentColor : nil, radius: HaloCorner.small)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressDim())
                    .accessibilityLabel(style.title)
                    .accessibilityAddTraits(on ? [.isSelected] : [])
                }
            }
        }
        .padding(16)
        .card()
    }
}

/// A small island in each closed style, two thirds of the way through a prayer and some way into
/// an intention.
struct IslandPreview: View {
    let style: IslandStyle
    let palette: Palette
    private let progress = 0.66, intention = 0.4

    var body: some View {
        let accent = palette.accentColor, amber = Palette.niyyah.accentColor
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
                    HStack(spacing: 3) {
                        bar(progress, accent)
                        bar(intention, amber)
                    }
                        .frame(width: w + 22)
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
                IslandTrace().trim(from: 0, to: intention)
                    .stroke(amber, style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    .shadow(color: amber.opacity(0.6), radius: 1.5)
                    .frame(width: w + 7.5, height: h + 7.5)
            case .rings:
                Capsule().fill(.black).frame(width: w, height: h)
                HaloRings(prayer: progress, color: accent, niyyah: intention, size: 15)
                    .offset(x: -w / 2 - 11)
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

    private func bar(_ p: Double, _ color: Color) -> some View {
        GeometryReader { g in
            Capsule().fill(.white.opacity(0.12))
            Capsule().fill(color).frame(width: g.size.width * p).shadow(color: color, radius: 2)
        }
        .frame(height: 1)
    }
}

// MARK: - Settings

struct SettingsSection: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var reminders: Reminders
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
            NavigationLink {
                PlaceForm()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Place and method").font(HaloType.title).foregroundStyle(.white)
                        Text("\(store.placeName) · \(MethodChoice.shortLabel(store.resolvedMethod)) · \(store.madhab == .hanafi ? "Hanafi" : "Standard") Asr")
                            .font(HaloType.body).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.fit(13, .semibold)).foregroundStyle(.white.opacity(0.6))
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
            if store.isElsewhere {
                Text("Shown in \(store.placeName) time")
                    .font(HaloType.body)
                    .foregroundStyle(.white.opacity(0.6))
            }
            Text(store.hijriLabel)
                .font(HaloType.body)
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(.top, 10)
    }
}
