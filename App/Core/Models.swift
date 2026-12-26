import Foundation

// MARK: - 地铁数据模型（来自 metro.json）

struct MetroData: Decodable {
    let updated: String
    let lines: [MetroLine]
    let routes: [MetroRoute]
}

struct MetroLine: Decodable, Identifiable {
    let id: String
    let name: String
    let badge: String
    let color: String
    let fg: String
    let routes: [String]
}

struct Station: Decodable {
    let name: String
    /// 广州地铁官方车站编号（如 "08"、"23"；3 号线东延段为 "01-4" 这类带后缀编号）
    let code: String?
    let open: String?
    let closed: Bool?
    let note: String?
}

struct MetroRoute: Decodable, Identifiable {
    let id: String
    let line: String
    let name: String
    let badge: String
    let color: String
    let fg: String
    let from: String
    let to: String
    let stations: [Station]
    let ring: Bool?
    let note: String?
    let breakFlag: Bool?

    enum CodingKeys: String, CodingKey {
        case id, line, name, badge, color, fg, from, to, stations, ring, note
        case breakFlag = "break"
    }
}

// MARK: - 时刻表模型（来自 timetable.json）

struct TimetableData: Decodable {
    let updated: String
    let lines: [String: LineTT]
}

struct LineTT: Decodable {
    let unit: Double?
    let approx: Bool?
    let ring: Bool?
    let d0: DirTT
    let d1: DirTT
}

struct DirTT: Decodable {
    let first: String
    let last: String
    let hw: [[Double]]
    let hwWk: [[Double]]?
    let hwWe: [[Double]]?
}

// MARK: - 公交模型（来自 bus.json）

struct BusData: Decodable {
    let updated: String
    let source: String?
    let lines: [BusLine]
}

struct BusLine: Decodable, Identifiable {
    let id: String
    let name: String
    let dirs: [BusDir]
}

struct BusDir: Decodable {
    /// 车来了线路方向 id（如 020-00380-0），实时到站查询用
    let lineId: String?
    let from: String
    let to: String
    let first: String
    let last: String
    let price: String?
    let stops: [String]
    /// 与 stops 一一对应的站点 id（车来了 sId）
    let sids: [String]?
    /// 与 stops 一一对应的 [纬度, 经度]（WGS-84），缺失为 null
    let coords: [[Double]?]?
    let loop: Bool?

    /// 第 i 站的坐标（WGS-84）
    func coord(at i: Int) -> (lat: Double, lon: Double)? {
        guard let coords = coords, i >= 0, i < coords.count, let c = coords[i], c.count >= 2, c[0] != 0, c[1] != 0 else { return nil }
        return (c[0], c[1])
    }
}

// MARK: - 轻量展示模型

struct LineRef: Identifiable, Hashable {
    let id: String
    let badge: String
    let color: String
    let fg: String
}

struct RouteRow: Identifiable {
    var id: Int { index }
    let index: Int
    let name: String
    let open: Bool
    let tag: String
    /// "soon" / "off" / ""
    let tagType: String
    let transfers: [LineRef]
}

struct OpenInfo {
    let date: String
    let label: String
    let open: Bool
    let days: Int
}

struct HomeStats {
    let lines: Int
    let routes: Int
    let stations: Int
    let updated: String
}

struct StationLine: Identifiable, Hashable {
    let id: String
    let badge: String
    let color: String
    let fg: String
    let routeId: String
}

struct StationEntry: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let lines: [StationLine]
}

/// 单个出入口：e 为出口编号（如 "A"、"D1"、"市政通道五"），a 为周边道路 / 地标 / 设施
struct StationExit: Decodable, Hashable {
    let e: String
    let a: [String]
}

/// 离线出入口数据（App/Resources/exits.json）
struct ExitsData: Decodable {
    let updated: String?
    let stations: [String: [StationExit]]
}

/// 离线站点与出口坐标（App/Resources/coords.json）：
/// 站点为高德地图公开地铁数据（GCJ-02，与 Apple 地图中国大陆底图同源），出口为 OpenStreetMap（WGS-84）
struct CoordsData: Decodable {
    let updated: String?
    let source: String?
    /// 站名 -> [纬度, 经度]
    let stations: [String: [Double]]
    /// 站名 -> [出口编号: [纬度, 经度]]
    let exits: [String: [String: [Double]]]
}

/// 快慢车信息（App/Resources/express.json）：有快车的线路里，快车停靠哪些站
struct ExpressRouteInfo: Decodable {
    let label: String?
    let localLabel: String?
    let stops: [String]
    let note: String?
}

struct ExpressData: Decodable {
    let updated: String?
    let routes: [String: ExpressRouteInfo]
}

struct PlanLeg: Identifiable, Hashable {
    var id: String { routeId + "|" + from + "|" + to }
    let routeId: String
    let badge: String
    let name: String
    let color: String
    let fg: String
    let from: String
    let to: String
    let stops: Int
    let via: String
}

struct TripPlan {
    var ok: Bool
    var msg: String? = nil
    var legs: [PlanLeg] = []
    var totalStops: Int = 0
    var transfers: Int = 0
    var from: String = ""
    var to: String = ""
    var alt: AltPlan? = nil

    var estimateMinutes: Int {
        planEstimateMinutes(legs, transfers)
    }
}

/// 备选方案（少站数），与 TripPlan 分开定义以避免值类型递归
struct AltPlan {
    let legs: [PlanLeg]
    let totalStops: Int
    let transfers: Int
    let from: String
    let to: String

    var estimateMinutes: Int {
        planEstimateMinutes(legs, transfers)
    }
}

func planEstimateMinutes(_ legs: [PlanLeg], _ transfers: Int) -> Int {
    var total = 0.0
    for l in legs { total += Double(l.stops) * ScheduleEngine.lineUnit(l.routeId) }
    total += Double(transfers) * 4
    return max(1, Int(total.rounded()))
}