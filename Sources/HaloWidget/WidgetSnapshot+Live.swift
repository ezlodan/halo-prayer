import Foundation

extension WidgetSnapshot {
    /// The widget's contents at any moment, from the shared settings and log. Nil where prayer
    /// times can't be worked out.
    init?(at date: Date, settings: HaloSettings, log: SunnahLog) {
        guard let schedule = settings.schedule(for: date) else { return nil }
        let moment = SunnahDay(now: date, schedule: schedule)
        let today = moment.day
        let ticked = log.done(on: today)

        let hijri = DateFormatter()
        hijri.calendar = Calendar(identifier: .islamicUmmAlQura)
        hijri.locale = Locale(identifier: "en")
        hijri.timeZone = settings.zone
        hijri.setLocalizedDateFormatFromTemplate("d MMMM")

        let cal = Calendar.current
        self.init(
            palette: Palette.at(date, schedule: schedule),
            dateLine: hijri.string(from: Ramadan.hijriDate(for: date)) + " · " + settings.place,
            city: SkylineChoice.city(settings.skyline, here: City.near(latitude: settings.latitude, longitude: settings.longitude)),
            waterfront: settings.waterfront,
            cards: SunnahDay.items(on: today).map { item in
                Card(id: item.rawValue, group: item.group, detail: item.widgetDetail, symbol: item.widgetSymbol,
                     done: ticked.contains(item), started: moment.hasStarted(item), counts: item.counts)
            },
            week: (0..<7).reversed().map { back in
                let day = cal.date(byAdding: .day, value: -back, to: today)!
                let counted = SunnahDay.items(on: day).filter(\.counts)
                let done = log.done(on: day)
                return (cal.veryShortStandaloneWeekdaySymbols[cal.component(.weekday, from: day) - 1],
                        Double(counted.filter(done.contains).count) / Double(counted.count))
            },
            day: SunnahLog.key(today))
    }

    /// The moments the widget looks different: each prayer, the new day, and every ten minutes
    /// while one palette blends into the next.
    static func changes(from start: Date, hours: Int, settings: HaloSettings) -> [Date] {
        let end = start.addingTimeInterval(Double(hours) * 3600)
        var dates: Set<Date> = []
        var last: Palette?
        for t in stride(from: start, to: end, by: 600) {
            guard let schedule = settings.schedule(for: t) else { continue }
            let palette = Palette.at(t, schedule: schedule)
            if palette != last { dates.insert(t) }
            last = palette
            let events = PrayerKind.allCases.map { schedule[$0] } + [schedule.day, schedule.lastThird, schedule.time(.lastThird)].compactMap { $0 }
            dates.formUnion(events.filter { $0 > start && $0 < end })
        }
        dates.insert(start)
        return dates.sorted()
    }
}
