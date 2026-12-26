import Foundation
import SwiftUI

/// 离线数据仓库：地铁线网 / 时刻表 / 公交 / 换乘规划（与网页版、手环版逻辑一致）
final class TransitData {
    static let shared = TransitData()

    let metro: MetroData
    let timetable: TimetableData
    let busData: BusData
    /// 各站出入口：[站名: [出口]]
    let exits: [String: [StationExit]]
    /// 出入口数据更新日期
    let exitsUpdated: String
    let exitsStationCount: Int
    let exitsTotal: Int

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

    private init() {
        metro = Self.load("metro")
        timetable = Self.load("timetable")
        busData = Self.load("bus")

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
                    // 12 号线中段开通前，东西段不连通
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
            return TripPlan(ok: false, msg: "两条线路暂不连通（未开通的预留段启用后可达）", from: fromName, to: toName)
        }
        if let alt = solvePlan(from: fromName, to: toName, stopsFirst: true), planSig(alt) != planSig(main) {
            main.alt = AltPlan(legs: alt.legs, totalStops: alt.totalStops, transfers: alt.transfers, from: alt.from, to: alt.to)
        }
        return main
    }
}