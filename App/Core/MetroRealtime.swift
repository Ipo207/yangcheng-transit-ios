import Foundation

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

struct StationLive: Sendable {
    let routeId: String
    let index: Int
    let dir: Int
    let fetchedAt: Date
    let supported: Bool
    /// 该站该方向未来到站时刻（已按时间升序；停靠中的列车保留当前时刻用于显示「即将到站」）
    let arrivals: [Date]
    /// 若首班正停靠站台，返回发车时间
    let dwellUntil: Date?
    let error: String?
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

private actor StationFetchGate {
    private let limit = 6
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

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

enum MetroRealtimeService {
    private static let base = "https://nmtr.site/api/metro-trace/gzmtr"
    private static let detailCache = TrainDetailCache()
    private static let stationGate = StationFetchGate()

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 12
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

    private static func post<T: Decodable>(_ path: String, query: [String: String], as type: T.Type, timeout: TimeInterval = 9) async throws -> T {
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

    private static func fetchStationRaw(lineId: String, stationNo: String) async throws -> [GZTrain] {
        try await post("/station/trains", query: ["station_no": stationNo, "line_id": lineId], as: [GZTrain].self, timeout: 9)
    }

    private static func fetchTrainDetail(trainId: String) async throws -> GZTrain {
        try await post("/trains/detail/id", query: ["train_id": trainId], as: GZTrain.self, timeout: 8)
    }

    // MARK: 解析工具

    private static func normalize(_ raw: GZTrain) -> RealtimeTrain? {
        let stops: [TimedStop] = (raw.schedule ?? []).compactMap { s in
            let arr = MetroTime.parse(s.arrTime)
            let dep = MetroTime.parse(s.depTime)
            guard arr != nil || dep != nil else { return nil }
            return TimedStop(name: s.stationName, arr: arr ?? dep, dep: dep ?? arr)
        }
        guard !stops.isEmpty else { return nil }
        let id = raw.id ?? raw.trainNo ?? "\(raw.terminal ?? "")-\(raw.arr ?? "")"
        return RealtimeTrain(
            id: id,
            trainNo: raw.trainNo ?? raw.id ?? "",
            category: raw.category ?? "NORMAL",
            terminal: raw.terminal ?? stops.last?.name ?? "",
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

    private static func arrivalsForStation(raws: [GZTrain], routeId: String, station: String, dir: Int, now: Date) -> (dates: [Date], dwellUntil: Date?) {
        var dates: [Date] = []
        var dwellUntil: Date?
        for raw in raws {
            let parsedTrain = normalize(raw)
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
            } else if let route = TransitData.shared.routeById[routeId] {
                let names = route.stations.map { $0.name }
                if let curIdx = names.firstIndex(of: station),
                   let term = raw.terminal, let tIdx = names.firstIndex(of: term), tIdx != curIdx {
                    travelDir = routeDirection(routeId: routeId, fromIdx: curIdx, toIdx: tIdx)
                } else {
                    travelDir = nil
                }
            } else {
                travelDir = nil
            }
            guard travelDir == dir else { continue }
            dates.append(arr <= now && leave >= now ? now : arr)
            if arr <= now && leave >= now {
                if dwellUntil == nil || leave < (dwellUntil ?? leave) { dwellUntil = leave }
            }
        }
        dates.sort()
        return (dates, dwellUntil)
    }

    // MARK: 单站实时

    static func fetchStationLive(routeId: String, index: Int, dir: Int, now: Date = Date()) async -> StationLive {
        guard let route = TransitData.shared.routeById[routeId],
              index >= 0, index < route.stations.count else {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: false, arrivals: [], dwellUntil: nil, error: nil)
        }
        let row = TransitData.shared.routeRows(routeId)[index]
        let station = route.stations[index].name
        let lineIds = MetroRealtimeMap.lineIds(routeId: routeId, station: station, dir: dir)
        guard row.open, !lineIds.isEmpty, let stationNo = MetroRealtimeMap.stationNos[station] else {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: false, arrivals: [], dwellUntil: nil, error: nil)
        }

        await stationGate.acquire()
        if Task.isCancelled {
            await stationGate.release()
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: true, arrivals: [], dwellUntil: nil, error: "已取消")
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
                lastErr = "网络连接失败"
            }
        }
        await stationGate.release()
        if Task.isCancelled {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: true, arrivals: [], dwellUntil: nil, error: "已取消")
        }
        if !anyOK {
            return StationLive(routeId: routeId, index: index, dir: dir, fetchedAt: Date(), supported: true, arrivals: [], dwellUntil: nil, error: lastErr ?? "网络连接失败")
        }
        let parsed = arrivalsForStation(raws: raws, routeId: routeId, station: station, dir: dir, now: now)
        return StationLive(
            routeId: routeId,
            index: index,
            dir: dir,
            fetchedAt: Date(),
            supported: true,
            arrivals: parsed.dates,
            dwellUntil: parsed.dwellUntil,
            error: nil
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
    /// 12 号线目前分北段（99）/东段（12）运营，北段终到广州体育馆、东段终到二沙岛属于分段正常交路，不算小交路。
    private static func isShortTurn(routeId: String, terminal: String, route: MetroRoute) -> Bool {
        guard route.ring != true, !terminal.isEmpty else { return false }
        if terminal == route.from || terminal == route.to { return false }
        if routeId == "12" && (terminal == "广州体育馆" || terminal == "二沙岛") { return false }
        return route.stations.contains { $0.name == terminal }
    }

    private static func buildSegment(raw: GZTrain, routeId: String, now: Date) -> LiveTrainSegment? {
        guard let route = TransitData.shared.routeById[routeId],
              let train = normalize(raw),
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

        // 1) 运行在区间中
        if stops.count >= 2 {
            for i in 0..<(stops.count - 1) {
                let cur = stops[i]
                let nxt = stops[i + 1]
                guard let dep = cur.dep ?? cur.arr, let arr = nxt.arr ?? nxt.dep else { continue }
                if now >= dep && now <= arr {
                    guard let a = idxMap[cur.name], let b = idxMap[nxt.name], a != b else { return nil }
                    let dir = routeDirection(routeId: routeId, fromIdx: a, toIdx: b)
                    let span = max(1, arr.timeIntervalSince(dep))
                    let p = max(0, min(1, now.timeIntervalSince(dep) / span))
                    return LiveTrainSegment(id: trainId, trainNo: trainNo, direction: dir, from: cur.name, to: nxt.name, atStation: false, isExpress: express, terminal: terminal, isShortTurn: shortTurn, startAt: dep, endAt: arr, progress: p)
                }
            }
        }

        // 2) 正在站台停靠
        for i in 0..<stops.count {
            let st = stops[i]
            guard let arr = st.arr, let dep = st.dep, now >= arr, now <= dep else { continue }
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
        return nil
    }

    private static func rawDirection(raw: GZTrain, routeId: String, station: String) -> Int? {
        guard let route = TransitData.shared.routeById[routeId],
              let curIdx = route.stations.firstIndex(where: { $0.name == station }),
              let term = raw.terminal,
              let tIdx = route.stations.firstIndex(where: { $0.name == term }),
              tIdx != curIdx else { return nil }
        return routeDirection(routeId: routeId, fromIdx: curIdx, toIdx: tIdx)
    }

    private static func fetchRawList(routeId: String, station: String, dir: Int) async -> [GZTrain]? {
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
                // 单条线路编号失败时尝试备用线路号（如 12 号线北段 99 / 东段 12）
            }
        }
        return anyOK ? out : nil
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

    /// 第一步：快速采样站查询，筛出当前线路方向的候选列车，并优先命中已缓存的列车时刻表
    static func fetchLineBase(routeId: String, dir: Int, now: Date = Date()) async -> LineTrainSnapshot {
        guard let route = TransitData.shared.routeById[routeId] else {
            return LineTrainSnapshot(routeId: routeId, dir: dir, fetchedAt: Date(), supported: false, openCount: 0, mappedCount: 0, failedStations: 0, allFailed: false, raws: [:], details: [:], pendingIDs: [])
        }
        let rows = TransitData.shared.routeRows(routeId)
        let openRows = rows.filter { $0.open }
        let mapped = openRows.filter { !MetroRealtimeMap.lineIds(routeId: routeId, station: $0.name, dir: dir).isEmpty }
        guard !mapped.isEmpty else {
            return LineTrainSnapshot(routeId: routeId, dir: dir, fetchedAt: Date(), supported: false, openCount: openRows.count, mappedCount: 0, failedStations: 0, allFailed: false, raws: [:], details: [:], pendingIDs: [])
        }

        let picks = sampleTrainRows(mapped)
        let results = await withTaskGroup(of: (String, [GZTrain]?).self, returning: [(String, [GZTrain]?)].self) { group in
            for row in picks {
                let station = row.name
                group.addTask {
                    (station, await MetroRealtimeService.fetchRawList(routeId: routeId, station: station, dir: dir))
                }
            }
            var out: [(String, [GZTrain]?)] = []
            for await r in group { out.append(r) }
            return out
        }

        let routeNames = Set(route.stations.map { $0.name })
        var raws: [String: GZTrain] = [:]
        var minArr: [String: Date] = [:]
        var failed = 0
        for (station, listOpt) in results {
            guard let list = listOpt else { failed += 1; continue }
            for raw in list {
                guard let term = raw.terminal, !term.isEmpty else { continue }
                // 3 号线支线 / 机场线等不属于本页面交路的列车直接跳过
                if !routeNames.contains(term) { continue }
                if let d = rawDirection(raw: raw, routeId: routeId, station: station), d != dir { continue }
                let key = raw.id ?? raw.trainNo ?? "\(term)-\(raw.arr ?? "")-\(raw.dep ?? "")"
                if raws[key] == nil {
                    raws[key] = raw
                    if let a = MetroTime.parse(raw.arr) ?? MetroTime.parse(raw.dep) { minArr[key] = a }
                }
            }
        }

        var details: [String: GZTrain] = [:]
        var pending: [String] = []
        for key in raws.keys {
            if let det = await detailCache.get(key) {
                details[key] = det
            } else {
                pending.append(key)
            }
        }
        // 优先补离当前最近的列车，首批返回后界面即可先显示最近列车
        pending.sort { (minArr[$0] ?? .distantFuture) < (minArr[$1] ?? .distantFuture) }

        let allFailed = !picks.isEmpty && failed >= picks.count
        return LineTrainSnapshot(
            routeId: routeId,
            dir: dir,
            fetchedAt: Date(),
            supported: true,
            openCount: openRows.count,
            mappedCount: mapped.count,
            failedStations: failed,
            allFailed: allFailed,
            raws: raws,
            details: details,
            pendingIDs: pending
        )
    }

    /// 单列列车时刻表：命中缓存直接返回，否则请求并写回缓存；供逐列到达进度发布使用
    static func fetchSingleTrainDetail(id: String) async -> GZTrain? {
        if let det = await detailCache.get(id) { return det }
        let det: GZTrain? = try? await fetchTrainDetail(trainId: id)
        if let det = det { await detailCache.put(id, det) }
        return det
    }

    static func makeLineLive(snapshot: LineTrainSnapshot, details: [String: GZTrain], now: Date = Date(), errorOverride: String? = nil) -> LineLive {
        guard snapshot.supported else {
            return LineLive(routeId: snapshot.routeId, dir: snapshot.dir, fetchedAt: snapshot.fetchedAt, supported: false, arrivalsByStation: [:], trains: [], failedStations: snapshot.failedStations, totalStations: snapshot.openCount, error: nil)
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
        // 这样即使个别车站（如 12 号线西洲、新市墟）缺少单站编号，也能显示联网等待时间；中段开通后新站同样兜底。
        var order: [String: Int] = [:]
        var arrivalsByStation: [Int: [Date]] = [:]
        if let route = TransitData.shared.routeById[snapshot.routeId] {
            for (i, s) in route.stations.enumerated() { order[s.name] = i }
            for (_, det) in details {
                guard let train = normalize(det), train.stops.count >= 2,
                      let firstStop = train.stops.first, let lastStop = train.stops.last,
                      let a = order[firstStop.name], let b = order[lastStop.name], a != b else { continue }
                let trainDir = routeDirection(routeId: snapshot.routeId, fromIdx: a, toIdx: b)
                guard trainDir == snapshot.dir else { continue }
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
        let err = errorOverride ?? (snapshot.allFailed ? "网络连接失败" : nil)
        return LineLive(
            routeId: snapshot.routeId,
            dir: snapshot.dir,
            fetchedAt: now,
            supported: true,
            arrivalsByStation: arrivalsByStation,
            trains: segments,
            failedStations: snapshot.failedStations,
            totalStations: snapshot.openCount,
            error: err
        )
    }
}

// MARK: - 缓存与状态发布（前台每 20 秒刷新）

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

        let snapshot = await MetroRealtimeService.fetchLineBase(routeId: routeId, dir: dir)
        if Task.isCancelled { return }
        var details = snapshot.details
        var detailFailures = 0
        let pending = snapshot.pendingIDs
        // 有缓存时刻表或没有待补列车时立即发布；否则等第一批（最近的 6 列）返回后再发布，避免先闪一下「暂无实时列车」
        if !details.isEmpty || pending.isEmpty {
            lineLives[key] = MetroRealtimeService.makeLineLive(snapshot: snapshot, details: details, now: Date())
        }

        var start = 0
        while start < pending.count {
            if Task.isCancelled { return }
            let end = min(start + 6, pending.count)
            let batch = Array(pending[start..<end])
            start = end
            // 每列时刻表返回一列就立即更新一列（不等批次里最慢的那列），确保「实时列车」和轨道区间几秒内出现
            await withTaskGroup(of: (String, GZTrain?).self) { group in
                for id in batch {
                    group.addTask {
                        (id, await MetroRealtimeService.fetchSingleTrainDetail(id: id))
                    }
                }
                for await (id, det) in group {
                    if Task.isCancelled {
                        group.cancelAll()
                        return
                    }
                    if let det = det {
                        details[id] = det
                        lineLives[key] = MetroRealtimeService.makeLineLive(snapshot: snapshot, details: details, now: Date())
                    } else {
                        detailFailures += 1
                    }
                }
            }
            if Task.isCancelled { return }
            if details.isEmpty {
                lineLives[key] = MetroRealtimeService.makeLineLive(
                    snapshot: snapshot,
                    details: details,
                    now: Date(),
                    errorOverride: snapshot.allFailed ? "网络连接失败" : "实时列车连接失败"
                )
            }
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
        var out = ArrInfo()
        let labels = ScheduleEngine.dirInfo(routeId, index, now: now)?.labels ?? ["—", "—"]
        if dir >= 0 && dir < labels.count { out.label = labels[dir] }
        out.lastText = ""
        out.firstText = ""

        if live == nil && loading {
            out.status = "loading"
            out.ok = false
            out.waitBig = "获取中…"
            out.subText = "正在联网获取实时到站数据"
            return out
        }
        guard let live = live else {
            out.status = "loading"
            out.waitBig = "获取中…"
            out.subText = "正在联网获取实时到站数据"
            return out
        }
        if !live.supported {
            out.status = "unavailable"
            out.waitBig = "暂无实时"
            out.subText = "该线路暂未接入联网实时到站"
            return out
        }
        let updated = "联网实时 · 更新 " + MetroTime.hms(live.fetchedAt)
        if let err = live.error {
            out.status = "error"
            out.waitBig = "连接失败"
            out.subText = "实时到站获取失败，请检查网络后重试"
            out.metaText = err
            return out
        }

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
            out.lastInfo = "联网实时数据 · 实际以站台显示屏为准"
            out.trainLeft = Int(max(0, min(1, 1 - wait / 300)) * 328)
            out.clockText = out.clockTimes.isEmpty ? "" : "近三班 " + out.clockTimes.joined(separator: " / ")
            return out
        }

        out.ok = true
        out.metaText = updated
        if isOutsideServiceHours(routeId: routeId, now: now) {
            out.status = "closed"
            out.waitLabel = "今日已收车"
            out.waitBig = "今日已收车"
            out.subText = "当前非运营时段，早班车请留意车站公告"
        } else {
            out.status = "empty"
            out.waitLabel = "实时到站"
            out.waitBig = "暂无列车"
            out.subText = "联网接口暂未返回该方向到站列车"
        }
        return out
    }
}