import Foundation
import SwiftUI

// MARK: - 出发规划：预约几点出门，显示那一刻（及之后）到站的列车
// 数据来自离线时刻表（首末班 + 全天行车间隔 + 站间运行时间），与站台实际到站可能有 1–2 分钟误差

struct DeparturePlan: Codable, Equatable {
    var routeId: String
    var station: String
    var dir: Int
    var hour: Int
    var minute: Int
}

struct DepartureEvaluation {
    let plan: DeparturePlan
    /// 预约的出门时刻（今天或明天）
    let departDate: Date
    /// 今天这个时刻已经过了，顺延到明天
    let isTomorrow: Bool
    let route: MetroRoute
    let stationCode: String
    let dirLabel: String
    let info: ArrInfo
    /// 出门后第一班到站的时刻（HH:mm）；已收车时为空
    let arrivalText: String
    /// 出门后要等几分钟（向上取整）；首班未发车 / 已收车时同样有效
    let waitMinutes: Int
    /// 到出门还有多少秒（可能为负：已到出门时刻）
    let untilDepart: Double
    /// 后两班到站时刻（HH:mm）
    let laterClocks: [String]
}

@MainActor
final class DeparturePlanStore: ObservableObject {
    static let shared = DeparturePlanStore()
    static let defaultsKey = "ycwx_departure_plan_v1"

    /// 当前预约（首页卡片实时读取；修改后立即写入 UserDefaults）
    @Published var plan: DeparturePlan? {
        didSet { persist() }
    }

    private init() {
        load()
    }

    var timeText: String {
        guard let p = plan else { return "" }
        return String(format: "%02d:%02d", p.hour, p.minute)
    }

    /// 根据当前时间算下一次「HH:mm」：今天还没到（或刚过 1 分钟内）就是今天，否则顺延到明天
    static func nextDepartDate(hour: Int, minute: Int, now: Date) -> (date: Date, tomorrow: Bool) {
        let cal = Calendar.current
        var c = cal.dateComponents([.year, .month, .day], from: now)
        c.hour = hour
        c.minute = minute
        c.second = 0
        let base = cal.date(from: c) ?? now
        if base.timeIntervalSince(now) > -60 {
            return (base, false)
        }
        let next = cal.date(byAdding: .day, value: 1, to: base) ?? base.addingTimeInterval(86400)
        return (next, true)
    }

    /// 评估一条预约：到了预约的出门时刻，最近一班列车几点到站、要等多久、后两班是几点
    static func evaluate(_ plan: DeparturePlan, now: Date = Date()) -> DepartureEvaluation? {
        let d = TransitData.shared
        guard let route = d.routeById[plan.routeId] else { return nil }
        let rows = d.routeRows(plan.routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == plan.station && $0.open }) else { return nil }
        let meta = ScheduleEngine.dirInfo(plan.routeId, idx, now: now)
        let labels = meta?.labels ?? ["—", "—"]
        let dir = min(max(plan.dir, 0), max(0, labels.count - 1))
        let nd = nextDepartDate(hour: plan.hour, minute: plan.minute, now: now)
        let info = ScheduleEngine.arrInfo(plan.routeId, idx, dir, nd.date)

        var arrivalText = ""
        var waitMinutes = 0
        var laterClocks: [String] = []
        if info.status == "run" {
            let arr = nd.date.addingTimeInterval(max(0, info.waitSec))
            arrivalText = clock(arr)
            waitMinutes = Int(ceil(max(0, info.waitSec) / 60.0))
            // info.clockTimes 是「预约时刻起最近三班」的到站时刻，第 0 班就是预约后第一班
            laterClocks = Array(info.clockTimes.dropFirst().prefix(2))
        } else if info.status == "before" {
            arrivalText = info.firstText
            waitMinutes = Int(ceil(max(0, info.waitSec) / 60.0))
        }

        return DepartureEvaluation(
            plan: plan,
            departDate: nd.date,
            isTomorrow: nd.tomorrow,
            route: route,
            stationCode: d.stationCode(routeId: plan.routeId, station: plan.station),
            dirLabel: labels[dir],
            info: info,
            arrivalText: arrivalText,
            waitMinutes: waitMinutes,
            untilDepart: nd.date.timeIntervalSince(now),
            laterClocks: laterClocks
        )
    }

    /// 默认预约站点：优先首页定位到的最近地铁站 → 第一个收藏站点 → 5 号线淘金
    static func defaultTarget(now: Date = Date()) -> (routeId: String, station: String) {
        if let st = LaunchStationCoordinator.shared.nearestStation,
           let pr = LaunchStationCoordinator.primaryRoute(for: st) {
            return (pr.routeId, st)
        }
        if let f = FavoritesStore.shared.favs.first(where: { $0.type == "station" && !$0.routeId.isEmpty }) {
            return (f.routeId, f.name)
        }
        return ("5", "淘金")
    }

    private static let clockFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "HH:mm"
        return df
    }()

    static func clock(_ date: Date) -> String {
        clockFormatter.string(from: date)
    }

    // MARK: 持久化

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
              let p = try? JSONDecoder().decode(DeparturePlan.self, from: data) else { return }
        plan = p
    }

    private func persist() {
        if let p = plan, let data = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
        }
    }
}