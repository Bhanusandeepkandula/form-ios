import Testing
@testable import FormCore

@Suite("Food portion presets")
struct FoodPortionPresetsTests {
    @Test func servingsScaleAroundTheDefault() {
        let m = PortionMeasure(kind: .katori, title: "Katori", gramsPerUnit: 150, weighed: .cooked,
                               step: 0.5, range: 0.5...10, defaultQuantity: 1)
        #expect(FoodPortionPreset.presets(for: m).map(\.quantity) == [0.5, 1, 1.5, 2])
        #expect(FoodPortionPreset.presets(for: m).map(\.size) == [.small, .regular, .large, .double])
    }

    @Test func gramsSnapToTheStep() {
        let m = PortionMeasure(kind: .grams, title: "g", gramsPerUnit: 1, weighed: .raw,
                               step: 10, range: 10...1000, defaultQuantity: 150)
        #expect(FoodPortionPreset.presets(for: m).map(\.quantity) == [80, 150, 230, 300])
    }

    @Test func duplicatesAfterClampingAreDropped() {
        let m = PortionMeasure(kind: .roti, title: "Roti", gramsPerUnit: 40, weighed: .cooked,
                               step: 1, range: 1...10, defaultQuantity: 1)
        // Half a roti clamps to one (Regular), and 1.5 rounds to two, which Large already offers.
        let presets = FoodPortionPreset.presets(for: m)
        #expect(presets.map(\.size) == [.regular, .large])
        #expect(presets.map(\.quantity) == [1, 2])
    }
}
