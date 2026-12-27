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

/// 单列实时列车追踪状态（灵动岛 / 锁屏常驻显示）
struct TrainTrackState: Codable, Hashable {
    /// 接口里的列车 id，如 02315_11
    var trainId: String
    /// 展示用车次号，如 02315
    var trainNo: String
    /// run（区间运行）/ atStation（站台停靠）/ lost（暂时定位不到）/ finished（行程已结束）
    var status: String
    /// 方向下标（0 或 1）
    var direction: Int
    /// 方向名，如「往 黄埔新港」「内环」
    var directionLabel: String
    var from: String
    var to: String
    var atStation: Bool
    var isExpress: Bool
    var isShortTurn: Bool
    /// 展示用终到信息（环线为「外环 / 内环」）
    var terminal: String
    /// 当前区间（或站台停靠）的起止时间，用于系统倒计时与进度条
    var segmentStart: Date
    var segmentEnd: Date
    var progress: Double
    var updatedAt: Date
    /// 最近一次成功更新的时间文本 HH:mm:ss
    var updatedText: String
    /// 异常/结束提示，如「实时连接中断 · 正在重试」「本趟列车已结束运营」
    var message: String
    /// "station" 表示追踪某班车到指定车站；nil / "line" 表示追踪线路上的当前运行列车
    var mode: String? = nil
    /// 到站追踪的目标车站名
    var targetStation: String? = nil

    var isStationMode: Bool { mode == "station" }

    var isActiveMotion: Bool { status == "run" || status == "atStation" }

    /// 灵动岛紧凑态 / 药丸对应的车站：
    /// 到站追踪 = 目标站；线路追踪 = 列车正在驶向（或正停靠）的车站
    var pillStationName: String {
        if isStationMode {
            if let t = targetStation, !t.isEmpty { return t }
            return from.isEmpty ? to : from
        }
        return atStation ? from : to
    }

    /// 到站追踪的目标车站（线路追踪为空）
    var stationTargetName: String {
        if isStationMode { return targetStation ?? (from.isEmpty ? to : from) }
        return ""
    }

    /// 预计到达时刻 HH:mm
    var arrivalClockText: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.calendar = Calendar(identifier: .gregorian)
        df.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone.current
        df.dateFormat = "HH:mm"
        return df.string(from: segmentEnd)
    }

    var headline: String {
        if isStationMode {
            switch status {
            case "arrived": return message.isEmpty ? "列车已到站" : message
            case "lost": return message.isEmpty ? "正在重新定位列车…" : message
            default: return "预计 \(arrivalClockText) 到站"
            }
        }
        if status == "lost" {
            return message.isEmpty ? "正在重新定位列车…" : message
        }
        if status == "finished" {
            return message.isEmpty ? "本趟列车已结束运营" : message
        }
        return atStation ? "停靠 \(from)" : "\(from) → \(to)"
    }

    var directionLine: String {
        var parts: [String] = []
        if !directionLabel.isEmpty { parts.append(directionLabel) }
        if !terminal.isEmpty && terminal != directionLabel { parts.append("终到 \(terminal)") }
        if isExpress { parts.append("快车") }
        if isShortTurn { parts.append("小交路") }
        return parts.joined(separator: " · ")
    }

    var statusText: String {
        switch status {
        case "lost": return "定位中"
        case "finished": return "已结束"
        case "arrived": return "已到站"
        default: return "实时追踪"
        }
    }

    var countdownTitle: String {
        if isStationMode { return "预计到站" }
        return atStation ? "距发车" : "到下一站"
    }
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

        /// 追踪单列实时列车模式（非空时灵动岛 / 锁屏显示列车实时位置）
        var tracking: TrainTrackState? = nil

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