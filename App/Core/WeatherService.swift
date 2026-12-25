import Foundation
import SwiftUI

// MARK: - 天气模型

struct WeatherNow {
    let temp: Double
    let feels: Double
    let humidity: Int
    let wind: Double
    let code: Int
    let precipProb: Int
    let updated: Date

    var desc: String { WeatherCode.describe(code).0 }
    var symbol: String { WeatherCode.describe(code).1 }
    var isRainy: Bool { WeatherCode.isRainy(code) }

    var advice: String {
        if isRainy { return "有雨，出门记得带伞" }
        if precipProb >= 50 { return "未来几小时降雨概率 \(precipProb)%，建议带伞" }
        if temp >= 33 { return "气温较高，注意防暑补水" }
        if temp <= 10 { return "气温较低，注意保暖" }
        if humidity >= 85 { return "湿度较大，体感闷热" }
        return "天气不错，适合出行"
    }
}

enum WeatherCode {
    static func describe(_ code: Int) -> (String, String) {
        switch code {
        case 0: return ("晴", "sun.max.fill")
        case 1: return ("晴间多云", "cloud.sun.fill")
        case 2: return ("多云", "cloud.sun.fill")
        case 3: return ("阴", "cloud.fill")
        case 45, 48: return ("雾", "cloud.fog.fill")
        case 51, 53, 55: return ("毛毛雨", "cloud.drizzle.fill")
        case 56, 57: return ("冻毛毛雨", "cloud.drizzle.fill")
        case 61, 63, 65: return ("雨", "cloud.rain.fill")
        case 66, 67: return ("冻雨", "cloud.sleet.fill")
        case 71, 73, 75, 77: return ("雪", "cloud.snow.fill")
        case 80, 81, 82: return ("阵雨", "cloud.heavyrain.fill")
        case 85, 86: return ("阵雪", "cloud.snow.fill")
        case 95: return ("雷阵雨", "cloud.bolt.rain.fill")
        case 96, 99: return ("雷暴冰雹", "cloud.bolt.rain.fill")
        default: return ("多云", "cloud.fill")
        }
    }

    static func isRainy(_ code: Int) -> Bool {
        switch code {
        case 51...67, 80...82, 95...99: return true
        default: return false
        }
    }
}

// MARK: - Open-Meteo 公开天气接口（免 API Key，https://open-meteo.com）

@MainActor
final class WeatherService: ObservableObject {
    static let shared = WeatherService()

    @Published var now: WeatherNow?
    @Published var loading: Bool = false
    @Published var failed: Bool = false

    private var lastFetch: Date?
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        session = URLSession(configuration: cfg)
    }

    private struct Response: Decodable {
        struct Cur: Decodable {
            let temperature_2m: Double?
            let apparent_temperature: Double?
            let relative_humidity_2m: Double?
            let weather_code: Int?
            let wind_speed_10m: Double?
        }
        struct Hourly: Decodable {
            let time: [String]?
            let precipitation_probability: [Double?]?
        }
        let current: Cur
        let hourly: Hourly?
    }

    /// 广州（公园前附近）坐标
    private let lat = 23.1291
    private let lon = 113.2644

    func refresh(force: Bool = false) async {
        if !force, let last = lastFetch, now != nil, Date().timeIntervalSince(last) < 600 { return }
        if loading { return }
        loading = true
        failed = false
        defer { loading = false }

        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(lat)),
            URLQueryItem(name: "longitude", value: String(lon)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "precipitation_probability"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "timezone", value: "Asia/Shanghai")
        ]
        guard let url = comps.url else { failed = true; return }
        var req = URLRequest(url: url)
        req.setValue("YangchengTransit/1.2 (iOS; https://github.com/Ipo207/yangcheng-transit-ios)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
            let r = try JSONDecoder().decode(Response.self, from: data)
            let cur = r.current
            let nowDate = Date()
            var prob = 0.0
            if let times = r.hourly?.time, let probs = r.hourly?.precipitation_probability {
                let fmt = DateFormatter()
                fmt.locale = Locale(identifier: "en_US_POSIX")
                fmt.timeZone = TimeZone(identifier: "Asia/Shanghai")
                fmt.dateFormat = "yyyy-MM-dd'T'HH:mm"
                var startIdx = 0
                for (i, t) in times.enumerated() {
                    if let d = fmt.date(from: t), d >= nowDate.addingTimeInterval(-3600) {
                        startIdx = i
                        break
                    }
                }
                let endIdx = min(times.count, startIdx + 6)
                if startIdx < probs.count && endIdx > startIdx {
                    for i in startIdx..<endIdx {
                        if let p = probs[i] { prob = max(prob, p) }
                    }
                }
            }
            let w = WeatherNow(
                temp: cur.temperature_2m ?? 0,
                feels: cur.apparent_temperature ?? (cur.temperature_2m ?? 0),
                humidity: Int((cur.relative_humidity_2m ?? 0).rounded()),
                wind: cur.wind_speed_10m ?? 0,
                code: cur.weather_code ?? 2,
                precipProb: Int(prob.rounded()),
                updated: nowDate
            )
            now = w
            lastFetch = nowDate
            failed = false
        } catch {
            if now == nil { failed = true }
        }
    }
}