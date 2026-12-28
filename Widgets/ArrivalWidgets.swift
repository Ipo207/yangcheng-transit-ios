import ActivityKit
import AppIntents
import WidgetKit
import SwiftUI

@main
struct ArrivalWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ArrivalLiveActivity()
        NextTrainWidget()
        StationBoardWidget()
        FirstLastWidget()
        UpcomingListWidget()
        StationOverviewWidget()
    }
}

/// 灵动岛 + 锁屏「下一班到站」倒计时，使用苹果官方 ActivityKit / WidgetKit
struct ArrivalLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ArrivalActivityAttributes.self) { context in
            Group {
                if let track = context.state.tracking {
                    LockScreenTrackView(context: context, track: track)
                } else if context.state.isDual {
                    LockScreenDualView(context: context)
                } else {
                    LockScreenArrivalView(context: context)
                }
            }
            .activityBackgroundTint(Color.black.opacity(0.45))
            .activitySystemActionForegroundColor(Color.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if let track = context.state.tracking {
                        TrackStationPill(attrs: context.attributes, track: track, height: 26)
                            .padding(.leading, 4)
                    } else {
                        AttributeStationPill(attrs: context.attributes, height: 26)
                            .padding(.leading, 4)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let track = context.state.tracking {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(TrackStatusStyle.dotColor(track.status))
                                .frame(width: 5, height: 5)
                            Text(track.statusText)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.78))
                                .lineLimit(1)
                        }
                        .padding(.trailing, 4)
                    } else if context.state.isDual {
                        Text(context.state.distanceText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.7))
                            .lineLimit(1)
                            .padding(.trailing, 4)
                    } else {
                        Text(context.attributes.directionLabel)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.7))
                            .lineLimit(1)
                            .padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    if let track = context.state.tracking {
                        Text(track.isStationMode ? "到 \(track.stationTargetName)站" : "\(track.pillStationName)站")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    } else if context.state.isDual {
                        Text("\(context.attributes.stationName)站")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    } else {
                        Text(context.attributes.stationName)
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let track = context.state.tracking {
                        TrackExpandedBottom(attrs: context.attributes, track: track)
                            .padding(.horizontal, 4)
                            .padding(.top, 2)
                    } else if context.state.isDual {
                        DualDirsView(state: context.state, showNote: false)
                            .padding(.horizontal, 4)
                            .padding(.top, 2)
                    } else {
                        VStack(spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(context.state.label)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.65))
                                Spacer()
                                CountdownText(state: context.state)
                                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                            }
                            Text(context.state.subText)
                                .font(.system(size: 11))
                                .foregroundStyle(Color.white.opacity(0.65))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 4)
                    }
                }
            } compactLeading: {
                if let track = context.state.tracking {
                    TrackStationPill(attrs: context.attributes, track: track, height: 22)
                } else {
                    AttributeStationPill(attrs: context.attributes, height: 22)
                }
            } compactTrailing: {
                if let track = context.state.tracking {
                    TrackCompactCountdown(track: track)
                } else if context.state.isDual {
                    DirCountdownText(dir: context.state.primaryDir, size: 12, minScale: 0.65)
                        .frame(maxWidth: 64)
                } else {
                    CountdownText(state: context.state)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: 62)
                }
            } minimal: {
                if let track = context.state.tracking {
                    LineBadgeView(
                        text: context.attributes.lineBadge,
                        colorHex: context.attributes.lineColorHex,
                        fgHex: context.attributes.lineFgHex,
                        size: 22
                    )
                } else {
                    AttributeStationPill(attrs: context.attributes, height: 22)
                }
            }
        }
    }
}

// MARK: - 最近地铁站 · 双方向锁屏卡片

struct LockScreenDualView: View {
    let context: ActivityViewContext<ArrivalActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AttributeStationPill(attrs: context.attributes, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(context.attributes.stationName)站 · 最近地铁站")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("\(context.attributes.lineName) · \(context.state.distanceText) · \(context.state.updatedText)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            DualDirsView(state: context.state, showNote: true)
        }
        .padding(14)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(hex: context.attributes.lineColorHex).opacity(0.42),
                        Color(hex: "#0a0f1f").opacity(0.94)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                LinearGradient(
                    colors: [Color.white.opacity(0.14), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
        )
    }
}

/// 两个方向的到达剩余时间（锁屏卡片与灵动岛展开态共用）
struct DualDirsView: View {
    let state: ArrivalActivityAttributes.ContentState
    var showNote: Bool = true

    var body: some View {
        VStack(spacing: 7) {
            row(state.dirA)
            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 0.6)
            row(state.dirB)
        }
    }

    private func row(_ d: DualDirState) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(d.label.isEmpty ? "—" : d.label)
                    .font(.system(size: showNote ? 13 : 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if showNote && !d.note.isEmpty {
                    Text(d.note)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.58))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            DirCountdownText(dir: d, size: showNote ? 22 : 18, minScale: 0.55)
        }
    }
}

/// 单个方向的到达剩余时间：运行中用系统 Text(timerInterval:) 逐秒倒计时
struct DirCountdownText: View {
    let dir: DualDirState
    var size: CGFloat = 18
    var minScale: CGFloat = 0.6

    var body: some View {
        Group {
            if dir.status == "run" && dir.waitSeconds > 5 {
                let end = max(dir.targetDate, Date().addingTimeInterval(1))
                Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
            } else if dir.status == "run" {
                Text("即将到站")
            } else if dir.status == "before" {
                let end = max(dir.targetDate, Date().addingTimeInterval(1))
                Text(timerInterval: Date()...end, countsDown: true, showsHours: true)
            } else if dir.status == "loading" {
                Text("获取中")
            } else if dir.status == "closed" {
                Text("已收车")
            } else {
                Text("暂无实时")
            }
        }
        .font(.system(size: size, weight: .heavy, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(minScale)
    }
}

// MARK: - 锁屏卡片

struct LockScreenArrivalView: View {
    let context: ActivityViewContext<ArrivalActivityAttributes>

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AttributeStationPill(attrs: context.attributes, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(context.attributes.lineName) · \(context.attributes.stationName)")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(context.attributes.directionLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .lineLimit(1)
                if !context.state.subText.isEmpty {
                    Text(context.state.subText)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(context.state.label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.65))
                CountdownText(state: context.state)
                    .font(.system(size: 25, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .padding(14)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(hex: context.attributes.lineColorHex).opacity(0.42),
                        Color(hex: "#0a0f1f").opacity(0.94)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                LinearGradient(
                    colors: [Color.white.opacity(0.14), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
        )
    }
}

// MARK: - 列车追踪 · 锁屏卡片

struct LockScreenTrackView: View {
    let context: ActivityViewContext<ArrivalActivityAttributes>
    let track: TrainTrackState

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                TrackStationPill(attrs: context.attributes, track: track, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(context.attributes.lineName) · \(track.isStationMode ? "到 \(track.stationTargetName)站" : "\(track.pillStationName)站")")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Circle()
                        .fill(TrackStatusStyle.dotColor(track.status))
                        .frame(width: 6, height: 6)
                    Text(track.statusText)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.14)))
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(track.headline)
                    .font(.system(size: 21, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    if track.isActiveMotion && track.status != "arrived" {
                        Text(track.countdownTitle)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
                    TrackCountdownText(track: track, size: 25)
                }
            }

            if track.isActiveMotion && !track.isStationMode {
                ProgressView(timerInterval: trackProgressRange(track), countsDown: false)
                    .progressViewStyle(.linear)
                    .tint(Color(hex: context.attributes.lineColorHex))
            }

            HStack(spacing: 6) {
                Text(footerText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Button(intent: StopTrainTrackingIntent()) {
                    HStack(spacing: 3) {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("停止追踪")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(Color.white.opacity(0.92))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(hex: context.attributes.lineColorHex).opacity(0.42),
                        Color(hex: "#0a0f1f").opacity(0.94)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                LinearGradient(
                    colors: [Color.white.opacity(0.14), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
        )
    }

    private var subtitle: String {
        var parts: [String] = []
        if !track.directionLabel.isEmpty { parts.append(track.directionLabel) }
        if !track.terminal.isEmpty && track.terminal != track.directionLabel { parts.append("终到 \(track.terminal)") }
        if track.isExpress { parts.append("快车") }
        if track.isShortTurn { parts.append("小交路") }
        parts.append("更新 \(track.updatedText)")
        return parts.joined(separator: " · ")
    }

    private var footerText: String {
        if track.isStationMode {
            if track.status == "arrived" { return "列车已到达 \(track.stationTargetName)站 · 实际以站台为准" }
            if !track.message.isEmpty { return "\(track.message) · 更新于 \(track.updatedText)" }
            return "实时到站每 12 秒刷新 · 实际以站台为准"
        }
        if track.status == "lost" || track.status == "finished" {
            return "上次位置 \(track.from) → \(track.to)"
        }
        if !track.message.isEmpty { return track.message }
        return "实时位置每 12 秒刷新 · 实际以站台为准"
    }
}

// MARK: - 列车追踪 · 灵动岛展开态底部

struct TrackExpandedBottom: View {
    let attrs: ArrivalActivityAttributes
    let track: TrainTrackState

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.headline)
                        .font(.system(size: 15.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    if track.isActiveMotion && track.status != "arrived" {
                        Text(track.countdownTitle)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.6))
                    }
                    TrackCountdownText(track: track, size: 21)
                }
            }
            if track.isActiveMotion && !track.isStationMode {
                ProgressView(timerInterval: trackProgressRange(track), countsDown: false)
                    .progressViewStyle(.linear)
                    .tint(Color(hex: attrs.lineColorHex))
            }
            HStack(spacing: 4) {
                Text(footerText)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Button(intent: StopTrainTrackingIntent()) {
                    HStack(spacing: 2) {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text("停止")
                            .font(.system(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if !track.directionLabel.isEmpty { parts.append(track.directionLabel) }
        if !track.terminal.isEmpty && track.terminal != track.directionLabel { parts.append("终到 \(track.terminal)") }
        if track.isExpress { parts.append("快车") }
        if track.isShortTurn { parts.append("小交路") }
        return parts.joined(separator: " · ")
    }

    private var footerText: String {
        if track.isStationMode {
            if track.status == "arrived" { return "已到达 \(track.stationTargetName)站 · 实际以站台为准" }
            if !track.message.isEmpty { return "\(track.message) · 更新于 \(track.updatedText)" }
            return "更新于 \(track.updatedText) · 每 12 秒刷新"
        }
        if track.status == "lost" || track.status == "finished" {
            return "上次位置 \(track.from) → \(track.to)"
        }
        if !track.message.isEmpty { return track.message }
        return "更新于 \(track.updatedText) · 每 12 秒刷新"
    }
}

// MARK: - 列车追踪 · 倒计时与状态

struct TrackCountdownText: View {
    let track: TrainTrackState
    var size: CGFloat = 18

    var body: some View {
        Group {
            if track.status == "arrived" {
                Text("已到站")
            } else if track.status == "lost" {
                Text("定位中")
            } else if track.status == "finished" {
                Text("已结束")
            } else if track.segmentEnd.timeIntervalSinceNow > 0.5 {
                let end = max(track.segmentEnd, Date().addingTimeInterval(1))
                Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
            } else {
                Text(track.isStationMode ? "即将到站" : (track.atStation ? "即将发车" : "即将到站"))
            }
        }
        .font(.system(size: size, weight: .heavy, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.55)
    }
}

struct TrackCompactCountdown: View {
    let track: TrainTrackState

    var body: some View {
        TrackCountdownText(track: track, size: 13)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: 68, alignment: .trailing)
    }
}

enum TrackStatusStyle {
    static func dotColor(_ status: String) -> Color {
        switch status {
        case "lost": return Color(hex: "#ff9f0a")
        case "finished": return Color.white.opacity(0.55)
        default: return Color(hex: "#34c759")
        }
    }
}

func trackProgressRange(_ track: TrainTrackState) -> ClosedRange<Date> {
    let start = min(track.segmentStart, track.segmentEnd)
    let end = max(track.segmentEnd, start.addingTimeInterval(1))
    return start...end
}

// MARK: - 倒计时文本（系统 timerInterval 自动跳动，无需持续刷新）

struct CountdownText: View {
    let state: ArrivalActivityAttributes.ContentState

    var body: some View {
        if state.status == "run" && state.waitSeconds > 5 {
            let end = max(state.targetDate, Date().addingTimeInterval(1))
            Text(timerInterval: Date()...end, countsDown: true)
        } else if state.status == "run" {
            Text("即将到站")
        } else if state.status == "before" {
            Text(shortWait(state.waitSeconds))
        } else if state.status == "loading" {
            Text("获取中")
        } else if state.status == "closed" {
            Text("已收车")
        } else {
            Text("暂无实时")
        }
    }

    private func shortWait(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded()))
        if s >= 3600 { return "\(s / 3600)小时\((s % 3600) / 60)分" }
        if s >= 60 { return "\(s / 60)分\(s % 60)秒" }
        return "\(s)秒"
    }
}

// MARK: - 小组件内的线路徽标

struct LineBadgeView: View {
    let text: String
    let colorHex: String
    let fgHex: String
    var size: CGFloat = 32

    var body: some View {
        let count = text.count
        let ratio: CGFloat = count >= 3 ? 0.36 : (count == 2 ? 0.46 : 0.56)
        Text(text)
            .font(.system(size: size * ratio, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: fgHex))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .fill(Color(hex: colorHex))
            )
    }
}

// MARK: - 小组件 / 灵动岛内的广州地铁「药丸」车站编号（线路号｜官方站号，白底 + 线路色描边与竖线 + 深色文字）

struct AttributeStationPill: View {
    let attrs: ArrivalActivityAttributes
    var height: CGFloat = 24

    var body: some View {
        let code = TransitData.shared.stationCode(routeId: attrs.lineId, station: attrs.stationName)
        WidgetStationPill(badge: attrs.lineBadge, code: code, colorHex: attrs.lineColorHex, fgHex: attrs.lineFgHex, height: height)
    }
}

/// 追踪灵动岛 / 锁屏左侧：列车将到达（或正停靠）车站的广州地铁「药丸」编号
struct TrackStationPill: View {
    let attrs: ArrivalActivityAttributes
    let track: TrainTrackState
    var height: CGFloat = 22

    var body: some View {
        let code = TransitData.shared.stationCode(routeId: attrs.lineId, station: track.pillStationName)
        WidgetStationPill(badge: attrs.lineBadge, code: code, colorHex: attrs.lineColorHex, fgHex: attrs.lineFgHex, height: height)
    }
}

struct WidgetStationPill: View {
    let badge: String
    let code: String
    var colorHex: String = "#e89e47"
    var fgHex: String = "#111111"
    var height: CGFloat = 24

    private var ink: Color { Color(hex: "#1A1A1A") }
    private var tint: Color { Color(hex: colorHex) }

    private var badgeFont: CGFloat {
        let c = badge.count
        return height * (c >= 3 ? 0.38 : (c == 2 ? 0.44 : 0.52))
    }

    private var codeFont: CGFloat {
        code.count >= 4 ? height * 0.37 : height * 0.48
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(badge)
                .font(.system(size: badgeFont, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.leading, height * (code.isEmpty ? 0.32 : 0.26))
                .padding(.trailing, height * (code.isEmpty ? 0.32 : 0.12))
            if !code.isEmpty {
                Rectangle()
                    .fill(tint)
                    .frame(width: max(1.5, height * 0.075), height: height * 0.62)
                Text(code)
                    .font(.system(size: codeFont, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.leading, height * 0.16)
                    .padding(.trailing, height * (code.count >= 4 ? 0.22 : 0.28))
            }
        }
        .foregroundStyle(ink)
        .frame(height: height)
        .fixedSize(horizontal: true, vertical: false)
        .background(Capsule().fill(Color.white))
        .overlay(Capsule().strokeBorder(tint, lineWidth: max(1.8, height * 0.095)))
    }
}