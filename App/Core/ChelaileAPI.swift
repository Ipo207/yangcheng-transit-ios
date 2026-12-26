import Foundation
import CryptoKit
import CommonCrypto

// MARK: - 车来了（chelaile）公开实时公交接口
// 公开 H5 接口：
//   POST/GET https://web.chelaile.net.cn/api/bus/line!encryptedTsfRealInfos.action
//   参数：reqSrc=2 & cityId=040 & localCityId=040 & lineStn=lineId,stopId,,targetOrder;...
//   签名：md5(「"k"="v"」按参数顺序用 & 连接 + 盐值)，结果放在 cryptoSign
//   响应：外层 JSON 里的 jsonr.data.encryptResult 为 AES-256-ECB(Base64) 密文
// 仅用于查询广州（cityId=040）公交实时到站，数据版权归原服务方所有。

struct BusArrivalInfo: Identifiable, Hashable {
    let arrivalAt: Date
    let distance: Int?

    var id: Double { arrivalAt.timeIntervalSince1970 }
}

struct BusStopETA: Hashable {
    let order: Int
    let buses: [BusArrivalInfo]
    /// 首站尚未发车时的预计发车时间文本（如 "12:50" 或 "12:48~12:58"）
    let preTime: String?
    /// 接口提示，如 "等待首站发车"
    let tip: String?
    /// 车来了线路状态：-1 等待发车，0 有车在线
    let state: Int?
    let fetchedAt: Date

    /// 距离到站还差多少秒（基于给定时间）
    func secondsToFirst(from now: Date) -> Double? {
        guard let first = buses.first else { return nil }
        return first.arrivalAt.timeIntervalSince(now)
    }
}

enum ChelaileAPIError: Error {
    case badURL
    case http(Int)
    case decode
}

final class ChelaileAPI {
    static let shared = ChelaileAPI()
    static let cityId = "040"

    private let base = "https://web.chelaile.net.cn"
    private let salt = "qwihrnbtmj"
    private let aesKey = "FF32AE65FBFD19414EAAFF6291A54B42"
    private let defaults: [(String, String)] = [
        ("s", "h5"), ("wxs", "wx_app"), ("sign", "1"), ("h5RealData", "1"), ("v", "3.11.28"),
        ("src", "weixinapp_cx"), ("ctm_mp", "mp_wx"), ("vc", "2"), ("favoriteGray", "1"),
        ("gpstype", "wgs"), ("geo_type", "wgs"), ("scene", "1256")
    ]

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpShouldSetCookies = false
        session = URLSession(configuration: cfg)
    }

    // MARK: 签名 / 解密

    private func sign(_ params: [(String, String)]) -> String {
        let s = params.map { "\"\($0.0)\"=\"\($0.1)\"" }.joined(separator: "&") + salt
        let digest = Insecure.MD5.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func enc(_ v: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._")
        return v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
    }

    private func decryptECB(_ b64: String) -> Data? {
        guard let data = Data(base64Encoded: b64), !data.isEmpty else { return nil }
        let keyData = Data(aesKey.utf8)
        var out = Data(count: data.count + kCCBlockSizeAES128)
        let outCap = out.count
        var outLen = 0
        let status = out.withUnsafeMutableBytes { outPtr -> CCCryptorStatus in
            data.withUnsafeBytes { inPtr -> CCCryptorStatus in
                keyData.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                    CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                            keyPtr.baseAddress, kCCKeySizeAES256, nil,
                            inPtr.baseAddress, data.count,
                            outPtr.baseAddress, outCap, &outLen)
                }
            }
        }
        guard status == kCCSuccess, outLen > 0 else { return nil }
        return out.prefix(outLen)
    }

    private func call(_ path: String, _ extra: [(String, String)]) async throws -> [String: Any] {
        var params = defaults
        params.append(contentsOf: extra)
        let sig = sign(params)
        var all = params
        all.append(("cryptoSign", sig))
        let qs = all.map { "\(enc($0.0))=\(enc($0.1))" }.joined(separator: "&")
        guard let url = URL(string: base + path + "?" + qs) else { throw ChelaileAPIError.badURL }

        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 MicroMessenger/8.0.40", forHTTPHeaderField: "User-Agent")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("https://servicewechat.com/wx71d589ea01ce3321/814/page-frame.html", forHTTPHeaderField: "Referer")

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        guard code == 200 else { throw ChelaileAPIError.http(code) }
        guard let text = String(data: data, encoding: .utf8),
              let start = text.firstIndex(of: "{"),
              let last = text.lastIndex(of: "}"),
              start < last,
              let envData = String(text[start...last]).data(using: .utf8),
              let envObj = try? JSONSerialization.jsonObject(with: envData),
              let env = envObj as? [String: Any] else {
            throw ChelaileAPIError.decode
        }
        let inner = ((env["jsonr"] as? [String: Any])?["data"] as? [String: Any]) ?? [:]
        if let cipher = inner["encryptResult"] as? String, let raw = decryptECB(cipher),
           let obj = try? JSONSerialization.jsonObject(with: raw),
           let dict = obj as? [String: Any] {
            return dict
        }
        return inner
    }

    // MARK: JSON 小工具

    private func asInt(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }

    private func asDouble(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    // MARK: 实时到站

    /// 批量查询 (线路方向, 站台, 站序) 的实时到站，返回字典 key 为 "lineId#order"
    func fetchArrivals(pairs: [BusETAQuery]) async throws -> [String: BusStopETA] {
        var result: [String: BusStopETA] = [:]
        var idx = 0
        let batch = 25
        while idx < pairs.count {
            let chunk = Array(pairs[idx..<min(idx + batch, pairs.count)])
            idx += batch
            let lineStn = chunk.map { "\($0.lineId),\($0.sid),,\($0.order)" }.joined(separator: ";")
            let json = try await call("/api/bus/line!encryptedTsfRealInfos.action", [
                ("reqSrc", "2"), ("cityId", Self.cityId), ("localCityId", Self.cityId), ("lineStn", lineStn)
            ])
            let items = json["lines"] as? [[String: Any]] ?? []
            var bySid: [String: String] = [:]
            for p in chunk { bySid[p.sid] = p.lineId }
            for it in items {
                guard let order = asInt(it["targetOrder"]) else { continue }
                let lineObj = it["line"] as? [String: Any]
                let respSid = it["sId"] as? String ?? ""
                let lineId = (lineObj?["lineId"] as? String) ?? bySid[respSid] ?? chunk.first?.lineId ?? ""
                guard !lineId.isEmpty else { continue }
                var arr: [BusArrivalInfo] = []
                for b in (it["buses"] as? [[String: Any]] ?? []) {
                    if let ms = asDouble(b["arrivalTime"]), ms > 0 {
                        arr.append(BusArrivalInfo(arrivalAt: Date(timeIntervalSince1970: ms / 1000), distance: asInt(b["distanceToTgt"])))
                    }
                }
                arr.sort { $0.arrivalAt < $1.arrivalAt }
                let pre = (it["preArrivalTime"] as? String)?.trimmingCharacters(in: .whitespaces)
                let tip = ((it["textTip"] as? [String: Any])?["firstTip"] as? String) ?? (lineObj?["desc"] as? String)
                let state = asInt(lineObj?["state"])
                let eta = BusStopETA(
                    order: order,
                    buses: arr,
                    preTime: (pre?.isEmpty == false) ? pre : nil,
                    tip: (tip?.isEmpty == false) ? tip : nil,
                    state: state,
                    fetchedAt: Date()
                )
                result["\(lineId)#\(order)"] = eta
            }
        }
        return result
    }
}

// MARK: - 实时到站状态模型（每 15 秒自动刷新）

final class BusRealtimeModel: ObservableObject {
    @Published var etas: [String: BusStopETA] = [:]
    @Published var updatedAt: Date?
    @Published var loading = false
    @Published var errorText: String?

    private var loopTask: Task<Void, Never>?
    private var pairs: [BusETAQuery] = []
    private var pairsKey: String = ""

    func bind(_ newPairs: [BusETAQuery]) {
        let key = newPairs.map { "\($0.lineId)#\($0.sid)#\($0.order)" }.joined(separator: "|")
        if key == pairsKey && loopTask != nil { return }
        loopTask?.cancel()
        pairs = newPairs
        pairsKey = key
        etas = [:]
        updatedAt = nil
        errorText = nil
        guard !newPairs.isEmpty else { return }
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshOnce()
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        pairsKey = ""
    }

    func refreshOnce() async {
        let ps = pairs
        guard !ps.isEmpty else { return }
        await MainActor.run { self.loading = true }
        do {
            let res = try await ChelaileAPI.shared.fetchArrivals(pairs: ps)
            await MainActor.run {
                self.loading = false
                if res.isEmpty {
                    if self.etas.isEmpty { self.errorText = "暂无实时到站数据" }
                } else {
                    self.etas = res
                    self.updatedAt = Date()
                    self.errorText = nil
                }
            }
        } catch {
            await MainActor.run {
                self.loading = false
                if self.etas.isEmpty { self.errorText = "实时到站服务暂不可用" }
            }
        }
    }
}

/// 时间格式化小工具
enum BusTimeFmt {
    private static let hmss: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func clock(_ d: Date) -> String { hmss.string(from: d) }
}