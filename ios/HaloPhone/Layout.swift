import SwiftUI

// The one standard every screen and sheet is set to (README › Standard). Nothing sets a size, a
// weight or a margin of its own.

/// Where things go.
enum HaloLayout {
    /// The screen's side margin, in tabs and sheets alike.
    static let margin: CGFloat = 20
    /// From the safe area to the header, and from the last control to the tab bar.
    static let top: CGFloat = 14, bottom: CGFloat = 24
    /// Between a header and what follows, between groups, and inside a card.
    static let section: CGFloat = 18, card: CGFloat = 16
    /// Every round glass button in a header.
    static let button: CGFloat = 48
}

/// Seven sizes. Weight means something: bold is the one title, semibold is a button or the one
/// row that's current, and everything else is regular.
enum HaloType {
    /// The tab's name, in capitals above the title.
    static var eyebrow: Font { .fit(12, .semibold) }
    /// One to a screen.
    static var title: Font { .fit(30, .bold) }
    /// The screen's one number: large, so it needs no weight.
    static let number = Font.system(size: 72, weight: .light, design: .rounded)
    /// The words that finish the number.
    static var unit: Font { .fit(20) }
    /// Buttons, a card's heading, the current row.
    static var label: Font { .fit(17, .semibold) }
    static var body: Font { .fit(17) }
    static var detail: Font { .fit(13) }

    /// The Arabic, in Apple's own face.
    static var arabic: Font { .fit(34, .medium, design: .default) }
    /// Beside the Dynamic Island, where the island sets the size.
    static let wing = Font.system(size: 11.5, weight: .semibold, design: .rounded)
}

extension ShapeStyle where Self == Color {
    /// Words that support others.
    static var quiet: Color { .white.opacity(0.6) }
}

/// The top of every tab: its name, what it's for or what it shows, and the gear in the corner.
/// A tab with a control of its own puts it to the gear's left.
struct ScreenHeader<Control: View>: View {
    let tab: RootTabs.HaloTab
    let title: String
    /// Takes the tab's name's place for a moment: "Asr has begun".
    var note: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text((note ?? tab.name).uppercased())
                    .font(HaloType.eyebrow)
                    .foregroundStyle(.quiet)
                    .contentTransition(.opacity)
                Phrase(id: title, alignment: .topLeading) {
                    Text(title)
                        .font(HaloType.title)
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .animation(Motion.standard, value: note)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            control
            SettingsButton(tab: tab)
        }
        .padding(.top, HaloLayout.top)
    }
}

extension ScreenHeader where Control == EmptyView {
    init(tab: RootTabs.HaloTab, title: String, note: String? = nil) {
        self.init(tab: tab, title: title, note: note) { EmptyView() }
    }
}

/// A header button's face: a symbol in a circle of glass, one size everywhere.
struct HeaderGlyph: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(HaloType.label)
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: HaloLayout.button, height: HaloLayout.button)
            .background(GlassSurface(shape: Circle(), interactive: true))
    }
}

/// The screen's number with the words that finish it: "26m left".
struct KeyNumber: View {
    let number: String
    let unit: String
    /// The unit held to the right margin, so it stays put as the number beside it grows.
    var apart = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(number)
                .font(HaloType.number)
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)      // a short screen scrolls; the number doesn't shrink
                .layoutPriority(1)
            Text(unit)
                .font(HaloType.unit)
                .monospacedDigit()
                .foregroundStyle(.quiet)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: apart ? .trailing : .leading)
        }
        .animation(Motion.quick, value: number + unit)
        .accessibilityElement(children: .combine)
    }
}

/// Words that give way to others in place: the old fade as the new come up, and the space between
/// never moves.
struct Phrase<ID: Hashable, Content: View>: View {
    let id: ID
    let alignment: Alignment
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: alignment) { content().id(id).transition(.blurReplace) }
            .animation(Motion.slow, value: id)
    }
}

/// One tab dissolving into the next. The system's tab bar swaps its pages with a cut; this fades
/// the pages alone, on the app's own curve. The stars stand in the same places on every tab, so
/// the sky holds still while what's in front of it changes.
@MainActor
enum TabFade {
    static func begin() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let tabs = windows.lazy.compactMap({ $0.rootViewController.flatMap(find) }).first else { return }
        let screens = tabs.children.compactMap(\.viewIfLoaded)
        // What holds the pages and outlives each, beside the tab bar and not around it.
        guard let pages = tabs.view.subviews.first(where: { v in screens.contains { $0.isDescendant(of: v) } }) else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = Motion.standardTime
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        pages.layer.add(fade, forKey: "tab")
    }

    static func find(_ c: UIViewController) -> UITabBarController? {
        c as? UITabBarController ?? c.children.lazy.compactMap(find).first
    }
}
