import Foundation
import FormCore

/// A meal photo sent in the chat. It runs the same scan pipeline as Scan (downsample without
/// metadata, then FORM's server or the person's own key) and comes back as a meal card the
/// person reviews and logs. The photo is never kept; nothing is logged without the review.
@MainActor
enum CoachPhotoScan {
    struct Failure: Error { let message: String }

    static let working = "Looking at your plate"
    static let intro = "Here's my estimate. Check it, then log it."

    /// Adds the photo message and a working reply. Returns the reply's id.
    static func begin(_ messages: inout [ChatMessage]) -> UUID {
        var user = ChatMessage(role: .user, text: "Meal photo")
        user.isPhoto = true
        var reply = ChatMessage(role: .assistant, text: "", status: .streaming)
        reply.toolStatus = working
        messages += [user, reply]
        return reply.id
    }

    static func run(_ photo: Data, scanner: @MainActor (Data) async throws -> CoachBlock.Meal) async -> Result<CoachBlock.Meal, Failure> {
        do {
            return .success(try await scanner(photo))
        } catch let failure as Failure {
            return .failure(failure)
        } catch {
            return .failure(Failure(message: "That photo couldn't be scanned. Try again, or log it by hand."))
        }
    }

    /// Only touches a reply that is still waiting (a stopped scan stays stopped).
    static func finish(_ messages: inout [ChatMessage], _ id: UUID, with result: Result<CoachBlock.Meal, Failure>) {
        guard let index = messages.firstIndex(where: { $0.id == id }), messages[index].status == .streaming else { return }
        messages[index].toolStatus = nil
        switch result {
        case .success(let meal):
            messages[index].text = intro
            messages[index].blocks = [.meal(meal)]
            messages[index].status = .complete
        case .failure(let failure):
            messages[index].status = .failed
            messages[index].errorMessage = failure.message
        }
    }

    // MARK: Scan result ⇄ meal card

    static func meal(from result: ScanResult) -> CoachBlock.Meal {
        let items = result.candidates.prefix(12).map {
            CoachBlock.Meal.Item(name: $0.name, foodKey: CoachFoodArt.match($0.name), gramsLow: $0.gramsLow, gramsHigh: $0.gramsHigh,
                                 kcalLow: $0.kcalLow, kcalHigh: $0.kcalHigh)
        }
        let known = result.candidates.filter { $0.kcalLow != nil && $0.kcalHigh != nil }
        let protein = result.candidates.compactMap(\.proteinMid)
        let title = result.candidates.count == 1 ? result.candidates[0].name
            : result.candidates.prefix(2).map(\.name).joined(separator: " and ") + (result.candidates.count > 2 ? " and more" : "")
        return CoachBlock.Meal(title: title, items: Array(items),
                               kcalLow: known.compactMap(\.kcalLow).reduce(0, +), kcalHigh: known.compactMap(\.kcalHigh).reduce(0, +),
                               proteinG: protein.isEmpty ? nil : protein.reduce(0, +).rounded(),
                               confidence: result.overallConfidence,
                               questions: Array(result.questions.map(\.text).filter { !$0.isEmpty }.prefix(3)))
    }

    /// The review screen's input. Per-food energy is kept when the card has it; otherwise the
    /// food is reviewed without energy rather than with a guessed share of the total.
    static func scanResult(from meal: CoachBlock.Meal) -> ScanResult {
        let candidates = meal.items.map {
            ScanCandidate(name: $0.name, gramsLow: $0.gramsLow, gramsHigh: $0.gramsHigh, kcalLow: $0.kcalLow, kcalHigh: $0.kcalHigh,
                          confidence: meal.confidence, assumptions: [], nutritionSource: "Coach estimate", nutritionVerified: false)
        }
        return ScanResult(candidates: candidates, questions: (meal.questions ?? []).map { ScanQuestion(id: $0, text: $0) },
                          overallConfidence: meal.confidence)
    }
}

extension AIServices {
    /// Same steps as `ScanModel.process` (Scan/ScanModel.swift), returning a meal card.
    func scanMealPhoto(_ original: Data) async throws -> CoachBlock.Meal {
        do {
            let jpeg = try await ImageDownsampler.jpeg(from: original)
            guard network.isOnline || scansOnDevice else {
                throw CoachPhotoScan.Failure(message: "Scanning needs a connection. You can log this meal by hand.")
            }
            let result: ScanResult
            if route == .direct || scansOnDevice {
                result = try await directScan(jpeg: jpeg)
            } else {
                result = try await api.send(ScanModel.endpoint(jpeg: jpeg))
            }
            guard !result.candidates.isEmpty else {
                throw CoachPhotoScan.Failure(message: "No food was recognised. Try a closer, brighter photo, or log it by hand.")
            }
            return CoachPhotoScan.meal(from: result)
        } catch let failure as CoachPhotoScan.Failure {
            throw failure
        } catch let failure as DirectAIFailure {
            throw CoachPhotoScan.Failure(message: failure.userMessage)
        } catch let failure as ImageDownsampler.Failure {
            throw CoachPhotoScan.Failure(message: failure == .tooLarge ? "That photo is too large. Try another one." : "That photo couldn't be read.")
        } catch {
            let mapped = APIError.from(error)
            handle(mapped)
            throw CoachPhotoScan.Failure(message: mapped.userMessage)
        }
    }
}
