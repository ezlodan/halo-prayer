import SwiftUI

/// Halo on iPhone: five places along the bottom, and the halo around the Dynamic Island on every
/// one of them. Widgets stay on the Home and Lock Screens; inside, each part has room to be itself.
struct RootTabs: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    @AppStorage("tab") private var tab: HaloTab = .today
    @Environment(\.dynamicTypeSize) private var typeSize

    enum HaloTab: String {
        case today, niyyah, tasbih, qibla, sunnah
        var name: String { self == .today ? "Prayer Times" : rawValue.capitalized }
    }

    private func go(_ t: HaloTab) {
        guard t != tab else { return }
        TabFade.begin()
        tab = t
    }

    var body: some View {
        GeometryReader { outer in
            let top = outer.safeAreaInsets.top
            ZStack(alignment: .top) {
                TabView(selection: Binding(get: { tab }, set: { t in if t != tab { Haptics.flip() }; go(t) })) {
                    TodayScreen()
                        .tabItem { TabLabel(HaloTab.today.name, "sun.horizon.fill") }
                        .tag(HaloTab.today)
                    NiyyahScreen()
                        .tabItem { TabLabel(HaloTab.niyyah.name, "flame.fill") }
                        .tag(HaloTab.niyyah)
                    TasbihScreen()
                        .tabItem { TabLabel(HaloTab.tasbih.name, "circle.hexagonpath.fill") }
                        .tag(HaloTab.tasbih)
                    QiblaScreen()
                        .tabItem { TabLabel(HaloTab.qibla.name, "location.north.fill") }
                        .tag(HaloTab.qibla)
                    SunnahScreen()
                        .tabItem { TabLabel(HaloTab.sunnah.name, "checkmark.circle.fill") }
                        .tag(HaloTab.sunnah)
                }
                .tint(store.steadyPalette.accentColor)
                .id(typeSize)      // redrawn when the reader changes their text size

                IslandHalo(top: top) { go(.today) }
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: niyyah.finishedAt) { _, f in if f != nil { go(.niyyah) } }
        .onAppear {
            // `-HaloTab tasbih|qibla|niyyah|sunnah|today` opens on that tab.
            if let t = UserDefaults.standard.string(forKey: "HaloTab").flatMap(HaloTab.init) { tab = t }
            // `-HaloTabTour YES` walks through them all, for recording the change between tabs.
            if UserDefaults.standard.bool(forKey: "HaloTabTour") {
                Task { @MainActor in
                    for t in [HaloTab.niyyah, .tasbih, .qibla, .sunnah, .today, .sunnah, .niyyah, .today] {
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        go(t)
                    }
                }
            }
        }
    }
}

/// A tab's name and symbol: every symbol filled, one size and one weight.
private struct TabLabel: View {
    let title: String
    let symbol: String
    init(_ title: String, _ symbol: String) { self.title = title; self.symbol = symbol }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            if let image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)) {
                Image(uiImage: image.withRenderingMode(.alwaysTemplate))
            }
        }
    }
}

/// The halo around the Dynamic Island, in the chosen style, over every tab. It glows with the
/// current prayer's light and pulses as a prayer's time runs out; a tap brings you to Today.
struct IslandHalo: View {
    @EnvironmentObject var store: PhoneStore
    let top: CGFloat
    let tap: () -> Void

    var body: some View {
        GeometryReader { g in
            let island = Island.rect(width: g.size.width, top: top)
            ZStack(alignment: .top) {
                IslandStyleView(island: island)
                    .allowsHitTesting(false)
                Color.clear
                    .frame(width: island.width + 30, height: island.maxY + 6)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: tap)
                    .accessibilityLabel("Prayer Times")
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .top)
        }
        .ignoresSafeArea()
        // The wings of Detailed sit where the clock and battery would.
        .statusBarHidden(store.islandStyle == .detailed || (store.islandStyle == .rings && !Island.exists(top: top)))
    }
}

// MARK: - Today

/// Today, as Weather shows a city: the prayer you're in as the title over its own sky, the time
/// left large, the sun's path over the city, and the day's times in one glass list.
struct TodayScreen: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var scrub: ScrubModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var showPlace = false

    var body: some View {
        let t = scrub.time ?? store.now
        let palette = scrub.time.map(store.palette) ?? store.steadyPalette
        GeometryReader { g in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header(t)
                        .padding(.horizontal, HaloLayout.margin)
                    if let today = store.today {
                        hero(t: t, palette: palette)
                            .padding(.horizontal, HaloLayout.margin)
                            .padding(.top, HaloLayout.section)
                        stage(today, palette: palette, width: g.size.width)
                            .padding(.top, 14)
                        times(today, accent: palette.accentColor)
                            .padding(.horizontal, HaloLayout.margin)
                            .padding(.top, 6)
                        Footer()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 18)
                            .padding(.bottom, 30)
                    } else {
                        EmptyLocationView()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 120)
                    }
                }
            }
            .background(alignment: .top) {
                // The current prayer's sky, falling into black below the city.
                SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: reduceTransparency,
                              highContrast: contrast == .increased)
                    .frame(height: g.size.height * 0.75 + g.safeAreaInsets.top)
                    .overlay(LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                                    .init(color: .black.opacity(0), location: 0.35),
                                                    .init(color: .black.opacity(0.55), location: 0.67),
                                                    .init(color: .black, location: 0.97)], startPoint: .top, endPoint: .bottom))
                    .clipped()
                    .ignoresSafeArea()
                    .animation(Motion.slow, value: palette)
            }
            .background(Color.black.ignoresSafeArea())
        }
        .onAppear {   // `-HaloPlaceSheet YES`
            if UserDefaults.standard.bool(forKey: "HaloPlaceSheet") { showPlace = true }
        }
        .sheet(isPresented: $showPlace) { PlaceSheet().presentationDetents([.medium, .large]) }
    }

    /// The prayer you're in, or while you hold the sun, the one at that time.
    private func header(_ t: Date) -> some View {
        let title: String = {
            switch scrub.snapped {
            case .lastThird: return "Last third"
            case .midnight: return "Midnight"
            default: return store.window(at: t)?.title ?? ""
            }
        }()
        return ScreenHeader(tab: .today, title: title, note: store.arrival.map { "\($0.title) has begun" }) {
            Button {
                Haptics.flip(); showPlace = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "location.fill").font(HaloType.detail)
                    Text(store.placeName).font(HaloType.body).lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, HaloLayout.card)
                .frame(height: HaloLayout.button)
                .background(GlassCapsule(interactive: true))
            }
            .buttonStyle(PressDim())
            .frame(maxWidth: 170, alignment: .trailing)
            .accessibilityLabel("Location: \(store.placeName)")
        }
    }

    /// The time left, as large as Weather sets its temperature, its line, and when it ends.
    private func hero(t: Date, palette: Palette) -> some View {
        let window = store.window(at: t)
        let (big, small) = remaining(t, window: window)
        return VStack(alignment: .leading, spacing: 10) {
            KeyNumber(number: big, unit: small)
            GlowBar(progress: window?.progress(at: t) ?? 0, color: palette.light(for: window), height: 3,
                    animated: !scrub.isActive && scrub.time == nil, pulse: store.pulse)
            if let window {
                Text(window.isWaiting ? "Begins at \(store.timeString(window.end))" : "Ends at \(store.timeString(window.end))")
                    .font(HaloType.detail)
                    .foregroundStyle(.quiet)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 8)
    }

    private func remaining(_ t: Date, window: PrayerWindow?) -> (String, String) {
        if scrub.isActive || scrub.time != nil { return (store.timeString(t), "") }
        guard let window else { return ("", "") }
        let s = max(0, Int(window.end.timeIntervalSince(store.now)))
        let big = s < 60 ? "1m" : store.countdown(to: window.end)
        return (big, window.isWaiting ? "away" : "left")
    }

    /// The sun's path over today's city, full width. Touch and drag to hold the sun.
    private func stage(_ today: DaySchedule, palette: Palette, width: CGFloat) -> some View {
        let height: CGFloat = 158
        let scene = CGSize(width: width - 24, height: height)
        let path = SunPath(size: scene, schedule: today)
        let sun = path.point(scrub.time ?? store.now)
        return ZStack(alignment: .top) {
            SceneGround(palette: palette, schedule: today, size: scene, orbX: sun.x, orbAbove: sun.y < path.horizonY,
                        candle: 0, warmth: 0)
                // Out of the notch the city's ground has no edge to stop at: let it fall away into the sky.
                .mask {
                    // Wider than the scene: the city runs past both screen edges, so only its foot fades.
                    LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.72),
                                           .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                        .padding(.horizontal, -60)
                }
            PhoneSkyScene(schedule: today, palette: palette)
        }
        .frame(width: scene.width, height: height)
        .padding(.horizontal, 12)
    }

    /// The day's times, one glass list; the one you're in lit with the accent.
    private func times(_ today: DaySchedule, accent: Color) -> some View {
        let window = store.window(at: store.now)
        let current = window?.kind, waiting = window?.isWaiting == true
        // Waiting for Fajr, the day ahead is the one that counts, even just before midnight.
        let day = waiting && store.now > today[.fajr] ? store.tomorrow ?? today : today
        return VStack(spacing: 0) {
            ForEach(Array(PrayerKind.allCases.enumerated()), id: \.element) { i, kind in
                let on = kind == current
                let past = !waiting && day[kind] < store.now && !on
                HStack(spacing: 14) {
                    Image(systemName: kind.symbol)
                        .font(HaloType.body)
                        .foregroundStyle(on ? accent : .quiet)
                        .frame(width: 24)
                    Text(kind.title)
                        .font(on ? HaloType.label : HaloType.body)
                        .foregroundStyle(.white.opacity(past ? 0.6 : 1))
                    Spacer()
                    if on {
                        Circle().fill(accent).frame(width: 6, height: 6)
                            .shadow(color: accent, radius: 4)
                    }
                    Text(store.timeString(day[kind]))
                        .font(on ? HaloType.label : HaloType.body)
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(past ? 0.6 : 1))
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 45)
                .background {
                    if on {
                        LinearGradient(colors: [accent.opacity(0.22), accent.opacity(0.04)], startPoint: .leading, endPoint: .trailing)
                    }
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? .isSelected : [])
                .onLongPressGesture(minimumDuration: 0.12, maximumDistance: 24) {
                } onPressingChanged: { down in
                    if down { scrub.pin(.prayer(kind), store: store) } else { scrub.release() }
                }
                if i < PrayerKind.allCases.count - 1 {
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 54)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: HaloCorner.large, style: .continuous))
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: HaloCorner.large, style: .continuous)))
    }
}

/// The gear: the same corner of every tab, the same sheet, the island's style first.
struct SettingsButton: View {
    let tab: RootTabs.HaloTab
    @State private var shown = false

    var body: some View {
        Button {
            Haptics.flip(); shown = true
        } label: {
            HeaderGlyph(symbol: "gearshape.fill")
        }
        .buttonStyle(PressDim())
        .accessibilityLabel("Settings")
        .sheet(isPresented: $shown) { SettingsSheet() }
        .onAppear {   // `-HaloSettings YES`, on the tab it opens
            let d = UserDefaults.standard
            if d.bool(forKey: "HaloSettings"), (d.string(forKey: "HaloTab") ?? "today") == tab.rawValue { shown = true }
        }
    }
}

/// Halo's settings: the island's style and the quiet things, in a sheet from any tab.
struct SettingsSheet: View {
    @EnvironmentObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: HaloLayout.section) {
                    IslandSection()
                    SettingsSection()
                }
                .padding(.horizontal, HaloLayout.margin)
                .padding(.vertical, HaloLayout.top)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(store.steadyPalette.accentColor)
        .presentationDetents([.large])
        .presentationBackground { HaloSky() }
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Sunnah

/// The sunnah prayers of today across the whole screen: the week, then a row for each prayer.
/// Tap a row when it's prayed; hold one, or tap ⓘ, for why it matters.
struct SunnahScreen: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var sunnah: SunnahStore
    @State private var showReasons = false

    var body: some View {
        let accent = store.steadyPalette.accentColor
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ScreenHeader(tab: .sunnah, title: "Extra prayers") {
                    Button {
                        Haptics.flip(); showReasons = true
                    } label: {
                        HeaderGlyph(symbol: "info")
                    }
                    .buttonStyle(PressDim())
                    .accessibilityLabel("Why they matter")
                }
                if let moment = store.sunnahDay {
                    SunnahSection(moment: moment, accent: accent)
                        .padding(.top, HaloLayout.section)
                        .padding(.bottom, HaloLayout.bottom)
                } else {
                    EmptyLocationView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .padding(.horizontal, HaloLayout.margin)
        }
        .background(HaloSky())
        .sheet(isPresented: $showReasons) {
            SunnahReferenceSheet(items: store.sunnahDay.map { SunnahDay.items(on: $0.day) } ?? [])
        }
    }
}
