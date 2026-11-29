import SwiftUI
import FormCore

/// Energy and logging, one tap from the Journey body list: days in the energy range over the
/// last 30 days, the logging streak and the 7-day average. Pushed onto Journey's stack.
struct JourneyEnergyView: View {
    @Environment(AppModel.self) private var model
    /// Daily food totals, oldest first. Days without logs are absent, never zero.
    let intake: [IntakeDay]

    private var calendar: Calendar { .current }

    private var series: [DatedValue] {
        intake.compactMap { day in day.kcal.map { DatedValue(date: day.date, value: $0) } }
    }

    var body: some View {
        let logged = intake.filter(\.isLogged).map(\.date)
        let streak = LoggingStats.streak(logged, now: .now, calendar: calendar)
        let average = LoggingStats.average(intake, lastDays: 7, now: .now, calendar: calendar)
        let series = self.series
        ScreenScroll {
            DemoBanner()
        } content: {
            VStack(alignment: .leading, spacing: Space.xl) {
                Panel(title: "30 days") {
                    ContentStateView(state: series.count < 3 || model.plan?.calories == nil ? .empty : .loaded(series),
                                     emptyTitle: "Log 3 days to see this") { series in
                        if let target = model.plan?.calories {
                            let inRange = series.filter { target.contains($0.value) }.count
                            Numeral(value: "\(inRange)", unit: "/ \(series.count) days in range")
                            HairlineHistogram(series: series, target: target)
                        }
                    }
                }
                .accessibilityIdentifier("journey.energyChart")
                TileGrid {
                    ProvenanceStatTile(symbol: "flame", value: logged.isEmpty ? nil : Double(streak),
                                       unit: streak == 1 ? "day" : "days", label: "Logging streak")
                        .accessibilityIdentifier("journey.tile.streak")
                    ProvenanceStatTile(symbol: "fork.knife", value: average, unit: "kcal", label: "7-day average",
                                       provenance: model.isDemo ? .estimated : .measured)
                        .accessibilityIdentifier("journey.tile.kcal")
                }
            }
        }
        .navigationTitle("Energy")
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
