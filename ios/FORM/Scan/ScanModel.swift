import Foundation
import Observation
import UIKit
import FormCore

enum ScanPaths {
    static let scan = "/v1/meals/scan"
}

/// One scan: downsample, upload, then hand the result to the review screen.
@MainActor
@Observable
final class ScanModel {
    enum Phase: Equatable {
        case choose
        case working(String)
        case review(ScanResult)
        case failed(String)
    }

    private(set) var phase: Phase = .choose
    private(set) var preview: UIImage?
    @ObservationIgnored private var task: Task<Void, Never>?

    func process(_ original: Data, using ai: AIServices) { process([original], using: ai) }

    /// One meal in up to 4 photos (from the library); the first is the preview.
    func process(_ originals: [Data], using ai: AIServices) {
        guard let original = originals.first else { return }
        task?.cancel()
        phase = .working(originals.count > 1 ? "Preparing \(min(originals.count, 4)) photos" : "Preparing the photo")
        task = Task {
            do {
                let jpeg = try await ImageDownsampler.jpeg(from: original)
                var jpegs = [jpeg]
                for more in originals.dropFirst().prefix(3) { jpegs.append(try await ImageDownsampler.jpeg(from: more)) }
                try Task.checkCancellation()
                preview = UIImage(data: jpeg)
                guard ai.network.isOnline || ai.scansOnDevice else {
                    phase = .failed("Scanning needs a connection. You can log this meal by hand.")
                    Haptics.error()
                    return
                }
                phase = .working("Estimating, this takes a few seconds")
                let result: ScanResult
                if ai.route == .direct || ai.scansOnDevice {
                    result = try await ai.directScan(jpegs: jpegs)
                } else {
                    result = try await ai.api.send(Self.endpoint(jpeg: jpeg))
                }
                try Task.checkCancellation()
                phase = result.candidates.isEmpty
                    ? .failed("No food was recognised. Try a closer, brighter photo, or log it by hand.")
                    : .review(result)
                if result.candidates.isEmpty { Haptics.error() } else { Haptics.success() }
            } catch is CancellationError {
                phase = .choose
            } catch let failure as DirectAIFailure {
                phase = .failed(failure.userMessage)
                Haptics.error()
            } catch let failure as ImageDownsampler.Failure {
                phase = .failed(failure == .tooLarge ? "That photo is too large. Try another one." : "That photo couldn't be read.")
                Haptics.error()
            } catch {
                let mapped = APIError.from(error)
                ai.handle(mapped)
                phase = mapped == .cancelled ? .choose : .failed(mapped.userMessage)
                if mapped != .cancelled { Haptics.error() }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .choose
    }

    func reset() {
        cancel()
        preview = nil
    }

    func fail(_ message: String) {
        phase = .failed(message)
        Haptics.error()
    }

    /// multipart/form-data with one `image` part (the server also accepts an optional `note`).
    /// Idempotent, so a retry after a timeout doesn't run a second scan.
    static func endpoint(jpeg: Data) -> Endpoint {
        let boundary = "form-\(UUID().uuidString)"
        var body = Data()
        func line(_ s: String) { body.append(Data((s + "\r\n").utf8)) }
        line("--\(boundary)")
        line("Content-Disposition: form-data; name=\"image\"; filename=\"meal.jpg\"")
        line("Content-Type: image/jpeg")
        line("")
        body.append(jpeg)
        line("")
        line("--\(boundary)--")
        return Endpoint(method: .post, path: ScanPaths.scan, body: body,
                        contentType: "multipart/form-data; boundary=\(boundary)",
                        idempotencyKey: UUID().uuidString, timeout: 60)
    }
}
