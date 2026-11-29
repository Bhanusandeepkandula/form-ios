import SwiftUI
import SwiftData
import FormCore

/// Links from Journey to the body screens, inside JourneyView's NavigationStack.
struct BodyJourneySection: View {
    @Query(sort: \BodyMeasurement.date) private var measurements: [BodyMeasurement]
    @Query private var photos: [ProgressPhoto]
    @Query private var journal: [JournalEntry]
    @AppStorage("body.lengthUnit") private var unitRaw = BodyLengthUnit.centimeters.rawValue

    private var waistDetail: String? {
        guard let last = measurements.last(where: { $0.waistCm != nil }), let waist = last.waistCm else { return nil }
        let unit = BodyLengthUnit(rawValue: unitRaw) ?? .centimeters
        return "Waist \(Format.number(unit.fromCentimeters(waist), decimals: 1)) \(unit.symbol)"
    }

    var body: some View {
        Panel(title: "Body") {
            VStack(spacing: 0) {
                link("Measurements", symbol: "ruler", detail: waistDetail ?? "Waist, chest, arms, hips", id: "measurements") { BodyMeasurementsView() }
                Divider().overlay(Palette.hairline)
                link("Progress photos", symbol: "photo.on.rectangle", detail: photos.isEmpty ? "Private, on this iPhone" : "\(photos.count) saved", id: "photos") { ProgressPhotosView() }
                Divider().overlay(Palette.hairline)
                link("Health journal", symbol: "heart.text.square", detail: journal.isEmpty ? "Labs and readings" : "\(journal.count) entries", id: "journal") { HealthJournalView() }
                Divider().overlay(Palette.hairline)
                link("Weekly review", symbol: "calendar.badge.checkmark", detail: "Last 7 days", id: "review") { WeeklyReviewView() }
            }
        }
    }

    private func link<Destination: View>(_ title: String, symbol: String, detail: String, id: String,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            BodyLinkRow(title: title, detail: detail, symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("journey.body.\(id)")
    }
}

struct BodyLinkRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    let detail: String
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: Space.s) {
            if let symbol { SymbolTile(symbol: symbol, size: 32) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.headline).foregroundStyle(tone.ink)
                Text(detail).textStyle(.footnote).foregroundStyle(tone.ink2)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink3)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.xs)
        .frame(minHeight: Size.minTouch)
        .contentShape(Rectangle())
    }
}
