import SwiftUI

/// The open notch's sky, at phone size: the hour's gradient and stars, the day's sun path as a
/// fine line with the sun (or moon) riding it, and the city standing on the horizon.
struct SkyScene: View {
    let palette: Palette
    let schedule: DaySchedule?
    let now: Date
    let city: City?
    var waterfront = false
    var showsSun = true

    /// Where the horizon sits, as a share of the screen's height.
    static let horizon: CGFloat = 0.74
    private let rise: CGFloat = 70

    var body: some View {
        GeometryReader { g in
            let horizonY = g.size.height * Self.horizon
            ZStack(alignment: .topLeading) {
                SkyBackground(palette: palette, notchHeight: 40, reduceTransparency: false, highContrast: false)

                if let schedule {
                    let path = SunPath(size: CGSize(width: g.size.width, height: horizonY / SunPath.horizonRatio),
                                       schedule: schedule)
                    SunArc(path: path, now: now, palette: palette)
                        .opacity(showsSun ? 1 : 0.35)
                        .animation(Motion.slow, value: showsSun)
                }

                Landscape(palette: palette, seed: daySeed, horizon: rise, city: city,
                          orbX: orbX(width: g.size.width, horizonY: horizonY), orbAbove: sunUp, waterfront: waterfront)
                    .frame(width: g.size.width, height: g.size.height - horizonY + rise)
                    .offset(y: horizonY - rise)
            }
            .animation(Motion.slow, value: palette)
        }
    }

    private var daySeed: UInt64 {
        UInt64(Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 1)
    }

    private var sunUp: Bool {
        guard let s = schedule else { return false }
        return now >= s[.sunrise] && now < s[.maghrib]
    }

    private func orbX(width: CGFloat, horizonY: CGFloat) -> CGFloat? {
        guard let s = schedule else { return nil }
        let f = SunPath.fraction(now, noon: s[.dhuhr])
        return width * (sunUp ? f : (f + 0.5).truncatingRemainder(dividingBy: 1))
    }
}

/// The day's sun path: dotted ahead, lit behind, with the sun glowing where it is now. Below
/// the horizon it becomes a small moon.
struct SunArc: View {
    let path: SunPath
    let now: Date
    let palette: Palette

    var body: some View {
        let f = path.fraction(now)
        let sun = path.point(fraction: f)
        let above = sun.y < path.horizonY
        // At night the moon rides the same arc, half a day behind the sun.
        let p = above ? sun : path.point(fraction: (f + 0.5).truncatingRemainder(dividingBy: 1))
        ZStack(alignment: .topLeading) {
            path.curve()
                .stroke(.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 5]))
            if above {
                path.curve(from: 0, to: f)
                    .stroke(LinearGradient(colors: [palette.accentColor.opacity(0), palette.accentColor.opacity(0.75)],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    .shadow(color: palette.glowColor.opacity(0.6), radius: 4)
            }

            // Soft light around the sun.
            Circle()
                .fill(RadialGradient(colors: [palette.glowColor.opacity(above ? 0.55 : 0.25), .clear],
                                     center: .center, startRadius: 2, endRadius: 60))
                .frame(width: 120, height: 120)
                .position(p)
            Group {
                if above {
                    Circle().fill(.white).frame(width: 12, height: 12)
                        .shadow(color: palette.glowColor, radius: 10)
                } else {
                    Image(systemName: "moon.fill").font(.system(size: 13)).foregroundStyle(.white.opacity(0.9))
                        .shadow(color: palette.glowColor, radius: 8)
                }
            }
            .position(p)
        }
        .allowsHitTesting(false)
    }
}
