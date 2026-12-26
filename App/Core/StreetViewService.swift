import Foundation
import UIKit

enum StreetViewError: Error {
    /// 还没有填写腾讯位置服务 Key
    case noKey
    /// 腾讯街景返回业务错误（如该位置没有街景覆盖）
    case failed(String)
    /// 网络异常
    case network(String)

    var message: String {
        switch self {
        case .noKey:
            return "还没有填写街景 Key"
        case .failed(let m):
            return m
        case .network(let m):
            return "网络异常：" + m
        }
    }
}

/// 腾讯地图街景静态图（https://apis.map.qq.com/ws/streetview/v1/image）
/// Apple Look Around 街景不覆盖中国大陆，因此广州各出口的街景改由腾讯位置服务提供；
/// Key 由用户在 App 内填写（lbs.qq.com 免费申请），保存在 UserDefaults。
final class StreetViewService {
    static let shared = StreetViewService()
    static let keyDefaults = "tencentMapKey"
    static let applyKeyURL = "https://lbs.qq.com/dev/console/application/mine"

    /// 清理首尾空白后的 Key
    static var apiKey: String {
        (UserDefaults.standard.string(forKey: keyDefaults) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var cache = NSCache<NSString, UIImage>()

    private init() {}

    /// 拉取出口位置的街景图片。heading：0 正北、90 正东、180 正南、270 正西
    func image(lat: Double, lon: Double, heading: Int) async -> Result<UIImage, StreetViewError> {
        let key = Self.apiKey
        guard !key.isEmpty else { return .failure(.noKey) }

        let cacheKey = NSString(string: String(format: "%.5f,%.5f,%d", lat, lon, heading))
        if let hit = cache.object(forKey: cacheKey) { return .success(hit) }

        var comps = URLComponents(string: "https://apis.map.qq.com/ws/streetview/v1/image")
        comps?.queryItems = [
            URLQueryItem(name: "size", value: "960x640"),
            URLQueryItem(name: "location", value: String(format: "%.6f,%.6f", lat, lon)),
            URLQueryItem(name: "heading", value: "\(heading)"),
            URLQueryItem(name: "pitch", value: "0"),
            URLQueryItem(name: "key", value: key)
        ]
        guard let url = comps?.url else { return .failure(.network("参数错误")) }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let mime = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? resp.mimeType ?? ""
            if mime.lowercased().hasPrefix("image/"), let img = UIImage(data: data) {
                cache.setObject(img, forKey: cacheKey)
                return .success(img)
            }
            // 腾讯接口出错时返回 JSON：{"status": 3xx, "message": "..."}
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let msg = (obj["message"] as? String) ?? "该位置暂无街景覆盖"
                let status = (obj["status"] as? Int) ?? -1
                if [110, 111, 112, 190, 301, 311].contains(status) {
                    return .failure(.failed("街景 Key 无效或未开通街景静态图权限（\(msg)），请到腾讯位置服务控制台检查"))
                }
                return .failure(.failed("该位置暂无街景覆盖（\(msg)）"))
            }
            return .failure(.failed("街景服务返回异常"))
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }
}