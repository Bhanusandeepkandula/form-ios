import SwiftUI
import FormCore

/// Exercise page, watch or band only: heart rate zones from age and resting heart rate, cardio
/// fitness from the watch's VO2 max readings, and how fast the heart rate drops after workouts.
/// Each card shows when its data is there; a phone-only person sees none of them.
struct HeartSection: View {
    let age: Int?
    let devices: DeviceCapabilities
    let restingHeartRate: [DatedValue]
    let vo2Max: [DatedValue]
    let recovery: [DatedValue]

    var body: some View {
        let fitness = HeartFitness.cardioFitness(vo2Max, asOf: .now, calendar: .current)
        let drop = HeartFitness.recovery(recovery)
        if devices.hasWearable || fitness != nil || drop != nil {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Heart").textStyle(.sectionTitle).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if devices.hasWearable { zones }
                if let fitness { fitnessCard(fitness) }
                if let drop { recoveryCard(drop) }
            }
        }
    }

    @ViewBuilder
    private var zones: some View {
        let resting = HeartFitness.restingForZones(restingHeartRate)
        PastelCard(.sky) {
            VStack(alignment: .leading, spacing: Space.s) {
                Label { Text("Your heart rate zones").textStyle(.headline) } icon: {
                    Image(systemName: "heart.fill").accessibilityHidden(true)
                }
                if let max = HeartFitness.maxHeartRate(age: age) {
                    ForEach(HeartFitness.zones(max: max, resting: resting), id: \.number) { zone in
                        HStack {
                            Text("Zone \(zone.number) · \(zone.title)").textStyle(.subheadline)
                            Spacer()
                            Text("\(zone.lower)–\(zone.upper) bpm").textStyle(.headline).monospacedDigit()
                        }
                    }
                    Text(resting.map { "From your age (max about \(Format.number(max))) and resting heart rate (\(Format.number($0)))." }
                         ?? "From your age (max about \(Format.number(max))). Wear your watch to bed to add your resting heart rate.")
                        .textStyle(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Add your age in You, Edit, to see your zones.").textStyle(.subheadline)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("heart.zones")
    }

    private func fitnessCard(_ f: HeartFitness.Fitness) -> some View {
        let change: String = {
            guard let c = f.change else { return "Your watch measures it on outdoor walks and runs." }
            if abs(c) < 0.5 { return "About the same as the 6 weeks before." }
            return "\(c > 0 ? "Up" : "Down") \(Format.number(abs(c), decimals: 1)) from the 6 weeks before."
        }()
        return PastelCard(.mint) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label { Text("Cardio fitness \(Format.number(f.value, decimals: 1))").textStyle(.headline) } icon: {
                    Image(systemName: "lungs.fill").accessibilityHidden(true)
                }
                Text("VO2 max, ml/kg/min, from \(f.readings) readings in the last 6 weeks. " + change)
                    .textStyle(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("heart.fitness")
    }

    private func recoveryCard(_ r: HeartFitness.Recovery) -> some View {
        PastelCard(.lilac) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label { Text("Drops \(Format.number(r.latest)) bpm in a minute").textStyle(.headline) } icon: {
                    Image(systemName: "arrow.down.heart.fill").accessibilityHidden(true)
                }
                Text(r.usual.map { "How fast your heart rate fell after your last workout. Usually \(Format.range($0.lowerBound, $0.upperBound)) bpm." }
                     ?? "How fast your heart rate fell after your last workout. Your usual shows after 5 more workouts.")
                    .textStyle(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("heart.recovery")
    }
}
