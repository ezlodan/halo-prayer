import SwiftUI

/// Halo on iPhone: five places along the bottom, and the halo around the Dynamic Island on every
/// one of them. Widgets stay on the Home and Lock Screens; inside, each part has room to be itself.
struct RootTabs: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    @AppStorage("tab") private var tab: HaloTab = .today
    @Environment(\.dynamicTypeSize) private var typeSize

    enum HaloTab: String { case today, niyyah, tasbih, qibla, sunnah }

    var body: some View {
        GeometryReader { outer in
            let top = outer.safeAreaInsets.top
            ZStack(alignment: .top) {
                TabView(selection: Binding(get: { tab }, set: { t in if t != tab { Haptics.flip() }; tab = t })) {
                    TodayScreen()
                        .tabItem { Label("Today", systemImage: "sun.horizon.fill") }
                        .tag(HaloTab.today)
                    NiyyahScreen()
                        .tabItem { Label("Niyyah", systemImage: "flame.fill") }
                        .tag(HaloTab.niyyah)
                    TasbihScreen()
                        .tabItem { Label("Tasbih", systemImage: "drop.fill") }
                        .tag(HaloTab.tasbih)
                    QiblaScreen()
                        .tabItem { Label("Qibla", systemImage: "location.north.line.fill") }
                        .tag(HaloTab.qibla)
                    SunnahScreen()
                        .tabItem { Label("Sunnah", systemImage: "moon.stars.fill") }
                        .tag(HaloTab.sunnah)
                }
                .tint(store.steadyPalette.accentColor)
                .id(typeSize)      // redrawn when the reader changes their text size

                IslandHalo(top: top) { withAnimation(Motion.standard) { tab = .today } }
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: niyyah.finishedAt) { _, f in if f != nil { tab = .niyyah } }
        .onAppear {
            // `-HaloTab tasbih|qibla|niyyah|sunnah|today` opens on that tab.
            if let t = UserDefaults.standard.string(forKey: "HaloTab").flatMap(HaloTab.init) { tab = t }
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
                    .accessibilityLabel("Today")
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .top)
        }
        .ignoresSafeArea()
        // The wings of Detailed sit where the clock and battery would.
        .statusBarHidden(store.islandStyle == .detailed)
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
    @State private var showSettings = false

    var body: some View {
        let t = scrub.time ?? store.now
        let palette = scrub.time.map(store.palette) ?? store.steadyPalette
        GeometryReader { g in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    topBar
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                    if let today = store.today {
                        hero(t: t, palette: palette)
                            .padding(.horizontal, 20)
                            .padding(.top, 22)
                        stage(today, palette: palette, width: g.size.width)
                            .padding(.top, 14)
                        times(today, accent: palette.accentColor)
                            .padding(.horizontal, 20)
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
        .onAppear { if UserDefaults.standard.bool(forKey: "HaloSettings") { showSettings = true } }   // `-HaloSettings YES`
        .sheet(isPresented: $showPlace) { PlaceSheet().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showSettings) { SettingsSheet(showPlace: $showPlace) }
    }

    private var topBar: some View {
        HStack {
            Button {
                Haptics.flip(); showPlace = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "location.fill").font(.fit(11, .semibold))
                    Text(store.placeName).font(.fit(15, .semibold)).lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(GlassCapsule(interactive: true))
            }
            .buttonStyle(PressDim())
            .accessibilityLabel("Place: \(store.placeName)")
            Spacer()
            Button {
                Haptics.flip(); showSettings = true
            } label: {
                Image(systemName: "circle.dashed")
                    .font(.fit(16, .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(GlassSurface(shape: Circle(), interactive: true))
            }
            .buttonStyle(PressDim())
            .accessibilityLabel("Halo and settings")
        }
    }

    /// The prayer as the title, the time left large beneath it, as Weather sets its temperature.
    /// Between midnight and Fajr no prayer is open, so it reads "Fajr in 2h 42m".
    private func hero(t: Date, palette: Palette) -> some View {
        let held = scrub.isActive || scrub.time != nil
        let window = store.window(at: t)
        let title: String = {
            switch scrub.snapped {
            case .lastThird: return "Last third"
            case .midnight: return "Midnight"
            default: return window.map { $0.isWaiting && !held ? "\($0.title) in" : $0.title } ?? ""
            }
        }()
        let (big, small) = remaining(t, window: window)
        let waiting = window?.isWaiting == true
        return VStack(alignment: .leading, spacing: 2) {
            Text(store.arrival.map { "\($0.title) has begun".uppercased() } ?? (waiting ? "NEXT" : "NOW"))
                .font(.fit(12, .semibold))
                .foregroundStyle(.white.opacity(0.65))
            Text(title)
                .font(.fit(40, .bold, design: .rounded))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(big)
                    .font(.system(size: 64, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text(small)
                    .font(.fit(22, .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.top, 2)
            GlowBar(progress: window?.progress(at: t) ?? 0, color: palette.light(for: window), height: 3,
                    animated: !scrub.isActive && scrub.time == nil, pulse: store.pulse)
                .padding(.top, 10)
            if let window {
                Text(window.isWaiting ? "Begins at \(store.timeString(window.end))" : "Ends at \(store.timeString(window.end))")
                    .font(.fit(13, .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 8)
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 8)
        .animation(Motion.standard, value: title)
        .accessibilityElement(children: .combine)
    }

    private func remaining(_ t: Date, window: PrayerWindow?) -> (String, String) {
        if scrub.isActive || scrub.time != nil { return (store.timeString(t), "") }
        guard let window else { return ("", "") }
        let s = max(0, Int(window.end.timeIntervalSince(store.now)))
        let big = s < 60 ? "1m" : store.countdown(to: window.end)
        return (big, window.isWaiting ? "" : "left")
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
                        .font(.fit(15, .semibold))
                        .foregroundStyle(on ? accent : .white.opacity(0.55))
                        .frame(width: 24)
                    Text(kind.title)
                        .font(.fit(17, on ? .semibold : .regular, design: .rounded))
                        .foregroundStyle(.white.opacity(past ? 0.6 : 1))
                    Spacer()
                    if on {
                        Circle().fill(accent).frame(width: 6, height: 6)
                            .shadow(color: accent, radius: 4)
                    }
                    Text(store.timeString(day[kind]))
                        .font(.fit(17, on ? .semibold : .regular, design: .rounded))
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
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
    }
}

/// Halo's settings: the island's style and the quiet things, in a sheet from Today.
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var showPlace: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    IslandSection()
                    SettingsSection(showPlace: Binding(get: { false }, set: { v in
                        if v { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showPlace = true } }
                    }))
                    Footer()
                }
                .padding(16)
            }
            .navigationTitle("Halo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(.black.opacity(0.6))
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Niyyah

/// Niyyah: name what you're about to do and hold to begin. The city sleeps until the intention
/// lights it; the candle burns down across the time you gave it.
struct NiyyahScreen: View {
    @EnvironmentObject var store: PhoneStore
    @EnvironmentObject var niyyah: NiyyahModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = Palette.niyyah(warmth: niyyah.warmth)
        GeometryReader { g in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NIYYAH")
                            .font(.fit(12, .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                        Text(niyyah.session != nil ? "In progress" : niyyah.finished != nil ? "Done" : "Set an intention")
                            .font(.fit(30, .bold))
                            .foregroundStyle(.white)
                            .contentTransition(.opacity)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)

                    if let today = store.today {
                        stage(today, width: g.size.width)
                            .padding(.top, 26)
                    }

                    Text("“Actions are only by intentions.” Name what you're about to do, give it time, and hold to begin. Halo keeps it with you, around the island and on the Lock Screen.")
                        .font(.fit(13, .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 20)
                        .padding(.top, 24)
                    Text("Bukhari 1")
                        .font(.fit(11, .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 30)
                }
            }
            .background(alignment: .top) {
                SkyBackground(palette: palette, notchHeight: 0, reduceTransparency: reduceTransparency,
                              highContrast: contrast == .increased)
                    .frame(height: g.size.height * 0.8 + g.safeAreaInsets.top)
                    .overlay(LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                                    .init(color: .black.opacity(0), location: 0.30),
                                                    .init(color: .black.opacity(0.55), location: 0.62),
                                                    .init(color: .black, location: 0.97)], startPoint: .top, endPoint: .bottom))
                    .clipped()
                    .ignoresSafeArea()
                    .animation(Motion.slow, value: niyyah.warmth)
            }
            .background(Color.black.ignoresSafeArea())
        }
    }

    /// The candle's arc over the sleeping city, the intention above it and the hold below.
    private func stage(_ today: DaySchedule, width: CGFloat) -> some View {
        let scene = CGSize(width: width - 24, height: PanelMetrics.scene)
        let heat = niyyah.heat
        return ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                RadialGradient(colors: [Color(hex: 0xFFC068), Color(hex: 0xFF7A22).opacity(0.55),
                                        Color(hex: 0xD04A14).opacity(0.22), .clear],
                               center: .center, startRadius: 0, endRadius: 220)
                    .frame(width: 460, height: 460)
                    .scaleEffect(x: 1.15, y: 0.5 + 0.25 * heat)
                    .offset(y: scene.height * SunPath.horizonRatio - 230)
                    .opacity(heat)
                    .blendMode(.plusLighter)
                    .frame(width: scene.width, height: scene.height, alignment: .top)
                    .allowsHitTesting(false)
                SceneGround(palette: store.steadyPalette, schedule: today, size: scene,
                            orbX: NiyyahArc.point(niyyah.sun(at: store.now), scene).x, orbAbove: true,
                            candle: 1, warmth: niyyah.warmth)
                    .mask {
                        // Wider than the scene: the city runs past both screen edges, so only its foot fades.
                        LinearGradient(stops: [.init(color: .white, location: 0), .init(color: .white, location: 0.72),
                                               .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                            .padding(.horizontal, -60)
                    }
            }
            .padding(.top, 8 + PanelMetrics.header + 4)
            .padding(.horizontal, 12)
            NiyyahSide(schedule: today)
        }
        .overlay(Embers())
        .frame(height: 8 + PanelMetrics.header + 4 + PanelMetrics.scene + 8 + PanelMetrics.cards + 14, alignment: .top)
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
                header
                    .padding(.top, 14)
                if let moment = store.sunnahDay {
                    SunnahSection(moment: moment, accent: accent)
                        .padding(.top, 18)
                    Text("Touch and hold a prayer for why it matters.")
                        .font(.fit(13, .regular))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 14)
                        .padding(.bottom, 24)
                } else {
                    EmptyLocationView().frame(maxWidth: .infinity).padding(.top, 80)
                }
            }
            .padding(.horizontal, 20)
        }
        .background {
            RadialGradient(colors: [store.steadyPalette.haloColor.opacity(0.22), .clear], center: .top,
                           startRadius: 0, endRadius: 420)
                .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showReasons) {
            SunnahReferenceSheet(items: store.sunnahDay.map { SunnahDay.items(on: $0.day) } ?? [])
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(progress)
                    .font(.fit(12, .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                    .contentTransition(.numericText())
                Text("Today")
                    .font(.fit(30, .bold))
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button {
                Haptics.flip(); showReasons = true
            } label: {
                Image(systemName: "info")
                    .font(.fit(17, .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(GlassSurface(shape: Circle(), interactive: true))
            }
            .buttonStyle(PressDim())
            .accessibilityLabel("Why the sunnah")
        }
    }

    private var progress: String {
        guard let day = store.sunnahDay?.day else { return "SUNNAH" }
        let counted = SunnahDay.items(on: day).filter(\.counts)
        let n = counted.filter(sunnah.log.done(on: day).contains).count
        return n == counted.count ? "SUNNAH · ALL DONE" : "SUNNAH · \(n) OF \(counted.count)"
    }
}
