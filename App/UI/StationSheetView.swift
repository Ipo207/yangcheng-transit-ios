import SwiftUI
import UIKit
import MapKit

struct StationSheetView: View {
    let routeId: String
    let index: Int
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    @ObservedObject private var realtime = MetroRealtimeStore.shared
    var onDirChange: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sDir: Int
    @State private var feedback: Int = 0
    @State private var toastText: String? = nil

    init(routeId: String, index: Int, initialDir: Int, app: AppState, favs: FavoritesStore, onDirChange: @escaping (Int) -> Void = { _ in }) {
        self.routeId = routeId
        self.index = index
        self._app = ObservedObject(wrappedValue: app)
        self._favs = ObservedObject(wrappedValue: favs)
        self.onDirChange = onDirChange
        self._sDir = State(initialValue: initialDir)
    }

    var body: some View {
        Group {
            if let route = TransitData.shared.routeById[routeId],
               index >= 0, index < route.stations.count {
                sheetContent(route: route)
            } else {
                Text("站点不存在").foregroundStyle(Theme.textPrimary)
            }
        }
    }

    private func sheetContent(route: MetroRoute) -> some View {
        let d = TransitData.shared
        let rows = d.routeRows(routeId)
        let row = rows[index]
        let dm = ScheduleEngine.dirInfo(routeId, index)
        let labels = dm?.labels ?? ["—", "—"]
        let isFav = favs.isFav(id: routeId, name: row.name)
        let dirBinding = Binding<Int>(
            get: { sDir },
            set: { v in
                sDir = v
                onDirChange(v)
            }
        )

        return ZStack {
            Theme.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(route.name) · 第 \(index + 1) 站")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                            Text(row.name)
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                        Spacer(minLength: 8)
                        Button {
                            favs.toggleFav(
                                FavEntry(
                                    routeId: routeId,
                                    name: row.name,
                                    type: "station",
                                    badge: route.badge,
                                    color: route.color,
                                    fg: route.fg
                                )
                            )
                            feedback += 1
                        } label: {
                            Image(systemName: isFav ? "star.fill" : "star")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(isFav ? Theme.amber : Theme.accent)
                                .symbolEffect(.bounce, value: feedback)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.impact(weight: .medium), trigger: feedback)
                    }

                    GlassSegmented(items: labels, index: dirBinding)
                        .sensoryFeedback(.selection, trigger: sDir)

                    if let ex = d.expressInfo(routeId), row.open {
                        let hit = ex.stops.contains(row.name)
                        HStack(spacing: 6) {
                            if hit {
                                Pill(text: "快车停靠", style: .soon)
                                Pill(text: "慢车停靠", style: .off)
                            } else {
                                Pill(text: "仅慢车停靠", style: .off)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let live = realtime.stationLive(routeId: routeId, index: index, dir: sDir)
                        let loading = realtime.isStationLoading(routeId: routeId, index: index, dir: sDir)
                        VStack(alignment: .leading, spacing: 14) {
                            ArrivalHeroCard(route: route, routeId: routeId, index: index, dir: sDir, live: live, loading: loading, now: context.date)
                            UpcomingTrainsCard(
                                route: route,
                                routeId: routeId,
                                index: index,
                                dir: sDir,
                                station: row.name,
                                direction: labels[sDir],
                                live: live,
                                loading: loading,
                                now: context.date,
                                onToast: { toastText = $0 }
                            )
                        }
                    }

                    if !row.transfers.isEmpty {
                        TransferRow(transfers: row.transfers, stationName: row.name) { t in
                            let rid = d.resolveTransferRoute(lineId: t.id, stationName: row.name)
                            dismiss()
                            app.openLine(rid, station: row.name)
                        }
                    }

                    StationExitsCard(station: row.name, isOpen: row.open)

                    LiveActivityCard(route: route, station: row.name, direction: labels[sDir], routeId: routeId, index: index, dir: sDir, refresh: $feedback)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .overlay(alignment: .bottom) {
            ToastView(text: $toastText)
                .padding(.bottom, 38)
        }
        .task(id: "\(routeId)#\(index)#\(sDir)") {
            while !Task.isCancelled {
                await realtime.refreshStation(routeId: routeId, index: index, dir: sDir)
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }
}

// MARK: - 大号到站倒计时卡片

struct ArrivalHeroCard: View {
    let route: MetroRoute
    let routeId: String
    let index: Int
    let dir: Int
    let live: StationLive?
    let loading: Bool
    let now: Date

    var body: some View {
        let info = MetroRealtimeArr.arrInfo(routeId: routeId, index: index, dir: dir, live: live, loading: loading, now: now)
        let run = info.status == "run"
        let prog = run ? CGFloat(max(0, min(1, Double(info.trainLeft) / 328.0))) : 0

        VStack(alignment: .leading, spacing: 10) {
            Text(labelText(info))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)

            BigCountdownView(info: info)

            if !info.subText.isEmpty {
                Text(info.subText)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if run {
                ArrivalTrack(progress: prog, color: Color(hex: route.color), near: info.near, active: run)
                    .frame(height: 46)
            }

            if !info.clockTimes.isEmpty {
                HStack(spacing: 6) {
                    Text("近三班")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(Array(info.clockTimes.enumerated()), id: \.offset) { i, t in
                        Text(t)
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(i == 0 ? Theme.eta : Theme.textPrimary.opacity(0.86))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(i == 0 ? Color(hex: "#12a36d").opacity(0.26) : Theme.softFill))
                    }
                }
            } else if !info.clockText.isEmpty {
                Text(info.clockText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }

            if !info.metaText.isEmpty {
                Text(info.metaText)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            if !info.lastInfo.isEmpty {
                Text(info.lastInfo)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 26, tint: Color(hex: route.color), radius: 14)
    }

    private func labelText(_ info: ArrInfo) -> String {
        if !info.waitLabel.isEmpty { return info.waitLabel }
        switch info.status {
        case "closed": return "今日已收车"
        case "loading": return "联网实时"
        case "unavailable", "empty", "error": return "实时到站"
        default: return info.ok ? "下一班到站" : "实时到站"
        }
    }
}

// MARK: - 近五班列车（可追踪单班到站，灵动岛显示倒计时）

struct UpcomingTrainsCard: View {
    let route: MetroRoute
    let routeId: String
    let index: Int
    let dir: Int
    let station: String
    let direction: String
    let live: StationLive?
    let loading: Bool
    let now: Date
    var onToast: (String) -> Void = { _ in }

    @ObservedObject private var tracker = LiveActivityManager.shared

    private var lineColor: Color { Color(hex: route.color) }

    private var trains: [StationTrainArrival] {
        guard let live = live, live.supported, live.error == nil else { return [] }
        return Array(live.trains.prefix(5))
    }

    private var activeInfo: TrackedTrainInfo? {
        guard let info = tracker.trackedInfo,
              info.routeId == routeId,
              info.state.isStationMode,
              info.state.stationTargetName == station else { return nil }
        return info
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "tram.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(lineColor)
                Text("近五班列车")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                if let live = live, live.supported, live.error == nil {
                    Text((live.source == .backup ? "备用接口 · " : "") + "更新 \(MetroTime.hms(live.fetchedAt))")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(live.source == .backup ? Theme.amber : Theme.textTertiary)
                }
            }

            Text("\(direction) · 点击「追踪」后，在灵动岛 / 锁屏查看这班车到 \(station)站的实时倒计时，到站后自动继续追踪下一站")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if let info = activeInfo {
                trackingBanner(info)
            }

            if let live = live {
                if !live.supported {
                    placeholder("该站暂未接入实时列车")
                } else if let err = live.error {
                    placeholder("\(err)，已使用离线时刻表")
                } else if trains.isEmpty {
                    let outside = MetroRealtimeArr.isOutsideServiceHours(routeId: routeId, now: now)
                    placeholder(outside ? "当前已收车，暂无即将到站的列车" : "当前方向暂无即将到站的列车")
                } else {
                    VStack(spacing: 0) {
                        ForEach(trains) { train in
                            trainRow(train)
                            if train.id != (trains.last?.id ?? "") {
                                Divider()
                                    .overlay(Theme.separator)
                                    .padding(.leading, 72)
                            }
                        }
                    }
                }
            } else {
                placeholder(loading ? "正在联网获取近五班列车…" : "暂无实时班次")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, tint: lineColor, radius: 14)
    }

    private func trainRow(_ train: StationTrainArrival) -> some View {
        let active = tracker.isTrackingStation(routeId: routeId, station: station, trainId: train.id, trainNo: train.trainNo)
        return UpcomingTrainRow(
            route: route,
            direction: direction,
            train: train,
            now: now,
            isActive: active,
            onTap: {
                if active {
                    tracker.stopTracking()
                    onToast("已停止追踪到 \(station)站")
                } else {
                    guard tracker.isSupported else {
                        onToast("请在系统设置中允许「羊城出行」实时活动")
                        return
                    }
                    let ok = tracker.startStationTracking(
                        route: route,
                        index: index,
                        dir: dir,
                        directionLabel: direction,
                        station: station,
                        train: train,
                        now: Date()
                    )
                    onToast(ok ? "灵动岛追踪中 · 预计 \(MetroTime.hm(train.arrival)) 到站" : "开启灵动岛追踪失败，请重试")
                }
            }
        )
    }

    private func trackingBanner(_ info: TrackedTrainInfo) -> some View {
        let t = info.state
        let summary: String = {
            if t.status == "arrived" { return "已到达 \(station)站 · 正在续跟下一站" }
            if t.status == "lost" { return t.message.isEmpty ? "正在重新定位列车…" : t.message }
            return "预计 \(t.arrivalClockText) 到站 · \(t.statusText)"
        }()
        return HStack(spacing: 7) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(lineColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("灵动岛追踪中 · 到 \(station)站")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(summary)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Button {
                tracker.stopTracking()
                onToast("已停止追踪")
            } label: {
                Text("停止")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(lineColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(lineColor.opacity(0.14)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(lineColor.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(lineColor.opacity(0.28), lineWidth: 0.7)
        )
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 1)
    }
}

private struct UpcomingTrainRow: View {
    let route: MetroRoute
    let direction: String
    let train: StationTrainArrival
    let now: Date
    let isActive: Bool
    let onTap: () -> Void

    private var lineColor: Color { Color(hex: route.color) }
    private var isAtStationNow: Bool { now >= train.arrival && now <= train.departure }
    private var remain: TimeInterval { train.arrival.timeIntervalSince(now) }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MetroTime.hm(train.arrival))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(remainText)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(remainTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(width: 62, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(terminalText)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if train.isExpress {
                        tag("快车", bg: Color(hex: "#ffb020"), fg: Color(hex: "#1c1300"))
                    }
                    if train.isShortTurn {
                        tag("小交路", bg: Color(hex: "#0a84ff"), fg: .white)
                    }
                }
                HStack(spacing: 5) {
                    Text(isAtStationNow ? "列车正在本站停靠" : "预计 \(MetroTime.hm(train.arrival)) 到站")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if isAtStationNow {
                        Text("停靠中")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Color(hex: "#1c1300"))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Theme.amber))
                    }
                }
            }

            Spacer(minLength: 2)

            Button(action: onTap) {
                HStack(spacing: 3) {
                    Image(systemName: isActive ? "dot.radiowaves.left.and.right" : "scope")
                        .font(.system(size: 10, weight: .bold))
                    Text(isActive ? "追踪中" : "追踪")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(isActive ? Color.white : lineColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Capsule().fill(isActive ? lineColor : lineColor.opacity(0.14)))
                .overlay(
                    Capsule().strokeBorder(lineColor.opacity(isActive ? 0 : 0.35), lineWidth: 0.7)
                )
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(trackButtonLabel)
        }
        .padding(.vertical, 9)
    }

    private var trackButtonLabel: String {
        isActive ? "停止追踪这班列车" : "追踪预计 \(MetroTime.hm(train.arrival)) 到站的列车"
    }

    private var remainText: String {
        if isAtStationNow { return "停靠中" }
        if remain <= 0 { return "已到站" }
        if remain < 60 { return "\(max(1, Int(remain.rounded(.up)))) 秒" }
        if remain < 3600 { return "约 \(Int(remain / 60)) 分钟" }
        return "约 \(Int(remain / 3600)) 小时 \((Int(remain) % 3600) / 60) 分"
    }

    private var remainTint: Color {
        if isAtStationNow || remain <= 60 { return Theme.amber }
        if remain <= 300 { return Theme.eta }
        return Theme.textSecondary
    }

    private var terminalText: String {
        if route.ring == true {
            return train.terminal.isEmpty ? direction : "\(train.terminal)方向"
        }
        if train.terminal.isEmpty { return direction }
        return "终到 \(train.terminal)"
    }

    private func tag(_ text: String, bg: Color, fg: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(fg)
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(bg))
    }
}

struct BigCountdownView: View {
    let info: ArrInfo

    var body: some View {
        Group {
            if info.status == "before" {
                // 距首班车：整圈收缩 + 秒针旋转 + 数字滚动动画
                HStack(alignment: .center, spacing: 12) {
                    StopwatchRing(remaining: info.waitSec, size: 50, color: Theme.cyan)
                    CountdownTimerText(seconds: info.waitSec, size: 52, weight: .semibold, color: Theme.textPrimary)
                }
            } else if info.status == "closed" || info.status != "run" {
                Text(info.waitBig.isEmpty ? "暂无实时" : info.waitBig)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            } else if info.waitSec <= 5 {
                HStack(alignment: .center, spacing: 12) {
                    StopwatchRing(remaining: 5, size: 50, color: Theme.amber)
                    PulsingArrivalText(size: 40, weight: .bold)
                }
            } else {
                HStack(alignment: .center, spacing: 14) {
                    StopwatchRing(remaining: info.waitSec, size: 58, color: Theme.eta)
                    CountdownTimerText(seconds: info.waitSec, size: 64, weight: .semibold, color: Theme.textPrimary)
                }
            }
        }
    }
}

/// 秒表环动画：整圈随剩余时间逐帧平滑收缩 + 秒针每帧丝滑旋转 + 内圈光晕呼吸；剩余 ≤10 秒时整圈脉冲发光
struct StopwatchRing: View {
    let remaining: Double
    var size: CGFloat = 50
    var color: Color = Theme.accent

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: remaining <= 0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let frac = t - t.rounded(.down)                // 当前这一秒的进度 0 → 1
            let start = max(1, remaining)
            let smoothLeft = max(0, start - frac)         // 平滑递减的剩余秒
            let progress = min(1, max(0, smoothLeft / start))
            let urgent = remaining <= 10 && remaining > 0
            let pulse = urgent ? (0.5 + 0.5 * sin(t * .pi * 4)) : 0   // 2 Hz 呼吸脉冲
            let lw = max(3, size * 0.075)
            ZStack {
                Circle()
                    .fill(color.opacity(urgent ? 0.10 + 0.16 * pulse : 0.06))
                Circle()
                    .stroke(Theme.textPrimary.opacity(0.12), lineWidth: lw)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0.03, progress)))
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [color.opacity(0.45), color, color]),
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(270)
                        ),
                        style: StrokeStyle(lineWidth: lw, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: color.opacity(urgent ? 0.35 + 0.5 * pulse : 0.3), radius: urgent ? 2 + 5 * pulse : 2)
                // 秒针：每帧平滑顺时针扫一圈，针尖一颗亮点
                ZStack {
                    Capsule()
                        .fill(color)
                        .frame(width: max(2, size * 0.05), height: size * 0.34)
                        .offset(y: -size * 0.17)
                    Circle()
                        .fill(Theme.textPrimary)
                        .frame(width: max(3, size * 0.095), height: max(3, size * 0.095))
                        .offset(y: -size * 0.34)
                        .shadow(color: color.opacity(0.8), radius: 2)
                }
                .rotationEffect(.degrees(frac * 360))
                Circle()
                    .fill(Theme.textPrimary.opacity(0.85))
                    .frame(width: max(4, size * 0.09), height: max(4, size * 0.09))
                    .scaleEffect(urgent ? 1 + 0.45 * pulse : 1)
            }
            .frame(width: size, height: size)
            .scaleEffect(urgent ? 1 + 0.06 * pulse : 1)
        }
        .accessibilityHidden(true)
    }
}

/// 倒计时数字：整个数字逐秒滚动（numericText）+ 冒号呼吸闪烁 + 最后 10 秒变琥珀色呼吸脉冲
struct CountdownTimerText: View {
    let seconds: Double
    var size: CGFloat = 60
    var weight: Font.Weight = .semibold
    var color: Color = Theme.textPrimary

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let total = max(0, Int(ceil(seconds)))
            let h = total / 3600
            let m = (total % 3600) / 60
            let s = total % 60
            let urgent = seconds <= 10 && seconds > 0
            let colon = 0.25 + 0.75 * abs(sin(t * .pi))            // 1 秒一次呼吸闪烁
            let pulse = urgent ? (0.5 + 0.5 * sin(t * .pi * 4)) : 0
            let tint = urgent ? Theme.amber : color
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if h > 0 {
                    digit("\(h)", total: total, tint: tint, weight: weight, size: size)
                    colonText(colon)
                }
                digit(h > 0 ? String(format: "%02d", m) : "\(m)", total: total, tint: tint, weight: weight, size: size)
                colonText(colon)
                digit(String(format: "%02d", s), total: total, tint: tint, weight: weight, size: size)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .shadow(color: urgent ? Theme.amber.opacity(0.2 + 0.45 * pulse) : .clear, radius: urgent ? 4 + 8 * pulse : 0)
            .scaleEffect(urgent ? 1 + 0.035 * pulse : 1, anchor: .leading)
        }
    }

    private func digit(_ str: String, total: Int, tint: Color, weight: Font.Weight, size: CGFloat) -> some View {
        Text(str)
            .font(.system(size: size, weight: weight, design: .rounded))
            .foregroundStyle(tint)
            .contentTransition(.numericText(countsDown: true))
            .animation(.snappy(duration: 0.45, extraBounce: 0.1), value: total)
    }

    private func colonText(_ opacity: Double) -> some View {
        Text(":")
            .font(.system(size: size * 0.9, weight: .bold, design: .rounded))
            .foregroundStyle(color.opacity(opacity))
            .padding(.horizontal, size * 0.03)
    }
}

/// 「即将到站」：逐帧呼吸缩放 + 发光脉冲
struct PulsingArrivalText: View {
    var text: String = "即将到站"
    var size: CGFloat = 30
    var weight: Font.Weight = .semibold
    var color: Color = Theme.amber

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let p = 0.5 + 0.5 * sin(t * .pi * 4)
            Text(text)
                .font(.system(size: size, weight: weight, design: .rounded))
                .foregroundStyle(color.opacity(0.62 + 0.38 * p))
                .shadow(color: color.opacity(0.2 + 0.4 * p), radius: 2 + 6 * p)
                .scaleEffect(1 + 0.045 * p, anchor: .leading)
        }
    }
}

// MARK: - 换乘直达

struct TransferRow: View {
    let transfers: [LineRef]
    let stationName: String
    let onPick: (LineRef) -> Void

    var body: some View {
        let rd = TransitData.shared
        HStack(spacing: 8) {
            Text("换乘直达")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            ForEach(transfers) { t in
                Button {
                    onPick(t)
                } label: {
                    StationCodePill(
                        lineBadge: t.badge,
                        color: t.color,
                        fg: t.fg,
                        code: rd.stationCode(routeId: rd.resolveTransferRoute(lineId: t.id, stationName: stationName), station: stationName),
                        height: 26
                    )
                }
                .buttonStyle(PressableStyle())
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 灵动岛 / 锁屏实时活动按钮（ActivityKit）

struct LiveActivityCard: View {
    let route: MetroRoute
    let station: String
    let direction: String
    let routeId: String
    let index: Int
    let dir: Int
    @Binding var refresh: Int
    @ObservedObject private var realtime = MetroRealtimeStore.shared

    var body: some View {
        let active = LiveActivityManager.shared.isActive(station: station)
        Button {
            let now = Date()
            let live = realtime.stationLive(routeId: routeId, index: index, dir: dir)
            let loading = realtime.isStationLoading(routeId: routeId, index: index, dir: dir)
            let info = MetroRealtimeArr.arrInfo(routeId: routeId, index: index, dir: dir, live: live, loading: loading, now: now)
            if active {
                LiveActivityManager.shared.end()
            } else {
                LiveActivityManager.shared.start(route: route, station: station, direction: direction, info: info, now: now)
            }
            refresh += 1
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 14, weight: .bold))
                Text(active ? "已开启灵动岛倒计时 · 点按关闭" : "在灵动岛 / 锁屏显示到站倒计时")
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: active ? "checkmark.circle.fill" : "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(active ? Theme.green : Theme.textTertiary)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(14)
            .glassCard(corner: 20, tint: Color(hex: "#4f7dff"), radius: 10)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - 出入口详情（离线数据 exits.json）

struct StationExitsCard: View {
    let station: String
    let isOpen: Bool
    @State private var expanded = false

    private let collapsedCount = 5
    @State private var photoTarget: ExitPhotoTarget? = nil

    var body: some View {
        let d = TransitData.shared
        let list = d.exits(for: station)
        let shown = (expanded || list.count <= collapsedCount + 2) ? list : Array(list.prefix(collapsedCount))

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "door.left.hand.open")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("出入口")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                if !list.isEmpty {
                    Text("\(list.count) 个出口")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if list.isEmpty {
                Text(isOpen ? "暂未收录该站出入口信息" : "新线开通后公布出入口信息")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, ex in
                        ExitDetailRow(ex: ex) {
                            let exact = d.hasExactExitCoord(station: station, exit: ex.e)
                            if let c = d.exitCoord(station: station, exit: ex.e) {
                                // 离线坐标为 WGS-84，腾讯地图街景 / Apple 地图需要 GCJ-02，先纠偏
                                photoTarget = ExitPhotoTarget(code: ex.e, coord: CoordTransform.wgs2gcj(c), exact: exact)
                            }
                        }
                        if i < shown.count - 1 {
                            Divider()
                                .overlay(Theme.separator)
                                .padding(.leading, 42)
                        }
                    }
                }

                if list.count > collapsedCount + 2 {
                    Button {
                        withAnimation(.snappy(duration: 0.28)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(expanded ? "收起" : "展开全部 \(list.count) 个出口")
                                .font(.system(size: 13, weight: .semibold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: expanded)
                }
            }

            if !list.isEmpty, let updated = TransitData.shared.exitsUpdated.nilIfEmpty {
                Text("出入口数据更新于 \(updated) · 点右侧相机查看出口街景")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 22, radius: 14)
        .sheet(item: $photoTarget) { t in
            ExitPhotoSheet(station: station, target: t)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.bg)
        }
        .onAppear {
            #if DEBUG
            // 仅 Debug：供 CI 模拟器截图时直接弹出指定出口的街景页（-photoExit A）
            guard photoTarget == nil else { return }
            let args = ProcessInfo.processInfo.arguments
            guard let i = args.firstIndex(of: "-photoExit"), i + 1 < args.count else { return }
            let code = args[i + 1]
            let d = TransitData.shared
            guard let c = d.exitCoord(station: station, exit: code) else { return }
            let exact = d.hasExactExitCoord(station: station, exit: code)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if photoTarget == nil {
                    photoTarget = ExitPhotoTarget(code: code, coord: CoordTransform.wgs2gcj(c), exact: exact)
                }
            }
            #endif
        }
    }
}

private struct ExitDetailRow: View {
    let ex: StationExit
    var onPhoto: () -> Void = {}

    private var isLetter: Bool {
        ex.e.count <= 2 && !ex.e.isEmpty && ex.e.unicodeScalars.allSatisfy { $0.isASCII }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if isLetter {
                    Text(ex.e)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    Image(systemName: "figure.walk")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 32, height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Theme.accent.opacity(0.85))
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(isLetter ? "\(ex.e) 出口" : ex.e)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                if !ex.a.isEmpty {
                    Text(ex.a.joined(separator: " · "))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(2.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 1)

            Spacer(minLength: 0)

            Button(action: onPhoto) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.softFill))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("查看 \(ex.e) 出口照片")
        }
        .padding(.vertical, 9)
    }
}

// MARK: - 出口照片（街景：Apple Look Around / 腾讯地图街景）

struct ExitPhotoTarget: Identifiable {
    let id = UUID()
    let code: String
    let coord: CLLocationCoordinate2D
    let exact: Bool
}

struct ExitPhotoSheet: View {
    let station: String
    let target: ExitPhotoTarget
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(StreetViewService.keyDefaults) private var apiKey: String = ""
    @State private var scene: MKLookAroundScene? = nil
    @State private var loading = true
    @State private var photo: UIImage? = nil
    @State private var photoLoading = false
    @State private var heading = 0
    @State private var errorText = ""
    @State private var keyDraft = ""
    @State private var started = false

    private var trimmedKey: String { apiKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var draftEmpty: Bool { keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var isLetter: Bool {
        target.code.count <= 2 && !target.code.isEmpty && target.code.unicodeScalars.allSatisfy { $0.isASCII }
    }

    private var exitTitle: String {
        isLetter ? "\(target.code) 出口" : target.code
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(station) · \(exitTitle) 街景")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(target.exact ? "按出口位置查看街景照片" : "该出口暂无精确坐标，按站点位置查看街景")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                            .liquidGlassCircle(interactive: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 12)

                stage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(.horizontal, 16)

                Button {
                    openMaps()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "map.fill")
                        Text("在 Apple 地图中打开该出口")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(PressableStyle())
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 8)

                Text("街景照片来自腾讯地图街景 / Apple 地图，仅供参考，以现场为准")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.bottom, 14)
            }
        }
        .task {
            guard !started else { return }
            started = true
            keyDraft = trimmedKey
            await loadAll()
        }
    }

    // MARK: 画面区域

    @ViewBuilder
    private var stage: some View {
        ZStack {
            if let s = scene {
                // Apple Look Around（境外 / 港澳可用）；中国大陆不覆盖，自动走腾讯街景
                LookAroundPreview(initialScene: s)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let p = photo {
                VStack(spacing: 10) {
                    Image(uiImage: p)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 340)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            Text("腾讯地图街景 · \(target.exact ? "出口位置" : "站点附近")")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.45)))
                                .padding(8)
                        }
                    headingBar
                    if !errorText.isEmpty {
                        Text(errorText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.amber)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 10)
                    }
                }
                .padding(12)
            } else if loading || photoLoading {
                VStack(spacing: 10) {
                    ProgressView().tint(Theme.accent)
                    Text(photoLoading ? "正在获取腾讯地图街景…" : "正在获取街景…")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
            } else if trimmedKey.isEmpty {
                keyGuide
                    .padding(.horizontal, 6)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.textTertiary)
                    Text(errorText.isEmpty ? "该位置暂无街景照片" : errorText)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24)
                    HStack(spacing: 10) {
                        Button {
                            Task { await loadTencent(heading: heading) }
                        } label: {
                            Text("重试")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(Theme.accent))
                        }
                        .buttonStyle(PressableStyle())
                        Button {
                            photo = nil
                            scene = nil
                            loading = false
                            errorText = ""
                            keyDraft = trimmedKey
                        } label: {
                            Text("更换 Key")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var headingBar: some View {
        HStack(spacing: 8) {
            headingChip("北", 0)
            headingChip("东", 90)
            headingChip("南", 180)
            headingChip("西", 270)
            Spacer(minLength: 0)
            Button {
                Task { await loadTencent(heading: (heading + 300) % 360) }
            } label: {
                Image(systemName: "rotate.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 36, height: 32)
                    .background(Circle().fill(Theme.card2))
            }
            .buttonStyle(PressableStyle())
            Button {
                Task { await loadTencent(heading: (heading + 60) % 360) }
            } label: {
                Image(systemName: "rotate.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 36, height: 32)
                    .background(Circle().fill(Theme.card2))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(.horizontal, 12)
    }

    private func headingChip(_ t: String, _ h: Int) -> some View {
        Button {
            Task { await loadTencent(heading: h) }
        } label: {
            Text(t)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(heading == h ? Color.white : Theme.textSecondary)
                .frame(width: 36, height: 32)
                .background(Capsule().fill(heading == h ? Theme.accent : Theme.card2))
        }
        .buttonStyle(PressableStyle())
    }

    private var keyGuide: some View {
        VStack(spacing: 12) {
            Image(systemName: "key.horizontal.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text("广州出口街景需要腾讯地图 Key")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text("Apple 地图街景（Look Around）不覆盖中国大陆。改用腾讯地图街景：到腾讯位置服务控制台免费创建一个 Key（勾选 WebServiceAPI），粘贴到下面即可加载这个出口的实景照片。")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            TextField("粘贴腾讯位置服务 Key", text: $keyDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
            HStack(spacing: 10) {
                Button {
                    let k = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    apiKey = k
                    if !k.isEmpty { Task { await loadTencent(heading: heading) } }
                } label: {
                    Text("保存并加载街景")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Theme.accent.opacity(draftEmpty ? 0.35 : 1)))
                }
                .buttonStyle(PressableStyle())
                .disabled(draftEmpty)
                Button {
                    if let u = URL(string: StreetViewService.applyKeyURL) {
                        openURL(u)
                    }
                } label: {
                    Text("去申请 Key")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Theme.card2))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(18)
    }

    // MARK: 加载

    private func loadAll() async {
        let req = MKLookAroundSceneRequest(coordinate: target.coord)
        if let s = try? await req.scene {
            await MainActor.run {
                scene = s
                loading = false
            }
            return
        }
        await MainActor.run { loading = false }
        let k = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !k.isEmpty {
            await loadTencent(heading: heading)
        }
    }

    private func loadTencent(heading h: Int) async {
        await MainActor.run {
            photoLoading = true
            errorText = ""
        }
        let res = await StreetViewService.shared.image(
            lat: target.coord.latitude,
            lon: target.coord.longitude,
            heading: h
        )
        await MainActor.run {
            photoLoading = false
            switch res {
            case .success(let img):
                heading = h
                photo = img
                errorText = ""
            case .failure(let e):
                errorText = e.message
            }
        }
    }

    private func openMaps() {
        let placemark = MKPlacemark(coordinate: target.coord)
        let item = MKMapItem(placemark: placemark)
        item.name = "\(station) \(exitTitle)"
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
        ])
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}