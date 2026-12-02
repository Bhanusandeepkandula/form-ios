import Foundation
import FormCore

/// Create with AI for the Recipes tab. Apple's model on this iPhone first (nothing leaves the
/// phone), then FORM's server (`POST /v1/recipes/generate` and `/v1/recipes/generate-image`) or
/// OpenAI with the person's own key only when it can't. Both return the same
/// checked `RecipeBatch` (FormCore drops malformed recipes and any that break the person's
/// recipe preferences). Nothing is saved here.
extension AIServices {
    enum RecipeAIProblem: Error, Equatable {
        case needsKey, signedOut, needsConsent, offline

        var message: String {
            switch self {
            case .needsKey: "Add your OpenAI key in Coach settings to create recipes."
            case .signedOut: "Sign in on the Coach tab to create recipes."
            case .needsConsent: "Turn on the coach first. It asks before anything goes to OpenAI."
            case .offline: "Creating recipes needs a connection."
            }
        }
    }

    /// Apple's model writes the recipes, unless FORM's own server is set up and signed in.
    private var recipesOnDevice: Bool { hasOnDeviceModel && !(route == .backend && auth.isSignedIn) }

    /// Why Create with AI can't run right now, or nil when it can.
    var recipeAIProblem: RecipeAIProblem? {
        if recipesOnDevice { return nil }
        return cloudRecipeProblem
    }

    /// Why the recipes can't go to FORM's server or OpenAI, or nil when they can.
    private var cloudRecipeProblem: RecipeAIProblem? {
        switch route {
        case .needsKey: return .needsKey
        case .backend where !auth.isSignedIn: return .signedOut
        default: break
        }
        if !consent.allowsAI { return .needsConsent }
        if !network.isOnline { return .offline }
        return nil
    }

    /// Recipes for the request, built around every preference and checked against its hard
    /// rules on the phone (`RecipeGuard`) whichever route wrote them. When recipes break the
    /// rules and too few are left, it asks once more for the missing ones; anything still
    /// breaking them is dropped and counted in `rejected`, never shown.
    func createRecipes(request: String, count: Int, preferences: RecipePreferences, planProteinG: ValueRange?) async throws -> RecipeBatch {
        let n = min(max(count, 1), RecipeDrafting.maxCount)
        var batch = try await createBatch(request: request, count: n, preferences: preferences, planProteinG: planProteinG, isRetry: false)
        guard batch.recipes.count < n, !batch.rejected.isEmpty else { return batch }
        let more = try await createBatch(request: request, count: n - batch.recipes.count, preferences: preferences,
                                         planProteinG: planProteinG, isRetry: true)
        let names = Set(batch.recipes.map { $0.name.lowercased() })
        batch.recipes += more.recipes.filter { !names.contains($0.name.lowercased()) }.prefix(n - batch.recipes.count)
        batch.dropped += more.dropped
        batch.rejected += more.rejected
        batch.note = batch.note ?? more.note
        return batch
    }

    private func createBatch(request: String, count n: Int, preferences: RecipePreferences, planProteinG: ValueRange?,
                             isRetry: Bool) async throws -> RecipeBatch {
        let rules = preferences.hardRules
        if recipesOnDevice {
            if let text = try? await OnDeviceAI.recipesJSON(request: request, count: n, preferences: preferences,
                                                            planProteinG: planProteinG, isRetry: isRetry),
               let batch = RecipeDrafting.decode(text, count: n, rules: rules),
               !batch.recipes.isEmpty || !batch.rejected.isEmpty {
                return batch
            }
            try Task.checkCancellation()
            // Apple's model couldn't: OpenAI or FORM's server, only when allowed.
            if let problem = cloudRecipeProblem { throw problem }
        }
        if route == .direct {
            guard let key = openAI.currentKey() else { throw DirectAIFailure.noKey }
            let body = try RecipeDrafting.body(model: openAI.modelID, request: request, count: n, preferences: preferences,
                                               planProteinG: planProteinG, isRetry: isRetry)
            do {
                // One retry on an unusable answer, as FORM's server does.
                for _ in 0..<2 {
                    let text = try await direct.respond(body: body, key: key, stub: Self.stubRecipes)
                    try Task.checkCancellation()
                    if let batch = RecipeDrafting.decode(text, count: n, rules: rules),
                       !batch.recipes.isEmpty || batch.note != nil || !batch.rejected.isEmpty {
                        return batch
                    }
                }
                throw DirectAIFailure.badResponse
            } catch let failure as DirectAIFailure {
                if failure == .invalidKey { openAI.setStatus(.rejected) }
                throw failure
            }
        }
        await ensureConsentSynced()
        let body = RecipeGenerateRequest(prompt: String(request.prefix(300)), count: n, diet: preferences.diet.rawValue,
                                         allergies: preferences.allergies.sorted().map(\.rawValue),
                                         preferences: RecipeDrafting.constraintLines(preferences, planProteinG: planProteinG, isRetry: isRetry),
                                         avoid: preferences.avoidTags, dislikes: preferences.dislikeTags, lite: openAI.isLite)
        var endpoint = try Endpoint.json(.post, RecipeAIPaths.generate, body: body)
        endpoint.timeout = 120
        let data = try await api.sendData(endpoint)
        guard let text = String(data: data, encoding: .utf8),
              let batch = RecipeDrafting.decode(text, count: n, rules: rules) else { throw DirectAIFailure.badResponse }
        return batch
    }

    /// One AI photo for a recipe (a few cents). Throws on any failure; callers keep the illustration.
    func recipeImage(for recipe: RecipeDraft) async throws -> Data {
        if route == .needsKey { throw DirectAIFailure.noKey }
        if route == .direct {
            guard let key = openAI.currentKey() else { throw DirectAIFailure.noKey }
            let body = try RecipeDrafting.imageBody(model: OpenAIModelChoice.imageID, prompt: RecipeDrafting.imagePrompt(for: recipe))
            return try await direct.generateImage(body: body, key: key)
        }
        let body = RecipeImageRequest(name: String(recipe.name.prefix(120)), cuisine: String(recipe.cuisine.prefix(60)),
                                      ingredients: recipe.ingredients.prefix(20).map { String($0.name.prefix(80)) })
        var endpoint = try Endpoint.json(.post, RecipeAIPaths.image, body: body, idempotencyKey: nil)
        endpoint.timeout = 150
        let reply: RecipeImageResponse = try await api.send(endpoint)
        guard let data = Data(base64Encoded: reply.imageBase64) else { throw DirectAIFailure.badResponse }
        return data
    }

    #if DEBUG
    /// `-stubOpenAI`: two checked recipes.
    static let stubRecipes = """
    {"recipes":[{"name":"Pesarattu with ginger chutney","cuisine":"Andhra","meal_type":"breakfast","summary":"Green moong crepes, high in protein.",\
    "servings":2,"ingredients":[{"name":"Green moong","amount":150,"unit":"g"},{"name":"Ginger","amount":10,"unit":"g"},\
    {"name":"Green chilli","amount":2,"unit":"piece"},{"name":"Salt","amount":null,"unit":null}],\
    "steps":["Soak the moong for 6 hours.","Grind with ginger and chilli.","Spread thin on a hot tawa and cook both sides."],\
    "cook_minutes":25,"kcal":320,"protein_g":20,"carbs_g":48,"fat_g":6,"food_key":"dosa"},\
    {"name":"Paneer bhurji","cuisine":"Punjabi","meal_type":"dinner","summary":"Scrambled paneer with onion and tomato.",\
    "servings":2,"ingredients":[{"name":"Paneer","amount":200,"unit":"g"},{"name":"Onion","amount":1,"unit":"piece"},\
    {"name":"Tomato","amount":1,"unit":"piece"}],"steps":["Fry the onion.","Add tomato and spices.","Crumble in the paneer."],\
    "cook_minutes":20,"kcal":360,"protein_g":20,"carbs_g":10,"fat_g":26,"food_key":"paneer"}],"note":null}
    """
    #else
    static let stubRecipes: String? = nil
    #endif
}

enum RecipeAIPaths {
    static let generate = "/v1/recipes/generate"
    static let image = "/v1/recipes/generate-image"
}

struct RecipeGenerateRequest: Encodable, Sendable {
    var prompt: String
    var count: Int
    var diet: String
    var allergies: [String]
    /// `RecipeDrafting.constraintLines`: the preferences in fixed wording.
    var preferences: [String]
    /// The person's own words (other allergies, dislikes); the server wraps them as data.
    var avoid: [String]
    var dislikes: [String]
    var lite: Bool
}

struct RecipeImageRequest: Encodable, Sendable {
    var name: String
    var cuisine: String
    var ingredients: [String]
}

struct RecipeImageResponse: Decodable, Sendable {
    let imageBase64: String
    enum CodingKeys: String, CodingKey { case imageBase64 = "image_base64" }
}
