import Foundation
import FormCore

extension AIServices {
    /// Photo estimate. OpenAI with the person's own key first when allowed (best at naming dishes
    /// and judging portions), Apple's model on this iPhone when it can see photos and OpenAI
    /// can't be used or fails. Responses API with the photo as a base64 data URL and the
    /// meal_scan JSON schema, then FORM's catalog and food database for the numbers. The result
    /// has the same shape as FORM's server, so the review screen is unchanged. Nothing is saved
    /// here; the person reviews and saves.
    func directScan(jpeg: Data) async throws -> ScanResult {
        try await directScan(jpegs: [jpeg])
    }

    /// One meal in up to 4 photos. OpenAI sees them all; Apple's model the first.
    func directScan(jpegs: [Data]) async throws -> ScanResult {
        guard let jpeg = jpegs.first else { throw DirectAIFailure.badResponse }
        // OpenAI when it can be used: it answers, or the person sees why it couldn't and can try
        // again. Apple's smaller model guessed foods and portions badly as a stand-in.
        if cloudBlocker == nil {
            return try await scanWithOpenAI(jpegs: jpegs).withDatabaseNumbers()
        }
        if scansOnDevice, let text = try? await OnDeviceAI.scanJSON(jpeg: jpeg),
           let enriched = DirectScanPrompting.enrich(modelOutput: text),
           let result = try? JSONCoding.decoder().decode(ScanResult.self, from: enriched), !result.candidates.isEmpty {
            return result.withDatabaseNumbers()
        }
        try Task.checkCancellation()
        throw DirectAIFailure.noKey
    }

    private func scanWithOpenAI(jpegs: [Data]) async throws -> ScanResult {
        guard let key = openAI.currentKey(), consent.allowsAI else { throw DirectAIFailure.noKey }
        let body = try DirectScanPrompting.body(model: OpenAIModelChoice.visionID, jpegsBase64: jpegs.map { $0.base64EncodedString() })
        let client = direct
        do {
            // One retry on a malformed answer, as FORM's server does.
            for _ in 0..<2 {
                let text = try await client.respond(body: body, key: key)
                try Task.checkCancellation()
                if let enriched = DirectScanPrompting.enrich(modelOutput: text),
                   let result = try? JSONCoding.decoder().decode(ScanResult.self, from: enriched) {
                    return result
                }
            }
            throw DirectAIFailure.badResponse
        } catch let failure as DirectAIFailure {
            if failure == .invalidKey { openAI.setStatus(.rejected) }
            throw failure
        }
    }
}

extension ScanResult {
    /// Where the AI supplied the numbers itself, the food database's values for the same grams
    /// instead, whenever it clearly has the food.
    func withDatabaseNumbers() -> ScanResult {
        guard let db = FoodDatabase.shared else { return self }
        var out = self
        for i in out.candidates.indices {
            let c = out.candidates[i]
            guard c.nutritionSource == nil || c.nutritionSource == DirectScanPrompting.aiSource,
                  let item = db.bestMatch(c.name) else { continue }
            // Keep the AI's number beside the database's, for the person to pick.
            if let kcal = c.kcalHigh, c.gramsHigh > 0 {
                out.candidates[i].aiPer100 = .init(kcal: kcal / c.gramsHigh * 100,
                                                   protein: c.proteinHigh.map { $0 / c.gramsHigh * 100 })
                out.candidates[i].databasePer100 = .init(kcal: item.per100.kcal, protein: item.per100.proteinG)
                out.candidates[i].databaseKey = FoodValueMemory.key(.food(item.foodID))
            }
            out.candidates[i].kcalLow = (item.per100.kcal * c.gramsLow / 100).rounded()
            out.candidates[i].kcalHigh = (item.per100.kcal * c.gramsHigh / 100).rounded()
            out.candidates[i].proteinLow = (item.per100.proteinG * c.gramsLow / 10).rounded() / 10
            out.candidates[i].proteinHigh = (item.per100.proteinG * c.gramsHigh / 10).rounded() / 10
            out.candidates[i].nutritionSource = item.sourceLine
            out.candidates[i].nutritionVerified = item.isUSDA
        }
        return out
    }
}
