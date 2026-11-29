import SwiftUI
import SwiftData
import FormCore

/// Links from Journey to the body screens. Place inside JourneyView's NavigationStack content,
/// e.g. after `energyPanel`.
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
                link("Measurements", detail: waistDetail ?? "Waist, chest, arms, hips", id: "measurements") { BodyMeasurementsView() }
                Divider().overlay(Palette.hairline)
                link("Progress photos", detail: photos.isEmpty ? "Private, on this iPhone" : "\(photos.count) saved", id: "photos") { ProgressPhotosView() }
                Divider().overlay(Palette.hairline)
                link("Health journal", detail: journal.isEmpty ? "Labs, readings and symptoms" : "\(journal.count) entries", id: "journal") { HealthJournalView() }
                Divider().overlay(Palette.hairline)
                link("Weekly review", detail: "The last 7 days", id: "review") { WeeklyReviewView() }
            }
        }
    }

    private func link<Destination: View>(_ title: String, detail: String, id: String,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            BodyLinkRow(title: title, detail: detail)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("journey.body.\(id)")
    }
}

struct BodyLinkRow: View {
    @Environment(\.surfaceTone) private var tone
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: Space.s) {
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
