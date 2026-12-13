import Adhan
import SwiftUI

/// The next prayer, large and light, over the day's sky; the six times as small glass cards on
/// the horizon.
struct TodayView: View {
    @EnvironmentObject var store: PhoneStore
    @State private var showPlace = false
    @State private var showReminders = false
    @State private var showQibla = false

    var body: some View {
        let accent = store.palette.accentColor
        VStack(spacing: 0) {
            header
            Spacer(minLength: 12)
            if let next = store.nextPrayer {
                hero(next, accent: accent)
            } else {
                locating
            }
            if store.today != nil { MadhabFlip(accent: accent).padding(.top, 16) }
            Spacer(minLength: 12)
            Spacer(minLength: 0)
            // Low, on the city, so the sun's arc stays open above.
            if let today = store.today { grid(today, accent: accent).padding(.bottom, 6) }
        }
        .padding(.horizontal, 18)
        .sheet(isPresented: $showPlace) { PlaceSheet().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showReminders) { RemindersSheet().presentationDetents([.medium, .large]) }
        .fullScreenCover(isPresented: $showQibla) { QiblaView() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Button { Haptics.detent(); showPlace = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: "location.fill").font(.system(size: 10, weight: .semibold))
                        Text(store.placeName).font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    Text(store.hijriLabel).modifier(Quiet(size: 12))
                }
            }
            .buttonStyle(.plain)
            Spacer()
            roundButton("bell", label: "Reminders") { showReminders = true }
            roundButton("location.north.line", label: "Qibla") { showQibla = true }
        }
        .padding(.top, 8)
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button { Haptics.detent(); action() } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .glass(Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func hero(_ next: PhoneStore.Upcoming, accent: Color) -> some View {
        VStack(spacing: 6) {
            if let w = store.currentWindow {
                HStack(spacing: 6) {
                    Circle().fill(accent).frame(width: 5, height: 5).shadow(color: accent, radius: 4)
                    Text("Now · \(w.windowTitle)")
                }
                .modifier(Quiet(size: 13))
            }
            Text(next.kind.title)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
                .padding(.top, 10)
            Text(store.countdown(to: next.time))
                .font(.system(size: 64, weight: .thin, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: true))
                .animation(Motion.quick, value: store.countdown(to: next.time))
                .shadow(color: accent.opacity(0.35), radius: 18)
            Text("at \(store.time(next.time))").modifier(Quiet(size: 15))
        }
        .accessibilityElement(children: .combine)
    }

    private var locating: some View {
        VStack(spacing: 14) {
            ProgressView().tint(.white)
            Text(store.locationDenied ? "Choose your city for prayer times" : "Finding where you are…").modifier(Quiet(size: 15))
            GlassPill(label: "Choose a city", symbol: "magnifyingglass") { showPlace = true }
        }
    }

    private func grid(_ today: DaySchedule, accent: Color) -> some View {
        let current = store.currentWindow
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(PrayerKind.allCases) { k in
                let isNow = k == current
                let past = today[k] < store.now && !isNow
                VStack(spacing: 5) {
                    Image(systemName: k.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isNow ? accent : .white.opacity(0.7))
                        .frame(height: 16)
                    Text(k.title).font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(isNow ? 1 : 0.75))
                    Text(store.time(today[k]))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                .opacity(past ? 0.6 : 1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .glassCard(radius: 18, tint: isNow ? accent : nil, scrim: true)
                .overlay {
                    if isNow {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(accent.opacity(0.7), lineWidth: 1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .animation(Motion.slow, value: current)
    }
}

/// One pill for the Asr madhab. Tapping rolls the label to the other school with a soft slide.
struct MadhabFlip: View {
    @EnvironmentObject var store: PhoneStore
    let accent: Color

    private func name(_ m: Madhab) -> String { m == .hanafi ? "Hanafi" : "Shafiʿi" }

    var body: some View {
        let text = "Asr · \(name(store.madhab))"
        Button {
            Haptics.flip()
            store.madhab = store.madhab == .shafi ? .hanafi : .shafi
        } label: {
            ZStack {
                Text(text).id(text)
                    .transition(.asymmetric(insertion: .offset(y: 8).combined(with: .opacity),
                                            removal: .offset(y: -8).combined(with: .opacity)))
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(height: 15)
            .clipped()
            .padding(.horizontal, 12).padding(.vertical, 7)
            .glass(Capsule(), interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(Motion.standard, value: text)
        .accessibilityHint("Switches the Asr calculation between Shafiʿi and Hanafi")
    }
}
