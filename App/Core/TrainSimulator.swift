import Foundation
import CoreLocation

/// 一列正在运行的列车（按离线时刻表推算的位置）
struct SimTrain: Identifiable {
    let id: String
    let routeId: String
    let dir: Int
    let lat: Double
    let lon: Double
    let fromName: String
    let toName: String
    /// 沿线进度（站点序号 + 区间内比例）
    let progress: Double
    /// 往 XXX
    let toward: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

/// 单个方向的列车运行状态
struct TrainDirStatus: Identifiable {
    var id: Int { dir }
    let dir: Int
    /// 往 文冲
    let label: String
    /// 在线列车数
    let count: Int
    /// 最远一列所在区间（如「杨箕 → 五羊邨」）
    let nearestSeg: String
}

/// 列车运行状态推算（不是实时列车位置，而是按首末班 / 行车间隔 / 站间时长推算的实时运行区间，
/// 用于在地图上展示列车当前大致位置与各方向在线列车数）
enum TrainSimulator {
    /// 当前运营的连续区段（12 号线中段未开通时拆成东西两段）
    static func openSegments(_ r: MetroRoute, now: Date) -> [(s: Int, e: Int)] {
        let d = TransitData.shared
        if r.ring == true { return [(0, r.stations.count - 1)] }
        var segs: [(Int, Int)] = []
        var start: Int? = nil
        for i in 0..<r.stations.count {
            let open = d.isOpen(r.stations[i], now: now)
            if open {
                if start == nil { start = i }
            } else if let s = start {
                if i - 1 >= s + 1 { segs.append((s, i - 1)) }
                start = nil
            }
        }
        if let s = start {
            let e = r.stations.count - 1
            if e >= s + 1 { segs.append((s, e)) }
        }
        return segs
    }

    /// 当前正在运行的所有列车位置（coord 返回站点的地图显示坐标）
    static func trains(routeId: String, now: Date = Date(), coord: (String) -> CLLocationCoordinate2D?) -> [SimTrain] {
        let d = TransitData.shared
        guard let r = d.routeById[routeId], let tt = d.timetable.lines[routeId] else { return [] }
        let clk = ScheduleEngine.serviceClock(now)
        let nowSec = clk.sec
        let unitSec = max(45.0, (tt.unit ?? 2.0) * 60)
        let segs = openSegments(r, now: now)
        var out: [SimTrain] = []
        for (si, seg) in segs.enumerated() {
            let segCount = seg.e - seg.s + 1
            if segCount < 2 { continue }
            for dir in 0..<2 {
                let dirObj = dir == 0 ? tt.d0 : tt.d1
                let firstAt = ScheduleEngine.parseHM(dirObj.first)
                let lastAt = ScheduleEngine.parseHM(dirObj.last)
                let hw = ScheduleEngine.pickHw(dirObj, weekday: clk.weekday)
                let seq: [Int] = dir == 0 ? Array(seg.s...seg.e) : Array((seg.s...seg.e).reversed())
                let targetName = r.stations[dir == 0 ? seg.e : seg.s].name
                let toward = "往 " + targetName
                var depart = firstAt
                var k = 0
                while depart <= lastAt + 20 && k < 600 {
                    let elapsed = nowSec - depart
                    if elapsed >= 0 && elapsed < Double(segCount - 1) * unitSec {
                        let pos = elapsed / unitSec
                        let i = min(segCount - 2, max(0, Int(pos)))
                        let frac = min(1, max(0, pos - Double(i)))
                        let na = r.stations[seq[i]].name
                        let nb = r.stations[seq[i + 1]].name
                        if let a = coord(na), let b = coord(nb) {
                            let lat = a.latitude + (b.latitude - a.latitude) * frac
                            let lon = a.longitude + (b.longitude - a.longitude) * frac
                            out.append(SimTrain(
                                id: "\(routeId)-\(si)-\(dir)-\(k)",
                                routeId: routeId,
                                dir: dir,
                                lat: lat,
                                lon: lon,
                                fromName: na,
                                toName: nb,
                                progress: Double(i) + frac,
                                toward: toward
                            ))
                        }
                    }
                    let iv = max(20.0, (ScheduleEngine.intervalAt(hw, depart / 60.0) * 60.0).rounded())
                    depart += iv
                    k += 1
                }
            }
        }
        return out
    }

    /// 某线路当前在线列车数（不需要坐标，用于全市地图统计）
    static func onlineCount(routeId: String, now: Date = Date()) -> Int {
        let d = TransitData.shared
        guard let r = d.routeById[routeId], let tt = d.timetable.lines[routeId] else { return 0 }
        let clk = ScheduleEngine.serviceClock(now)
        let nowSec = clk.sec
        let unitSec = max(45.0, (tt.unit ?? 2.0) * 60)
        var total = 0
        for seg in openSegments(r, now: now) {
            let segCount = seg.e - seg.s + 1
            if segCount < 2 { continue }
            for dir in 0..<2 {
                let dirObj = dir == 0 ? tt.d0 : tt.d1
                let firstAt = ScheduleEngine.parseHM(dirObj.first)
                let lastAt = ScheduleEngine.parseHM(dirObj.last)
                let hw = ScheduleEngine.pickHw(dirObj, weekday: clk.weekday)
                var depart = firstAt
                var k = 0
                while depart <= lastAt + 20 && k < 600 {
                    let elapsed = nowSec - depart
                    if elapsed >= 0 && elapsed < Double(segCount - 1) * unitSec { total += 1 }
                    let iv = max(20.0, (ScheduleEngine.intervalAt(hw, depart / 60.0) * 60.0).rounded())
                    depart += iv
                    k += 1
                }
            }
        }
        return total
    }

    /// 两个方向的运行状态摘要（方向名、在线列车数、最远列车所在区间）
    static func status(routeId: String, trains: [SimTrain], now: Date = Date()) -> [TrainDirStatus] {
        guard let r = TransitData.shared.routeById[routeId] else { return [] }
        let firstIdx = openSegments(r, now: now).first?.s ?? 0
        let meta = ScheduleEngine.dirInfo(routeId, firstIdx, now: now)
        var out: [TrainDirStatus] = []
        for dir in 0..<2 {
            let label: String
            if r.ring == true {
                label = dir == 0 ? "内环" : "外环"
            } else {
                let name = meta?.labels[dir] ?? ""
                label = name.isEmpty ? (dir == 0 ? "往 " + r.to : "往 " + r.from) : name
            }
            let list = trains.filter { $0.dir == dir }
            let lead = list.max { $0.progress < $1.progress }
            let seg = lead.map { "\($0.fromName) → \($0.toName)" } ?? "当前无运行中列车"
            out.append(TrainDirStatus(dir: dir, label: label, count: list.count, nearestSeg: seg))
        }
        return out
    }
}