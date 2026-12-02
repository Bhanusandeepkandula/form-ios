import Foundation
import FormCore

/// "Describe it" in the log sheet: the same words described before (`AIMemory`), then OpenAI with
/// the person's own key when allowed (AI consent, online). Apple's model on this iPhone answers
/// only when OpenAI can't be used at all. The AI reads what was eaten and how much; the food
/// database supplies the numbers wherever it has the dish (`MealReview` with `FoodDatabase.match`).
/// FormCore checks every answer (`MealDescribing`); nothing is logged here, the person reviews
/// every item first.
extension AIServices {
    enum DescribeAIProblem: Error, Equatable {
        case needsKey, needsConsent, offline

        var message: String {
            switch self {
            case .needsKey: "Add your OpenAI key for an AI estimate. The food database works without it."
            case .needsConsent: "Turn on AI sharing first. Nothing goes to OpenAI until you do."
            case .offline: "AI estimates need a connection. The food database works offline."
            }
        }
    }

    /// Why the AI estimate can't run right now, or nil when it can.
    var describeAIProblem: DescribeAIProblem? {
        if hasOnDeviceModel { return nil }
        if !openAI.hasKey { return .needsKey }
        if !consent.allowsAI { return .needsConsent }
        if !network.isOnline { return .offline }
        return nil
    }

    /// One non-streamed Responses call, retried once on an unusable answer. Throws
    /// `DescribeAIProblem` without a key or consent, `DirectAIFailure` on any other failure.
    func estimateMeal(_ description: String) async throws -> MealEstimate {
        let memory = AIMemory.shared
        // 1. The same meal, described the same way before.
        if let saved = memory.meal(for: description) { return saved }
        // 2. OpenAI when allowed: better at naming dishes and judging portions. The numbers that
        // get logged still come from the food database wherever it has the dish. When it fails,
        // the person sees why and can try again: Apple's smaller model guessed badly as a stand-in.
        if cloudBlocker == nil {
            return try await estimateWithOpenAI(description)
        }
        // 3. Apple's model on this iPhone: no key, no AI sharing, or offline. Not remembered, so
        // OpenAI answers these same words once it can.
        if hasOnDeviceModel, let json = try? await OnDeviceAI.estimateMealJSON(description),
           let estimate = MealDescribing.decode(json), !estimate.items.isEmpty || estimate.note != nil {
            try Task.checkCancellation()
            return estimate
        }
        try Task.checkCancellation()
        if !consent.allowsAI { throw DescribeAIProblem.needsConsent }
        if !openAI.hasKey { throw DescribeAIProblem.needsKey }
        throw DescribeAIProblem.offline
    }

    /// One non-streamed Responses call, retried once on an unusable answer.
    private func estimateWithOpenAI(_ description: String) async throws -> MealEstimate {
        guard consent.allowsAI else { throw DescribeAIProblem.needsConsent }
        guard let key = openAI.currentKey() else { throw DescribeAIProblem.needsKey }
        let body = try MealDescribing.body(model: OpenAIModelChoice.mealDescribeID, description: description)
        do {
            for _ in 0..<2 {
                let text = try await direct.respond(body: body, key: key, stub: Self.stubMealEstimate)
                try Task.checkCancellation()
                if let estimate = MealDescribing.decode(text), !estimate.items.isEmpty || estimate.note != nil {
                    AIMemory.shared.remember(meal: text, for: description)
                    return estimate
                }
            }
            throw DirectAIFailure.badResponse
        } catch let failure as DirectAIFailure {
            if failure == .invalidKey { openAI.setStatus(.rejected) }
            throw failure
        }
    }

    #if DEBUG
    /// `-stubOpenAI`: the example meal.
    static let stubMealEstimate: String? = """
    {"items":[{"name":"Roti","portion":"2 rotis","amount":80,"unit":"g","kcal":240,"protein_g":7,"carbs_g":40,"fat_g":6,\
    "confidence":"high","assumption":"Assumed 1 tsp ghee on each roti"},\
    {"name":"Dal","portion":"1 bowl","amount":200,"unit":"g","kcal":230,"protein_g":12,"carbs_g":30,"fat_g":7,\
    "confidence":"medium","assumption":"Assumed toor dal with a ghee tempering"},\
    {"name":"Rice","portion":"1 cup","amount":180,"unit":"g","kcal":230,"protein_g":4,"carbs_g":50,"fat_g":0,\
    "confidence":"medium","assumption":"Assumed plain white rice"},\
    {"name":"Buttermilk","portion":"1 glass","amount":250,"unit":"ml","kcal":60,"protein_g":3,"carbs_g":5,"fat_g":2,\
    "confidence":"medium","assumption":"Assumed thin salted chaas"}],"note":null}
    """
    #else
    static let stubMealEstimate: String? = nil
    #endif
}
