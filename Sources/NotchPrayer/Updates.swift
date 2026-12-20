import AppKit
import SwiftUI
import Sparkle

// MARK: - Release notes

/// One line of a release's notes: "Title: detail", or a title alone.
struct ReleaseNote: Hashable {
    let title: String
    let detail: String?

    init(line: String) {
        let line = line.trimmingCharacters(in: .whitespaces)
        if let r = line.range(of: ": ") {
            title = String(line[..<r.lowerBound])
            let rest = line[r.upperBound...].trimmingCharacters(in: .whitespaces)
            detail = rest.isEmpty ? nil : rest
        } else {
            title = line
            detail = nil
        }
    }

    init(title: String, detail: String?) {
        self.title = title
        self.detail = detail
    }
}

struct Release: Hashable {
    let version: String
    let notes: [ReleaseNote]
}

enum ReleaseNotes {
    /// Every release's notes, newest first, from the WhatsNew.md that ships inside the app.
    /// release.sh adds a section to the top of Support/WhatsNew.md for each version.
    static let bundled: [Release] = {
        guard let url = Bundle.main.url(forResource: "WhatsNew", withExtension: "md")
                ?? devCopy,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }()

    /// Running from `swift run` there's no bundle: read the file in the checkout.
    private static var devCopy: URL? {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Support/WhatsNew.md")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// `## 0.2.2 · 20 Dec 2026` starts a release; `- Title: detail` is one note in it.
    static func parse(_ text: String) -> [Release] {
        var out: [Release] = []
        var version: String?
        var notes: [ReleaseNote] = []
        func flush() {
            if let version, !notes.isEmpty { out.append(Release(version: version, notes: notes)) }
            notes = []
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                flush()
                version = line.dropFirst(3).split(whereSeparator: { $0 == " " || $0 == "·" }).first.map(String.init)
            } else if line.hasPrefix("- "), version != nil {
                notes.append(ReleaseNote(line: String(line.dropFirst(2))))
            }
        }
        flush()
        return out
    }

    /// The notes in an appcast item's description, as release.sh writes them:
    /// `<li><b>Title</b> detail</li>`. Older items only have a `<p>`.
    static func fromHTML(_ html: String) -> [ReleaseNote] {
        let items = matches(of: "<li[^>]*>(.*?)</li>", in: html)
        if !items.isEmpty {
            return items.map { item in
                if let bold = matches(of: "<b>(.*?)</b>", in: item).first {
                    let rest = plain(item.replacingOccurrences(of: "<b>\(bold)</b>", with: ""))
                    return ReleaseNote(title: plain(bold), detail: rest.isEmpty ? nil : rest)
                }
                return ReleaseNote(line: plain(item))
            }
        }
        return matches(of: "<p[^>]*>(.*?)</p>", in: html).map { ReleaseNote(title: plain($0), detail: nil) }
    }

    private static func matches(of pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap {
            $0.numberOfRanges > 1 ? ns.substring(with: $0.range(at: 1)) : nil
        }
    }

    private static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (k, v) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
            t = t.replacingOccurrences(of: k, with: v)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "0.2.10" > "0.2.9".
    static func isNewer(_ a: String, than b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedDescending
    }
}

// MARK: - The updater

/// Halo's own face for Sparkle. Sparkle still finds, checks the signature of, downloads and
/// installs updates; this draws every step of it in one window that looks like Halo:
/// "Halo 0.2.2 is here" with what's new, one Update button, a glowing progress line, and Halo
/// restarting itself. After an update, the first launch shows what's new once.
@MainActor
final class HaloUpdater: NSObject, ObservableObject, SPUUserDriver {
    enum Phase: Equatable {
        case checking
        case available(stage: SPUUserUpdateStage, infoOnly: Bool)
        case downloading(Double?)
        case installing
        case upToDate
        case failed(String)
        case whatsNew
    }

    @Published private(set) var phase: Phase = .checking
    @Published private(set) var version = ""
    @Published private(set) var releases: [Release] = []
    /// An update found and put off ("Later"). The menu offers it and the menu bar icon has a dot.
    @Published private(set) var waiting: String?

    var onWaitingChange: ((String?) -> Void)?
    /// While true (a Niyyah session under way), a scheduled check only marks the menu.
    var isBusy: () -> Bool = { false }
    weak var store: PrayerStore?

    private var updater: SPUUpdater?
    private var window: NSWindow?
    private var reply: ((SPUUserUpdateChoice) -> Void)?
    private var acknowledge: (() -> Void)?
    private var cancelDownload: (() -> Void)?
    private var infoURL: URL?
    private var expected: UInt64 = 0
    private var received: UInt64 = 0

    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private static let seenKey = "whatsNew.seen"

    /// A build without Halo's key (`./release.sh keys` not run) leaves the updater off.
    func start() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? "SPARKLE_PUBLIC_KEY"
        guard key != "SPARKLE_PUBLIC_KEY" else { return }
        let u = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: nil)
        do {
            try u.start()
            updater = u
        } catch {
            NSLog("Updater: \(error)")
        }
    }

    func checkForUpdates() {
        guard let updater else {
            show(.failed("Updates are off in this copy of Halo."), activate: true)
            return
        }
        updater.checkForUpdates()
    }

    // MARK: What's new after an update

    /// On the first launch of a new version, once: what's new since the version last seen.
    /// A first install has nothing to compare with, so it only remembers this version.
    func launched(firstRun: Bool) {
        let d = UserDefaults.standard
        let seen = d.string(forKey: Self.seenKey)
        d.set(Self.current, forKey: Self.seenKey)
        if CommandLine.arguments.contains("--whats-new") { showWhatsNew(since: nil); return }
        guard !firstRun, seen != Self.current else { return }
        // Read in the update window just before the restart.
        if d.string(forKey: "whatsNew.read") == Self.current { return }
        // Before this window existed (0.2.1 and older) nothing was remembered.
        if let seen, !ReleaseNotes.isNewer(Self.current, than: seen) { return }
        showWhatsNew(since: seen)
    }

    /// Releases newer than `since` (or the latest alone), at most three.
    func showWhatsNew(since: String?) {
        let all = ReleaseNotes.bundled
        var list = all.filter { since.map { s in ReleaseNotes.isNewer($0.version, than: s) } ?? false }
        if list.isEmpty { list = Array(all.prefix(1)) }
        guard !list.isEmpty else { return }
        releases = Array(list.prefix(3))
        version = Self.current
        show(.whatsNew, activate: true)
    }

    /// `--update-preview [available|downloading|installing|uptodate]`: the window as it looks
    /// at that step, with the newest notes, and no real update behind it.
    func preview(_ what: String) {
        version = ReleaseNotes.bundled.first?.version ?? Self.current
        releases = Array(ReleaseNotes.bundled.prefix(1))
        let p: Phase = switch what {
        case "downloading": .downloading(0.42)
        case "installing": .installing
        case "uptodate": .upToDate
        default: .available(stage: .notDownloaded, infoOnly: false)
        }
        show(p, activate: true)
    }

    // MARK: Buttons

    func update() {
        if case .available(_, true) = phase {
            if let infoURL { NSWorkspace.shared.open(infoURL) }
            finish(.dismiss)
            return
        }
        // They've read this version's notes here; no need to show them again after the restart.
        UserDefaults.standard.set(version, forKey: "whatsNew.read")
        let r = reply
        reply = nil
        withAnimation(Motion.standard) { phase = .downloading(nil) }
        r?(.install)
    }

    func later() { finish(.dismiss) }

    func skip() {
        setWaiting(nil)
        finish(.skip)
    }

    func cancel() {
        cancelDownload?()
        cancelDownload = nil
        close()
    }

    func done() {
        let a = acknowledge
        acknowledge = nil
        a?()
        close()
    }

    private func finish(_ choice: SPUUserUpdateChoice) {
        if choice == .dismiss, case .available = phase { setWaiting(version) }
        let r = reply
        reply = nil
        r?(choice)
        close()
    }

    private func setWaiting(_ v: String?) {
        waiting = v
        onWaitingChange?(v)
    }

    // MARK: SPUUserDriver

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        // Info.plist already turns daily checks on; this is only asked if that's missing.
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        version = Self.current
        releases = []
        show(.checking, activate: true)
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        self.reply = reply
        version = appcastItem.displayVersionString
        infoURL = appcastItem.infoURL
        let notes = ReleaseNotes.fromHTML(appcastItem.itemDescription ?? "")
        releases = notes.isEmpty ? [] : [Release(version: version, notes: notes)]
        let phase = Phase.available(stage: state.stage, infoOnly: appcastItem.isInformationOnlyUpdate)
        // A background check never interrupts a Niyyah: the menu holds the update until later.
        if !state.userInitiated && isBusy() && window == nil {
            setWaiting(version)
            self.reply = nil
            reply(.dismiss)
            return
        }
        setWaiting(version)
        show(phase, activate: state.userInitiated)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        let html = String(data: downloadData.data, encoding: .utf8) ?? ""
        let notes = ReleaseNotes.fromHTML(html)
        if !notes.isEmpty { releases = [Release(version: version, notes: notes)] }
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        acknowledge = acknowledgement
        version = Self.current
        show(.upToDate, activate: false)
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        acknowledge = acknowledgement
        // Errors from a background check stay quiet; Sparkle tries again tomorrow.
        guard window != nil else { acknowledgement(); acknowledge = nil; return }
        show(.failed(error.localizedDescription), activate: false)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        cancelDownload = cancellation
        expected = 0
        received = 0
        show(.downloading(nil), activate: false)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expected = expectedContentLength
        received = 0
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        guard expected > 0 else { return }
        // Downloading is the first 85% of the line; unpacking the rest.
        phase = .downloading(0.85 * min(1, Double(received) / Double(expected)))
    }

    func showDownloadDidStartExtractingUpdate() {
        cancelDownload = nil
        phase = .downloading(0.85)
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        phase = .downloading(0.85 + 0.15 * progress)
    }

    /// They already chose Update, so Halo goes straight on to restart.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        show(.installing, activate: false)
        setWaiting(nil)
        reply(.install)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        show(.installing, activate: false)
        // Something kept Halo from quitting (a menu held open, say): ask again shortly.
        if !applicationTerminated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { retryTerminatingApplication() }
        }
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func showUpdateInFocus() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func dismissUpdateInstallation() {
        cancelDownload = nil
        reply = nil
        switch phase {
        case .whatsNew, .upToDate, .failed: break
        default: close()
        }
    }

    // MARK: Window

    private func show(_ p: Phase, activate: Bool) {
        if window == nil {
            withAnimation(nil) { phase = p }
            makeWindow()
        } else {
            withAnimation(Motion.standard) { phase = p }
        }
        guard let window else { return }
        if activate || NSApp.isActive {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            // A background check: in front, without taking the keyboard from what they're doing.
            window.orderFrontRegardless()
        }
    }

    private func makeWindow() {
        let view = UpdateView(model: self, store: store)
        let w = UpdateWindow(contentRect: NSRect(origin: .zero, size: UpdateView.size),
                             styleMask: [.titled, .closable, .fullSizeContentView],
                             backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = .black
        w.isReleasedWhenClosed = false
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.onClose = { [weak self] in self?.windowClosed() }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        w.contentView = host
        w.setFrame(NSRect(origin: .zero, size: UpdateView.size), display: false)
        w.center()
        window = w
    }

    private func close() {
        guard let w = window else { return }
        window = nil
        w.onClose = nil
        w.close()
        w.contentView = nil
    }

    /// The close button: whatever the window was asking, the answer is "not now".
    private func windowClosed() {
        window = nil
        if reply != nil { finish(.dismiss) }
        if let a = acknowledge { acknowledge = nil; a() }
    }
}

private final class UpdateWindow: NSWindow {
    var onClose: (() -> Void)?
    override func close() {
        let c = onClose
        onClose = nil
        super.close()
        c?()
    }
}

// MARK: - The window

struct UpdateView: View {
    static let size = CGSize(width: 440, height: 500)
    static let sceneHeight: CGFloat = 176

    @ObservedObject var model: HaloUpdater
    let store: PrayerStore?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewState private var appeared = false

    private var palette: Palette {
        guard let store, let d = store.today else { return .isha }
        return PrayerStore.palette(at: store.now, schedule: d)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
                .padding(.top, 12)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.black)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(Motion.slow) { appeared = true } }
    }

    // MARK: Header

    private var kicker: String {
        switch model.phase {
        case .whatsNew: "Updated"
        case .available, .downloading, .installing: "Update available"
        case .checking, .upToDate, .failed: "Updates"
        }
    }

    private var title: String {
        switch model.phase {
        case .whatsNew: "What’s new in Halo"
        case .available: "Halo \(model.version) is here"
        case .downloading: "Getting Halo \(model.version)"
        case .installing: "Restarting Halo"
        case .checking: "Checking for updates"
        case .upToDate: "You’re up to date"
        case .failed: "Couldn’t check for updates"
        }
    }

    private var subtitle: String {
        switch model.phase {
        case .whatsNew: "You’re on version \(HaloUpdater.current)."
        case .available(.downloaded, _), .available(.installing, _): "Ready to install. You have \(HaloUpdater.current)."
        case .available: "You have \(HaloUpdater.current)."
        case .downloading: "This takes a few seconds."
        case .installing: "Halo will be back in a moment."
        case .checking: "One moment."
        case .upToDate: "Halo \(HaloUpdater.current) is the newest version."
        case .failed(let message): message
        }
    }

    private var header: some View {
        let p = palette
        let city = SkylineChoice.city(UserDefaults.standard.string(forKey: "style.skyline"), here: store?.city)
        return ZStack(alignment: .bottomLeading) {
            SkyBackground(palette: p, notchHeight: 0, reduceTransparency: reduceTransparency,
                          highContrast: contrast == .increased)
            Landscape(palette: p, seed: 20807, horizon: 74, city: city)
                .frame(width: Self.size.width + 40, height: 98)
                .offset(x: -20)
                .frame(maxHeight: .infinity, alignment: .bottom)
            // The scene sinks into the window's black, so the notes sit on night.
            LinearGradient(colors: [.clear, .black.opacity(0.55), .black],
                           startPoint: UnitPoint(x: 0.5, y: 0.45), endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Text(kicker.uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(p.accentColor)
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
                    .contentTransition(.opacity)
            }
            .shadow(color: .black.opacity(0.35), radius: 8)
            .padding(.horizontal, 24)
            .padding(.bottom, 6)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 6)
        }
        .frame(width: Self.size.width, height: Self.sceneHeight)
        .clipped()
        .animation(Motion.standard, value: model.phase)
    }

    // MARK: Notes

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .checking:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .upToDate, .failed:
            EmptyView()
        default:
            if model.releases.isEmpty {
                Text("Improvements and fixes.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
            } else {
                notes
            }
        }
    }

    private var notes: some View {
        let accent = palette.accentColor
        let several = model.releases.count > 1
        var index = 0
        let rows: [(Release, [(Int, ReleaseNote)])] = model.releases.map { r in
            (r, r.notes.map { n in defer { index += 1 }; return (index, n) })
        }
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(rows, id: \.0) { release, items in
                    if several {
                        Text("Halo \(release.version)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.45))
                            .padding(.top, release == rows.first?.0 ? 0 : 6)
                    }
                    ForEach(items, id: \.0) { i, note in
                        NoteRow(note: note, accent: accent)
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 8)
                            .animation(Motion.slow.delay(0.12 + 0.06 * Double(min(i, 8))), value: appeared)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 8)
        }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88),
                                     .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    /// `--update-preview [available|downloading|installing|uptodate]`: the window as it looks
    /// at that step, with the newest notes, and no real update behind it.
    func preview(_ what: String) {
        version = ReleaseNotes.bundled.first?.version ?? Self.current
        releases = Array(ReleaseNotes.bundled.prefix(1))
        let p: Phase = switch what {
        case "downloading": .downloading(0.42)
        case "installing": .installing
        case "uptodate": .upToDate
        default: .available(stage: .notDownloaded, infoOnly: false)
        }
        show(p, activate: true)
    }

    // MARK: Buttons

    @ViewBuilder private var footer: some View {
        let accent = palette.accentColor
        switch model.phase {
        case .available(let stage, let infoOnly):
            HStack(spacing: 14) {
                if stage == .notDownloaded {
                    Button("Skip This Version") { model.skip() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.4))
                }
                Spacer()
                Button("Later") { model.later() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
                    .keyboardShortcut(.cancelAction)
                PrimaryButton(title: infoOnly ? "Learn More" : stage == .notDownloaded ? "Update" : "Restart Halo") { model.update() }
            }
        case .downloading, .installing:
            let p: Double? = { if case .downloading(let v) = model.phase { return v } else { return 1 } }()
            VStack(alignment: .leading, spacing: 10) {
                GlowBar(progress: max(0.02, p ?? 0.02), color: accent, height: 3, trackOpacity: 0.12, bloom: 0.5)
                HStack {
                    Text(p.map { $0 >= 1 ? "Installing…" : "Downloading… \(Int(($0 * 100).rounded()))%" } ?? "Downloading…")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.6))
                        .contentTransition(.numericText())
                    Spacer()
                    if case .downloading = model.phase, (p ?? 0) < 0.85 {
                        Button("Cancel") { model.cancel() }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
            }
            .animation(Motion.quick, value: model.phase)
        case .checking:
            HStack { Spacer() }
        case .whatsNew, .upToDate, .failed:
            HStack {
                Spacer()
                PrimaryButton(title: model.phase == .whatsNew ? "Continue" : "OK") { model.done() }
            }
        }
    }
}

/// A glowing point in the hour's colour, the title, and a quieter line under it.
private struct NoteRow: View {
    let note: ReleaseNote
    let accent: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Circle()
                .fill(accent)
                .frame(width: 6, height: 6)
                .shadow(color: accent.opacity(0.9), radius: 4)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                if let d = note.detail {
                    Text(d)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    @ViewState private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(Capsule().fill(.white.opacity(hover ? 1 : 0.92)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.defaultAction)
        .onHover { h in withAnimation(Motion.quick) { hover = h } }
    }
}
