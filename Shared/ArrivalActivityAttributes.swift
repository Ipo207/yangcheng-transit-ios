import ActivityKit
import Foundation

/// 灵动岛 / 锁屏实时活动（ActivityKit 官方框架）的数据结构，主 App 与 Widget 扩展共用
struct ArrivalActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// run / before / closed
        var status: String
        var waitSeconds: Double
        var targetDate: Date
        var label: String
        var subText: String
        var nextTimes: [String]
    }

    var lineId: String
    var lineName: String
    var lineBadge: String
    var lineColorHex: String
    var lineFgHex: String
    var stationName: String
    var directionLabel: String
}