import Adhan
import SwiftUI

/// Place and method on their own, from the location on Prayer Times.
struct PlaceSheet: View {
    @EnvironmentObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PlaceForm(done: { dismiss() })
                .toolbar {
                    if store.hasLocation {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
                }
        }
        .tint(store.steadyPalette.accentColor)
        .environment(\.colorScheme, .dark)
        .presentationBackground { HaloSky() }
    }
}

/// Where you are and how times are worked out: current location or a city, the method, the Asr,
/// and the skyline on the horizon.
struct PlaceForm: View {
    @EnvironmentObject var store: PhoneStore
    @State private var query = ""
    @State private var searching = false
    @State private var failed = false
    /// Once a place is chosen. Within Settings there's nothing to close.
    var done: () -> Void = {}

    var body: some View {
        Form {
            Section("Location") {
                HStack {
                    Text(store.placeName)
                    Spacer()
                    if searching { ProgressView() }
                }
                TextField("Search a city", text: $query)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.search)
                    .onSubmit(search)
                Button {
                    Haptics.flip()
                    store.useCurrentLocation()
                    done()
                } label: { Label("Use current location", systemImage: "location.fill") }
                if failed { Text("No city by that name.").foregroundStyle(.secondary) }
            }
            .listRowBackground(Color.white.opacity(0.08))

            Section("Prayer times") {
                Picker("Method", selection: $store.method) {
                    ForEach(MethodChoice.allCases) { Text($0.label).tag($0) }
                }
                Picker("Asr", selection: $store.madhab) {
                    Text("Shafiʿi, Maliki, Hanbali").tag(Madhab.shafi)
                    Text("Hanafi").tag(Madhab.hanafi)
                }
            }
            .listRowBackground(Color.white.opacity(0.08))

            Section {
                NavigationLink {
                    SkylineList()
                } label: {
                    LabeledContent("Skyline", value: store.skylineName)
                }
            }
            .listRowBackground(Color.white.opacity(0.08))
        }
        .fontDesign(.rounded)
        .scrollContentBackground(.hidden)
        .background(HaloSky())
        .navigationTitle("Location and method")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        failed = false
        store.setCity(q) { ok in
            searching = false
            failed = !ok
            if ok { query = ""; Haptics.confirm(); done() }
        }
    }
}

/// The Mac's Skyline menu: where you are, the skyline of everywhere else, or any city in the
/// world. Prayer times never change with it.
private struct SkylineList: View {
    @EnvironmentObject var store: PhoneStore

    var body: some View {
        List {
            Section {
                row(store.city.map { "Automatic (\($0.name))" } ?? "Automatic", SkylineChoice.automatic)
                row("Default", SkylineChoice.plain)
            }
            .listRowBackground(Color.white.opacity(0.08))
            ForEach(City.Region.allCases, id: \.self) { region in
                Section(region.rawValue) {
                    ForEach(City.inRegion(region), id: \.id) { row($0.name, $0.id) }
                }
                .listRowBackground(Color.white.opacity(0.08))
            }
        }
        .fontDesign(.rounded)
        .scrollContentBackground(.hidden)
        .background(HaloSky())
        .navigationTitle("Skyline")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ choice: String) -> some View {
        Button {
            Haptics.flip()
            withAnimation(Motion.slow) { store.skyline = choice }
        } label: {
            HStack {
                Text(title).foregroundStyle(.white)
                Spacer()
                if store.skyline == choice { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
        }
        .accessibilityAddTraits(store.skyline == choice ? .isSelected : [])
    }
}
