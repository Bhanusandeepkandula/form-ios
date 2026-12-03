import Testing
@testable import FormCore

@Suite("Food checks")
struct FoodChecksTests {
    @Test func caloriesAgainstMacros() {
        // 10 g protein, 60 g carbs, 25 g fat = 505 kcal.
        #expect(!FoodChecks.caloriesDoubtful(kcal: 520, protein: 10, carbs: 60, fat: 25))
        #expect(FoodChecks.caloriesDoubtful(kcal: 250, protein: 10, carbs: 60, fat: 25))
        #expect(!FoodChecks.caloriesDoubtful(kcal: 5, protein: 0, carbs: 3, fat: 0)) // tiny foods skip
    }

    @Test func impossibleLabels() {
        #expect(FoodChecks.impossible(per100: 5, carbs: 10, fat: 2, sugar: 20).count == 1)
        #expect(FoodChecks.impossible(per100: 5, carbs: 10, fat: 2, sugar: 10.5).isEmpty)
        #expect(FoodChecks.impossible(per100: 50, carbs: 40, fat: 20, sugar: nil).count == 1)
        #expect(FoodChecks.impossible(per100: 1, carbs: 1, fat: 3, sugar: nil, saturatedFat: 5).count == 1)
    }

    @Test func checkDigits() {
        #expect(Barcode.isValid("8901063010031")) // EAN-13
        #expect(!Barcode.isValid("8901063010032"))
        #expect(Barcode.isValid("036000291452")) // UPC-A
        #expect(Barcode.isValid("96385074")) // EAN-8
        #expect(!Barcode.isValid("12ab"))
    }

    @Test func variantsMatchUPCAndEAN() {
        let v = Barcode.variants("036000291452")
        #expect(v.contains("0036000291452"))
        #expect(v.contains("00036000291452"))
        #expect(Barcode.variants("0036000291452").contains("036000291452"))
    }
}

@Suite("Multi-photo scan request")
struct MultiPhotoScanTests {
    @Test func sendsEveryPhotoUpToFour() throws {
        let data = try DirectScanPrompting.body(model: "m", jpegsBase64: ["a", "b", "c", "d", "e"])
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.components(separatedBy: "input_image").count - 1 == 4)
        #expect(text.contains("these 4 photos of one meal"))
        let one = String(decoding: try DirectScanPrompting.body(model: "m", jpegBase64: "a"), as: UTF8.self)
        #expect(one.contains("this photo"))
    }
}
