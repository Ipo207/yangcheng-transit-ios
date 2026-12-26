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
    let progress: Double

    var text: String {
        atStation ? "停靠 \(from)" : "\(from) → \(to)"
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

enum MetroRealtimeService {
    private static let base = "https://nmtr.site/api/metro-trace/gzmtr"

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 16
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

    private static func post<T: Decodable>(_ path: String, query: [String: String], as type: T.Type) async throws -> T {
        var comp = URLComponents(string: base + path)
        comp?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = comp?.url else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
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
        try await post("/station/trains", query: ["station_no": stationNo, "line_id": lineId], as: [GZTrain].self)
    }

    private static func fetchTrainDetail(trainId: String) async throws -> GZTrain {
        try await post("/trains/detail/id", query: ["train_id": trainId], as: GZTrain.self)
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

        var raws: [GZTrain] = []
        var anyOK = false
        var lastErr: String?
        for lid in lineIds {
            do {
                let list = try await fetchStationRaw(lineId: lid, stationNo: stationNo)
                raws.append(contentsOf: list)
                anyOK = true
            } catch {
                lastErr = "网络连接失败"
            }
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
                    return LiveTrainSegment(id: trainId, trainNo: trainNo, direction: dir, from: cur.name, to: nxt.name, atStation: false, isExpress: express, progress: p)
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
                return LiveTrainSegment(id: trainId, trainNo: trainNo, direction: dir, from: st.name, to: st.name, atStation: true, isExpress: express, progress: 0)
            }
            return nil
        }
        return nil
    }

    static func fetchLineLive(routeId: String, dir: Int, now: Date = Date()) async -> LineLive {
        guard let route = TransitData.shared.routeById[routeId] else {
            return LineLive(routeId: routeId, dir: dir, fetchedAt: Date(), supported: false, arrivalsByStation: [:], trains: [], failedStations: 0, totalStations: 0, error: nil)
        }
        let rows = TransitData.shared.routeRows(routeId)
        let openRows = rows.filter { $0.open }
        let mapped = openRows.filter { !MetroRealtimeMap.lineIds(routeId: routeId, station: $0.name, dir: dir).isEmpty }
        guard !mapped.isEmpty else {
            return LineLive(routeId: routeId, dir: dir, fetchedAt: Date(), supported: false, arrivalsByStation: [:], trains: [], failedStations: 0, totalStations: openRows.count, error: nil)
        }

        var arrivalsByStation: [Int: [Date]] = [:]
        var rawByID: [String: GZTrain] = [:]
        var failedCount = 0
        var supportedCount = 0
        let chunkSize = 6
        var start = 0
        while start < mapped.count {
            let end = min(start + chunkSize, mapped.count)
            let chunk = Array(mapped[start..<end])
            let results = await withTaskGroup(of: StationRawResult.self, returning: [StationRawResult].self) { group in
                for row in chunk {
                    group.addTask {
                        await fetchStationRawResult(routeId: routeId, index: row.index, name: row.name, dir: dir, now: now)
                    }
                }
                var out: [StationRawResult] = []
                for await r in group { out.append(r) }
                return out
            }
            for r in results {
                if r.supported { supportedCount += 1 }
                if r.failed { failedCount += 1; continue }
                if !r.arrivals.isEmpty { arrivalsByStation[r.index] = r.arrivals }
                for raw in r.raws {
                    let key = raw.id ?? raw.trainNo ?? "\(raw.terminal ?? "")-\(raw.arr ?? "")-\(raw.dep ?? "")"
                    // 优先保留自带完整时刻表的版本
                    if let old = rawByID[key], (old.schedule?.count ?? 0) >= (raw.schedule?.count ?? 0) { continue }
                    rawByID[key] = raw
                }
            }
            start = end
        }

        // 少数没有 schedule 的列车按 id 补详情（最多 12 列，防止突发请求过多）
        let missing = rawByID.values.filter { ($0.schedule ?? []).isEmpty && $0.id != nil }.prefix(12)
        for raw in missing {
            guard let id = raw.id else { continue }
            if let det = try? await fetchTrainDetail(trainId: id) {
                var merged = det
                if merged.id == nil {
                    merged = GZTrain(id: id, trainNo: det.trainNo, category: det.category, terminal: det.terminal, direction: det.direction, nextStop: det.nextStop, arr: det.arr, dep: det.dep, schedule: det.schedule)
                }
                rawByID[id] = merged
            }
        }

        var segments: [LiveTrainSegment] = []
        var seen: Set<String> = []
        for raw in rawByID.values {
            guard let seg = buildSegment(raw: raw, routeId: routeId, now: now) else { continue }
            guard seg.direction == dir else { continue }
            guard !seen.contains(seg.id) else { continue }
            seen.insert(seg.id)
            segments.append(seg)
        }
        var order: [String: Int] = [:]
        for (i, s) in route.stations.enumerated() { order[s.name] = i }
        segments.sort { lhs, rhs in
            let a = order[lhs.from] ?? 0
            let b = order[rhs.from] ?? 0
            if a == b { return lhs.trainNo < rhs.trainNo }
            return dir == 0 ? a < b : a > b
        }

        let allFailed = supportedCount > 0 && failedCount >= supportedCount
        return LineLive(
            routeId: routeId,
            dir: dir,
            fetchedAt: Date(),
            supported: true,
            arrivalsByStation: arrivalsByStation,
            trains: segments,
            failedStations: failedCount,
            totalStations: openRows.count,
            error: allFailed ? "网络连接失败" : nil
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
        stationLives[key] = live
        stationLoading.remove(key)
    }

    func refreshLine(routeId: String, dir: Int) async {
        let key = Self.lineKey(routeId, dir)
        if lineLoading.contains(key) { return }
        lineLoading.insert(key)
        let live = await MetroRealtimeService.fetchLineLive(routeId: routeId, dir: dir)
        lineLives[key] = live
        lineLoading.remove(key)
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