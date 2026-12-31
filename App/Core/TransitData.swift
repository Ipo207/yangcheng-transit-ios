import Foundation
import SwiftUI
import CoreLocation

/// 离线数据仓库：地铁线网 / 时刻表 / 公交 / 换乘规划（与网页版、手环版逻辑一致）
final class TransitData {
    static let shared = TransitData()

    let metro: MetroData
    let timetable: TimetableData
    /// 全市公交离线库（约 3 MB）：首次使用时才解码，避免小组件进程白白占内存
    lazy var busData: BusData = Self.load("bus")
    /// 各站出入口：[站名: [出口]]
    let exits: [String: [StationExit]]
    /// 出入口数据更新日期
    let exitsUpdated: String
    let exitsStationCount: Int
    let exitsTotal: Int
    /// 离线站点坐标（GCJ-02，高德公开地铁数据）与出口坐标（WGS-84，OpenStreetMap）
    let stationCoords: [String: [Double]]
    let exitCoords: [String: [String: [Double]]]
    /// 快慢车信息：有快车的线路 -> 快车停靠站
    let expressRoutes: [String: ExpressRouteInfo]

    let routeById: [String: MetroRoute]
    let lineById: [String: MetroLine]

    struct Edge {
        let to: String
        let routeId: String
        let lineId: String
    }

    private var stationLinesMap: [String: Set<String>] = [:]
    private var stationSeen: Set<String> = []
    private(set) var adj: [String: [Edge]] = [:]

    private var _stationDirectory: [StationEntry] = []

    // 公交索引（首次使用时构建）
    private var _busLinesById: [String: BusLine]?
    private var _busStopIndex: [String: BusStopInfo]?
    private var _busStopList: [BusStopInfo]?

    private init() {
        metro = Self.load("metro")
        timetable = Self.load("timetable")

        if let ex: ExitsData = Self.loadOptional("exits") {
            exits = ex.stations
            exitsUpdated = ex.updated ?? ""
            exitsStationCount = ex.stations.count
            exitsTotal = ex.stations.values.reduce(0) { $0 + $1.count }
        } else {
            exits = [:]
            exitsUpdated = ""
            exitsStationCount = 0
            exitsTotal = 0
        }

        if let cd: CoordsData = Self.loadOptional("coords") {
            stationCoords = cd.stations
            exitCoords = cd.exits
        } else {
            stationCoords = [:]
            exitCoords = [:]
        }

        if let exd: ExpressData = Self.loadOptional("express") {
            expressRoutes = exd.routes
        } else {
            expressRoutes = [:]
        }

        var rm: [String: MetroRoute] = [:]
        for r in metro.routes { rm[r.id] = r }
        routeById = rm

        var lm: [String: MetroLine] = [:]
        for l in metro.lines { lm[l.id] = l }
        lineById = lm

        buildIndex()
    }

    private static func load<T: Decodable>(_ name: String) -> T {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            fatalError("缺少资源文件 \(name).json")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            fatalError("解析 \(name).json 失败：\(error)")
        }
    }

    /// 可选资源：文件缺失或解码失败时返回 nil（不崩溃，App 与小组件扩展共用）
    private static func loadOptional<T: Decodable>(_ name: String) -> T? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// 某个站的出入口列表（未收录返回空数组）
    func exits(for station: String) -> [StationExit] {
        exits[station] ?? []
    }

    // MARK: - 离线坐标（站点 GCJ-02；出口 WGS-84）

    private func coord(_ pair: [Double]?) -> CLLocationCoordinate2D? {
        guard let p = pair, p.count == 2 else { return nil }
        return CLLocationCoordinate2D(latitude: p[0], longitude: p[1])
    }

    /// 站点离线坐标（GCJ-02，可直接放到 Apple 地图 / 腾讯街景；若无则 nil，由界面回退 Apple 地图检索）
    func stationCoord(_ name: String) -> CLLocationCoordinate2D? {
        coord(stationCoords[name])
    }

    /// 出口离线坐标（WGS-84）：优先精确出口坐标；缺失时用站点坐标反算回 WGS-84，调用方统一再做 WGS-84 → GCJ-02
    func exitCoord(station: String, exit: String) -> CLLocationCoordinate2D? {
        if let c = coord(exitCoords[station]?[exit]) { return c }
        guard let s = stationCoord(station) else { return nil }
        return CoordTransform.gcj2wgs(s)
    }

    /// 某出口是否有精确坐标（区分“出口位置街景”与“站点附近街景”）
    func hasExactExitCoord(station: String, exit: String) -> Bool {
        coord(exitCoords[station]?[exit]) != nil
    }

    /// 离线找最近的地铁站（已开通站点，按直线距离）；center 需为 GCJ-02（与站点坐标同坐标系）
    func nearestStations(to center: CLLocationCoordinate2D, limit: Int = 3) -> [(name: String, coord: CLLocationCoordinate2D, distance: CLLocationDistance)] {
        let here = CLLocation(latitude: center.latitude, longitude: center.longitude)
        var out: [(name: String, coord: CLLocationCoordinate2D, distance: CLLocationDistance)] = []
        for entry in stationDirectory {
            guard let c = stationCoord(entry.name) else { continue }
            let d = here.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            out.append((entry.name, c, d))
        }
        out.sort { $0.distance < $1.distance }
        return Array(out.prefix(limit))
    }

    // MARK: - 快慢车

    func expressInfo(_ routeId: String) -> ExpressRouteInfo? {
        expressRoutes[routeId]
    }

    func hasExpress(_ routeId: String) -> Bool {
        expressRoutes[routeId] != nil
    }

    func isExpressStop(routeId: String, station: String) -> Bool {
        expressRoutes[routeId]?.stops.contains(station) ?? false
    }

    // MARK: - 距离 / 票价估算（广州地铁按里程计价）

    private func haversineKm(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let r = 6371.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let la1 = a.latitude * .pi / 180
        let la2 = b.latitude * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(la1) * cos(la2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    /// 某条线路上一段行程的估算里程（公里）：相邻站直线距离求和 × 1.15（线路弯曲系数）
    func legDistanceKm(routeId: String, from: String, to: String) -> Double {
        guard let r = routeById[routeId] else { return 0 }
        let names = r.stations.map { $0.name }
        guard let i = names.firstIndex(of: from), let j = names.firstIndex(of: to), i != j else { return 0 }
        let lo = min(i, j), hi = max(i, j)
        var km = 0.0
        for k in lo..<hi {
            guard let a = stationCoord(names[k]), let b = stationCoord(names[k + 1]) else { continue }
            km += haversineKm(a, b)
        }
        return km * 1.15
    }

    /// 广州地铁票价规则：起步 4 公里 2 元；4–12 公里每 4 公里 +1 元；12–24 公里每 6 公里 +1 元；24 公里以上每 8 公里 +1 元
    func fareYuan(km: Double) -> Int {
        if km <= 0 { return 0 }
        if km <= 4 { return 2 }
        if km <= 12 { return 2 + Int(ceil((km - 4) / 4.0)) }
        if km <= 24 { return 4 + Int(ceil((km - 12) / 6.0)) }
        return 6 + Int(ceil((km - 24) / 8.0))
    }

    /// 整段行程的估算里程与票价（含换乘）
    func tripFare(legs: [PlanLeg]) -> (km: Double, fare: Int, discount: Double) {
        var km = 0.0
        for l in legs { km += legDistanceKm(routeId: l.routeId, from: l.from, to: l.to) }
        let fare = fareYuan(km: km)
        let discount = (Double(fare) * 0.95 * 100).rounded() / 100
        return (km, fare, discount)
    }

    // MARK: - 日期 / 开通状态

    func todayNum(_ date: Date = Date()) -> Int {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    func isOpen(_ st: Station, now: Date = Date()) -> Bool {
        if st.closed == true { return false }
        if let open = st.open {
            let num = Int(open.replacingOccurrences(of: "-", with: "")) ?? 99999999
            return num <= todayNum(now)
        }
        return true
    }

    // MARK: - 索引

    private func addEdge(_ a: String, _ b: String, _ r: MetroRoute) {
        adj[a, default: []].append(Edge(to: b, routeId: r.id, lineId: r.line))
        adj[b, default: []].append(Edge(to: a, routeId: r.id, lineId: r.line))
    }

    private func buildIndex() {
        for r in metro.routes {
            var prev: String? = nil
            var first: String? = nil
            var last: String? = nil
            for st in r.stations {
                if isOpen(st) {
                    stationLinesMap[st.name, default: []].insert(r.line)
                    if !stationSeen.contains(st.name) {
                        stationSeen.insert(st.name)
                    }
                    if let p = prev, p != st.name { addEdge(p, st.name, r) }
                    prev = st.name
                    if first == nil { first = st.name }
                    last = st.name
                } else if r.breakFlag == true {
                    // 线路中间存在未开通站时，按连续运营区段分别处理
                    prev = nil
                }
            }
            if r.ring == true, let f = first, let l = last, f != l {
                addEdge(l, f, r)
            }
        }
    }

    func linesAt(_ name: String, selfLine: String) -> [LineRef] {
        let set = stationLinesMap[name] ?? []
        var out: [LineRef] = []
        for l in metro.lines where l.id != selfLine && set.contains(l.id) {
            out.append(LineRef(id: l.id, badge: l.badge, color: l.color, fg: l.fg))
        }
        return out
    }

    // MARK: - 线路详情

    func routeRows(_ routeId: String, now: Date = Date()) -> [RouteRow] {
        guard let r = routeById[routeId] else { return [] }
        var result: [RouteRow] = []
        for (idx, st) in r.stations.enumerated() {
            let open = isOpen(st, now: now)
            var tag = ""
            var tagType = ""
            if !open {
                if let od = st.open {
                    let p = od.split(separator: "-")
                    if p.count == 3, let m = Int(p[1]), let d = Int(p[2]) {
                        tag = "\(m)月\(d)日开通"
                    } else {
                        tag = "即将开通"
                    }
                    tagType = "soon"
                } else {
                    tag = st.note ?? "未开通"
                    tagType = "off"
                }
            } else if let n = st.note {
                tag = n
                tagType = "off"
            }
            let transfers = open ? linesAt(st.name, selfLine: r.line) : []
            result.append(RouteRow(index: idx, name: st.name, open: open, tag: tag, tagType: tagType, transfers: transfers))
        }
        return result
    }

    func routeTerm(_ routeId: String, now: Date = Date()) -> (from: String, to: String) {
        guard let r = routeById[routeId] else { return ("", "") }
        var f = ""
        var t = ""
        for st in r.stations where isOpen(st, now: now) {
            if f.isEmpty { f = st.name }
            t = st.name
        }
        return (f.isEmpty ? r.from : f, t.isEmpty ? r.to : t)
    }

    func lineOpenInfo(_ routeId: String, now: Date = Date()) -> OpenInfo? {
        guard let r = routeById[routeId] else { return nil }
        guard let dateStr = r.stations.compactMap({ $0.open }).first else { return nil }
        let p = dateStr.split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]) else { return nil }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        let cal = Calendar.current
        guard let target = cal.date(from: comps) else { return nil }
        let today = cal.startOfDay(for: now)
        let targetDay = cal.startOfDay(for: target)
        let days = cal.dateComponents([.day], from: today, to: targetDay).day ?? 0
        return OpenInfo(date: dateStr, label: "\(m)月\(d)日", open: days <= 0, days: days > 0 ? days : 0)
    }

    var homeStats: HomeStats {
        HomeStats(lines: metro.lines.count, routes: metro.routes.count, stations: stationLinesMap.count, updated: metro.updated)
    }

    // MARK: - 已开通站点目录（选择器 / 最近站点）

    var stationDirectory: [StationEntry] {
        if !_stationDirectory.isEmpty { return _stationDirectory }
        var map: [String: StationEntry] = [:]
        var order: [String] = []
        for r in metro.routes {
            for st in r.stations where isOpen(st) {
                if map[st.name] == nil {
                    map[st.name] = StationEntry(name: st.name, lines: [])
                    order.append(st.name)
                }
                if let e = map[st.name], !e.lines.contains(where: { $0.id == r.line }) {
                    let sl = StationLine(id: r.line, badge: r.badge, color: r.color, fg: r.fg, routeId: r.id)
                    map[st.name] = StationEntry(name: e.name, lines: e.lines + [sl])
                }
            }
        }
        _stationDirectory = order.compactMap { map[$0] }
        return _stationDirectory
    }

    func stationMeta(_ name: String) -> StationEntry? {
        stationDirectory.first { $0.name == name }
    }

    /// 广州地铁官方车站编号（如 1 号线西塱为 "01"，3 号线客村为 "08"，6 号线长湴为 "22"）
    /// 直接读取 metro.json 中每站的官方编号（3 号线支线/14 号线支线共用主线编号体系）；资源缺失时回退为站序
    func stationCode(routeId: String, station: String) -> String {
        guard let r = routeById[routeId], let idx = r.stations.firstIndex(where: { $0.name == station }) else { return "" }
        if let c = r.stations[idx].code, !c.isEmpty { return c }
        return String(format: "%02d", idx + 1)
    }

    /// 换乘直达：3 号线 / 14 号线自动区分主线与支线
    func resolveTransferRoute(lineId: String, stationName: String) -> String {
        for candidate in [lineId, lineId + "z"] {
            if let r = routeById[candidate], r.stations.contains(where: { $0.name == stationName }) {
                return candidate
            }
        }
        return lineId
    }

    // MARK: - 换乘规划（换乘次数最少优先 / 站数最少优先）

    private struct PathState {
        let name: String
        let route: String
        let stops: Int
        let tr: Int
        let prev: String?
        let edge: Edge?
    }

    private struct PlanStep {
        let from: String
        let to: String
        let routeId: String
    }

    private struct RawLeg {
        var routeId: String
        var from: String
        var to: String
        var stops: Int
        var names: [String]
    }

    private func solvePlan(from fromName: String, to toName: String, stopsFirst: Bool) -> TripPlan? {
        var dist: [String: PathState] = [:]
        var order: [String] = []
        var visited = Set<String>()
        let startKey = fromName + "|"
        dist[startKey] = PathState(name: fromName, route: "", stops: 0, tr: 0, prev: nil, edge: nil)
        order.append(startKey)
        var endKey: String? = nil

        while true {
            var bestKey: String? = nil
            var best: PathState? = nil
            for key in order {
                if visited.contains(key) { continue }
                guard let d = dist[key] else { continue }
                var better = false
                if let b = best {
                    if stopsFirst {
                        better = d.stops < b.stops || (d.stops == b.stops && d.tr < b.tr)
                    } else {
                        better = d.tr < b.tr || (d.tr == b.tr && d.stops < b.stops)
                    }
                } else {
                    better = true
                }
                if better {
                    best = d
                    bestKey = key
                }
            }
            guard let curKey = bestKey, let cur = dist[curKey] else { break }
            visited.insert(curKey)
            if cur.name == toName {
                endKey = curKey
                break
            }
            for e in adj[cur.name] ?? [] {
                let ns = cur.stops + 1
                let nt = cur.tr + ((!cur.route.isEmpty && cur.route != e.routeId) ? 1 : 0)
                let nk = e.to + "|" + e.routeId
                let old = dist[nk]
                var better = false
                if let o = old {
                    if stopsFirst {
                        better = ns < o.stops || (ns == o.stops && nt < o.tr)
                    } else {
                        better = nt < o.tr || (nt == o.tr && ns < o.stops)
                    }
                } else {
                    better = true
                }
                if better {
                    if old == nil { order.append(nk) }
                    dist[nk] = PathState(name: e.to, route: e.routeId, stops: ns, tr: nt, prev: curKey, edge: e)
                }
            }
        }

        guard let ek = endKey else { return nil }

        var steps: [PlanStep] = []
        var cur = ek
        while cur != startKey {
            guard let d = dist[cur], let prev = d.prev, let edge = d.edge, let pd = dist[prev] else { break }
            steps.insert(PlanStep(from: pd.name, to: d.name, routeId: edge.routeId), at: 0)
            cur = prev
        }

        var raw: [RawLeg] = []
        for s in steps {
            if var last = raw.last, last.routeId == s.routeId {
                last.to = s.to
                last.stops += 1
                last.names.append(s.to)
                raw[raw.count - 1] = last
            } else {
                raw.append(RawLeg(routeId: s.routeId, from: s.from, to: s.to, stops: 1, names: [s.from, s.to]))
            }
        }

        var legs: [PlanLeg] = []
        for l in raw {
            guard let r = routeById[l.routeId] else { continue }
            var via = ""
            if l.names.count > 2 {
                via = l.names[1..<(l.names.count - 1)].joined(separator: " · ")
            }
            legs.append(PlanLeg(routeId: l.routeId, badge: r.badge, name: r.name, color: r.color, fg: r.fg, from: l.from, to: l.to, stops: l.stops, via: via))
        }

        return TripPlan(ok: true, msg: nil, legs: legs, totalStops: steps.count, transfers: max(0, legs.count - 1), from: fromName, to: toName, alt: nil)
    }

    private func planSig(_ p: TripPlan) -> String {
        p.legs.map { "\($0.routeId):\($0.from):\($0.to)" }.joined(separator: "|")
    }

    func planTrip(from fromName: String, to toName: String) -> TripPlan {
        if fromName.isEmpty || toName.isEmpty {
            return TripPlan(ok: false, msg: "请先选择起点和终点", from: fromName, to: toName)
        }
        if fromName == toName {
            return TripPlan(ok: false, msg: "起点和终点相同", from: fromName, to: toName)
        }
        if adj[fromName] == nil || adj[toName] == nil {
            return TripPlan(ok: false, msg: "所选站点暂未开通，无法规划", from: fromName, to: toName)
        }
        guard var main = solvePlan(from: fromName, to: toName, stopsFirst: false) else {
            return TripPlan(ok: false, msg: "两条线路暂不连通（可尝试换乘其他线路）", from: fromName, to: toName)
        }
        if let alt = solvePlan(from: fromName, to: toName, stopsFirst: true), planSig(alt) != planSig(main) {
            main.alt = AltPlan(legs: alt.legs, totalStops: alt.totalStops, transfers: alt.transfers, from: alt.from, to: alt.to)
        }
        return main
    }
}

// MARK: - 全市公交检索 / 附近站点（车来了离线库）

/// 一次实时到站查询的 (线路方向, 站点, 站序)
struct BusETAQuery: Hashable {
    let lineId: String
    let sid: String
    let order: Int
}

/// 某个站台上经过的线路方向
struct BusStopRef: Hashable {
    let lineId: String
    let dirIndex: Int
    let order: Int
}

/// 公交站台（按车来了 sId 聚合）
struct BusStopInfo: Identifiable {
    var id: String { sid }
    let sid: String
    let name: String
    let lat: Double
    let lon: Double
    let refs: [BusStopRef]
}

struct NearbyBusStop: Identifiable {
    var id: String { info.sid }
    let info: BusStopInfo
    let distance: Double

    var distanceText: String {
        distance < 1000 ? "\(Int(distance.rounded())) 米" : String(format: "%.1f 公里", distance / 1000)
    }
}

extension TransitData {
    private func ensureBusIndex() -> ([String: BusLine], [String: BusStopInfo], [BusStopInfo]) {
        if let byId = _busLinesById, let idx = _busStopIndex, let list = _busStopList {
            return (byId, idx, list)
        }
        var byId: [String: BusLine] = [:]
        var refsBySid: [String: [BusStopRef]] = [:]
        var nameBySid: [String: String] = [:]
        var coordBySid: [String: (lat: Double, lon: Double)] = [:]
        for line in busData.lines {
            if byId[line.id] == nil { byId[line.id] = line }
            for (di, dir) in line.dirs.enumerated() {
                let sids = dir.sids ?? []
                for i in 0..<dir.stops.count {
                    let sid = i < sids.count ? sids[i] : ""
                    if sid.isEmpty { continue }
                    let ref = BusStopRef(lineId: line.id, dirIndex: di, order: i + 1)
                    if refsBySid[sid] == nil { refsBySid[sid] = [ref] }
                    else if !refsBySid[sid]!.contains(ref) { refsBySid[sid]!.append(ref) }
                    if nameBySid[sid] == nil { nameBySid[sid] = dir.stops[i] }
                    if coordBySid[sid] == nil, let c = dir.coord(at: i) { coordBySid[sid] = c }
                }
            }
        }
        var idx: [String: BusStopInfo] = [:]
        var list: [BusStopInfo] = []
        for (sid, refs) in refsBySid {
            guard let nm = nameBySid[sid] else { continue }
            let c = coordBySid[sid] ?? (0, 0)
            let info = BusStopInfo(sid: sid, name: nm, lat: c.0, lon: c.1, refs: refs)
            idx[sid] = info
            if c.0 != 0 && c.1 != 0 { list.append(info) }
        }
        _busLinesById = byId
        _busStopIndex = idx
        _busStopList = list
        return (byId, idx, list)
    }

    func busLine(id: String) -> BusLine? {
        ensureBusIndex().0[id]
    }

    func busStop(sid: String) -> BusStopInfo? {
        ensureBusIndex().1[sid]
    }

    /// 按线路号 / 线路名 / 途经站名搜索公交线路
    func searchBusLines(_ raw: String) -> [BusLine] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = busData.lines
        if q.isEmpty { return all }
        var hit: [BusLine] = []
        var stopHitLines = Set<String>()
        for line in all {
            if line.id.lowercased().contains(q) || line.name.lowercased().contains(q) {
                hit.append(line)
                continue
            }
            var matched = false
            outer: for dir in line.dirs {
                for s in dir.stops where s.lowercased().contains(q) {
                    matched = true
                    break outer
                }
            }
            if matched { stopHitLines.insert(line.id) }
        }
        if !stopHitLines.isEmpty {
            // 站名命中的线路排在后面，保持原排序
            let headIds = Set(hit.map { $0.id })
            let tailLines = all.filter { stopHitLines.contains($0.id) && !headIds.contains($0.id) }
            hit.append(contentsOf: tailLines)
        }
        return hit
    }

    /// 距离 (lat, lon) 最近的公交站台（默认 2.5 km 内）
    func nearestBusStops(lat: Double, lon: Double, limit: Int = 16, maxDistance: Double = 2500) -> [NearbyBusStop] {
        let list = ensureBusIndex().2
        let center = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        var out: [NearbyBusStop] = []
        for s in list {
            let c = CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon)
            let meters = haversineKm(center, c) * 1000
            if meters <= maxDistance {
                out.append(NearbyBusStop(info: s, distance: meters))
            }
        }
        out.sort { $0.distance < $1.distance }
        return Array(out.prefix(limit))
    }
}