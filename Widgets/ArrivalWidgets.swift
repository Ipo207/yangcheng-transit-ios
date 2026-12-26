import ActivityKit
import WidgetKit
import SwiftUI

@main
struct ArrivalWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ArrivalLiveActivity()
        NextTrainWidget()
    }
}

/// 灵动岛 + 锁屏「下一班到站」倒计时，使用苹果官方 ActivityKit / WidgetKit
struct ArrivalLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ArrivalActivityAttributes.self) { context in
            Group {
                if context.state.isDual {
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
                    AttributeStationPill(attrs: context.attributes, height: 26)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.isDual {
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
                    if context.state.isDual {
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
                    if context.state.isDual {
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
                AttributeStationPill(attrs: context.attributes, height: 22)
            } compactTrailing: {
                if context.state.isDual {
                    DirCountdownText(dir: context.state.primaryDir, size: 12, minScale: 0.65)
                        .frame(maxWidth: 64)
                } else {
                    CountdownText(state: context.state)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: 62)
                }
            } minimal: {
                AttributeStationPill(attrs: context.attributes, height: 22)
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