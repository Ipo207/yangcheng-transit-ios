import Foundation
import WidgetKit

/// 主屏小组件联网实时数据辅助：来源标记、时间线切换点与刷新策略
enum WidgetRealtimeHelper {
    /// 数据来源角标：实时 + 更新时间 / 时刻表兜底
    static func sourceText(info: ArrInfo, live: StationLive?) -> String {
        if info.isTimetable { return "时刻表" }
        if let live = live {
            return "实时 " + MetroTime.hm(live.fetchedAt)
        }
        return "实时"
    }

    /// 两方向 / 多方向合并后的来源角标
    static func sourceText(infos: [ArrInfo], live: StationLive?) -> String {
        let liveCount = infos.filter { !$0.isTimetable }.count
        if liveCount == 0 { return "时刻表" }
        if liveCount < infos.count { return "部分实时" }
        if let live = live {
            return "实时 " + MetroTime.hm(live.fetchedAt)
        }
        return "实时"
    }

    /// 在每班车到站后切到下一条时间线条目，避免 WidgetKit 刷新受限时倒计时停在 00:00。
    /// 实时数据在到站后 25 秒内仍会把该班车判为「即将到站」，所以切换点放在到站后第 26 秒，确保能选到下一班。
    static func transitionDates(live: StationLive?, now: Date, limit: Int = 5) -> [Date] {
        guard let live = live, live.error == nil, live.supported else { return [now] }
        var dates: [Date] = [now]
        let future = live.arrivals.filter { $0 > now.addingTimeInterval(4) }.sorted().prefix(limit)
        for d in future {
            let t = d.addingTimeInterval(26)
            if t.timeIntervalSince(now) > 2 { dates.append(t) }
        }
        return dates
    }

    /// 两个方向合并后的切换时间点（按时间升序去重）
    static func transitionDates(live0: StationLive?, live1: StationLive?, now: Date, limitPerDir: Int = 4) -> [Date] {
        var dates: [Date] = [now]
        for live in [live0, live1] {
            guard let live = live, live.error == nil, live.supported else { continue }
            let future = live.arrivals.filter { $0 > now.addingTimeInterval(4) }.sorted().prefix(limitPerDir)
            for d in future {
                let t = d.addingTimeInterval(26)
                if t.timeIntervalSince(now) > 2 { dates.append(t) }
            }
        }
        let sorted = Array(Set(dates.map { $0.timeIntervalSince1970 })).sorted()
        return sorted.map { Date(timeIntervalSince1970: $0) }
    }

    static func reloadPolicy(now: Date, hasLive: Bool) -> TimelineReloadPolicy {
        .after(now.addingTimeInterval(hasLive ? 120 : 300))
    }
}