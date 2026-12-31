import Foundation
import Combine

// MARK: - 广州地铁联网实时到站（metro-trace 接口）
// 数据来源：https://nmtr.site/api/metro-trace/gzmtr/*
// 仅使用联网返回的实时列车到站时刻，不再用离线时刻表推算「下一班」。

struct GZStop: Decodable, Sendable {
    let stationName: String
    let arrTime: String?
    let depTime: String?
}

struct GZTrain: Decodable, Sendable {
    let id: String?
    let trainNo: String?
    let category: String?
    let terminal: String?
    let direction: Int?
    let nextStop: String?
    let arr: String?
    let dep: String?
    let schedule: [GZStop]?
}

struct TimedStop {
    let name: String
    let arr: Date?
    let dep: Date?
}

struct RealtimeTrain {
    let id: String
    let trainNo: String
    let category: String
    let terminal: String
    let stops: [TimedStop]

    var isExpress: Bool {
        let c = category.uppercased()
        return c.contains("EXPRESS") || category.contains("快")
    }
}

struct LiveTrainSegment: Identifiable, Equatable, Sendable {
    let id: String
    let trainNo: String
    let direction: Int
    let from: String
    let to: String
    let atStation: Bool
    let isExpress: Bool
    /// 列车终到站（与线路端点不同即为小交路 / 区间短交路）
    let terminal: String
    let isShortTurn: Bool
    /// 当前区间（或站台停靠）的起止时间，用于界面按秒平滑推算列车在轨道上的位置
    let startAt: Date
    let endAt: Date
    let progress: Double

    var text: String {
        atStation ? "停靠 \(from)" : "\(from) → \(to)"
    }

    func position(at now: Date) -> Double {
        guard !atStation else { return 0 }
        let span = endAt.timeIntervalSince(startAt)
        guard span > 0 else { return progress }
        return max(0, min(1, now.timeIntervalSince(startAt) / span))
    }
}

/// 即将到达某站的具体班次（站点详情页「近五班列车」与单班到站追踪用）
struct StationTrainArrival: Identifiable, Equatable, Sendable {
    let id: String
    let trainNo: String
    /// 到达本站的实时时刻（未按当前时间截断）
    let arrival: Date
    /// 离开本站的实时时刻（用于判断是否仍在站台停靠）
    let departure: Date
    /// 展示用终到（环线为「外环 / 内环」）
    let terminal: String
    let isExpress: Bool
    let isShortTurn: Bool

    var isAtStation: Bool {
        let now = Date()
        return arrival <= now && departure >= now
    }
}

enum RealtimeSource: String, Sendable, Equatable {
    case primary
    case backup

    var label: String {
        switch self {
        case .primary: return "主接口"
        case .backup: return "备用接口"
        }
    }
}

struct StationLive: Sendable {
    let routeId: String
    let index: Int
    let dir: Int
    let fetchedAt: Date
    let supported: Bool
    /// 该站该方向未来到站时刻（已按时间升序；停靠中的列车保留当前时刻用于显示「即将到站」）
    let arrivals: [Date]
    /// 即将到达本站的具体班次（按到达时刻升序）
    let trains: [StationTrainArrival]
    /// 若首班正停靠站台，返回发车时间
    let dwellUntil: Date?
    let error: String?
    /// 本次实时数据来自主接口还是备用接口
    let source: RealtimeSource
}

struct LineLive: Sendable {
    let routeId: String
    let dir: Int
    let fetchedAt: Date
    let supported: Bool
    let arrivalsByStation: [Int: [Date]]
    let trains: [LiveTrainSegment]
    let failedStations: Int
    let totalStations: Int
    let error: String?
    /// 本次实时数据来自主接口还是备用接口
    let source: RealtimeSource
}

struct LineTrainSnapshot: Sendable {
    let routeId: String
    let dir: Int
    let fetchedAt: Date
    let supported: Bool
    let openCount: Int
    let mappedCount: Int
    let failedStations: Int
    let allFailed: Bool
    let raws: [String: GZTrain]
    let details: [String: GZTrain]
    let pendingIDs: [String]
}

struct LineSamplePlan: Sendable {
    let supported: Bool
    let openCount: Int
    let mappedCount: Int
    let samples: [String]
    let routeNames: Set<String>
}

// MARK: - 时间解析（接口返回广州本地时间，无时区后缀）

enum MetroTime {
    static let timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone.current

    static func parse(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = timeZone
        for f in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss"] {
            df.dateFormat = f
            if let d = df.date(from: raw) { return d }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: raw) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: raw)
    }

    static func format(_ date: Date, _ pattern: String) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = timeZone
        df.dateFormat = pattern
        return df.string(from: date)
    }

    static func hm(_ date: Date) -> String { format(date, "HH:mm") }
    static func hms(_ date: Date) -> String { format(date, "HH:mm:ss") }

    static func minuteOfServiceDay(_ date: Date) -> Double {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        let h = c.hour ?? 0
        let m = c.minute ?? 0
        let s = c.second ?? 0
        let total = h * 3600 + m * 60 + s
        return Double(total)
    }
}

// MARK: - 接口与解析

private actor FetchGate {
    private let limit: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func acquire() async {
        if active < limit {
            active += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty {
            active = max(0, active - 1)
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}

private actor StationRawCache {
    private var entries: [String: (list: [GZTrain], at: Date)] = [:]
    private let ttl: TimeInterval = 5

    func get(_ key: String) -> [GZTrain]? {
        guard let e = entries[key], Date().timeIntervalSince(e.at) < ttl else { return nil }
        return e.list
    }

    func put(_ key: String, _ list: [GZTrain]) {
        entries[key] = (list, Date())
        if entries.count > 160 {
            let now = Date()
            entries = entries.filter { now.timeIntervalSince($0.value.at) < ttl }
        }
    }
}

private actor TrainDetailCache {
    private var entries: [String: (train: GZTrain, at: Date)] = [:]
    private let ttl: TimeInterval = 1800

    func get(_ id: String) -> GZTrain? {
        guard let e = entries[id], Date().timeIntervalSince(e.at) < ttl else { return nil }
        return e.train
    }

    func put(_ id: String, _ train: GZTrain) {
        entries[id] = (train, Date())
        if entries.count > 600 {
            let now = Date()
            entries = entries.filter { now.timeIntervalSince($0.value.at) < ttl }
        }
    }
}

// MARK: - 实时接口主备切换（主接口失败才切备用接口）

struct RealtimeEndpointNotice: Identifiable, Equatable, Sendable {
    let id = UUID()
    let text: String
    let isWarning: Bool
}

@MainActor
final class RealtimeEndpointStatus: ObservableObject {
    static let shared = RealtimeEndpointStatus()

    @Published private(set) var source: RealtimeSource = .primary
    @Published private(set) var allDown: Bool = false
    @Published private(set) var notice: RealtimeEndpointNotice?

    private var dismissTask: Task<Void, Never>?

    private init() {}

    func apply(source: RealtimeSource, allDown: Bool, noticeText: String?, isWarning: Bool) {
        self.source = source
        self.allDown = allDown
        guard let noticeText, !noticeText.isEmpty else { return }
        dismissTask?.cancel()
        notice = RealtimeEndpointNotice(text: noticeText, isWarning: isWarning)
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }
}

enum RealtimeEndpointError: LocalizedError {
    case allFailed
    case coolingDown

    var errorDescription: String? {
        switch self {
        case .allFailed:
            return "实时接口暂不可用（主接口、备用接口均连接失败）"
        case .coolingDown:
            return "实时接口暂不可用（主备均连接失败，稍后自动重试）"
        }
    }
}

actor RealtimeEndpointRouter {
    struct Endpoint: Sendable {
        let index: Int
        let label: String
        let base: String
        let timeout: TimeInterval

        var source: RealtimeSource { index == 0 ? .primary : .backup }
    }

    static let shared = RealtimeEndpointRouter()

    /// 主接口：nmtr.site 官方路径；备用接口：同服务的 api.nmtr.site 备用域名。
    let endpoints: [Endpoint] = [
        Endpoint(index: 0, label: "主接口", base: "https://nmtr.site/api/metro-trace/gzmtr", timeout: 9),
        Endpoint(index: 1, label: "备用接口", base: "https://api.nmtr.site/metro-trace/gzmtr", timeout: 6)
    ]

    private var preferredIndex = 0
    private var cooldownUntil: [Int: Date] = [:]
    private let primaryRetryInterval: TimeInterval = 45
    private let backupRetryInterval: TimeInterval = 30
    private let allDownCooldown: TimeInterval = 20
    private var allDownUntil = Date.distantPast
    private var lastNotifiedIndex: Int?
    private var lastNotifiedAllDown = false

    /// 返回本次请求按顺序尝试的接口下标；只有主接口不可用时才会把备用接口排进来。
    func candidateOrder() -> [Int] {
        let now = Date()
        if now < allDownUntil { return [] }

        let primaryCooling = now < (cooldownUntil[0] ?? .distantPast)
        if !primaryCooling {
            // 主接口已过冷却期：优先重试主接口，主接口失败后才继续尝试未冷却的备用接口
            preferredIndex = 0
            var order = [0]
            for i in 1..<endpoints.count where now >= (cooldownUntil[i] ?? .distantPast) {
                order.append(i)
            }
            return order
        }

        // 主接口冷却中：只在备用接口里选未冷却的
        if preferredIndex == 0 || now < (cooldownUntil[preferredIndex] ?? .distantPast) {
            guard let next = (1..<endpoints.count).first(where: { now >= (cooldownUntil[$0] ?? .distantPast) }) else {
                return []
            }
            preferredIndex = next
        }
        var order = [preferredIndex]
        for i in 1..<endpoints.count where i != preferredIndex && now >= (cooldownUntil[i] ?? .distantPast) {
            order.append(i)
        }
        return order
    }

    func endpoint(at index: Int) -> Endpoint {
        endpoints[index]
    }

    func currentSource() -> RealtimeSource {
        endpoints[min(max(preferredIndex, 0), endpoints.count - 1)].source
    }

    func markSuccess(_ index: Int) async {
        let source = endpoints[index].source
        preferredIndex = index
        // 有接口成功即清空旧冷却，避免主接口恢复后备用接口仍被旧失败记录拖累
        cooldownUntil.removeAll()
        allDownUntil = .distantPast

        var noticeText: String?
        if lastNotifiedAllDown {
            noticeText = index == 0 ? "主接口已恢复，已切回主接口" : "已连接备用接口（主接口暂不可用）"
        } else if lastNotifiedIndex != index {
            if index == 0 {
                if lastNotifiedIndex != nil { noticeText = "主接口已恢复，已切回主接口" }
            } else {
                noticeText = "主接口连接失败，已自动切换备用接口（api.nmtr.site）"
            }
        }
        lastNotifiedIndex = index
        lastNotifiedAllDown = false
        let warning = source == .backup
        await MainActor.run {
            RealtimeEndpointStatus.shared.apply(source: source, allDown: false, noticeText: noticeText, isWarning: warning)
        }
    }

    func markFailure(_ index: Int) async {
        let now = Date()
        if index == 0 {
            cooldownUntil[0] = now.addingTimeInterval(primaryRetryInterval)
            if let next = (1..<endpoints.count).first(where: { now >= (cooldownUntil[$0] ?? .distantPast) }) {
                preferredIndex = next
            } else {
                preferredIndex = 0
                allDownUntil = now.addingTimeInterval(allDownCooldown)
                await notifyAllDown()
            }
            return
        }

        cooldownUntil[index] = now.addingTimeInterval(backupRetryInterval)
        if let next = (1..<endpoints.count).first(where: { $0 != index && now >= (cooldownUntil[$0] ?? .distantPast) }) {
            preferredIndex = next
        } else if now >= (cooldownUntil[0] ?? .distantPast) {
            preferredIndex = 0
        } else {
            preferredIndex = 0
            allDownUntil = now.addingTimeInterval(allDownCooldown)
            await notifyAllDown()
        }
    }

    private func notifyAllDown() async {
        guard !lastNotifiedAllDown else { return }
        lastNotifiedAllDown = true
        lastNotifiedIndex = nil
        await MainActor.run {
            RealtimeEndpointStatus.shared.apply(
                source: .primary,
                allDown: true,
                noticeText: "主接口与备用接口均连接失败，已回退离线时刻表",
                isWarning: true
            )
        }
    }
}

enum MetroRealtimeService {
    static let allDownMessage = "实时接口暂不可用（主接口、备用接口均连接失败）"
    private static let endpointRouter = RealtimeEndpointRouter.shared
    private static let detailCache = TrainDetailCache()
    private static let stationRawCache = StationRawCache()
    private static let stationGate = FetchGate(limit: 12)
    private static let detailGate = FetchGate(limit: 10)

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 12
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = ["Accept": "application/json"]
        return URLSession(configuration: cfg)
    }()

    private struct StationRawResult: Sendable {
        let index: Int
        let name: String
        let supported: Bool
        let raws: [GZTrain]
        let arrivals: [Date]
        let dwellUntil: Date?
        let failed: Bool
        let fetchedAt: Date
    }

    private static func postOnce<T: Decodable>(base: String, path: String, query: [String: String], as type: T.Type, timeout: TimeInterval) async throws -> T {
        var comp = URLComponents(string: base + path)
        comp?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = comp?.url else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.httpBody = Data("{}".utf8)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// 先请求主接口；只有主接口失败（超时 / 网络 / HTTP 非 2xx / 解析失败）才按顺序切换备用接口。
    private static func post<T: Decodable>(_ path: String, query: [String: String], as type: T.Type, timeout: TimeInterval = 9) async throws -> T {
        let order = await endpointRouter.candidateOrder()
        if order.isEmpty { throw RealtimeEndpointError.coolingDown }
        for index in order {
            let ep = await endpointRouter.endpoint(at: index)
            do {
                let value: T = try await postOnce(
                    base: ep.base,
                    path: path,
                    query: query,
                    as: type,
                    timeout: min(timeout, ep.timeout)
                )
                await endpointRouter.markSuccess(index)
                return value
            } catch {
                if Task.isCancelled { throw error }
                await endpointRouter.markFailure(index)
            }
        }
        throw RealtimeEndpointError.allFailed
    }

    private static func failureText(_ error: Error) -> String {
        if let e = error as? RealtimeEndpointError, let desc = e.errorDescription { return desc }
        return "实时接口暂不可用（主备接口连接失败）"
    }

    private static func fetchStationRaw(lineId: String, stationNo: String) async throws -> [GZTrain] {
        let cacheKey = "\(lineId)|\(stationNo)"
        if let cached = await stationRawCache.get(cacheKey) { return cached }
        let list: [GZTrain] = try await post("/station/trains", query: ["station_no": stationNo, "line_id": lineId], as: [GZTrain].self, timeout: 9)
        await stationRawCache.put(cacheKey, list)
        return list
    }

    private static func fetchTrainDetail(trainId: String) async throws -> GZTrain {
        try await post("/trains/detail/id", query: ["train_id": trainId], as: GZTrain.self, timeout: 8)
    }

    // MARK: 解析工具

    /// 环线（11 号线）接口返回的 terminal 形如「外环·员村」「内环·赤沙」，「·」后面是下一站而不是终点站。
    /// 外环 = 站序正向（0），内环 = 站序反向（1），与 App 的 dir 0/1 一致。
    private static func ringDirection(raw: GZTrain) -> Int? {
        if let t = raw.terminal {
            if t.hasPrefix("外环") { return 0 }
            if t.hasPrefix("内环") { return 1 }
        }
        if let d = raw.direction, d == 0 || d == 1 { return d }
        return nil
    }

    private static func normalize(_ raw: GZTrain, route: MetroRoute? = nil) -> RealtimeTrain? {
        let isRing = route?.ring == true
        let routeNames = Set(route?.stations.map { $0.name } ?? [])
        var stops: [TimedStop] = []
        var ringClosure: TimedStop?
        for s in raw.schedule ?? [] {
            let arr = MetroTime.parse(s.arrTime)
            let dep = MetroTime.parse(s.depTime)
            guard arr != nil || dep != nil else { continue }
            if isRing && (s.stationName == "外环" || s.stationName == "内环") {
                ringClosure = TimedStop(name: s.stationName, arr: arr ?? dep, dep: dep ?? arr)
                continue
            }
            if isRing && !routeNames.isEmpty && !routeNames.contains(s.stationName) { continue }
            stops.append(TimedStop(name: s.stationName, arr: arr ?? dep, dep: dep ?? arr))
        }
        guard !stops.isEmpty else { return nil }
        // 环线时刻表末尾的「外环 / 内环」伪站代表回到起点站；补成起点站后，闭环最后一段也能正常算出区间
        if isRing, let closure = ringClosure, let first = stops.first {
            stops.append(TimedStop(name: first.name, arr: closure.arr, dep: closure.dep))
        }
        let id = raw.id ?? raw.trainNo ?? "\(raw.terminal ?? "")-\(raw.arr ?? "")"
        var terminal = raw.terminal ?? stops.last?.name ?? ""
        if isRing {
            if let d = ringDirection(raw: raw) {
                terminal = d == 0 ? "外环" : "内环"
            } else {
                terminal = ""
            }
        }
        return RealtimeTrain(
            id: id,
            trainNo: raw.trainNo ?? raw.id ?? "",
            category: raw.category ?? "NORMAL",
            terminal: terminal,
            stops: stops
        )
    }

    private static func routeDirection(routeId: String, fromIdx: Int, toIdx: Int) -> Int {
        guard let route = TransitData.shared.routeById[routeId] else { return toIdx > fromIdx ? 0 : 1 }
        if route.ring == true {
            let n = max(1, route.stations.count)
            let fwd = (toIdx - fromIdx + n) % n
            let bwd = (fromIdx - toIdx + n) % n
            return fwd <= bwd ? 0 : 1
        }
        return toIdx > fromIdx ? 0 : 1
    }

    /// 列车到达指定站的方向；无法判断时返回 nil（如 3 号线支线列车在主线页面）
    private static func directionAtStation(train: RealtimeTrain, routeId: String, station: String) -> Int? {
        guard let route = TransitData.shared.routeById[routeId] else { return nil }
        let names = route.stations.map { $0.name }
        var idxMap: [String: Int] = [:]
        for (i, n) in names.enumerated() { idxMap[n] = i }
        guard let curIdx = idxMap[station] else { return nil }

        if let si = train.stops.firstIndex(where: { $0.name == station }) {
            if si + 1 < train.stops.count {
                for j in (si + 1)..<train.stops.count {
                    if let nextIdx = idxMap[train.stops[j].name], nextIdx != curIdx {
                        return routeDirection(routeId: routeId, fromIdx: curIdx, toIdx: nextIdx)
                    }
                }
            }
            if si > 0 {
                for j in stride(from: si - 1, through: 0, by: -1) {
                    if let prevIdx = idxMap[train.stops[j].name], prevIdx != curIdx {
                        return routeDirection(routeId: routeId, fromIdx: prevIdx, toIdx: curIdx)
                    }
                }
            }
        }
        if let t = idxMap[train.terminal], t != curIdx {
            return routeDirection(routeId: routeId, fromIdx: curIdx, toIdx: t)
        }
        return nil
    }

    private static func arrivalsForStation(raws: [GZTrain], routeId: String, station: String, dir: Int, now: Date) -> (dates: [Date], dwellUntil: Date?, trains: [StationTrainArrival]) {
        var dates: [Date] = []
        var trains: [StationTrainArrival] = []
        var seen = Set<String>()
        var dwellUntil: Date?
        let route = TransitData.shared.routeById[routeId]
        for raw in raws {
            let parsedTrain = normalize(raw, route: route)
            let stop = raw.schedule?.first(where: { $0.stationName == station })
            let arr = MetroTime.parse(stop?.arrTime) ?? MetroTime.parse(stop?.depTime) ?? MetroTime.parse(raw.arr) ?? MetroTime.parse(raw.dep)
            let dep = MetroTime.parse(stop?.depTime) ?? MetroTime.parse(raw.dep) ?? arr
            guard let arr = arr else { continue }
            let leave = dep ?? arr
            // 已离开本站较久的车次忽略
            if leave < now.addingTimeInterval(-15) { continue }
            let travelDir: Int?
            if let train = parsedTrain {
                travelDir = directionAtStation(train: train, routeId: routeId, station: station)
            } else {
                travelDir = rawDirection(raw: raw, routeId: routeId, station: station)
            }
            guard travelDir == dir else { continue }
            dates.append(arr <= now && leave >= now ? now : arr)
            if arr <= now && leave >= now {
                if dwellUntil == nil || leave < (dwellUntil ?? leave) { dwellUntil = leave }
            }

            let id = raw.id ?? raw.trainNo ?? "\(raw.terminal ?? "")-\(raw.arr ?? "")-\(raw.dep ?? "")"
            if seen.insert(id).inserted {
                let terminal: String
                if route?.ring == true {
                    terminal = dir == 0 ? "外环" : "内环"
                } else {
                    terminal = raw.terminal ?? parsedTrain?.terminal ?? ""
                }
                let category = raw.category ?? ""
                let upper = category.uppercased()
                let express = parsedTrain?.isExpress ?? (upper.contains("EXPRESS") || category.contains("快"))
                let shortTurn = route.map { isShortTurn(routeId: routeId, terminal: terminal, route: $0) } ?? false
                trains.append(
                    StationTrainArrival(
                        id: id,
                        trainNo: raw.trainNo ?? raw.id ?? "",
                        arrival: arr,
                        departure: leave,
                        terminal: terminal,
                        isExpress: express,
                        isShortTurn: shortTurn
                    )
                )
            }
        }
        dates.sort()
        trains.sort { lhs, rhs in
            if lhs.arrival == rhs.arrival { return lhs.trainNo < rhs.trainNo }
            return lhs.arrival < rhs.arrival
        }
        return (dates, dwellUntil, trains)
    }

    // MARK: 单站实时

    static func fetchStationLive(routeId: String, index: Int, dir: Int, now: Date = Date()) async -> StationLive {
        guard let route = TransitData.shared.routeById[routeId],
              index >= 0, index < route.stations.count else {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: false, arrivals: [], trains: [], dwellUntil: nil, error: nil, source: .primary)
        }
        let row = TransitData.shared.routeRows(routeId)[index]
        let station = route.stations[index].name
        let lineIds = MetroRealtimeMap.lineIds(routeId: routeId, station: station, dir: dir)
        guard row.open, !lineIds.isEmpty, let stationNo = MetroRealtimeMap.stationNos[station] else {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: false, arrivals: [], trains: [], dwellUntil: nil, error: nil, source: .primary)
        }

        await stationGate.acquire()
        if Task.isCancelled {
            await stationGate.release()
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: true, arrivals: [], trains: [], dwellUntil: nil, error: "已取消", source: .primary)
        }
        var raws: [GZTrain] = []
        var anyOK = false
        var lastErr: String?
        for lid in lineIds {
            do {
                let list = try await fetchStationRaw(lineId: lid, stationNo: stationNo)
                raws.append(contentsOf: list)
                anyOK = true
                break
            } catch {
                lastErr = failureText(error)
                if error is RealtimeEndpointError { break }
            }
        }
        await stationGate.release()
        if Task.isCancelled {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: true, arrivals: [], trains: [], dwellUntil: nil, error: "已取消", source: .primary)
        }
        if !anyOK {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: true, arrivals: [], trains: [], dwellUntil: nil, error: lastErr ?? allDownMessage, source: .primary)
        }
        let parsed = arrivalsForStation(raws: raws, routeId: routeId, station: station, dir: dir, now: now)
        let source = await endpointRouter.currentSource()
        return StationLive(
            routeId: routeId,
            index: index,
            dir: dir,
            fetchedAt: Date(),
            supported: true,
            arrivals: parsed.dates,
            trains: parsed.trains,
            dwellUntil: parsed.dwellUntil,
            error: nil,
            source: source
        )
    }

    // MARK: 整条线路实时（所有站点的下一班 + 当前列车区间）

    private static func fetchStationRawResult(routeId: String, index: Int, name: String, dir: Int, now: Date) async -> StationRawResult {
        let lineIds = MetroRealtimeMap.lineIds(routeId: routeId, station: name, dir: dir)
        guard !lineIds.isEmpty, let stationNo = MetroRealtimeMap.stationNos[name] else {
            return StationRawResult(index: index, name: name, supported: false, raws: [], arrivals: [], dwellUntil: nil, failed: false, fetchedAt: Date())
        }
        var raws: [GZTrain] = []
        var anyOK = false
        for lid in lineIds {
            do {
                let list = try await fetchStationRaw(lineId: lid, stationNo: stationNo)
                raws.append(contentsOf: list)
                anyOK = true
                break
            } catch {
                // 记录到 failed，稍后统一判断
            }
        }
        if !anyOK {
            return StationRawResult(index: index, name: name, supported: true, raws: [], arrivals: [], dwellUntil: nil, failed: true, fetchedAt: Date())
        }
        let parsed = arrivalsForStation(raws: raws, routeId: routeId, station: name, dir: dir, now: now)
        return StationRawResult(index: index, name: name, supported: true, raws: raws, arrivals: parsed.dates, dwellUntil: parsed.dwellUntil, failed: false, fetchedAt: Date())
    }

    /// 判断是否为小交路（区间短线车）：终到站是本线站点、但不是本线端点。
    /// 13 号线全线为大小交路运行（大交路 鸦岗—新沙，小交路 松洲—新沙），终到松洲等中间站即小交路。
    private static func isShortTurn(routeId: String, terminal: String, route: MetroRoute) -> Bool {
        guard route.ring != true, !terminal.isEmpty else { return false }
        if terminal == route.from || terminal == route.to { return false }
        return route.stations.contains { $0.name == terminal }
    }

    /// 按指定时刻把某列车的完整时刻表换算成当前所在区间（供列车追踪跨站续跟使用）
    static func liveSegment(for raw: GZTrain, routeId: String, now: Date) -> LiveTrainSegment? {
        buildSegment(raw: raw, routeId: routeId, now: now)
    }

    /// 该车完整时刻表的终点站名（环线为回到起点站的闭环终点）
    static func terminalStationName(for raw: GZTrain, routeId: String) -> String? {
        guard let route = TransitData.shared.routeById[routeId],
              let train = normalize(raw, route: route) else { return nil }
        return train.stops.last?.name
    }

    private static func buildSegment(raw: GZTrain, routeId: String, now: Date) -> LiveTrainSegment? {
        guard let route = TransitData.shared.routeById[routeId],
              let train = normalize(raw, route: route),
              train.stops.count >= 2 else { return nil }
        let stops = train.stops
        let names = route.stations.map { $0.name }
        var idxMap: [String: Int] = [:]
        for (i, n) in names.enumerated() { idxMap[n] = i }

        let start = stops.first?.dep ?? stops.first?.arr
        let end = stops.last?.arr ?? stops.last?.dep
        guard let start = start, let end = end, now >= start, now <= end else { return nil }
        let trainId = train.id
        let trainNo = train.trainNo
        let express = train.isExpress
        let terminal = train.terminal.isEmpty ? (stops.last?.name ?? "") : train.terminal
        let shortTurn = isShortTurn(routeId: routeId, terminal: terminal, route: route)

        // 1) 正在站台停靠：到站瞬间优先归到停靠站，避免停在 0:00；终点站到达后不再算停靠
        for i in 0..<(stops.count - 1) {
            let st = stops[i]
            guard let arr = st.arr ?? st.dep else { continue }
            let dep = st.dep ?? arr
            guard now >= arr, now < dep else { continue }
            guard let curIdx = idxMap[st.name] else { return nil }
            var dir: Int?
            if i + 1 < stops.count {
                for j in (i + 1)..<stops.count {
                    if let nxtIdx = idxMap[stops[j].name], nxtIdx != curIdx {
                        dir = routeDirection(routeId: routeId, fromIdx: curIdx, toIdx: nxtIdx)
                        break
                    }
                }
            }
            if dir == nil, i > 0 {
                for j in stride(from: i - 1, through: 0, by: -1) {
                    if let prevIdx = idxMap[stops[j].name], prevIdx != curIdx {
                        dir = routeDirection(routeId: routeId, fromIdx: prevIdx, toIdx: curIdx)
                        break
                    }
                }
            }
            if let dir = dir {
                return LiveTrainSegment(id: trainId, trainNo: trainNo, direction: dir, from: st.name, to: st.name, atStation: true, isExpress: express, terminal: terminal, isShortTurn: shortTurn, startAt: arr, endAt: dep, progress: 0)
            }
            return nil
        }

        // 2) 运行在区间中（左闭右开，到站瞬间交给上面的停靠分支，离开站台后立刻接下一段）
        for i in 0..<(stops.count - 1) {
            let cur = stops[i]
            let nxt = stops[i + 1]
            guard let dep = cur.dep ?? cur.arr, let arr = nxt.arr ?? nxt.dep else { continue }
            if now >= dep && now < arr {
                guard let a = idxMap[cur.name], let b = idxMap[nxt.name], a != b else { return nil }
                let dir = routeDirection(routeId: routeId, fromIdx: a, toIdx: b)
                let span = max(1, arr.timeIntervalSince(dep))
                let p = max(0, min(1, now.timeIntervalSince(dep) / span))
                return LiveTrainSegment(id: trainId, trainNo: trainNo, direction: dir, from: cur.name, to: nxt.name, atStation: false, isExpress: express, terminal: terminal, isShortTurn: shortTurn, startAt: dep, endAt: arr, progress: p)
            }
        }
        return nil
    }

    static func rawDirection(raw: GZTrain, routeId: String, station: String) -> Int? {
        guard let route = TransitData.shared.routeById[routeId] else { return nil }
        if route.ring == true {
            return ringDirection(raw: raw)
        }
        guard let curIdx = route.stations.firstIndex(where: { $0.name == station }),
              let term = raw.terminal,
              let tIdx = route.stations.firstIndex(where: { $0.name == term }),
              tIdx != curIdx else { return nil }
        return routeDirection(routeId: routeId, fromIdx: curIdx, toIdx: tIdx)
    }

    /// 判断整列列车的运行方向：普通线路看首末站；环线（11 号线）看接口方向标记，缺省时看相邻两站站序
    private static func trainDirection(raw: GZTrain, train: RealtimeTrain, routeId: String) -> Int? {
        guard let route = TransitData.shared.routeById[routeId] else { return nil }
        if route.ring == true {
            if let d = ringDirection(raw: raw) { return d }
            var idxMap: [String: Int] = [:]
            for (i, s) in route.stations.enumerated() { idxMap[s.name] = i }
            if train.stops.count >= 2 {
                for i in 0..<(train.stops.count - 1) {
                    if let a = idxMap[train.stops[i].name], let b = idxMap[train.stops[i + 1].name], a != b {
                        return routeDirection(routeId: routeId, fromIdx: a, toIdx: b)
                    }
                }
            }
            return nil
        }
        guard let firstStop = train.stops.first, let lastStop = train.stops.last,
              let a = route.stations.firstIndex(where: { $0.name == firstStop.name }),
              let b = route.stations.firstIndex(where: { $0.name == lastStop.name }),
              a != b else { return nil }
        return routeDirection(routeId: routeId, fromIdx: a, toIdx: b)
    }

    static func fetchRawList(routeId: String, station: String, dir: Int) async -> [GZTrain]? {
        let lineIds = MetroRealtimeMap.lineIds(routeId: routeId, station: station, dir: dir)
        guard !lineIds.isEmpty, let stationNo = MetroRealtimeMap.stationNos[station] else { return nil }
        var out: [GZTrain] = []
        var anyOK = false
        for lid in lineIds {
            do {
                let list = try await fetchStationRaw(lineId: lid, stationNo: stationNo)
                out.append(contentsOf: list)
                anyOK = true
                break
            } catch {
                // 单条线路编号失败时尝试备用线路号
            }
        }
        return anyOK ? out : nil
    }

    static func trainKey(_ raw: GZTrain) -> String {
        raw.id ?? raw.trainNo ?? "\(raw.terminal ?? "")-\(raw.arr ?? "")-\(raw.dep ?? "")"
    }

    /// 从某采样站返回的列车里筛出属于本线路、本方向且尚未收录的车次
    static func candidates(from list: [GZTrain], station: String, routeId: String, dir: Int, routeNames: Set<String>) -> [GZTrain] {
        let isRing = TransitData.shared.routeById[routeId]?.ring == true
        var out: [GZTrain] = []
        for raw in list {
            if isRing {
                // 环线 terminal 带「外环· / 内环·」前缀，不能按普通线路的终点站名过滤
                guard ringDirection(raw: raw) != nil else { continue }
            } else {
                guard let term = raw.terminal, !term.isEmpty, routeNames.contains(term) else { continue }
            }
            if let d = rawDirection(raw: raw, routeId: routeId, station: station), d != dir { continue }
            out.append(raw)
        }
        return out
    }

    static func linePlan(routeId: String, dir: Int, now: Date = Date()) -> LineSamplePlan {
        guard let route = TransitData.shared.routeById[routeId] else {
            return LineSamplePlan(supported: false, openCount: 0, mappedCount: 0, samples: [], routeNames: [])
        }
        let routeNames = Set(route.stations.map { $0.name })
        let rows = TransitData.shared.routeRows(routeId)
        let openRows = rows.filter { $0.open }
        let mapped = openRows.filter { !MetroRealtimeMap.lineIds(routeId: routeId, station: $0.name, dir: dir).isEmpty }
        guard !mapped.isEmpty else {
            return LineSamplePlan(supported: false, openCount: openRows.count, mappedCount: 0, samples: [], routeNames: routeNames)
        }
        return LineSamplePlan(
            supported: true,
            openCount: openRows.count,
            mappedCount: mapped.count,
            samples: sampleTrainRows(mapped).map { $0.name },
            routeNames: routeNames
        )
    }

    /// 均匀抽取线路中段 4–6 个站作为实时列车采样站，避免整条线 30 个站全部请求导致几十秒才加载出来
    private static func sampleTrainRows(_ mapped: [RouteRow]) -> [RouteRow] {
        let n = mapped.count
        if n <= 8 { return mapped }
        let count = n >= 14 ? 4 : 3
        var out: [RouteRow] = []
        var seen = Set<Int>()
        for j in 1...count {
            let pos = Int((Double(j) * Double(n - 1) / Double(count + 1)).rounded())
            let idx = max(1, min(n - 2, pos))
            if seen.insert(idx).inserted { out.append(mapped[idx]) }
        }
        if out.isEmpty { out = [mapped[n / 2]] }
        return out
    }

    /// 单列列车时刻表：命中缓存直接返回，否则请求并写回缓存；供逐列到达进度发布使用
    static func fetchSingleTrainDetail(id: String) async -> GZTrain? {
        if let det = await detailCache.get(id) { return det }
        await detailGate.acquire()
        if Task.isCancelled {
            await detailGate.release()
            return nil
        }
        if let det = await detailCache.get(id) {
            await detailGate.release()
            return det
        }
        let det: GZTrain? = try? await fetchTrainDetail(trainId: id)
        await detailGate.release()
        if let det = det { await detailCache.put(id, det) }
        return det
    }

    static func makeLineLive(snapshot: LineTrainSnapshot, details: [String: GZTrain], now: Date = Date(), errorOverride: String? = nil, source: RealtimeSource = .primary) -> LineLive {
        guard snapshot.supported else {
            return LineLive(routeId: snapshot.routeId, dir: snapshot.dir, fetchedAt: snapshot.fetchedAt, supported: false, arrivalsByStation: [:], trains: [], failedStations: snapshot.failedStations, totalStations: snapshot.openCount, error: nil, source: source)
        }
        var segments: [LiveTrainSegment] = []
        var seen: Set<String> = []
        for (key, _) in snapshot.raws {
            guard let det = details[key] else { continue }
            guard let seg = buildSegment(raw: det, routeId: snapshot.routeId, now: now) else { continue }
            guard seg.direction == snapshot.dir else { continue }
            guard seen.insert(seg.id).inserted else { continue }
            segments.append(seg)
        }

        // 用已获取的列车完整时刻表，汇总本方向各站的实时到站时刻。
        // 这样即使个别车站缺少单站编号，也能显示联网等待时间；新站同样兜底。
        var order: [String: Int] = [:]
        var arrivalsByStation: [Int: [Date]] = [:]
        if let route = TransitData.shared.routeById[snapshot.routeId] {
            for (i, s) in route.stations.enumerated() { order[s.name] = i }
            for (_, det) in details {
                guard let train = normalize(det, route: route), train.stops.count >= 2,
                      let trainDir = trainDirection(raw: det, train: train, routeId: snapshot.routeId),
                      trainDir == snapshot.dir else { continue }
                for stop in train.stops {
                    guard let idx = order[stop.name] else { continue }
                    guard let arr = stop.arr ?? stop.dep else { continue }
                    let dep = stop.dep ?? arr
                    if dep < now.addingTimeInterval(-15) { continue }
                    let shown = arr <= now && dep >= now ? now : arr
                    if shown < now.addingTimeInterval(-25) { continue }
                    arrivalsByStation[idx, default: []].append(shown)
                }
            }
            var trimmed: [Int: [Date]] = [:]
            for (idx, dates) in arrivalsByStation {
                trimmed[idx] = Array(dates.sorted().prefix(6))
            }
            arrivalsByStation = trimmed
        }

        segments.sort { lhs, rhs in
            let a = order[lhs.from] ?? 0
            let b = order[rhs.from] ?? 0
            if a == b { return lhs.trainNo < rhs.trainNo }
            return snapshot.dir == 0 ? a < b : a > b
        }
        let err = errorOverride ?? (snapshot.allFailed ? allDownMessage : nil)
        return LineLive(
            routeId: snapshot.routeId,
            dir: snapshot.dir,
            fetchedAt: now,
            supported: true,
            arrivalsByStation: arrivalsByStation,
            trains: segments,
            failedStations: snapshot.failedStations,
            totalStations: snapshot.openCount,
            error: err,
            source: source
        )
    }
}

// MARK: - 缓存与状态发布（前台每 20 秒刷新）

private enum LineRefreshEvent: Sendable {
    case sample(String, [GZTrain]?)
    case detail(String, GZTrain?)
}

@MainActor
final class MetroRealtimeStore: ObservableObject {
    static let shared = MetroRealtimeStore()

    @Published private(set) var stationLives: [String: StationLive] = [:]
    @Published private(set) var lineLives: [String: LineLive] = [:]
    @Published private(set) var stationLoading: Set<String> = []
    @Published private(set) var lineLoading: Set<String> = []

    private init() {}

    static func stationKey(_ routeId: String, _ index: Int, _ dir: Int) -> String {
        "\(routeId)#\(index)#\(dir)"
    }

    static func lineKey(_ routeId: String, _ dir: Int) -> String {
        "\(routeId)#\(dir)"
    }

    func stationLive(routeId: String, index: Int, dir: Int) -> StationLive? {
        stationLives[Self.stationKey(routeId, index, dir)]
    }

    func isStationLoading(routeId: String, index: Int, dir: Int) -> Bool {
        stationLoading.contains(Self.stationKey(routeId, index, dir))
    }

    func lineLive(routeId: String, dir: Int) -> LineLive? {
        lineLives[Self.lineKey(routeId, dir)]
    }

    func isLineLoading(routeId: String, dir: Int) -> Bool {
        lineLoading.contains(Self.lineKey(routeId, dir))
    }

    func refreshStation(routeId: String, index: Int, dir: Int) async {
        let key = Self.stationKey(routeId, index, dir)
        if stationLoading.contains(key) { return }
        stationLoading.insert(key)
        let live = await MetroRealtimeService.fetchStationLive(routeId: routeId, index: index, dir: dir)
        stationLoading.remove(key)
        if Task.isCancelled { return }
        stationLives[key] = live
    }

    func refreshLine(routeId: String, dir: Int) async {
        let key = Self.lineKey(routeId, dir)
        if lineLoading.contains(key) { return }
        lineLoading.insert(key)
        defer { lineLoading.remove(key) }

        let plan = MetroRealtimeService.linePlan(routeId: routeId, dir: dir)
        guard plan.supported else {
            lineLives[key] = LineLive(
                routeId: routeId, dir: dir, fetchedAt: Date(), supported: false,
                arrivalsByStation: [:], trains: [], failedStations: 0,
                totalStations: plan.openCount, error: nil, source: .primary
            )
            return
        }

        let startedAt = Date()
        let totalSamples = plan.samples.count
        var raws: [String: GZTrain] = [:]
        var details: [String: GZTrain] = [:]
        var failedSamples = 0

        func snapshot() -> LineTrainSnapshot {
            LineTrainSnapshot(
                routeId: routeId, dir: dir, fetchedAt: startedAt, supported: true,
                openCount: plan.openCount, mappedCount: plan.mappedCount,
                failedStations: failedSamples,
                allFailed: totalSamples > 0 && failedSamples >= totalSamples,
                raws: raws, details: details, pendingIDs: []
            )
        }
        func publish(errorOverride: String? = nil) {
            lineLives[key] = MetroRealtimeService.makeLineLive(
                snapshot: snapshot(), details: details, now: Date(), errorOverride: errorOverride,
                source: RealtimeEndpointStatus.shared.source
            )
        }

        // 采样站返回一列就立刻拉它的时刻表，不等所有采样站全部返回；列车时刻表回来一列就立刻发布一列
        await withTaskGroup(of: LineRefreshEvent.self) { group in
            for station in plan.samples {
                group.addTask {
                    .sample(station, await MetroRealtimeService.fetchRawList(routeId: routeId, station: station, dir: dir))
                }
            }
            while let event = await group.next() {
                if Task.isCancelled {
                    group.cancelAll()
                    return
                }
                switch event {
                case .sample(let station, let listOpt):
                    guard let list = listOpt else { failedSamples += 1; continue }
                    let found = MetroRealtimeService.candidates(
                        from: list, station: station, routeId: routeId,
                        dir: dir, routeNames: plan.routeNames
                    )
                    var added = false
                    for raw in found {
                        let id = MetroRealtimeService.trainKey(raw)
                        guard raws[id] == nil else { continue }
                        raws[id] = raw
                        added = true
                        group.addTask {
                            .detail(id, await MetroRealtimeService.fetchSingleTrainDetail(id: id))
                        }
                    }
                    if added && details.isEmpty {
                        // 先标记线路已接入实时，列车区间等时刻表一返回就更新；站点等待时间继续用时刻表兜底
                        publish()
                    }
                case .detail(let id, let det):
                    if let det = det {
                        details[id] = det
                        publish()
                    }
                }
            }
        }
        if Task.isCancelled { return }
        if details.isEmpty {
            if totalSamples > 0 && failedSamples >= totalSamples {
                publish(errorOverride: MetroRealtimeService.allDownMessage)
            } else if !raws.isEmpty {
                publish(errorOverride: "实时列车连接失败（主备接口均不可用）")
            } else {
                publish()
            }
        } else {
            publish()
        }
    }
}

// MARK: - 联网实时 → ArrInfo（供站点详情 / 首页 / 灵动岛复用）

enum MetroRealtimeArr {
    static func isOutsideServiceHours(routeId: String, now: Date) -> Bool {
        guard let tt = TransitData.shared.timetable.lines[routeId] else { return false }
        let firsts = [ScheduleEngine.parseHM(tt.d0.first), ScheduleEngine.parseHM(tt.d1.first)]
        var first = firsts.min() ?? 6 * 3600
        let lasts = [ScheduleEngine.parseHM(tt.d0.last), ScheduleEngine.parseHM(tt.d1.last)]
        var last = lasts.max() ?? 23 * 3600
        if first > 12 * 3600 { first -= 24 * 3600 }
        if last < first { last += 86400 }
        if first < 0 { first += 86400; last += 86400 }
        var m = MetroTime.minuteOfServiceDay(now)
        if m < first - 1800 { m += 86400 }
        return m < first - 1800 || m > last + 1200
    }

    static func arrInfo(routeId: String, index: Int, dir: Int, live: StationLive?, loading: Bool, now: Date) -> ArrInfo {
        if live == nil {
            return timetableFallback(routeId: routeId, index: index, dir: dir, now: now, reason: loading ? "正在获取实时" : "暂无实时数据")
        }
        guard let live = live else {
            return timetableFallback(routeId: routeId, index: index, dir: dir, now: now, reason: "暂无实时数据")
        }
        if !live.supported {
            return timetableFallback(routeId: routeId, index: index, dir: dir, now: now, reason: "该线路暂未接入实时")
        }
        if let err = live.error {
            return timetableFallback(routeId: routeId, index: index, dir: dir, now: now, reason: err)
        }

        var out = ArrInfo()
        let labels = ScheduleEngine.dirInfo(routeId, index, now: now)?.labels ?? ["—", "—"]
        if dir >= 0 && dir < labels.count { out.label = labels[dir] }
        out.lastText = ""
        out.firstText = ""
        let usingBackup = live.source == .backup
        let updated = (usingBackup ? "联网实时（备用接口） · 更新 " : "联网实时 · 更新 ") + MetroTime.hms(live.fetchedAt)
        let sourceNote = usingBackup
            ? "主接口暂不可用，已自动切换备用接口 · 实际以站台显示屏为准"
            : "联网实时数据 · 实际以站台显示屏为准"

        // 只保留还没开走（含正在停靠）的到站时刻
        let future = live.arrivals.filter { $0 >= now.addingTimeInterval(-25) }.sorted()
        if let first = future.first {
            let wait = max(0, first.timeIntervalSince(now))
            out.ok = true
            out.status = "run"
            out.waitSec = wait
            out.near = wait <= 30
            out.waitLabel = wait <= 5 ? "列车进站中" : "下一班到站"
            out.waitBig = wait <= 5 ? "即将到站" : Fmt.wait(wait)
            out.clockTimes = future.prefix(3).map { MetroTime.hm($0) }
            if future.count >= 3 {
                out.subText = "后两班 " + Fmt.short(max(0, future[1].timeIntervalSince(now))) + " / " + Fmt.short(max(0, future[2].timeIntervalSince(now)))
            } else if future.count == 2 {
                out.subText = "下一班之后 " + Fmt.short(max(0, future[1].timeIntervalSince(now)))
            } else {
                out.subText = "当前仅查询到这一班实时到站"
            }
            out.metaText = updated
            out.lastInfo = sourceNote
            out.trainLeft = Int(max(0, min(1, 1 - wait / 300)) * 328)
            out.clockText = out.clockTimes.isEmpty ? "" : "近三班 " + out.clockTimes.joined(separator: " / ")
            return out
        }

        if isOutsideServiceHours(routeId: routeId, now: now) {
            out.ok = true
            out.metaText = updated
            out.lastInfo = sourceNote
            out.status = "closed"
            out.waitLabel = "今日已收车"
            out.waitBig = "今日已收车"
            out.subText = "当前非运营时段，早班车请留意车站公告"
            return out
        }
        return timetableFallback(routeId: routeId, index: index, dir: dir, now: now, reason: "实时暂无列车")
    }

    /// 实时数据还没回来 / 获取失败 / 接口无数据时，先用本地时刻表给出下一班时间，并明确标注来源
    private static func timetableFallback(routeId: String, index: Int, dir: Int, now: Date, reason: String) -> ArrInfo {
        var out = ScheduleEngine.arrInfo(routeId, index, dir, now)
        out.isTimetable = true
        if out.status == "run" {
            out.waitLabel = "时刻表 · 下一班到站"
        } else if out.status == "before" {
            out.waitLabel = "时刻表 · 距首班车"
        }
        let prefix = reason.isEmpty ? "时刻表估算" : "时刻表估算 · " + reason
        out.metaText = out.metaText.isEmpty ? prefix : prefix + " · " + out.metaText
        out.lastInfo = "离线时刻表推算，实时数据到达后自动切换 · 实际以站台显示屏为准"
        return out
    }
}