import Foundation
import Vision
import UIKit

/// Reads the text of a photographed nutrition label on this iPhone (Vision), nothing sent anywhere.
/// Words on the same line are joined left to right, so the label's table comes back as rows
/// ("Protein 12.5 g") for `NutritionLabelParser`. Row grouping as in Loopr (MIT, NOTICES.md).
enum LabelTextReader {
    static func read(jpeg: Data) async -> String {
        guard let image = UIImage(data: jpeg)?.cgImage else { return "" }
        // Results are read after perform returns, so the continuation resumes exactly once.
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = false
                let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
                guard (try? handler.perform([request])) != nil else { continuation.resume(returning: ""); return }
                continuation.resume(returning: rows(request.results ?? []))
            }
        }
    }

    /// Candidates under 0.35 confidence are dropped; boxes whose middles are within half a line
    /// height share a row.
    private static func rows(_ observations: [VNRecognizedTextObservation]) -> String {
        let words = observations.compactMap { o -> (text: String, box: CGRect)? in
            guard let best = o.topCandidates(1).first, best.confidence >= 0.35 else { return nil }
            return (best.string, o.boundingBox)
        }
        // Vision's y runs bottom to top: read from the top.
        let sorted = words.sorted { $0.box.midY > $1.box.midY }
        var rows: [[(text: String, box: CGRect)]] = []
        for word in sorted {
            if let last = rows.last?.first, abs(last.box.midY - word.box.midY) < max(last.box.height, word.box.height) / 2 {
                rows[rows.count - 1].append(word)
            } else {
                rows.append([word])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }
}
