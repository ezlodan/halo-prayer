import SwiftUI
import UserNotifications

/// One quiet notification per prayer, optionally a few minutes early, chosen per prayer. The
/// next six days are scheduled ahead and topped up whenever the app opens.
@MainActor
final class Reminders: ObservableObject {
    @Published var enabled: Set<PrayerKind> { didSet { persist() } }
    @Published var lead: Int { didSet { persist() } }
    @Published private(set) var authorized = false

    static let leads = [0, 5, 10, 15, 30]
    private let defaults = UserDefaults.standard
    private weak var store: PhoneStore?

    init() {
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: "reminders.enabled")
        enabled = Set((saved ?? []).compactMap(PrayerKind.init(rawValue:)))
        lead = defaults.integer(forKey: "reminders.lead")
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let ok = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            Task { @MainActor in self.authorized = ok }
        }
    }

    func toggle(_ k: PrayerKind) {
        if enabled.contains(k) { enabled.remove(k) } else { enabled.insert(k) }
        if !authorized { requestPermission() }
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            Task { @MainActor in
                self.authorized = ok
                if let store = self.store { self.schedule(with: store) }
            }
        }
    }

    private func persist() {
        defaults.set(enabled.map(\.rawValue), forKey: "reminders.enabled")
        defaults.set(lead, forKey: "reminders.lead")
        if let store { schedule(with: store) }
    }

    func schedule(with store: PhoneStore) {
        self.store = store
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let ours = pending.map(\.identifier).filter { $0.hasPrefix("prayer.") }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ours)
        }
        guard !enabled.isEmpty, let settings = HaloSettings.load(from: store.defaults) else { return }
        let now = Date()
        let cal = Calendar.current
        let lead = self.lead
        let enabled = self.enabled
        for offset in 0..<6 {
            guard let day = cal.date(byAdding: .day, value: offset, to: now),
                  let schedule = settings.schedule(for: day) else { continue }
            for kind in PrayerKind.prayers where enabled.contains(kind) {
                let fire = schedule[kind].addingTimeInterval(-Double(lead) * 60)
                guard fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = lead == 0 ? kind.title : "\(kind.title) in \(lead) min"
                content.body = lead == 0 ? "It's time for \(kind.title) · \(PhoneStore.timeFormatter.string(from: schedule[kind]))"
                                         : "At \(PhoneStore.timeFormatter.string(from: schedule[kind])) in \(settings.place)"
                content.sound = .default
                content.threadIdentifier = "prayer"
                content.interruptionLevel = .timeSensitive
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                let id = "prayer.\(SunnahLog.key(schedule.day)).\(kind.rawValue)"
                center.add(UNNotificationRequest(identifier: id, content: content,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
    }
}

struct RemindersSheet: View {
    @EnvironmentObject var reminders: Reminders
    @EnvironmentObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss
    @State private var live = NextPrayerActivity.enabled

    var body: some View {
        let accent = store.palette.accentColor
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("A quiet note when each prayer comes in.").modifier(Quiet(size: 15))
                VStack(spacing: 0) {
                    ForEach(PrayerKind.prayers) { k in
                        let on = reminders.enabled.contains(k)
                        Button {
                            on ? Haptics.untick() : Haptics.tick()
                            withAnimation(Motion.quick) { reminders.toggle(k) }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: k.symbol).font(.system(size: 14))
                                    .foregroundStyle(on ? accent : .white.opacity(0.5)).frame(width: 22)
                                Text(k.title).font(.system(size: 16, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                                Spacer()
                                if let t = store.today?[k] { Text(store.time(t)).modifier(Quiet(size: 14)) }
                                ZStack {
                                    Circle().strokeBorder(on ? accent : .white.opacity(0.3), lineWidth: 1.2)
                                    Circle().fill(accent).padding(4).scaleEffect(on ? 1 : 0.01).opacity(on ? 1 : 0)
                                }
                                .frame(width: 20, height: 20)
                            }
                            .padding(.horizontal, 14).frame(height: 52).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .glassCard()

                VStack(alignment: .leading, spacing: 10) {
                    Text("When").modifier(Quiet(size: 13))
                    HStack(spacing: 8) {
                        ForEach(Reminders.leads, id: \.self) { m in
                            let on = reminders.lead == m
                            Button {
                                Haptics.detent()
                                withAnimation(Motion.quick) { reminders.lead = m }
                            } label: {
                                Text(m == 0 ? "On time" : "\(m) min")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(.white.opacity(on ? 1 : 0.7))
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .background(Capsule().fill(on ? accent.opacity(0.22) : .clear))
                                    .overlay(Capsule().strokeBorder(on ? accent.opacity(0.7) : .white.opacity(0.2), lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Toggle(isOn: Binding(get: { live }, set: { v in
                    live = v
                    NextPrayerActivity.enabled = v
                    if v { NextPrayerActivity.refresh(store) }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Countdown in the Dynamic Island").font(.system(size: 15, weight: .semibold, design: .rounded))
                        Text("And on the lock screen, to the next prayer or the end of a Niyyah.").modifier(Quiet(size: 12))
                    }
                }
                .tint(accent)
                .padding(.top, 6)
                Spacer()
            }
            .padding(18)
            .navigationTitle("Reminders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationBackground(.ultraThinMaterial)
    }
}
