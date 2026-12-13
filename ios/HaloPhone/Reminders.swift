import SwiftUI
import UserNotifications

/// Halo's reminders, as on the Mac: a soft signal ten minutes before the current prayer's time
/// ends, and again at five. Optionally, a quiet note when a prayer begins. Scheduled a few days
/// ahead and topped up whenever Halo opens.
@MainActor
final class Reminders: ObservableObject {
    @Published var endingSoon: Bool { didSet { persist() } }
    @Published var begins: Bool { didSet { persist() } }
    @Published private(set) var authorized = false

    private let defaults = UserDefaults.standard
    private weak var store: PhoneStore?

    init() {
        let defaults = UserDefaults.standard
        endingSoon = defaults.object(forKey: "reminders.on") as? Bool ?? true
        begins = defaults.bool(forKey: "reminders.begins")
        refreshAuthorization()
    }

    func refreshAuthorization() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let ok = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            Task { @MainActor in self.authorized = ok }
        }
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
            Task { @MainActor in
                self.authorized = ok
                if let store = self.store { self.schedule(with: store) }
            }
        }
    }

    private func persist() {
        defaults.set(endingSoon, forKey: "reminders.on")
        defaults.set(begins, forKey: "reminders.begins")
        if (endingSoon || begins) && !authorized { requestPermission() }
        if let store { schedule(with: store) }
    }

    /// Where each prayer's time ends: Fajr at sunrise, Isha at midnight, the rest at the next.
    private static func end(of kind: PrayerKind, in d: DaySchedule) -> Date {
        switch kind {
        case .fajr: d[.sunrise]
        case .dhuhr: d[.asr]
        case .asr: d[.maghrib]
        case .maghrib: d[.isha]
        default: d.midnight.flatMap { $0 > d[.isha] ? $0 : nil } ?? d.nextFajr
        }
    }

    func schedule(with store: PhoneStore) {
        self.store = store
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let ours = pending.map(\.identifier).filter { $0.hasPrefix("prayer.") }
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ours)
        }
        guard endingSoon || begins, let settings = HaloSettings.load(from: store.defaults) else { return }
        let now = Date(), cal = Calendar.current
        // iOS keeps 64 pending: stay under it.
        let days = endingSoon && begins ? 4 : 6
        var requests: [UNNotificationRequest] = []
        for offset in 0..<days {
            guard let day = cal.date(byAdding: .day, value: offset, to: now),
                  let d = settings.schedule(for: day) else { continue }
            for kind in PrayerKind.prayers {
                let key = "\(SunnahLog.key(d.day)).\(kind.rawValue)"
                if begins, d[kind] > now {
                    requests.append(Self.request("prayer.\(key).begins", at: d[kind], title: "\(kind.title) has begun",
                                                 body: "Until \(PhoneStore.timeFormatter.string(from: Self.end(of: kind, in: d)))"))
                }
                guard endingSoon else { continue }
                let end = Self.end(of: kind, in: d)
                for lead in [10, 5] {
                    let fire = end.addingTimeInterval(-Double(lead) * 60)
                    guard fire > now, fire > d[kind] else { continue }
                    requests.append(Self.request("prayer.\(key).\(lead)", at: fire, title: kind.title, body: "\(lead)m left",
                                                 sensitive: true))
                }
            }
        }
        for r in requests { center.add(r) }
    }

    private static func request(_ id: String, at date: Date, title: String, body: String,
                                sensitive: Bool = false) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "prayer"
        content.interruptionLevel = sensitive ? .timeSensitive : .active
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return UNNotificationRequest(identifier: id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }
}
