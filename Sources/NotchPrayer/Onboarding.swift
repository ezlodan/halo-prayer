import AppKit
import SwiftUI
import ServiceManagement
import Adhan

/// The first-run welcome: location, calculation, closed style and open at login.
@MainActor
final class OnboardingWindow {
    static let doneKey = "onboarded.v1"

    /// True on first run, or when launched with `--onboarding`.
    static var needed: Bool {
        !UserDefaults.standard.bool(forKey: doneKey) || CommandLine.arguments.contains("--onboarding")
    }

    private var window: NSWindow?

    func show(store: PrayerStore, notch: NotchController) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = OnboardingView(store: store, state: notch.state) { [weak self] openAtLogin in
            self?.finish(openAtLogin: openAtLogin, notch: notch)
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 540),
                         styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        w.contentView = host
        // With a full-size content view the frame is the whole window, title bar included.
        w.setFrame(NSRect(x: 0, y: 0, width: 460, height: 540), display: false)
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func finish(openAtLogin: Bool, notch: NotchController) {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        do {
            if openAtLogin {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Open at login: \(error)")
        }
        window?.close()
        window = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            MainActor.assumeIsolated { notch.peek() }
        }
    }
}

struct OnboardingView: View {
    @ObservedObject var store: PrayerStore
    @ObservedObject var state: NotchState
    let onFinish: (Bool) -> Void

    @ViewState private var step = 0
    @ViewState private var city = ""
    @ViewState private var cityFailed = false
    @ViewState private var openAtLogin = true

    private let stepCount = 4

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack(alignment: .top) {
                content
                    .id(step)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 16)),
                                            removal: .opacity))
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            footer
        }
        .frame(width: 460, height: 540)
        .background(Color(white: 0.07))
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    // MARK: Header

    private var header: some View {
        let p = store.palette(at: store.now)
        return ZStack(alignment: .top) {
            LinearGradient(colors: [p.skyTop.color, p.skyBottom.color], startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(p.glow.color)
                .frame(width: 46, height: 46)
                .shadow(color: p.glow.color.opacity(0.9), radius: 22)
                .shadow(color: p.glow.color.opacity(0.5), radius: 44)
                .offset(y: 62)
            NotchShape(topRadius: 6, bottomRadius: 10)
                .fill(Color.black)
                .frame(width: 150, height: 28)
        }
        .frame(height: 150)
        .frame(maxWidth: .infinity)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .black, location: 0.55),
                                     .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    // MARK: Steps

    @ViewBuilder private var content: some View {
        switch step {
        case 0: welcome
        case 1: location
        case 2: calculation
        default: style
        }
    }

    private func title(_ t: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 22) {
            title("Prayer times, in your notch.",
                  "A quiet countdown to the current prayer lives in your MacBook's notch. Hover it to see the whole day.")
            Label("Works offline. Your location never leaves this Mac.", systemImage: "lock.fill")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.top, 8)
    }

    private var location: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Where are you?", "Prayer times depend on where you are. Your location stays on this Mac.")
            Button {
                cityFailed = false
                store.useCurrentLocation()
            } label: {
                Label("Use my location", systemImage: "location.fill")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            HStack(spacing: 8) {
                TextField("Or type a city, e.g. Toronto", text: $city)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .onSubmit(setCity)
                Button("Set", action: setCity)
                    .controlSize(.large)
                    .disabled(city.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            status
        }
        .padding(.top, 8)
    }

    private func setCity() {
        let q = city.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        cityFailed = false
        store.setCity(q) { ok in cityFailed = !ok }
    }

    @ViewBuilder private var status: some View {
        Group {
            if cityFailed {
                Label("Couldn't find that place. Try adding the country.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if store.locationDenied && !store.hasLocation {
                Label("Location is off for Notch Prayer. Type your city instead.", systemImage: "location.slash")
                    .foregroundStyle(.white.opacity(0.6))
            } else if store.hasLocation {
                Label {
                    Text(store.placeName).foregroundStyle(.white)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            } else {
                Text("Locating…").foregroundStyle(.white.opacity(0.5))
            }
        }
        .font(.system(size: 12.5))
    }

    private var calculation: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("How times are calculated", "Picked for your region. You can change this anytime from the menu bar.")
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel("METHOD")
                Picker("", selection: $store.method) {
                    ForEach(MethodChoice.allCases) { choice in
                        Text(choice == .auto
                             ? "Automatic (\(MethodChoice.shortLabel(store.regionalMethod)))"
                             : choice.label)
                            .tag(choice)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel("ASR")
                HStack(spacing: 10) {
                    ChoiceCard(title: "Standard", detail: "Shafiʿi, Maliki, Hanbali",
                               selected: store.madhab == .shafi) { store.madhab = .shafi }
                    ChoiceCard(title: "Hanafi", detail: "Later Asr",
                               selected: store.madhab == .hanafi) { store.madhab = .hanafi }
                }
            }
        }
        .padding(.top, 8)
    }

    private var style: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Make it yours", "How the notch looks when it's closed.")
            HStack(spacing: 10) {
                ChoiceCard(title: "Detailed", detail: "Prayer, time left and a progress bar",
                           selected: !state.minimal) { withAnimation(Motion.close) { state.minimal = false } }
                ChoiceCard(title: "Minimal", detail: "Just a thin glowing line",
                           selected: state.minimal) { withAnimation(Motion.close) { state.minimal = true } }
            }
            HStack {
                Text("Open at login")
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                Spacer()
                Toggle("Open at login", isOn: $openAtLogin)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            Label("Hover the notch anytime. Slide along the sun's path to see the whole day.", systemImage: "hand.point.up.left")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private func sectionLabel(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(.white.opacity(0.45))
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<stepCount, id: \.self) { i in
                    Circle()
                        .fill(.white.opacity(i == step ? 0.9 : 0.2))
                        .frame(width: 6, height: 6)
                }
            }
            Spacer()
            if step > 0 {
                Button("Back") { withAnimation(Motion.snappy) { step -= 1 } }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 8)
            }
            Button(action: next) {
                Text(step == 0 ? "Get started" : step == stepCount - 1 ? "Done" : "Continue")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(.white.opacity(canContinue ? 1 : 0.35)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .disabled(!canContinue)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 26)
        .padding(.top, 12)
    }

    private var canContinue: Bool { step != 1 || store.hasLocation }

    private func next() {
        guard canContinue else { return }
        if step == stepCount - 1 {
            onFinish(openAtLogin)
        } else {
            withAnimation(Motion.snappy) { step += 1 }
        }
    }
}

private struct ChoiceCard: View {
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(selected ? 0.12 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(selected ? 0.5 : 0.1), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
