import Combine
import SwiftUI
import UserNotifications

/// One intention held for a set time. Survives the app closing: the session is its start, end
/// and words, kept in defaults.
@MainActor
final class NiyyahModel: ObservableObject {
    struct Session: Codable, Equatable { let intention: String; let start: Date; let end: Date }

    @Published var intention: String
    @Published var minutes: Int
    @Published private(set) var session: Session?
    /// Set for a moment when a session ends on time.
    @Published private(set) var kept: Session?
    @Published private(set) var todayMinutes: Int

    private let defaults = UserDefaults.standard
    private static let notificationID = "niyyah.end"

    init() {
        let defaults = UserDefaults.standard
        intention = defaults.string(forKey: "niyyah.intention") ?? ""
        minutes = max(5, defaults.integer(forKey: "niyyah.minutes") == 0 ? 25 : defaults.integer(forKey: "niyyah.minutes"))
        session = defaults.data(forKey: "niyyah.session").flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        let key = Self.dayKey(Date())
        todayMinutes = defaults.string(forKey: "niyyah.day") == key ? defaults.integer(forKey: "niyyah.total") : 0
    }

    private static func dayKey(_ d: Date) -> String { SunnahLog.key(Calendar.current.startOfDay(for: d)) }

    func begin() {
        let words = intention.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = Session(intention: words.isEmpty ? "Presence" : words, start: Date(),
                        end: Date().addingTimeInterval(Double(minutes) * 60))
        session = s
        kept = nil
        defaults.set(intention, forKey: "niyyah.intention")
        defaults.set(minutes, forKey: "niyyah.minutes")
        save()
        let content = UNMutableNotificationContent()
        content.title = "Intention kept"
        content.body = "\(s.intention) · \(minutes) min"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes) * 60, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
        NextPrayerActivity.showNiyyah(s)
    }

    /// Ends early. The minutes held still count.
    func end() {
        guard let s = session else { return }
        record(Int(Date().timeIntervalSince(s.start) / 60))
        session = nil
        save()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        NextPrayerActivity.endNiyyah()
    }

    /// Called every second while open: finishes a session whose time is up.
    func check(_ now: Date) {
        guard let s = session, now >= s.end else { return }
        record(Int(s.end.timeIntervalSince(s.start) / 60))
        session = nil
        save()
        kept = s
        Haptics.roundDone()
        NextPrayerActivity.endNiyyah()
    }

    func dismissKept() { kept = nil }

    private func record(_ m: Int) {
        let key = Self.dayKey(Date())
        if defaults.string(forKey: "niyyah.day") != key { todayMinutes = 0 }
        todayMinutes += max(0, m)
        defaults.set(key, forKey: "niyyah.day")
        defaults.set(todayMinutes, forKey: "niyyah.total")
    }

    private func save() {
        if let session, let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: "niyyah.session")
        } else {
            defaults.removeObject(forKey: "niyyah.session")
        }
    }
}

/// Set an intention and a length, then hold the ring to begin. While it runs, the ring drains
/// like the notch's glowing line; holding again ends it early.
struct NiyyahView: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var model: NiyyahModel
    @FocusState private var typing: Bool

    private let suggestions = ["Read Quran", "Dhikr", "Study", "Deep work", "Family", "Make dua"]

    var body: some View {
        let accent = store.palette.accentColor
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Niyyah").font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Spacer()
                if model.todayMinutes > 0 {
                    Text("Today · \(model.todayMinutes) min").modifier(Quiet(size: 14))
                }
            }
            .padding(.top, 14)

            if let s = model.session {
                Spacer()
                Text(s.intention)
                    .font(.system(size: 24, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 28)
                RunningRing(session: s, now: store.now, accent: accent) { model.end() }
                Text("Ends at \(store.time(s.end)) · hold to end").modifier(Quiet(size: 13)).padding(.top, 26)
                Spacer()
            } else if let k = model.kept {
                Spacer()
                KeptView(session: k, accent: accent) { withAnimation(Motion.standard) { model.dismissKept() } }
                Spacer()
            } else {
                setup(accent: accent)
            }
        }
        .padding(.horizontal, 18)
        .onChange(of: store.now) { _, now in withAnimation(Motion.standard) { model.check(now) } }
        .animation(Motion.standard, value: model.session)
        .animation(Motion.standard, value: model.kept)
        .onTapGesture { typing = false }
    }

    private func setup(accent: Color) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("One intention, for a set time.").modifier(Quiet(size: 15))
                TextField("", text: $model.intention, prompt: Text("What is this time for?").foregroundColor(.white.opacity(0.4)))
                    .font(.system(size: 22, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .focused($typing)
                    .submitLabel(.done)
                    .padding(.top, 10)
                Rectangle().fill(LinearGradient(colors: [accent.opacity(typing ? 0.9 : 0.5), .white.opacity(0.08)],
                                                startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { s in
                            let on = model.intention == s
                            Button {
                                Haptics.detent()
                                model.intention = s
                                typing = false
                            } label: {
                                Text(s).font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(on ? .white : .white.opacity(0.75))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Capsule().fill(on ? accent.opacity(0.22) : .clear))
                                    .overlay(Capsule().strokeBorder(on ? accent.opacity(0.7) : .white.opacity(0.22), lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 18)
                }
                // Runs to the screen's edges so the chips scroll off them, not off a margin.
                .padding(.horizontal, -18)
                .padding(.top, 6)
            }
            .padding(.top, 10)
            Spacer(minLength: 16)
            DurationDial(minutes: $model.minutes, accent: accent) { model.begin() }
            Spacer(minLength: 16)
        }
    }
}

/// A thin ring: drag round it to choose the minutes, in five-minute detents; hold its middle
/// to begin, the ring filling with light while a rising hum answers the finger.
struct DurationDial: View {
    @Binding var minutes: Int
    let accent: Color
    let onBegin: () -> Void

    @State private var hold = 0.0
    @State private var holding = false
    @State private var holdStart: Date?
    private let holdTime = 1.3
    private let ticker = Timer.publish(every: 1 / 60, on: .main, in: .common).autoconnect()

    var body: some View {
        let fraction = Double(minutes) / 120
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            let r = d / 2 - 14
            ZStack {
                // Five-minute ticks.
                ForEach(0..<24) { i in
                    Capsule().fill(.white.opacity(i % 3 == 0 ? 0.35 : 0.15))
                        .frame(width: 1, height: i % 3 == 0 ? 8 : 5)
                        .offset(y: -r + 16)
                        .rotationEffect(.degrees(Double(i) * 15))
                }
                Circle().stroke(.white.opacity(0.12), lineWidth: 2).frame(width: r * 2, height: r * 2)
                Circle().trim(from: 0, to: fraction)
                    .stroke(LinearGradient(colors: [accent.opacity(0.5), accent], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: r * 2, height: r * 2)
                    .shadow(color: accent.opacity(0.7), radius: 6)
                // The handle.
                Circle().fill(.white).frame(width: 14, height: 14)
                    .shadow(color: accent, radius: 6)
                    .offset(y: -r)
                    .rotationEffect(.degrees(fraction * 360))

                // Hold-to-begin: light rising inside the ring.
                Circle()
                    .fill(RadialGradient(colors: [accent.opacity(0.55 * hold), accent.opacity(0.12 * hold)],
                                         center: .center, startRadius: 0, endRadius: r))
                    .frame(width: r * 2 * (0.5 + 0.5 * hold), height: r * 2 * (0.5 + 0.5 * hold))
                Circle().trim(from: 0, to: hold)
                    .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: r * 2 - 22, height: r * 2 - 22)

                VStack(spacing: 4) {
                    Text("\(minutes)")
                        .font(.system(size: 72, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(minutes)))
                    Text(holding ? "Keep holding" : "min · hold to begin").modifier(Quiet(size: 13))
                }
                .foregroundStyle(.white)
                .frame(width: r * 1.3, height: r * 1.3)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !holding { startHold() } }
                    .onEnded { _ in endHold(completed: false) })
            }
            .frame(width: g.size.width, height: g.size.height)
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { v in
                guard !holding else { return }
                let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
                let dx = v.location.x - c.x, dy = v.location.y - c.y
                guard hypot(dx, dy) > r * 0.6 else { return }
                var angle = atan2(dx, -dy) * 180 / .pi
                if angle < 0 { angle += 360 }
                let m = min(120, max(5, Int((angle / 360 * 24).rounded()) * 5))
                if m != minutes {
                    minutes = m
                    Haptics.detent()
                }
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 320)
        .animation(Motion.quick, value: minutes)
        .onReceive(ticker) { now in
            guard holding, let s = holdStart else { return }
            hold = min(1, now.timeIntervalSince(s) / holdTime)
            Haptics.updateHold(hold)
            if hold >= 1 { endHold(completed: true) }
        }
        .accessibilityElement()
        .accessibilityLabel("Niyyah length")
        .accessibilityValue("\(minutes) minutes")
        .accessibilityAdjustableAction { dir in
            minutes = min(120, max(5, minutes + (dir == .increment ? 5 : -5)))
        }
        .accessibilityAction(named: "Begin") { onBegin() }
    }

    private func startHold() {
        holding = true
        holdStart = Date()
        Haptics.beginHold()
    }

    private func endHold(completed: Bool) {
        guard holding else { return }
        holding = false
        holdStart = nil
        Haptics.endHold(completed: completed)
        if completed { onBegin() }
        withAnimation(Motion.standard) { hold = 0 }
    }
}

/// The session running: the ring drains with the time left, a bead riding its end. Holding the
/// middle for a moment ends it.
struct RunningRing: View {
    let session: NiyyahModel.Session
    let now: Date
    let accent: Color
    let onEnd: () -> Void
    @State private var pressing = false

    var body: some View {
        let total = session.end.timeIntervalSince(session.start)
        let left = max(0, session.end.timeIntervalSince(now))
        let fraction = left / max(1, total)
        let s = Int(left.rounded(.up))
        ZStack {
            Circle().stroke(.white.opacity(0.1), lineWidth: 2)
            Circle().trim(from: 0, to: fraction)
                .stroke(LinearGradient(colors: [accent.opacity(0.4), accent], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: accent.opacity(0.8), radius: 8)
                .animation(.linear(duration: 1), value: fraction)
            GeometryReader { g in
                let r = g.size.width / 2
                Circle().fill(.white).frame(width: 10, height: 10)
                    .shadow(color: accent, radius: 8)
                    .position(x: r, y: 0)
                    .rotationEffect(.degrees(fraction * 360))
                    .animation(.linear(duration: 1), value: fraction)
            }
            // Slow breathing light in the middle.
            TimelineView(.animation(minimumInterval: 1 / 30)) { tl in
                let b = 0.5 + 0.5 * sin(tl.date.timeIntervalSinceReferenceDate * 2 * .pi / 8)
                Circle().fill(RadialGradient(colors: [accent.opacity(0.18 + 0.12 * b), .clear], center: .center,
                                             startRadius: 0, endRadius: 130))
                    .scaleEffect(0.85 + 0.1 * b)
            }
            Text(String(format: "%d:%02d", s / 60, s % 60))
                .font(.system(size: 64, weight: .thin, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .scaleEffect(pressing ? 0.94 : 1)
        }
        .frame(width: 270, height: 270)
        .contentShape(Circle())
        .onLongPressGesture(minimumDuration: 1.0, pressing: { p in
            withAnimation(Motion.quick) { pressing = p }
            if p { Haptics.flip() }
        }) {
            Haptics.endHold(completed: true)
            onEnd()
        }
        .accessibilityElement()
        .accessibilityLabel("\(session.intention), \(s / 60) minutes left")
        .accessibilityAction(named: "End early") { onEnd() }
    }
}

/// A session that ran its full length: a halo of light and a word of thanks.
struct KeptView: View {
    let session: NiyyahModel.Session
    let accent: Color
    let onDone: () -> Void
    @State private var open = false

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                ForEach(0..<3) { i in
                    Circle().stroke(accent.opacity(open ? 0 : 0.6), lineWidth: 1)
                        .frame(width: open ? 300 : 120, height: open ? 300 : 120)
                        .animation(.easeOut(duration: 2.2).delay(Double(i) * 0.35), value: open)
                }
                Circle().fill(accent.opacity(0.25)).frame(width: 110, height: 110)
                    .overlay(Circle().strokeBorder(accent, lineWidth: 1.5))
                    .shadow(color: accent, radius: 20)
                Image(systemName: "checkmark").font(.system(size: 34, weight: .light)).foregroundStyle(.white)
            }
            .frame(height: 300)
            Text("ٱلْحَمْدُ لِلَّٰهِ").font(.system(size: 28)).foregroundStyle(.white)
            Text("\(session.intention) · \(Int(session.end.timeIntervalSince(session.start) / 60)) min kept").modifier(Quiet(size: 15))
            GlassPill(label: "Done", tint: accent, action: onDone).padding(.top, 8)
        }
        .onAppear { open = true }
    }
}
