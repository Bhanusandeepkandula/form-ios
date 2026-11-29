import Foundation
import SwiftData

/// One drink. A day's intake is the sum of its entries; deleting an entry is the undo.
@Model
final class WaterLog {
    @Attribute(.unique) var id: UUID
    var date: Date
    var ml: Double
    var isDemo: Bool

    init(id: UUID = UUID(), date: Date = .now, ml: Double, isDemo: Bool = false) {
        self.id = id; self.date = date; self.ml = ml; self.isDemo = isDemo
    }
}
