import Adhan
import SwiftUI

/// Where you are and how times are worked out: current location or a city, the method, the
/// madhab, and the scenery.
struct PlaceSheet: View {
    @EnvironmentObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searching = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Search a city", text: $query)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.search)
                            .onSubmit(search)
                        if searching { ProgressView() }
                    }
                    Button {
                        Haptics.detent()
                        store.useCurrentLocation()
                        dismiss()
                    } label: { Label("Use current location", systemImage: "location.fill") }
                    if failed { Text("Couldn't find that place.").foregroundStyle(.secondary) }
                } header: { Text("Place · \(store.placeName)") }

                Section("Calculation") {
                    Picker("Method", selection: $store.method) {
                        ForEach(MethodChoice.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Asr", selection: $store.madhab) {
                        Text("Shafiʿi, Maliki, Hanbali").tag(Madhab.shafi)
                        Text("Hanafi").tag(Madhab.hanafi)
                    }
                }
                Section {
                    Toggle("Waterfront skyline", isOn: $store.waterfront)
                } footer: {
                    Text("Stands the city on calm water that mirrors it.")
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Halo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if store.hasLocation {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        }
        .presentationBackground(.ultraThinMaterial)
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        failed = false
        store.setCity(q) { ok in
            searching = false
            failed = !ok
            if ok { Haptics.confirm(); dismiss() }
        }
    }
}
