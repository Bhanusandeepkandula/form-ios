import SwiftUI
import SwiftData
import FormCore

/// Links from Journey to the body and energy screens, inside JourneyView's NavigationStack.
/// Three rows show; See all adds photos and the weekly review (both also quick actions).
struct BodyJourneySection: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \BodyMeasurement.date) private var measurements: [BodyMeasurement]
    @Query private var photos: [ProgressPhoto]
    @Query private var journal: [JournalEntry]
    @AppStorage("body.lengthUnit") private var unitRaw = BodyLengthUnit.centimeters.rawValue
    /// Daily food totals for the Energy row and page.
    let intake: [IntakeDay]

    enum Destination: Hashable { case measurements, energy, journal, photos, review }

    struct BodyLink: Identifiable {
        let id: Destination
        let symbol: String
        let title: String
        let value: String?
    }

    private var waist: String? {
        guard let last = measurements.last(where: { $0.waistCm != nil }), let waist = last.waistCm else { return nil }
        let unit = BodyLengthUnit(rawValue: unitRaw) ?? .centimeters
        return "\(Format.number(unit.fromCentimeters(waist), decimals: 1)) \(unit.symbol)"
    }

    /// Days in the energy range over the last 30 logged days, as "18/30".
    private var energyValue: String? {
        guard let target = model.plan?.calories else { return nil }
        let days = intake.compactMap(\.kcal).suffix(30)
        guard days.count >= 3 else { return nil }
        return "\(days.filter { target.contains($0) }.count)/\(days.count)"
    }

    private var links: [BodyLink] {
        [BodyLink(id: .measurements, symbol: "ruler", title: "Measurements", value: waist),
         BodyLink(id: .energy, symbol: "flame", title: "Energy", value: energyValue),
         BodyLink(id: .journal, symbol: "heart.text.square", title: "Health journal", value: journal.isEmpty ? nil : "\(journal.count)"),
         BodyLink(id: .photos, symbol: "photo.on.rectangle", title: "Progress photos", value: photos.isEmpty ? nil : "\(photos.count)"),
         BodyLink(id: .review, symbol: "calendar.badge.checkmark", title: "Weekly review", value: nil)]
    }

    var body: some View {
        ShortList(title: "Body", items: links) { link in
            NavigationLink {
                destination(link.id)
            } label: {
                LandingLinkRow(symbol: link.symbol, title: link.title, value: link.value)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("journey.body.\(Self.identifier(link.id))")
        }
    }

    @ViewBuilder
    private func destination(_ destination: Destination) -> some View {
        switch destination {
        case .measurements: BodyMeasurementsView()
        case .energy: JourneyEnergyView(intake: intake)
        case .journal: HealthJournalView()
        case .photos: ProgressPhotosView()
        case .review: WeeklyReviewView()
        }
    }

    private static func identifier(_ destination: Destination) -> String {
        switch destination {
        case .measurements: "measurements"
        case .energy: "energy"
        case .journal: "journal"
        case .photos: "photos"
        case .review: "review"
        }
    }
}
