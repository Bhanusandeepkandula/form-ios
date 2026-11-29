import Foundation

/// One package as sold. Prices are estimates in USD, never live prices.
public struct GroceryPrice: Codable, Sendable, Equatable, Hashable {
    public var foodID: String
    public var packageGrams: Double
    public var packageLabel: String
    public var priceUSD: Double
    /// Always true for the built-in table. Set false only for a price the user typed from a receipt.
    public var isEstimate: Bool

    public init(_ foodID: String, grams: Double, label: String, usd: Double, isEstimate: Bool = true) {
        self.foodID = foodID
        packageGrams = grams
        packageLabel = label
        priceUSD = usd
        self.isEstimate = isEstimate
    }

    public var costPerGram: Double { packageGrams > 0 ? priceUSD / packageGrams : 0 }
}

/// Editable price table. The defaults are rough Northern Virginia estimates (Indian grocers and
/// discount supermarkets, late 2026) entered by hand, not fetched from any store.
public struct GroceryPriceTable: Codable, Sendable, Equatable {
    public var prices: [String: GroceryPrice]
    public static let note = "Estimated prices in USD for Northern Virginia. Not live store prices; edit them to match your receipts."

    public init(prices: [GroceryPrice]) {
        var map: [String: GroceryPrice] = [:]
        for p in prices { map[p.foodID] = p }
        self.prices = map
    }

    public func price(_ foodID: String) -> GroceryPrice? { prices[foodID] }
    public func costPerGram(_ foodID: String) -> Double? { prices[foodID].map(\.costPerGram) }

    /// Overrides the package price (and optionally size) for one food.
    public mutating func set(_ foodID: String, priceUSD: Double, packageGrams: Double? = nil, label: String? = nil,
                             isEstimate: Bool = false) {
        guard priceUSD >= 0 else { return }
        if var existing = prices[foodID] {
            existing.priceUSD = priceUSD
            if let packageGrams, packageGrams > 0 { existing.packageGrams = packageGrams }
            if let label { existing.packageLabel = label }
            existing.isEstimate = isEstimate
            prices[foodID] = existing
        } else if let packageGrams, packageGrams > 0 {
            prices[foodID] = GroceryPrice(foodID, grams: packageGrams, label: label ?? "\(Int(packageGrams)) g",
                                          usd: priceUSD, isEstimate: isEstimate)
        }
    }

    public static let standard = GroceryPriceTable(prices: [
        GroceryPrice("chicken-breast", grams: 1361, label: "3 lb pack", usd: 8.97),
        GroceryPrice("chicken-thigh", grams: 1361, label: "3 lb pack", usd: 7.47),
        GroceryPrice("egg", grams: 900, label: "18 eggs", usd: 4.49),
        GroceryPrice("fish-tilapia", grams: 907, label: "2 lb frozen fillets", usd: 7.99),
        GroceryPrice("rice-basmati", grams: 907, label: "2 lb bag", usd: 4.49),
        GroceryPrice("rice-sona-masoori", grams: 1814, label: "4 lb bag", usd: 5.99),
        GroceryPrice("rice-idli", grams: 1814, label: "4 lb bag", usd: 5.49),
        GroceryPrice("atta", grams: 1814, label: "4 lb bag", usd: 5.49),
        GroceryPrice("oats", grams: 1190, label: "42 oz canister", usd: 3.98),
        GroceryPrice("semolina", grams: 907, label: "2 lb bag", usd: 2.99),
        GroceryPrice("moong-dal", grams: 907, label: "2 lb bag", usd: 3.99),
        GroceryPrice("toor-dal", grams: 907, label: "2 lb bag", usd: 4.49),
        GroceryPrice("masoor-dal", grams: 907, label: "2 lb bag", usd: 3.49),
        GroceryPrice("chana-dal", grams: 907, label: "2 lb bag", usd: 3.49),
        GroceryPrice("chickpeas", grams: 907, label: "2 lb bag", usd: 2.99),
        GroceryPrice("roasted-chana", grams: 400, label: "14 oz bag", usd: 3.49),
        GroceryPrice("urad-dal", grams: 907, label: "2 lb bag", usd: 4.49),
        GroceryPrice("peanuts", grams: 907, label: "2 lb bag", usd: 4.99),
        GroceryPrice("curd", grams: 907, label: "32 oz tub", usd: 3.49),
        GroceryPrice("milk", grams: 3900, label: "1 gallon", usd: 3.79),
        GroceryPrice("paneer", grams: 397, label: "14 oz block", usd: 5.49),
        GroceryPrice("ghee", grams: 454, label: "16 oz jar", usd: 7.99),
        GroceryPrice("cabbage", grams: 907, label: "1 head, about 2 lb", usd: 1.98),
        GroceryPrice("carrot", grams: 907, label: "2 lb bag", usd: 1.79),
        GroceryPrice("green-beans", grams: 454, label: "1 lb", usd: 1.99),
        GroceryPrice("spinach", grams: 340, label: "12 oz bag", usd: 2.49),
        GroceryPrice("okra", grams: 454, label: "1 lb", usd: 2.99),
        GroceryPrice("onion", grams: 1361, label: "3 lb bag", usd: 2.99),
        GroceryPrice("tomato", grams: 454, label: "1 lb", usd: 1.29),
        GroceryPrice("potato", grams: 2268, label: "5 lb bag", usd: 3.99),
        GroceryPrice("cucumber", grams: 300, label: "1 cucumber", usd: 0.69),
        GroceryPrice("frozen-mixed-veg", grams: 454, label: "16 oz bag", usd: 1.39),
        GroceryPrice("coconut", grams: 400, label: "14 oz frozen grated", usd: 2.49),
        GroceryPrice("banana", grams: 454, label: "1 lb, about 3 bananas peeled", usd: 0.62),
        GroceryPrice("guava", grams: 454, label: "1 lb", usd: 2.99),
        GroceryPrice("tamarind", grams: 400, label: "14 oz block", usd: 2.49),
        GroceryPrice("peanut-oil", grams: 1290, label: "48 fl oz bottle", usd: 7.49),
        GroceryPrice("sunflower-oil", grams: 1290, label: "48 fl oz bottle", usd: 5.99),
        GroceryPrice("garlic", grams: 150, label: "3 bulbs", usd: 1.49),
        GroceryPrice("ginger", grams: 227, label: "1/2 lb", usd: 1.49),
        GroceryPrice("green-chili", grams: 200, label: "7 oz pack", usd: 1.49),
        GroceryPrice("fresh-herbs", grams: 60, label: "1 bunch each", usd: 1.29),
        GroceryPrice("mustard-seeds", grams: 200, label: "7 oz pack", usd: 1.99),
        GroceryPrice("spice-powders", grams: 400, label: "3 packs, turmeric, chilli and coriander", usd: 6.99),
        GroceryPrice("black-pepper", grams: 100, label: "3.5 oz pack", usd: 3.49),
        GroceryPrice("salt", grams: 737, label: "26 oz canister", usd: 1.29),
    ])
}
