import Foundation

public enum MealPrepStorage: String, Codable, Sendable, Hashable {
    case fridge, freezer
}

/// A labelled container from a prep session.
public struct MealPrepContainer: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var recipeID: String
    public var mealID: String
    /// "Andhra chicken curry, Tue lunch"
    public var label: String
    public var mealDate: Date
    public var servings: Double
    /// Cooked grams to portion into this container.
    public var portionG: Double
    public var cookedOn: Date
    public var useBy: Date
    public var storage: MealPrepStorage
    public var instructions: String
}

/// One recipe cooked in bulk.
public struct MealPrepBatch: Codable, Sendable, Equatable, Identifiable {
    public var recipeID: String
    public var name: String
    public var servings: Double
    public var ingredients: [RecipeIngredient]
    public var cookedYieldG: Double
    public var containers: Int

    public var id: String { recipeID }
}

/// A step placed on the session timeline.
public struct MealPrepStep: Codable, Sendable, Equatable, Identifiable {
    public var recipeID: String
    public var recipeName: String
    public var index: Int
    public var text: String
    public var kind: RecipeStepKind
    public var startMinute: Int
    public var minutes: Int
    /// 1-based burner number for steps that use heat.
    public var burner: Int?

    public var id: String { "\(recipeID)-\(index)" }
    public var endMinute: Int { startMinute + minutes }
}

public struct MealPrepSession: Codable, Sendable, Equatable, Identifiable {
    public var date: Date
    /// 1 = Sunday, 4 = Wednesday (Calendar weekday numbering).
    public var weekday: Int
    public var title: String
    public var batches: [MealPrepBatch]
    /// Long soaks to start the night before; not on the timeline.
    public var beforeYouStart: [String]
    public var steps: [MealPrepStep]
    public var containers: [MealPrepContainer]
    /// Meals in this stretch that are best cooked fresh (rice, roti, dosa).
    public var freshMeals: [String]
    public var notes: [String]

    public var id: String { "prep-\(Int(date.timeIntervalSince1970))" }
    public var totalMinutes: Int { steps.map(\.endMinute).max() ?? 0 }
    public var handsOnMinutes: Int { steps.filter { $0.kind.needsCook }.map(\.minutes).reduce(0, +) }
}

/// What a Live Activity shows during prep. The app's ActivityKit attributes wrap this.
public struct MealPrepLiveState: Codable, Sendable, Hashable {
    public var sessionTitle: String
    public var stepText: String
    public var recipeName: String
    public var stepEndsAt: Date?
    public var completedSteps: Int
    public var totalSteps: Int

    public init(sessionTitle: String, stepText: String, recipeName: String, stepEndsAt: Date?, completedSteps: Int, totalSteps: Int) {
        self.sessionTitle = sessionTitle
        self.stepText = stepText
        self.recipeName = recipeName
        self.stepEndsAt = stepEndsAt
        self.completedSteps = completedSteps
        self.totalSteps = totalSteps
    }
}

/// Sunday and Wednesday batch sessions. Sunday covers Sunday to Tuesday, Wednesday covers
/// Wednesday to Saturday, so nothing sits in the fridge longer than 3 days (FSIS: 3 to 4).
public enum MealPrepPlanner {
    public static let burners = 3
    /// Rest steps at least this long at the start of a recipe (soaking) move to the night before.
    static let nightBeforeMinutes = 120
    static let weekdayShort = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    public static func sessions(for plan: NutritionWeekPlan, recipes: [Recipe] = RecipeLibrary.all,
                                catalog: FoodCatalog = .standard, calendar: Calendar = .gregorianUTC) -> [MealPrepSession] {
        let adapted = RecipeEngine.library(recipes, diet: plan.request.diet, allergies: plan.request.allergies, catalog: catalog,
                                           preferred: plan.request.foodSwaps)
        let byID = Dictionary(adapted.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        struct Use { let meal: NutritionPlannedMeal; let date: Date; let component: PlannedComponent }
        var bySession: [Date: [Use]] = [:]
        var fresh: [Date: [String]] = [:]
        for day in plan.days {
            let date = calendar.startOfDay(for: day.date)
            let session = sessionDate(for: date, calendar: calendar)
            for meal in day.meals {
                for component in meal.components {
                    guard let recipe = byID[component.recipeID] else { continue }
                    if recipe.prepStyle == .batch {
                        bySession[session, default: []].append(Use(meal: meal, date: date, component: component))
                    } else if recipe.cookMinutes > 0, meal.slot != .breakfast || recipe.role == .main {
                        let name = "\(recipe.name), \(label(date, meal.slot, calendar))"
                        if !(fresh[session]?.contains(name) ?? false) { fresh[session, default: []].append(name) }
                    }
                }
            }
        }

        return bySession.keys.sorted().map { sessionDay in
            let uses = bySession[sessionDay] ?? []
            var order: [String] = []
            var servings: [String: Double] = [:]
            var containers: [MealPrepContainer] = []
            for use in uses {
                guard let recipe = byID[use.component.recipeID] else { continue }
                if servings[recipe.id] == nil { order.append(recipe.id) }
                servings[recipe.id, default: 0] += use.component.servings
                let ageDays = calendar.dateComponents([.day], from: sessionDay, to: use.date).day ?? 0
                let fridgeOK = ageDays <= recipe.storage.fridgeDaysMin
                let storage: MealPrepStorage = fridgeOK || recipe.storage.freezerMonths == nil ? .fridge : .freezer
                let useBy: Date
                let instructions: String
                if storage == .fridge {
                    useBy = calendar.date(byAdding: .day, value: recipe.storage.fridgeDaysMin, to: sessionDay) ?? sessionDay
                    instructions = "Refrigerate within 2 hours. \(recipe.storage.reheat)"
                } else {
                    useBy = calendar.date(byAdding: .month, value: recipe.storage.freezerMonths ?? 2, to: sessionDay) ?? sessionDay
                    instructions = "Freeze today. Thaw in the fridge the night before. \(recipe.storage.reheat)"
                }
                containers.append(MealPrepContainer(
                    id: "\(use.meal.id)-\(recipe.id)", recipeID: recipe.id, mealID: use.meal.id,
                    label: "\(recipe.name), \(label(use.date, use.meal.slot, calendar))", mealDate: use.date,
                    servings: use.component.servings, portionG: (recipe.cookedGramsPerServing * use.component.servings).rounded(),
                    cookedOn: sessionDay, useBy: useBy, storage: storage, instructions: instructions))
            }
            let batches = order.compactMap { id -> MealPrepBatch? in
                guard let recipe = byID[id], let s = servings[id] else { return nil }
                let scaled = recipe.scaled(toServings: s)
                return MealPrepBatch(recipeID: id, name: recipe.name, servings: s, ingredients: scaled.ingredients,
                                     cookedYieldG: scaled.cookedYieldG, containers: containers.filter { $0.recipeID == id }.count)
            }
            let jobs = order.compactMap { id in byID[id].map { ($0, (servings[id] ?? $0.servings) / $0.servings) } }
            let (steps, before) = schedule(jobs)
            let weekday = calendar.component(.weekday, from: sessionDay)
            var notes = ["Cool food in shallow containers and refrigerate within 2 hours.",
                         "Reheat leftovers to 165 °F (74 °C). Cook chicken to 165 °F (74 °C) and fish to 145 °F (63 °C)."]
            if containers.contains(where: { $0.storage == .freezer }) {
                notes.append("Containers past 3 days go in the freezer.")
            }
            return MealPrepSession(
                date: sessionDay, weekday: weekday, title: weekday == 1 ? "Sunday prep" : (weekday == 4 ? "Wednesday prep" : "Prep"),
                batches: batches, beforeYouStart: before, steps: steps,
                containers: containers.sorted { ($0.mealDate, $0.label) < ($1.mealDate, $1.label) },
                freshMeals: fresh[sessionDay] ?? [], notes: notes)
        }
    }

    /// Sunday on or before Sun–Tue dates, Wednesday on or before Wed–Sat dates.
    public static func sessionDate(for date: Date, calendar: Calendar = .gregorianUTC) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let back = weekday <= 3 ? weekday - 1 : weekday - 4
        return calendar.date(byAdding: .day, value: -back, to: day) ?? day
    }

    static func label(_ date: Date, _ slot: MealSlot, _ calendar: Calendar) -> String {
        let weekday = calendar.component(.weekday, from: date)
        return "\(weekdayShort[(weekday - 1) % 7]) \(slot.title.lowercased())"
    }

    /// Places every step on one cook and `burners` burners. Steps of a recipe stay in order;
    /// hands-off steps (simmering, resting) let the cook start the next recipe.
    public static func schedule(_ jobs: [(Recipe, Double)], burners: Int = burners) -> (steps: [MealPrepStep], beforeYouStart: [String]) {
        var before: [String] = []
        var chains: [[(index: Int, step: RecipeStep)]] = []
        for (recipe, scale) in jobs {
            var steps = Array(recipe.steps.enumerated()).map { (index: $0.offset, step: $0.element) }
            while let first = steps.first, first.step.kind == .rest, first.step.minutes >= nightBeforeMinutes {
                before.append("\(recipe.name): \(first.step.text)")
                steps.removeFirst()
            }
            let factor = min(2, max(1, scale.squareRoot()))
            chains.append(steps.map { item in
                var s = item.step
                if s.kind == .prep { s.minutes = Int((Double(s.minutes) * factor).rounded()) }
                return (item.index, s)
            })
        }
        let remaining: (Int, Int) -> Int = { job, from in chains[job][from...].map { $0.step.minutes }.reduce(0, +) }
        var next = Array(repeating: 0, count: chains.count)
        var readyAt = Array(repeating: 0, count: chains.count)
        var cookFree = 0
        var burnerFree = Array(repeating: 0, count: max(1, burners))
        var out: [MealPrepStep] = []
        var t = 0
        while next.enumerated().contains(where: { $0.element < chains[$0.offset].count }), t < 24 * 60 {
            let order = chains.indices
                .filter { next[$0] < chains[$0].count && readyAt[$0] <= t }
                .sorted { remaining($0, next[$0]) != remaining($1, next[$1]) ? remaining($0, next[$0]) > remaining($1, next[$1]) : $0 < $1 }
            for job in order {
                let (index, step) = chains[job][next[job]]
                if step.kind.needsCook && cookFree > t { continue }
                var burner: Int?
                if step.kind.needsBurner {
                    guard let b = burnerFree.firstIndex(where: { $0 <= t }) else { continue }
                    burner = b
                }
                let end = t + max(1, step.minutes)
                if step.kind.needsCook { cookFree = end }
                if let burner { burnerFree[burner] = end }
                readyAt[job] = end
                next[job] += 1
                let recipe = jobs[job].0
                out.append(MealPrepStep(recipeID: recipe.id, recipeName: recipe.name, index: index, text: step.text,
                                        kind: step.kind, startMinute: t, minutes: max(1, step.minutes),
                                        burner: burner.map { $0 + 1 }))
            }
            t += 1
        }
        return (out.sorted { ($0.startMinute, $0.recipeID, $0.index) < ($1.startMinute, $1.recipeID, $1.index) }, before)
    }

    /// The Live Activity state for a session in progress.
    public static func liveState(_ session: MealPrepSession, completed: Set<String>, activeStepID: String?,
                                 activeStartedAt: Date?) -> MealPrepLiveState {
        let active = activeStepID.flatMap { id in session.steps.first { $0.id == id } }
            ?? session.steps.first { !completed.contains($0.id) }
        let endsAt = bothPresent(active, activeStartedAt).map { step, start in start.addingTimeInterval(Double(step.minutes) * 60) }
        return MealPrepLiveState(
            sessionTitle: session.title,
            stepText: active?.text ?? "All steps done",
            recipeName: active?.recipeName ?? session.title,
            stepEndsAt: activeStepID == nil ? nil : endsAt,
            completedSteps: session.steps.filter { completed.contains($0.id) }.count,
            totalSteps: session.steps.count)
    }
}

private func bothPresent<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
