import ActivityKit
import Foundation
import SwiftUI

/// 当前正在追踪的列车（供 App 内按钮 / 横幅观察）
struct TrackedTrainInfo: Equatable {
    let routeId: String
    let trainId: String
    let trainNo: String
    var state: TrainTrackState
}

/// 灵动岛 / 锁屏实时活动：使用 Apple 官方 ActivityKit（Live Activities）
/// - 单方向模式：站点详情页的「在灵动岛 / 锁屏显示到站倒计时」按钮
/// - 双方向模式：App 启动定位后自动以最近地铁站开启，同时显示两个方向的到达剩余时间
/// - 列车追踪模式：线路页点击任一实时列车「追踪」，灵动岛 / 锁屏常驻显示该列车实时位置与倒计时
@MainActor
final class LiveActivityManager: ObservableObject {
    static let shared = LiveActivityManager()

    private struct DualContext {
        let routeId: String
        let index: Int
        let distanceMeters: Double
    }

    private struct TrackContext {
        let routeId: String
        let dir: Int
        let directionLabel: String
        let trainId: String
        let trainNo: String
        var lastState: TrainTrackState?
        var emptyStreak: Int
    }

    private var activity: Activity<ArrivalActivityAttributes>?
    private var refreshTask: Task<Void, Never>?
    private var dualContext: DualContext?
    private var trackCtx: TrackContext?
    private var stopObserver: NSObjectProtocol?

    /// 正在灵动岛追踪的列车；nil 表示当前不是追踪模式
    @Published private(set) var trackedInfo: TrackedTrainInfo?

    private init() {
        stopObserver = NotificationCenter.default.addObserver(
            forName: .stopTrainTrackingRequested,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleExternalStop()
            }
        }
        restoreTrackingIfNeeded()
    }

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// 当前活跃的实时活动（含 App 重启后系统里仍在显示的活动）
    private var current: Activity<ArrivalActivityAttributes>? {
        if let a = activity, a.activityState == .active { return a }
        return Activity<ArrivalActivityAttributes>.activities.first(where: { $0.activityState == .active })
    }

    /// 当前活跃的「列车追踪」活动
    private var trackingActivity: Activity<ArrivalActivityAttributes>? {
        if let a = activity, a.activityState == .active, a.content.state.tracking != nil { return a }
        return Activity<ArrivalActivityAttributes>.activities.first(where: {
            $0.activityState == .active && $0.content.state.tracking != nil
        })
    }

    func isActive(station: String) -> Bool {
        guard let a = current, a.content.state.tracking == nil else { return false }
        return a.attributes.stationName == station
    }

    func isTracking(routeId: String, trainId: String) -> Bool {
        guard let info = trackedInfo else { return false }
        return info.routeId == routeId && info.trainId == trainId
    }

    func isTracking(routeId: String, trainNo: String) -> Bool {
        guard let info = trackedInfo, !trainNo.isEmpty else { return false }
        return info.routeId == routeId && info.trainNo == trainNo
    }

    // MARK: - 单方向（站点详情页手动开启）

    func start(route: MetroRoute, station: String, direction: String, info: ArrInfo, now: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil
        trackCtx = nil
        trackedInfo = nil

        let attrs = ArrivalActivityAttributes(
            lineId: route.id,
            lineName: route.name,
            lineBadge: route.badge,
            lineColorHex: route.color,
            lineFgHex: route.fg,
            stationName: station,
            directionLabel: direction
        )
        let empty = DualDirState(label: "", status: "closed", waitSeconds: 0, targetDate: now, note: "")
        let state = ArrivalActivityAttributes.ContentState(
            status: info.status,
            waitSeconds: info.waitSec,
            targetDate: now.addingTimeInterval(max(0, info.waitSec)),
            label: info.waitLabel.isEmpty ? "下一班到站" : info.waitLabel,
            subText: info.subText,
            nextTimes: info.clockTimes,
            isDual: false,
            dirA: empty,
            dirB: empty,
            updatedText: "",
            distanceText: "",
            tracking: nil
        )
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(max(60, info.waitSec + 30)))
        let old = Activity<ArrivalActivityAttributes>.activities
        do {
            let a = try Activity.request(attributes: attrs, content: content, pushType: nil)
            activity = a
            Task {
                for o in old where o.id != a.id {
                    await o.end(nil, dismissalPolicy: .immediate)
                }
            }
        } catch {
            activity = nil
        }
    }

    // MARK: - 双方向（启动定位 → 最近地铁站）

    /// 以指定线路 + 站点开启（或刷新）双方向实时活动
    func startDual(routeId: String, station: String, distanceMeters: Double, now: Date = Date()) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // 正在追踪某趟列车时，不被最近站双方向活动覆盖
        if trackedInfo != nil || trackingActivity != nil { return }
        guard let route = TransitData.shared.routeById[routeId],
              let idx = route.stations.firstIndex(where: { $0.name == station }) else { return }

        let attrs = ArrivalActivityAttributes(
            lineId: routeId,
            lineName: route.name,
            lineBadge: route.badge,
            lineColorHex: route.color,
            lineFgHex: route.fg,
            stationName: station,
            directionLabel: "最近地铁站"
        )
        dualContext = DualContext(routeId: routeId, index: idx, distanceMeters: distanceMeters)

        // 同一站点、同一线路已经在灵动岛上：直接刷新内容，不重复创建
        if let existing = current,
           existing.content.state.tracking == nil,
           existing.attributes.lineId == routeId,
           existing.attributes.stationName == station,
           existing.content.state.isDual {
            activity = existing
            startDualRefreshLoop()
            return
        }

        let state = Self.makeDualState(routeId: routeId, index: idx, distanceMeters: distanceMeters, now: now, live0: nil, live1: nil, loading: true)
        let old = Activity<ArrivalActivityAttributes>.activities
        do {
            let a = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: state, staleDate: now.addingTimeInterval(45)),
                pushType: nil
            )
            activity = a
            Task {
                for o in old where o.id != a.id {
                    await o.end(nil, dismissalPolicy: .immediate)
                }
            }
            startDualRefreshLoop()
        } catch {
            activity = nil
        }
    }

    /// App 在前台时每 20 秒联网拉取两个方向的实时到站并刷新灵动岛
    private func startDualRefreshLoop() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshDual()
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    private func refreshDual() async {
        guard let ctx = dualContext, let a = current, a.content.state.isDual else { return }
        async let l0 = MetroRealtimeService.fetchStationLive(routeId: ctx.routeId, index: ctx.index, dir: 0)
        async let l1 = MetroRealtimeService.fetchStationLive(routeId: ctx.routeId, index: ctx.index, dir: 1)
        let live0 = await l0
        let live1 = await l1
        let now = Date()
        let state = Self.makeDualState(routeId: ctx.routeId, index: ctx.index, distanceMeters: ctx.distanceMeters, now: now, live0: live0, live1: live1, loading: false)
        await a.update(ActivityContent(state: state, staleDate: now.addingTimeInterval(45)))
    }

    // MARK: - 列车追踪（灵动岛 / 锁屏常驻显示）

    /// 开始追踪一列实时列车；成功返回 true
    @discardableResult
    func startTracking(route: MetroRoute, dir: Int, directionLabel: String, train: LiveTrainSegment, now: Date = Date()) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil

        let status = train.atStation ? "atStation" : "run"
        let initial = Self.makeTrackState(route: route, dir: dir, directionLabel: directionLabel, train: train, now: now, status: status, message: "")
        let attrs = ArrivalActivityAttributes(
            lineId: route.id,
            lineName: route.name,
            lineBadge: route.badge,
            lineColorHex: route.color,
            lineFgHex: route.fg,
            stationName: train.trainNo.isEmpty ? "列车追踪" : train.trainNo,
            directionLabel: directionLabel
        )
        let old = Activity<ArrivalActivityAttributes>.activities
        do {
            let a = try Activity.request(
                attributes: attrs,
                content: Self.trackingContent(initial),
                pushType: nil
            )
            activity = a
            trackCtx = TrackContext(
                routeId: route.id,
                dir: dir,
                directionLabel: directionLabel,
                trainId: train.id,
                trainNo: train.trainNo,
                lastState: initial,
                emptyStreak: 0
            )
            trackedInfo = TrackedTrainInfo(routeId: route.id, trainId: train.id, trainNo: train.trainNo, state: initial)
            Task {
                for o in old where o.id != a.id {
                    await o.end(nil, dismissalPolicy: .immediate)
                }
            }
            startTrackRefreshLoop()
            return true
        } catch {
            activity = nil
            // 若从另一趟追踪切换失败，恢复原来的追踪循环
            if trackedInfo != nil { startTrackRefreshLoop() }
            return false
        }
    }

    /// 停止列车追踪并结束灵动岛 / 锁屏活动
    func stopTracking() {
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil
        trackCtx = nil
        trackedInfo = nil
        activity = nil
        let all = Activity<ArrivalActivityAttributes>.activities
        Task {
            for a in all {
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// App 回到前台 / 启动时调用：恢复或校验追踪状态
    func appBecameActive() {
        if trackedInfo != nil && trackingActivity() == nil {
            // 系统里活动已被结束（用户划掉、系统过期等）
            refreshTask?.cancel()
            refreshTask = nil
            trackCtx = nil
            trackedInfo = nil
            activity = nil
            return
        }
        if trackedInfo == nil, trackCtx == nil {
            restoreTrackingIfNeeded()
        }
        if trackCtx != nil {
            startTrackRefreshLoop()
        }
    }

    /// 重启 App 后接续系统里仍然存在的追踪活动
    private func restoreTrackingIfNeeded() {
        guard let a = trackingActivity(), let state = a.content.state.tracking else { return }
        activity = a
        trackedInfo = TrackedTrainInfo(
            routeId: a.attributes.lineId,
            trainId: state.trainId,
            trainNo: state.trainNo,
            state: state
        )
        trackCtx = TrackContext(
            routeId: a.attributes.lineId,
            dir: state.direction,
            directionLabel: state.directionLabel,
            trainId: state.trainId,
            trainNo: state.trainNo,
            lastState: state,
            emptyStreak: 0
        )
        startTrackRefreshLoop()
    }

    /// 追踪刷新：每 12 秒拉一次线路实时数据并更新活动内容
    private func startTrackRefreshLoop() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshTrack()
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 12_000_000_000)
            }
        }
    }

    private func refreshTrack() async {
        guard let ctx = trackCtx, let a = trackingActivity() else { return }
        let before = MetroRealtimeStore.shared.lineLive(routeId: ctx.routeId, dir: ctx.dir)?.fetchedAt
        await MetroRealtimeStore.shared.refreshLine(routeId: ctx.routeId, dir: ctx.dir)
        if Task.isCancelled { return }
        guard let latest = trackCtx,
              latest.routeId == ctx.routeId,
              latest.trainId == ctx.trainId,
              latest.trainNo == ctx.trainNo,
              let active = trackingActivity() else { return }

        let live = MetroRealtimeStore.shared.lineLive(routeId: latest.routeId, dir: latest.dir)
        let stillLoading = MetroRealtimeStore.shared.isLineLoading(routeId: latest.routeId, dir: latest.dir)
        let refreshed = live != nil && live?.fetchedAt != before
        if stillLoading && !refreshed { return }

        let now = Date()
        var updated = latest
        let nextState: TrainTrackState

        if let live, live.supported, live.error == nil {
            let sameTrain = live.trains.first(where: { $0.id == latest.trainId })
                ?? live.trains.first(where: { !latest.trainNo.isEmpty && $0.trainNo == latest.trainNo })
            if let train = sameTrain, let route = TransitData.shared.routeById[latest.routeId] {
                let st = Self.makeTrackState(
                    route: route,
                    dir: latest.dir,
                    directionLabel: latest.directionLabel,
                    train: train,
                    now: now,
                    status: train.atStation ? "atStation" : "run",
                    message: ""
                )
                updated.lastState = st
                updated.emptyStreak = 0
                trackCtx = updated
                trackedInfo = TrackedTrainInfo(routeId: latest.routeId, trainId: latest.trainId, trainNo: latest.trainNo, state: st)
                await a.update(Self.trackingContent(st))
                return
            }

            // 本次成功联网但列表里没有这趟车
            updated.emptyStreak += 1
            if var last = updated.lastState {
                if updated.emptyStreak >= 2 {
                    last.status = "finished"
                    last.message = "本趟列车已结束运营"
                    last.atStation = false
                    last.updatedAt = now
                    last.updatedText = MetroTime.hms(now)
                } else {
                    last.status = "lost"
                    last.message = "正在重新定位列车…"
                    last.updatedAt = now
                    last.updatedText = MetroTime.hms(now)
                }
                updated.lastState = last
                nextState = last
            } else {
                return
            }
        } else {
            // 网络失败 / 未取到有效数据：保留最后位置，提示断线
            guard var last = updated.lastState else { return }
            last.message = "实时连接中断 · 正在重试"
            updated.lastState = last
            nextState = last
        }

        trackCtx = updated
        trackedInfo = TrackedTrainInfo(routeId: latest.routeId, trainId: latest.trainId, trainNo: latest.trainNo, state: nextState)
        await a.update(Self.trackingContent(nextState, staleAfter: 45))
    }

    /// 灵动岛 / 锁屏上的「停止追踪」按钮经 Intent 结束后，同步清理 App 内状态
    private func handleExternalStop() {
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil
        trackCtx = nil
        trackedInfo = nil
        activity = nil
    }

    func end() {
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil
        trackCtx = nil
        trackedInfo = nil
        let all = Activity<ArrivalActivityAttributes>.activities
        Task {
            for a in all {
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
        activity = nil
    }

    // MARK: - 状态构造

    private static func makeTrackState(
        route: MetroRoute,
        dir: Int,
        directionLabel: String,
        train: LiveTrainSegment,
        now: Date,
        status: String,
        message: String
    ) -> TrainTrackState {
        let terminalLabel: String
        if route.ring == true {
            terminalLabel = directionLabel
        } else if train.terminal.isEmpty {
            terminalLabel = directionLabel
        } else {
            terminalLabel = train.terminal
        }
        return TrainTrackState(
            trainId: train.id,
            trainNo: train.trainNo,
            status: status,
            direction: dir,
            directionLabel: directionLabel,
            from: train.from,
            to: train.to,
            atStation: train.atStation,
            isExpress: train.isExpress,
            isShortTurn: train.isShortTurn,
            terminal: terminalLabel,
            segmentStart: train.startAt,
            segmentEnd: train.endAt,
            progress: train.progress,
            updatedAt: now,
            updatedText: MetroTime.hms(now),
            message: message
        )
    }

    private static func trackingContent(
        _ track: TrainTrackState,
        staleAfter: TimeInterval = 60
    ) -> ActivityContent<ArrivalActivityAttributes.ContentState> {
        let empty = DualDirState(label: "", status: "closed", waitSeconds: 0, targetDate: track.updatedAt, note: "")
        let state = ArrivalActivityAttributes.ContentState(
            status: "",
            waitSeconds: 0,
            targetDate: track.segmentEnd,
            label: "",
            subText: "",
            nextTimes: [],
            isDual: false,
            dirA: empty,
            dirB: empty,
            updatedText: track.updatedText,
            distanceText: "",
            tracking: track
        )
        return ActivityContent(state: state, staleDate: Date().addingTimeInterval(staleAfter))
    }

    private static func dirState(_ a: ArrInfo, now: Date) -> DualDirState {
        let active = a.status == "run" || a.status == "before"
        var note = ""
        if a.status == "before" {
            note = "首班 " + a.firstText
        } else if a.status == "closed" {
            note = a.lastText.isEmpty ? "今日已收车" : "末班 " + a.lastText
        } else if a.status == "loading" {
            note = "联网获取中…"
        } else if a.status == "error" {
            note = "实时连接失败"
        } else if a.status == "unavailable" {
            note = "暂无实时"
        } else if a.status == "empty" {
            note = "暂无实时"
        } else if a.clockTimes.count >= 3 {
            note = "后两班 " + a.clockTimes[1] + " / " + a.clockTimes[2]
        } else if a.clockTimes.count == 2 {
            note = "下一班之后 " + a.clockTimes[1]
        } else if let t = a.clockTimes.first {
            note = "末班 " + t
        }
        if a.isTimetable && !note.isEmpty && !note.hasPrefix("时刻表") {
            note = "时刻表 · " + note
        }
        return DualDirState(
            label: a.label,
            status: a.status,
            waitSeconds: a.waitSec,
            targetDate: now.addingTimeInterval(active ? max(0, a.waitSec) : 0),
            note: note
        )
    }

    private static func makeDualState(routeId: String, index: Int, distanceMeters: Double, now: Date, live0: StationLive?, live1: StationLive?, loading: Bool) -> ArrivalActivityAttributes.ContentState {
        let a0 = MetroRealtimeArr.arrInfo(routeId: routeId, index: index, dir: 0, live: live0, loading: loading, now: now)
        let a1 = MetroRealtimeArr.arrInfo(routeId: routeId, index: index, dir: 1, live: live1, loading: loading, now: now)
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "HH:mm:ss"
        let dist: String
        if distanceMeters < 1000 {
            dist = "距你 \(Int(distanceMeters.rounded())) 米"
        } else {
            dist = String(format: "距你 %.1f 公里", distanceMeters / 1000.0)
        }
        return ArrivalActivityAttributes.ContentState(
            status: "",
            waitSeconds: 0,
            targetDate: now,
            label: "",
            subText: "",
            nextTimes: [],
            isDual: true,
            dirA: dirState(a0, now: now),
            dirB: dirState(a1, now: now),
            updatedText: loading ? "联网获取中…" : "更新于 " + df.string(from: now),
            distanceText: dist,
            tracking: nil
        )
    }
}