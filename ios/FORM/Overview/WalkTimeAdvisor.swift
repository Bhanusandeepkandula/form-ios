import Foundation
import CoreLocation
import Observation

/// "Find the best time to walk": asks for When In Use location once, reads Open-Meteo's free
/// hourly forecast and keeps the answer for an hour. Coordinates are rounded to about 1 km,
/// sent only to Open-Meteo and never stored.
@MainActor
@Observable
final class WalkTimeAdvisor {
    static let shared = WalkTimeAdvisor()

    enum State: Equatable {
        /// Location not asked yet.
        case idle
        case working
        case ready(WalkTimeAdvice)
        /// Daylight is over for today.
        case noDaylight
        case denied
        case offline
        case failed
    }

    private(set) var state: State = .idle
    /// The weather right now (from the same request), for the live scene. nil until fetched.
    private(set) var current: WalkTimeForecast.Now?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var cachedAt: Date?
    private static let cacheKey = "overview.walkTime"
    private static let maxAge: TimeInterval = 3_600

    private struct Cache: Codable {
        var advice: WalkTimeAdvice?
        var current: WalkTimeForecast.Now?
        var fetchedAt: Date
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cache = try? JSONDecoder().decode(Cache.self, from: data), isFresh(cache.fetchedAt) {
            cachedAt = cache.fetchedAt
            state = cache.advice.map(State.ready) ?? .noDaylight
            current = cache.current
        }
        if isDenied { state = .denied }
    }

    private var isDenied: Bool {
        manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
    }

    private var isAuthorized: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    private func isFresh(_ date: Date, now: Date = .now) -> Bool {
        now.timeIntervalSince(date) < Self.maxAge && Calendar.current.isDate(date, inSameDayAs: now)
    }

    /// On appear: refresh quietly when location is already allowed and the answer is stale.
    func refreshIfAllowed() async {
        if isDenied { state = .denied; return }
        guard isAuthorized, cachedAt.map({ !isFresh($0) }) ?? true, state != .working else { return }
        _ = await run()
    }

    /// The Continue button. Returns true when a recommendation (or an honest "no daylight") landed.
    func find() async -> Bool {
        if let cachedAt, isFresh(cachedAt), case .ready = state { return true }
        return await run()
    }

    private func run() async -> Bool {
        state = .working
        let coordinate: (Double, Double)
        do {
            coordinate = try await locate()
        } catch LocateError.denied {
            state = .denied
            return false
        } catch {
            state = .failed
            return false
        }
        guard let url = WalkTimeForecast.url(latitude: coordinate.0, longitude: coordinate.1) else {
            state = .failed
            return false
        }
        do {
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { state = .failed; return false }
            let now = Date.now
            let forecast = try WalkTimeForecast.decode(data)
            let advice = forecast.best(now: now)
            state = advice.map(State.ready) ?? .noDaylight
            current = forecast.now
            cachedAt = now
            if let data = try? JSONEncoder().encode(Cache(advice: advice, current: forecast.now, fetchedAt: now)) {
                UserDefaults.standard.set(data, forKey: Self.cacheKey)
            }
            return true
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
                                              .internationalRoamingOff, .timedOut].contains(error.code) {
            state = .offline
            return false
        } catch {
            state = .failed
            return false
        }
    }

    private enum LocateError: Error { case denied, unavailable }

    /// One location fix. The service session shows the When In Use prompt the first time.
    private func locate() async throws -> (Double, Double) {
        if isDenied { throw LocateError.denied }
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        return try await withThrowingTaskGroup(of: (Double, Double).self) { group in
            group.addTask {
                for try await update in CLLocationUpdate.liveUpdates() {
                    if let location = update.location {
                        return (location.coordinate.latitude, location.coordinate.longitude)
                    }
                    if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                        throw LocateError.denied
                    }
                }
                throw LocateError.unavailable
            }
            group.addTask {
                // Long enough for the permission prompt and a cold GPS start.
                try await Task.sleep(for: .seconds(60))
                throw LocateError.unavailable
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw LocateError.unavailable }
            return first
        }
    }
}
