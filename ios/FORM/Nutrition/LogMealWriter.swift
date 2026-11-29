import SwiftUI
import SwiftData
import FormCore

// One write path for every way of logging a meal (log sheet, recipe page, restaurant, scan,
// planned meal). `MealLog` is Today's source of truth for the rings; `FoodLogEntry` keeps the
// full nutrients and links back through `mealLogID`. `MealLog.slot` is always `MealSlot.order`.

/// A planned meal's values before a log changed it, so Undo can put it back.
struct MealSnapshot: Equatable, Sendable {
    let id: UUID
    let name: String
    let statusRaw: String
    let kcal: Double
    let proteinG: Double
    let isEstimate: Bool

    @MainActor
    init(_ meal: MealLog) {
        id = meal.id
        name = meal.name
        statusRaw = meal.statusRaw
        kcal = meal.kcal
        proteinG = meal.proteinG
        isEstimate = meal.isEstimate
    }
}

/// What one log wrote, for the confirmation banner and Undo.
struct LogReceipt: Identifiable, Equatable, Sendable {
    enum Change: Equatable, Sendable {
        /// `inserted` is a new `MealLog`; `restore` is the planned meal it replaced or adjusted.
        case meal(inserted: UUID?, entry: UUID?, restore: MealSnapshot?)
    }

    let id = UUID()
    let title: String
    let value: String
    let change: Change

    /// "Dinner logged · 620 kcal"
    var accessibilityText: String { "\(title), \(value)" }
}

@MainActor
enum MealLogWriter {
    private static func dayMeals(_ day: Date, isDemo: Bool, context: ModelContext) -> [MealLog] {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? day
        let descriptor = FetchDescriptor<MealLog>(predicate: #Predicate { $0.day >= start && $0.day < end && $0.isDemo == isDemo })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Puts an eaten meal into its slot. A planned meal in that slot becomes what was eaten
    /// (status `.replaced`), so the plan stops showing as next and nothing is counted twice.
    private static func place(name: String, slot: MealSlot, kcal: Double, proteinG: Double, isEstimate: Bool,
                              day: Date, replacePlanned: Bool, isDemo: Bool,
                              context: ModelContext) -> (meal: MealLog, inserted: UUID?, restore: MealSnapshot?) {
        let todays = dayMeals(day, isDemo: isDemo, context: context)
        let placement = MealLogging.placement(
            for: slot, in: todays.map { MealLogging.DayMeal(id: $0.id, slot: $0.slot, status: $0.status) },
            replacePlanned: replacePlanned)
        if case .replacePlanned(let id) = placement, let planned = todays.first(where: { $0.id == id }) {
            let snapshot = MealSnapshot(planned)
            planned.name = name
            planned.kcal = kcal
            planned.proteinG = proteinG
            planned.isEstimate = isEstimate
            planned.status = .replaced
            return (planned, nil, snapshot)
        }
        let meal = MealLog(day: day, slot: slot.order, name: name, status: .eaten, kcal: kcal, proteinG: proteinG,
                           isEstimate: isEstimate, isDemo: isDemo)
        context.insert(meal)
        return (meal, meal.id, nil)
    }

    /// Logs a sized portion: a `MealLog` for Today and a `FoodLogEntry` with full nutrients.
    static func log(_ draft: FoodLogDraft, day: Date = .now, replacePlanned: Bool = true, context: ModelContext,
                    isDemo: Bool) -> (entry: FoodLogEntry, receipt: LogReceipt) {
        let kcal = draft.nutrients.kcal.rounded()
        let placed = place(name: draft.name, slot: draft.slot, kcal: kcal, proteinG: draft.nutrients.proteinG.rounded(),
                           isEstimate: draft.provenance != .measured, day: day, replacePlanned: replacePlanned,
                           isDemo: isDemo, context: context)
        let entry = FoodLogEntry(day: day, slot: draft.slot, name: draft.name, foodID: draft.foodID, recipeID: draft.recipeID,
                                 restaurantDishID: draft.restaurantDishID, grams: draft.grams, servings: draft.servings,
                                 unit: draft.unit, nutrients: draft.nutrients, kcalRange: draft.kcalRange, source: draft.source,
                                 provenance: draft.provenance, mealLogID: placed.meal.id, isDemo: isDemo)
        context.insert(entry)
        remember(draft, context: context, isDemo: isDemo)
        try? context.save()
        if !isDemo { saveToHealth(placed.meal, at: day) }
        let receipt = LogReceipt(title: "\(draft.slot.title) logged", value: "\(Format.number(kcal)) kcal",
                                 change: .meal(inserted: placed.inserted, entry: entry.id, restore: placed.restore))
        return (entry, receipt)
    }

    /// "Ate as planned" (portion 1) or a planned meal eaten in another amount.
    static func markPlanned(_ meal: MealLog, portion: Double = 1, context: ModelContext) -> LogReceipt {
        let snapshot = MealSnapshot(meal)
        let adjusted = MealLogging.adjusted(meal.entry, portion: portion)
        meal.kcal = adjusted.kcal
        meal.proteinG = adjusted.proteinG
        meal.status = adjusted.status
        try? context.save()
        if !meal.isDemo, adjusted.status != .skipped { saveToHealth(meal, at: meal.day) }
        let slot = MealLogging.slot(order: meal.slot)
        return LogReceipt(title: "\(slot?.title ?? "Meal") logged", value: "\(Format.number(adjusted.kcal)) kcal",
                          change: .meal(inserted: nil, entry: nil, restore: snapshot))
    }

    /// A reviewed photo scan. Stores the midpoint of the range and flags it as an estimate.
    static func logScan(_ scanned: ScannedMeal, slot: MealSlot, context: ModelContext, isDemo: Bool) -> LogReceipt {
        let placed = place(name: scanned.name, slot: slot, kcal: scanned.kcalMidpoint,
                           proteinG: (scanned.proteinG ?? 0).rounded(), isEstimate: true, day: .now,
                           replacePlanned: true, isDemo: isDemo, context: context)
        try? context.save()
        if !isDemo { saveToHealth(placed.meal, at: .now) }
        return LogReceipt(title: "\(slot.title) logged", value: "\(Format.number(scanned.kcalMidpoint)) kcal",
                          change: .meal(inserted: placed.inserted, entry: nil, restore: placed.restore))
    }

    /// Apple Health gets the meal's energy and protein, keyed by the meal's id.
    private static func saveToHealth(_ meal: MealLog, at date: Date) {
        let (id, kcal, protein) = (meal.id, meal.kcal, meal.proteinG)
        Task { await HealthKitService.shared.saveMeal(kcal: kcal, proteinG: protein, at: date, id: id) }
    }

    /// Takes a log back: removes what it added and restores the plan it changed.
    static func undo(_ receipt: LogReceipt, context: ModelContext) {
        switch receipt.change {
        case .meal(let inserted, let entry, let restore):
            if let id = inserted ?? restore?.id {
                Task { await HealthKitService.shared.deleteMeal(id: id) }
            }
            if let id = entry {
                for e in (try? context.fetch(FetchDescriptor<FoodLogEntry>(predicate: #Predicate { $0.id == id }))) ?? [] {
                    context.delete(e)
                }
            }
            if let id = inserted {
                for m in (try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.id == id }))) ?? [] {
                    context.delete(m)
                }
            }
            if let s = restore {
                let id = s.id
                if let m = try? context.fetch(FetchDescriptor<MealLog>(predicate: #Predicate { $0.id == id })).first {
                    m.name = s.name
                    m.kcal = s.kcal
                    m.proteinG = s.proteinG
                    m.isEstimate = s.isEstimate
                    m.statusRaw = s.statusRaw
                    m.updatedAt = .now
                }
            }
        }
        try? context.save()
    }

    /// Recent meals are kept automatically so they can be logged again in one tap.
    private static func remember(_ draft: FoodLogDraft, context: ModelContext, isDemo: Bool) {
        guard draft.source != .restaurant else { return }
        let name = draft.name
        let saved = (try? context.fetch(FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.name == name && $0.isDemo == isDemo }))) ?? []
        if let match = saved.first {
            match.useCount += 1
            match.lastUsedAt = .now
            match.foodID = draft.foodID
            match.recipeID = draft.recipeID
            match.grams = draft.grams
            match.servings = draft.servings
            match.unitRaw = draft.unit.rawValue
            match.kcal = draft.nutrients.kcal
            match.proteinG = draft.nutrients.proteinG
            match.carbsG = draft.nutrients.carbsG
            match.fatG = draft.nutrients.fatG
            // The heart in the portion step starts from this value, so it is the user's choice.
            match.isFavourite = draft.isFavourite
        } else {
            context.insert(SavedMeal(name: draft.name, foodID: draft.foodID, recipeID: draft.recipeID, grams: draft.grams,
                                     servings: draft.servings, unit: draft.unit, nutrients: draft.nutrients,
                                     isFavourite: draft.isFavourite, isDemo: isDemo))
        }
    }
}

// MARK: - Confirmation banner

/// The last log, shown for five seconds wherever a `logToastHost()` is on screen.
@MainActor
@Observable
final class LogToastCenter {
    static let shared = LogToastCenter()

    private(set) var receipt: LogReceipt?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    init() {}

    func show(_ receipt: LogReceipt) {
        self.receipt = receipt
        AccessibilityNotification.Announcement(receipt.accessibilityText).post()
        hideTask?.cancel()
        let id = receipt.id
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, self?.receipt?.id == id else { return }
            self?.receipt = nil
        }
    }

    func dismiss() {
        hideTask?.cancel()
        receipt = nil
    }
}

/// "Dinner logged · 620 kcal" with Undo.
struct LogToast: View {
    let receipt: LogReceipt
    let undo: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            SymbolTile(symbol: "checkmark", tint: Palette.success, size: 32)
            HStack(spacing: Space.xxs) {
                Text(receipt.title).textStyle(.headline).foregroundStyle(Palette.ink)
                Text("·").textStyle(.headline).foregroundStyle(Palette.inkTertiary).accessibilityHidden(true)
                Text(receipt.value).textStyle(.callout).foregroundStyle(Palette.inkSecondary).monospacedDigit()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: Space.xs)
            Button(action: undo) {
                Text("Undo").textStyle(.callout).fontWeight(.semibold)
                    .foregroundStyle(Palette.panelAccent)
                    .frame(minWidth: Size.minTouch, minHeight: Size.minTouch)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("logToast.undo")
        }
        .padding(.leading, Space.s)
        .padding(.trailing, Space.xs)
        .padding(.vertical, Space.xxs)
        .background(RoundedRectangle(cornerRadius: Radius.well + 4, style: .continuous).fill(Palette.surface)
            .shadow(color: Palette.onVolt.opacity(0.18), radius: 16, y: 6))
        .tone(.panel)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(receipt.accessibilityText)
        .accessibilityAction(named: "Undo") { undo() }
        .accessibilityIdentifier("logToast")
    }
}

private struct LogToastHost: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var undoTick = 0
    private var center: LogToastCenter { .shared }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let receipt = center.receipt {
                    LogToast(receipt: receipt) {
                        MealLogWriter.undo(receipt, context: context)
                        undoTick += 1
                        center.dismiss()
                    }
                    .padding(.horizontal, Space.gutter)
                    .padding(.bottom, Space.s)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Motion.resolve(Motion.step, reduceMotion: reduceMotion), value: center.receipt)
            .sensoryFeedback(.success, trigger: center.receipt?.id) { _, new in new != nil }
            .sensoryFeedback(.impact(weight: .light), trigger: undoTick)
    }
}

extension View {
    /// Shows the "Dinner logged" banner with Undo over this screen. Put it on a tab's root.
    func logToastHost() -> some View { modifier(LogToastHost()) }
}

// MARK: - Scan

extension ScanHost {
    /// Saves a reviewed scan into the right slot (replacing that slot's plan) and confirms it.
    @MainActor
    static func mealLog(model: AppModel, context: ModelContext, slot: MealSlot? = nil) -> ScanHost {
        ScanHost { meal in
            let receipt = MealLogWriter.logScan(meal, slot: slot ?? MealLogging.defaultSlot(for: .now),
                                                context: context, isDemo: model.isDemo)
            LogToastCenter.shared.show(receipt)
        }
    }
}
