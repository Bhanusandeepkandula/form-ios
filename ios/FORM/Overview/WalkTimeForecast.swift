import Foundation

/// Open-Meteo's hourly forecast (https://open-meteo.com, free, no key) and the pick of the best
/// hour left today for a walk. Foundation only, no I/O.
struct WalkTimeForecast: Sendable, Equatable {
    struct Hour: Sendable, Equatable {
        var start: Date
        var temperatureC: Double
        var rainChance: Int
        var uvIndex: Double
        var isDay: Bool
    }

    var hours: [Hour]

    /// The weather right now, for the card's live scene.
    struct Now: Sendable, Equatable, Codable {
        /// WMO weather code (0 clear, 1 to 3 clouds, 45 and 48 fog, 51 to 67 and 80 to 82 rain,
        /// 71 to 77, 85 and 86 snow, 95 to 99 thunderstorm).
        var code: Int
        var windKmh: Double
        var isDay: Bool
        var temperatureC: Double
    }

    var now: Now? = nil

    /// The forecast request. Coordinates are rounded to 2 decimals (about 1 km) before they leave the phone.
    static func url(latitude: Double, longitude: Double) -> URL? {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "hourly", value: "temperature_2m,precipitation_probability,uv_index,is_day"),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,wind_speed_10m,is_day"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        return parts?.url
    }

    private struct Response: Decodable {
        struct Hourly: Decodable {
            var time: [String]
            var temperature_2m: [Double?]
            var precipitation_probability: [Int?]
            var uv_index: [Double?]
            var is_day: [Int?]
        }
        struct Current: Decodable {
            var temperature_2m: Double?
            var weather_code: Int?
            var wind_speed_10m: Double?
            var is_day: Int?
        }
        var utc_offset_seconds: Int
        var hourly: Hourly
        var current: Current?
    }

    /// Parses the JSON. Hours with a missing value are left out rather than guessed.
    static func decode(_ data: Data) throws -> WalkTimeForecast {
        let r = try JSONDecoder().decode(Response.self, from: data)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        formatter.timeZone = TimeZone(secondsFromGMT: r.utc_offset_seconds)
        let h = r.hourly
        var hours: [Hour] = []
        for i in h.time.indices {
            guard let start = formatter.date(from: h.time[i]),
                  let t = h.temperature_2m[safe: i] ?? nil,
                  let rain = h.precipitation_probability[safe: i] ?? nil,
                  let uv = h.uv_index[safe: i] ?? nil,
                  let day = h.is_day[safe: i] ?? nil else { continue }
            hours.append(Hour(start: start, temperatureC: t, rainChance: rain, uvIndex: uv, isDay: day == 1))
        }
        var now: Now?
        if let c = r.current, let code = c.weather_code, let wind = c.wind_speed_10m, let day = c.is_day, let t = c.temperature_2m {
            now = Now(code: code, windKmh: wind, isDay: day == 1, temperatureC: t)
        }
        return WalkTimeForecast(hours: hours, now: now)
    }

    static let comfortable: ClosedRange<Double> = 10...24
    static let uvLimit = 6.0

    /// The best daylight hour that hasn't ended yet: lowest rain chance, a comfortable
    /// temperature and UV under 6 win; otherwise the least bad hour with the reason why.
    /// nil when no daylight is left today.
    func best(now: Date) -> WalkTimeAdvice? {
        let left = hours.filter { $0.isDay && $0.start.addingTimeInterval(3_600) > now }
        guard let pick = left.min(by: { Self.score($0) < Self.score($1) }) else { return nil }
        return WalkTimeAdvice(start: pick.start, temperatureC: pick.temperatureC, rainChance: pick.rainChance,
                              uvIndex: pick.uvIndex, reason: Self.reason(pick))
    }

    /// Lower is better. Rain chance in points, plus 3 a degree outside the comfortable range, plus
    /// 20 and 5 a unit for UV at 6 or more. Ties go to the earlier hour (`min` keeps the first).
    static func score(_ h: Hour) -> Double {
        let t = h.temperatureC
        let cold = max(0, comfortable.lowerBound - t), hot = max(0, t - comfortable.upperBound)
        let uv = h.uvIndex >= uvLimit ? 20 + (h.uvIndex - uvLimit) * 5 : 0
        return Double(h.rainChance) + (cold + hot) * 3 + uv
    }

    static func reason(_ h: Hour) -> WalkTimeAdvice.Reason {
        if h.rainChance >= 50 { return .wetDay }
        if h.temperatureC < comfortable.lowerBound { return .cold }
        if h.temperatureC > comfortable.upperBound { return .hot }
        if h.uvIndex >= uvLimit { return .strongSun }
        return .ideal
    }
}

/// The recommendation shown on the card. Codable for the one-hour cache.
struct WalkTimeAdvice: Sendable, Equatable, Codable {
    enum Reason: String, Sendable, Codable {
        case ideal, wetDay, cold, hot, strongSun

        var sentence: String {
            switch self {
            case .ideal: "Low rain chance, a comfortable temperature and gentle sun."
            case .wetDay: "Rain is likely all day. This is the driest hour left."
            case .cold: "Chilly today. This is the mildest hour left, so dress warm."
            case .hot: "Hot today. This is the coolest hour left, so bring water."
            case .strongSun: "Strong sun at this hour. Wear sunscreen and a hat."
            }
        }
    }

    var start: Date
    var temperatureC: Double
    var rainChance: Int
    var uvIndex: Double
    var reason: Reason
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
