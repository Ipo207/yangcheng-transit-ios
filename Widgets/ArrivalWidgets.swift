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
            LockScreenArrivalView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.45))
                .activitySystemActionForegroundColor(Color.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LineBadgeView(
                        text: context.attributes.lineBadge,
                        colorHex: context.attributes.lineColorHex,
                        fgHex: context.attributes.lineFgHex,
                        size: 26
                    )
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.directionLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.7))
                        .lineLimit(1)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.stationName)
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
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
            } compactLeading: {
                LineBadgeView(
                    text: context.attributes.lineBadge,
                    colorHex: context.attributes.lineColorHex,
                    fgHex: context.attributes.lineFgHex,
                    size: 22
                )
            } compactTrailing: {
                CountdownText(state: context.state)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(maxWidth: 62)
            } minimal: {
                LineBadgeView(
                    text: context.attributes.lineBadge,
                    colorHex: context.attributes.lineColorHex,
                    fgHex: context.attributes.lineFgHex,
                    size: 22
                )
            }
        }
    }
}

// MARK: - 锁屏卡片

struct LockScreenArrivalView: View {
    let context: ActivityViewContext<ArrivalActivityAttributes>

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            LineBadgeView(
                text: context.attributes.lineBadge,
                colorHex: context.attributes.lineColorHex,
                fgHex: context.attributes.lineFgHex,
                size: 42
            )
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
        } else {
            Text("已收车")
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