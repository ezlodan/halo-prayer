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

    /// Days in a row, ending today (or yesterday, while today is still young), with every
    /// counted sunnah prayed.
    func streak(endingAt today: Date) -> Int {
        let cal = Calendar.current
        var n = 0
        var day = today
        if !full(day) { day = cal.date(byAdding: .day, value: -1, to: day)! }
        while full(day) && n < 60 {
            n += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return n
    }

    func part(_ day: Date) -> Double {
        let counted = SunnahDay.items(on: day).filter(\.counts)
        return Double(counted.filter(log.done(on: day).contains).count) / Double(max(1, counted.count))
    }

    private func full(_ day: Date) -> Bool { part(day) >= 1 }
}

/// Today's sunnah prayers as a quiet list of dots that light when ticked, in prayer order,
/// with the week underneath.
struct SunnahView: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var sunnah: SunnahStore

    var body: some View {
        let accent = store.palette.accentColor
        if let moment = store.sunnahDay {
            let day = moment.day
            let items = SunnahDay.items(on: day)
            let done = sunnah.log.done(on: day)
            let counted = items.filter(\.counts)
            let doneCount = counted.filter(done.contains).count

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Sunnah").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Spacer()
                        Text(doneCount == counted.count ? "All done" : "\(doneCount) of \(counted.count)")
                            .modifier(Quiet(size: 15))
                            .contentTransition(.numericText(value: Double(doneCount)))
                    }
                    GlowLine(value: Double(doneCount) / Double(max(1, counted.count)), color: accent)
                        .padding(.top, 12)
                        .animation(Motion.standard, value: doneCount)

                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element) { i, item in
                            row(item, done: done.contains(item), started: moment.hasStarted(item), accent: accent) {
                                let was = done.contains(item)
                                withAnimation(Motion.standard) { sunnah.toggle(item, on: day) }
                                was ? Haptics.untick() : Haptics.tick()
                                if !was && doneCount + 1 == counted.count && item.counts { Haptics.confirm() }
                            }
                            if i < items.count - 1 { Divider().overlay(.white.opacity(0.08)).padding(.leading, 44) }
                        }
                    }
                    .padding(.vertical, 6)
                    .glassCard(scrim: true)
                    .padding(.top, 22)

                    week(today: day, accent: accent).padding(.top, 14)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 24)
            }
        } else {
            Text("Set your city to see today's sunnah prayers").modifier(Quiet(size: 15))
        }
    }

    private func row(_ item: SunnahItem, done: Bool, started: Bool, accent: Color, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().strokeBorder(done ? accent : .white.opacity(0.35), lineWidth: 1.2)
                    Circle().fill(accent).padding(5).scaleEffect(done ? 1 : 0.01).opacity(done ? 1 : 0)
                        .shadow(color: accent, radius: 5)
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    Text(item.counts ? item.group : "Extra · night prayer").modifier(Quiet(size: 12))
                }
                Spacer()
                Image(systemName: item.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(done ? accent : .white.opacity(0.4))
            }
            .padding(.horizontal, 14)
            .frame(height: 58)
            .opacity(started || done ? 1 : 0.7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(done ? "Prayed" : started ? "Not yet" : "Later today")
    }

    private func week(today: Date, accent: Color) -> some View {
        let cal = Calendar.current
        let days = (0..<7).reversed().map { cal.date(byAdding: .day, value: -$0, to: today)! }
        let streak = sunnah.streak(endingAt: today)
        return VStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { d in
                    let part = sunnah.part(d)
                    let isToday = d == today
                    VStack(spacing: 7) {
                        ZStack {
                            Circle().stroke(.white.opacity(0.12), lineWidth: 2)
                            Circle().trim(from: 0, to: part)
                                .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .shadow(color: accent.opacity(0.6), radius: 3)
                            if part >= 1 { Circle().fill(accent).frame(width: 6, height: 6) }
                        }
                        .frame(width: 26, height: 26)
                        Text(cal.veryShortStandaloneWeekdaySymbols[cal.component(.weekday, from: d) - 1])
                            .font(.system(size: 11, weight: isToday ? .bold : .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(isToday ? 1 : 0.55))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if streak > 1 {
                Text("\(streak) full days in a row").modifier(Quiet(size: 12))
            }
        }
        .padding(.vertical, 14)
        .glassCard(scrim: true)
        .animation(Motion.standard, value: sunnah.log.done(on: today))
    }
}

extension SunnahItem {
    /// The symbol of the prayer it belongs to.
    var symbol: String {
        switch self {
        case .fajrBefore: PrayerKind.fajr.symbol
        case .duha: PrayerKind.sunrise.symbol
        case .dhuhrBefore, .dhuhrAfter: PrayerKind.dhuhr.symbol
        case .maghribAfter: PrayerKind.maghrib.symbol
        case .ishaAfter, .witr, .taraweeh: PrayerKind.isha.symbol
        case .qiyam: "sparkles"
        }
    }
}
