import SwiftUI

/// Why each sunnah prayer matters, in the words of the Quran and the hadith, with where each
/// is found. Quiet reference: one tap on ⓘ, or touch and hold a card.
struct SunnahReason {
    let when: String
    let text: String
    let source: String
}

extension SunnahItem {
    var reason: SunnahReason {
        switch self {
        case .fajrBefore:
            SunnahReason(when: "Two rakʿahs, after the adhan of Fajr and before the prayer.",
                         text: "“The two rakʿahs of Fajr are better than the world and all it contains.”",
                         source: "Sahih Muslim 725")
        case .duha:
            SunnahReason(when: "Two or more rakʿahs, once the sun has risen until just before Dhuhr.",
                         text: "“Charity is due on every joint of each of you every morning… and two rakʿahs prayed in the forenoon suffice for all of it.”",
                         source: "Sahih Muslim 720")
        case .dhuhrBefore:
            SunnahReason(when: "Four rakʿahs, after Dhuhr comes in and before the prayer.",
                         text: "ʿAʾishah said the Prophet ﷺ never left the four rakʿahs before Dhuhr.",
                         source: "Sahih al-Bukhari 1182")
        case .dhuhrAfter, .maghribAfter, .ishaAfter:
            SunnahReason(when: "Two rakʿahs, after the obligatory prayer.",
                         text: "Ibn ʿUmar said: “I prayed with the Prophet ﷺ two rakʿahs before Dhuhr and two after it, two after Maghrib and two after ʿIsha.”",
                         source: "Sahih al-Bukhari 1172")
        case .witr:
            SunnahReason(when: "An odd number of rakʿahs, after ʿIsha and before Fajr.",
                         text: "“Make witr the last of your prayer at night.”",
                         source: "Sahih al-Bukhari 998 · Sahih Muslim 751")
        case .taraweeh:
            SunnahReason(when: "The night prayer of Ramadan, after ʿIsha.",
                         text: "“Whoever stands in prayer in Ramadan out of faith and hoping for reward, his past sins are forgiven.”",
                         source: "Sahih al-Bukhari 37 · Sahih Muslim 759")
        case .qiyam:
            SunnahReason(when: "Any prayer in the night, best in its last third.",
                         text: "“Our Lord descends every night to the lowest heaven when the last third of the night remains, and says: Who is calling upon Me, that I may answer him?”",
                         source: "Sahih al-Bukhari 1145 · Sahih Muslim 758")
        }
    }
}

/// The reference, as one calm page over the app.
struct SunnahReferenceSheet: View {
    @EnvironmentObject var store: PhoneStore
    @Environment(\.dismiss) private var dismiss
    let items: [SunnahItem]

    var body: some View {
        let accent = store.steadyPalette.accentColor
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("“My servant keeps drawing near to Me with voluntary deeds until I love him.”")
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Hadith qudsi · Sahih al-Bukhari 6502")
                            .font(HaloType.body)
                            .foregroundStyle(.white.opacity(0.55))
                        Text("Whoever keeps twelve rakʿahs in a day and night, a house is built for him in Paradise: four before Dhuhr and two after, two after Maghrib, two after ʿIsha, and two before Fajr.")
                            .font(.system(size: 14, weight: .regular, design: .rounded))
                            .foregroundStyle(.white.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 6)
                        Text("Sahih Muslim 728 · Jamiʿ at-Tirmidhi 415")
                            .font(HaloType.body)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(.horizontal, 4)

                    ForEach(items) { item in
                        SunnahReasonCard(item: item, accent: accent)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .navigationTitle("Why the sunnah")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationBackground(.ultraThinMaterial)
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(30)
        .environment(\.colorScheme, .dark)
    }
}

/// One sunnah's reason, as a card: also the preview when a sunnah card is held.
struct SunnahReasonCard: View {
    let item: SunnahItem
    let accent: Color

    var body: some View {
        let r = item.reason
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: item.referenceSymbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                Text(item.title)
                    .font(HaloType.title)
                    .foregroundStyle(.white)
            }
            Text(r.when)
                .font(HaloType.body)
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
            Text(r.text)
                .font(.system(size: 15, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(r.source)
                .font(HaloType.caption)
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card()
    }
}

extension SunnahItem {
    var referenceSymbol: String {
        switch self {
        case .fajrBefore: PrayerKind.fajr.symbol
        case .duha: PrayerKind.sunrise.symbol
        case .dhuhrBefore, .dhuhrAfter: PrayerKind.dhuhr.symbol
        case .maghribAfter: PrayerKind.maghrib.symbol
        case .ishaAfter, .witr, .taraweeh, .qiyam: PrayerKind.isha.symbol
        }
    }
}
