import Foundation
import FormCore

extension AIServices {
    /// Photo estimate with the person's own OpenAI key: Responses API with the photo as a
    /// base64 data URL and the meal_scan JSON schema, then FORM's catalog for nutrition. The
    /// result has the same shape as FORM's server, so the review screen is unchanged. Nothing
    /// is saved here; the person reviews and saves.
    func directScan(jpeg: Data) async throws -> ScanResult {
        guard let key = openAI.currentKey() else { throw DirectAIFailure.noKey }
        let body = try DirectScanPrompting.body(model: OpenAIModelChoice.visionID, jpegBase64: jpeg.base64EncodedString())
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
