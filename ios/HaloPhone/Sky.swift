import SwiftUI

/// The sky as a whole screen's background, twinkling slowly, in the colour of the prayer it is.
struct HaloSky: View {
    @EnvironmentObject var store: PhoneStore
    var body: some View {
        let palette = store.steadyPalette
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { tl in
            StarSky(palette: palette, t: tl.date.timeIntervalSinceReferenceDate)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
