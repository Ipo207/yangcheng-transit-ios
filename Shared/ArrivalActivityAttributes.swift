import ActivityKit
import Foundation

/// 单个方向的到站状态（最近地铁站双方向灵动岛用）
struct DualDirState: Codable, Hashable {
    /// 方向名，如「往 黄埔新港」「内环」
    var label: String
    /// run / before / closed
    var status: String
    var waitSeconds: Double
    var targetDate: Date
    /// 辅助说明：首班 06:15 / 近两班 13:24 / 末班 13:55
    var note: String
}

/// 灵动岛 / 锁屏实时活动（ActivityKit 官方框架）的数据结构，主 App 与 Widget 扩展共用
struct ArrivalActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// 单方向模式（站点详情页手动开启）
        /// run / before / closed
        var status: String
        var waitSeconds: Double
        var targetDate: Date
        var label: String
        var subText: String
        var nextTimes: [String]

        /// 双方向模式（App 启动定位 → 最近地铁站，两个方向同时显示）
        var isDual: Bool
        var dirA: DualDirState
        var dirB: DualDirState
        var updatedText: String
        var distanceText: String

        /// 两个方向里最快的那个（用于灵动岛紧凑态）
        var primaryDir: DualDirState {
            let list = [dirA, dirB].filter { $0.status == "run" || $0.status == "before" }
            if list.isEmpty { return dirA }
            return list.min { $0.waitSeconds < $1.waitSeconds } ?? dirA
        }
    }

    var lineId: String
    var lineName: String
    var lineBadge: String
    var lineColorHex: String
    var lineFgHex: String
    var stationName: String
    var directionLabel: String
}