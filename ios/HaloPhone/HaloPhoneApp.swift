import SwiftUI
import WidgetKit

@main
struct HaloPhoneApp: App {
    @StateObject private var store = PhoneStore()
    @StateObject private var sunnah = SunnahStore()
    @StateObject private var reminders = Reminders()
    @StateObject private var tasbih = TasbihModel()
    @StateObject private var niyyah = NiyyahModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(sunnah)
                .environmentObject(reminders)
                .environmentObject(tasbih)
                .environmentObject(niyyah)
                .preferredColorScheme(.dark)
                .onAppear { store.start() }
                .onChange(of: phase) { _, p in
                    guard p == .active else { return }
                    store.start()
                    sunnah.reload()            // a widget may have ticked one meanwhile
                }
                .onChange(of: store.today) { _, _ in
                    reminders.schedule(with: store)
                    NextPrayerActivity.refresh(store)
                }
        }
    }
}

enum Tab: String, CaseIterable, Identifiable {
    case today, niyyah, tasbih, sunnah
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .niyyah: "Niyyah"
        case .tasbih: "Tasbih"
        case .sunnah: "Sunnah"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.horizon"
        case .niyyah: "hourglass"
        case .tasbih: "drop"
        case .sunnah: "moon.stars"
        }
    }
}

/// One living sky behind everything, with each tab as light text and glass over it.
struct RootView: View {
    @EnvironmentObject var store: PhoneStore
    /// `-HaloTab tasbih` on launch opens a tab directly (for screenshots).
    @State private var tab: Tab = Tab(rawValue: UserDefaults.standard.string(forKey: "HaloTab") ?? "") ?? .today
    /// Tasbih and Niyyah are quieter: the sky dims a little behind them.
    private var hush: Double { tab == .today ? 0 : tab == .sunnah ? 0.15 : 0.3 }

    var body: some View {
        ZStack {
            SkyScene(palette: store.palette, schedule: store.today, now: store.now, city: store.city,
                     waterfront: store.waterfront, showsSun: tab == .today)
                .overlay(Color.black.opacity(hush).allowsHitTesting(false))
                .animation(Motion.slow, value: hush)
                .ignoresSafeArea()

            Group {
                switch tab {
                case .today: TodayView()
                case .niyyah: NiyyahView()
                case .tasbih: TasbihView()
                case .sunnah: SunnahView()
                }
            }
            .transition(.opacity.combined(with: .offset(y: 8)))
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 76) }

            VStack { Spacer(); TabBar(tab: $tab, accent: store.palette.accentColor) }
                .ignoresSafeArea(.keyboard)

            ArrivalHalo(kind: store.arrival, color: store.palette.glowColor)
        }
        .animation(Motion.standard, value: tab)
        .sheet(isPresented: .constant(!store.hasLocation && store.locationDenied)) {
            PlaceSheet().presentationDetents([.medium]).interactiveDismissDisabled()
        }
    }
}

/// Four thin symbols on a pane of glass; the chosen one lights in the hour's colour.
struct TabBar: View {
    @Binding var tab: Tab
    let accent: Color
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases) { t in
                Button {
                    guard tab != t else { return }
                    Haptics.detent()
                    tab = t
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: t.symbol)
                            .font(.system(size: 18, weight: tab == t ? .semibold : .regular))
                            .foregroundStyle(tab == t ? accent : .white.opacity(0.7))
                            .frame(height: 22)
                        Text(t.title)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(tab == t ? 1 : 0.55))
                    }
                    .frame(width: 72, height: 54)
                    .background {
                        if tab == t {
                            Capsule().fill(accent.opacity(0.16))
                                .overlay(Capsule().strokeBorder(accent.opacity(0.35), lineWidth: 0.75))
                                .matchedGeometryEffect(id: "lit", in: ns)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
        }
        .padding(5)
        .glass(Capsule(), interactive: true)
        .padding(.bottom, 8)
    }
}

/// When a prayer time arrives with the app open: a ring of light breathes out from the centre
/// and the prayer's name rests under it for a moment.
struct ArrivalHalo: View {
    let kind: PrayerKind?
    let color: Color
    @State private var grow = false

    var body: some View {
        ZStack {
            if let kind {
                Circle()
                    .strokeBorder(color.opacity(grow ? 0 : 0.8), lineWidth: grow ? 1 : 3)
                    .frame(width: grow ? 520 : 80, height: grow ? 520 : 80)
                    .shadow(color: color, radius: 12)
                    .animation(.easeOut(duration: 2.4).repeatCount(3, autoreverses: false), value: grow)
                VStack(spacing: 6) {
                    Image(systemName: kind.symbol).font(.system(size: 22, weight: .light))
                    Text("Time for \(kind.title)").font(.system(size: 22, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22).padding(.vertical, 14)
                .glass(Capsule(), tint: color)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .onAppear { grow = false; DispatchQueue.main.async { grow = true } }
            }
        }
        .allowsHitTesting(false)
        .animation(Motion.slow, value: kind)
    }
}
