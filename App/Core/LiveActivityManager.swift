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
        /// "line"（线路上的运行列车）/ "station"（近五班列车 → 追踪到站，到站后自动续跟下一站）
        var mode: String
        let routeId: String
        let dir: Int
        let directionLabel: String
        let trainId: String
        let trainNo: String
        var stationIndex: Int?
        var stationName: String?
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
        guard let info = trackedInfo, !info.state.isStationMode else { return false }
        return info.routeId == routeId && info.trainId == trainId
    }

    func isTracking(routeId: String, trainNo: String) -> Bool {
        guard let info = trackedInfo, !info.state.isStationMode, !trainNo.isEmpty else { return false }
        return info.routeId == routeId && info.trainNo == trainNo
    }

    /// 站点详情页：某班车是否正在被追踪到该站
    func isTrackingStation(routeId: String, station: String, trainId: String, trainNo: String) -> Bool {
        guard let info = trackedInfo,
              info.routeId == routeId,
              info.state.isStationMode,
              info.state.stationTargetName == station else { return false }
        if !trainId.isEmpty && info.trainId == trainId { return true }
        if !trainNo.isEmpty && info.trainNo == trainNo { return true }
        return false
    }

    /// 站点详情页：该站当前是否有正在追踪的到站列车
    func isTrackingStation(routeId: String, station: String) -> Bool {
        guard let info = trackedInfo, info.routeId == routeId, info.state.isStationMode else { return false }
        return info.state.stationTargetName == station
    }

    // MARK: - 单方向（站点详情页手动开启）

    func start(route: MetroRoute, station: String, direction: String, info: ArrInfo, now: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil
        trackCtx = nil
        trackedInfo = nil
        ArrivalNotifier.shared.cancelArrival()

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
                mode: "line",
                routeId: route.id,
                dir: dir,
                directionLabel: directionLabel,
                trainId: train.id,
                trainNo: train.trainNo,
                stationIndex: nil,
                stationName: nil,
                lastState: initial,
                emptyStreak: 0
            )
            trackedInfo = TrackedTrainInfo(routeId: route.id, trainId: train.id, trainNo: train.trainNo, state: initial)
            ArrivalNotifier.shared.cancelArrival()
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

    /// 站点详情页「近五班列车」：追踪某一班车到该站，灵动岛显示到站倒计时；到站后自动续跟下一站；成功返回 true
    @discardableResult
    func startStationTracking(
        route: MetroRoute,
        index: Int,
        dir: Int,
        directionLabel: String,
        station: String,
        train: StationTrainArrival,
        now: Date = Date()
    ) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil

        let arrived = now >= train.arrival
        let initial = Self.makeStationTrackState(
            route: route,
            dir: dir,
            directionLabel: directionLabel,
            station: station,
            train: train,
            now: now,
            status: arrived ? "arrived" : "run",
            message: arrived ? "已到达 \(station)" : ""
        )
        let attrs = ArrivalActivityAttributes(
            lineId: route.id,
            lineName: route.name,
            lineBadge: route.badge,
            lineColorHex: route.color,
            lineFgHex: route.fg,
            stationName: station,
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
                mode: "station",
                routeId: route.id,
                dir: dir,
                directionLabel: directionLabel,
                trainId: train.id,
                trainNo: train.trainNo,
                stationIndex: index,
                stationName: station,
                lastState: initial,
                emptyStreak: 0
            )
            trackedInfo = TrackedTrainInfo(routeId: route.id, trainId: train.id, trainNo: train.trainNo, state: initial)
            ArrivalNotifier.shared.cancelArrival()
            if !arrived {
                ArrivalNotifier.shared.scheduleStationArrival(
                    routeId: route.id,
                    lineName: route.name,
                    station: station,
                    arrival: train.arrival,
                    now: now
                )
            }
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
        ArrivalNotifier.shared.cancelArrival()
        let all = Activity<ArrivalActivityAttributes>.activities
        Task {
            for a in all {
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// App 回到前台 / 启动时调用：恢复或校验追踪状态
    func appBecameActive() {
        if trackedInfo != nil && trackingActivity == nil {
            // 系统里活动已被结束（用户划掉、系统过期等）
            refreshTask?.cancel()
            refreshTask = nil
            trackCtx = nil
            trackedInfo = nil
            activity = nil
            ArrivalNotifier.shared.cancelArrival()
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
        guard let a = trackingActivity, let state = a.content.state.tracking else { return }
        activity = a
        trackedInfo = TrackedTrainInfo(
            routeId: a.attributes.lineId,
            trainId: state.trainId,
            trainNo: state.trainNo,
            state: state
        )
        trackCtx = TrackContext(
            mode: state.isStationMode ? "station" : "line",
            routeId: a.attributes.lineId,
            dir: state.direction,
            directionLabel: state.directionLabel,
            trainId: state.trainId,
            trainNo: state.trainNo,
            stationIndex: state.isStationMode ? TransitData.shared.routeById[a.attributes.lineId]?.stations.firstIndex(where: { $0.name == state.stationTargetName }) : nil,
            stationName: state.isStationMode ? state.stationTargetName : nil,
            lastState: state,
            emptyStreak: 0
        )
        if state.isStationMode {
            if state.status != "arrived" {
                let lineName = TransitData.shared.routeById[a.attributes.lineId]?.name ?? a.attributes.lineName
                ArrivalNotifier.shared.scheduleStationArrival(
                    routeId: a.attributes.lineId,
                    lineName: lineName,
                    station: state.stationTargetName,
                    arrival: state.segmentEnd
                )
            }
        } else {
            ArrivalNotifier.shared.cancelArrival()
        }
        startTrackRefreshLoop()
    }

    /// 追踪刷新：每 12 秒拉一次实时数据；临近到站 / 发车时提前在区间切换点刷新，到站后立即接续下一站
    private func startTrackRefreshLoop() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshTrack()
                if Task.isCancelled { break }
                let delay = self?.nextTrackRefreshDelay() ?? 12
                try? await Task.sleep(nanoseconds: UInt64(max(0.4, delay) * 1_000_000_000))
            }
        }
    }

    /// 下一次追踪刷新间隔：在到站 / 发车边界后约 0.8 秒立刻刷新，其余时间保持 12 秒
    private func nextTrackRefreshDelay() -> TimeInterval {
        guard let ctx = trackCtx, let state = ctx.lastState else { return 12 }
        if state.status == "arrived" { return 3 }
        if state.status == "lost" { return 6 }
        if state.isActiveMotion {
            let remain = state.segmentEnd.timeIntervalSinceNow
            if remain > 0 { return min(12, max(0.6, remain + 0.25)) }
            return 0.8
        }
        return 12
    }

    private func refreshTrack() async {
        guard let ctx = trackCtx else { return }
        if ctx.mode == "station" {
            await refreshStationTrack()
        } else {
            await refreshLineTrack()
        }
    }

    /// 用列车完整时刻表按当前时刻定位所在区间（即使已离开线路采样站，也能继续跟踪后续站点）
    private func segmentFromTrainDetail(routeId: String, trainId: String, now: Date) async -> LiveTrainSegment? {
        guard !trainId.isEmpty,
              let raw = await MetroRealtimeService.fetchSingleTrainDetail(id: trainId),
              let seg = MetroRealtimeService.liveSegment(for: raw, routeId: routeId, now: now) else { return nil }
        return seg
    }

    /// 应用线路追踪区间并刷新灵动岛
    private func applyLineSegment(
        _ train: LiveTrainSegment,
        latest: TrackContext,
        now: Date,
        activity: Activity<ArrivalActivityAttributes>
    ) async {
        guard let route = TransitData.shared.routeById[latest.routeId] else { return }
        let st = Self.makeTrackState(
            route: route,
            dir: latest.dir,
            directionLabel: latest.directionLabel,
            train: train,
            now: now,
            status: train.atStation ? "atStation" : "run",
            message: ""
        )
        var updated = latest
        updated.mode = "line"
        updated.stationIndex = nil
        updated.stationName = nil
        updated.lastState = st
        updated.emptyStreak = 0
        trackCtx = updated
        trackedInfo = TrackedTrainInfo(routeId: latest.routeId, trainId: latest.trainId, trainNo: latest.trainNo, state: st)
        await activity.update(Self.trackingContent(st))
    }

    /// 追踪刷新：每 12 秒拉一次实时数据；临近到站 / 发车时提前在区间切换点刷新，到站后立即接续下一站
    private func refreshLineTrack() async {
        guard let ctx = trackCtx, ctx.mode != "station", trackingActivity != nil else { return }

        // 1) 先用缓存里的完整时刻表按当前时刻推进到下一段，避免到站瞬间停在 0:00 等网络
        let quickNow = Date()
        if let quick = await segmentFromTrainDetail(routeId: ctx.routeId, trainId: ctx.trainId, now: quickNow) {
            if Task.isCancelled { return }
            guard let latest = trackCtx,
                  latest.mode != "station",
                  latest.routeId == ctx.routeId,
                  latest.trainId == ctx.trainId,
                  latest.trainNo == ctx.trainNo,
                  let active = trackingActivity else { return }
            await applyLineSegment(quick, latest: latest, now: quickNow, activity: active)
        }

        let before = MetroRealtimeStore.shared.lineLive(routeId: ctx.routeId, dir: ctx.dir)?.fetchedAt
        await MetroRealtimeStore.shared.refreshLine(routeId: ctx.routeId, dir: ctx.dir)
        if Task.isCancelled { return }
        guard let latest = trackCtx,
              latest.mode != "station",
              latest.routeId == ctx.routeId,
              latest.trainId == ctx.trainId,
              latest.trainNo == ctx.trainNo,
              let active = trackingActivity else { return }

        let live = MetroRealtimeStore.shared.lineLive(routeId: latest.routeId, dir: latest.dir)
        let stillLoading = MetroRealtimeStore.shared.isLineLoading(routeId: latest.routeId, dir: latest.dir)
        let refreshed = live != nil && live?.fetchedAt != before
        if stillLoading && !refreshed { return }

        let now = Date()
        var updated = latest
        let nextState: TrainTrackState

        if let live, live.supported, live.error == nil {
            // 完整时刻表优先（可覆盖线路采样站以外的最后一程）；没有详情时再退回线路快照
            var sameTrain = await segmentFromTrainDetail(routeId: latest.routeId, trainId: latest.trainId, now: now)
            if sameTrain == nil {
                sameTrain = live.trains.first(where: { $0.id == latest.trainId })
                    ?? live.trains.first(where: { !latest.trainNo.isEmpty && $0.trainNo == latest.trainNo })
            }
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
                await active.update(Self.trackingContent(st))
                return
            }

            // 本次成功联网且完整时刻表也没有后续区间：这趟车确实到终点/结束运营了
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
            // 网络失败 / 未取到线路快照：仍尽量用已缓存的完整时刻表推进到下一站
            if let seg = await segmentFromTrainDetail(routeId: latest.routeId, trainId: latest.trainId, now: now) {
                if Task.isCancelled { return }
                guard let fresh = trackCtx,
                      fresh.mode != "station",
                      fresh.trainId == latest.trainId,
                      let act = trackingActivity else { return }
                await applyLineSegment(seg, latest: fresh, now: now, activity: act)
                return
            }
            guard var last = updated.lastState else { return }
            last.message = "实时连接中断 · 正在重试"
            last.updatedAt = now
            last.updatedText = MetroTime.hms(now)
            updated.lastState = last
            nextState = last
        }

        trackCtx = updated
        trackedInfo = TrackedTrainInfo(routeId: latest.routeId, trainId: latest.trainId, trainNo: latest.trainNo, state: nextState)
        await active.update(Self.trackingContent(nextState, staleAfter: 45))
    }

    /// 到站追踪：到站后自动切换为线路追踪，继续跟到下一站；仅终点站才结束
    private func continueTrackingAfterArrival(
        latest: TrackContext,
        station: String,
        now: Date
    ) async -> Bool {
        guard let raw = await MetroRealtimeService.fetchSingleTrainDetail(id: latest.trainId) else { return false }
        if Task.isCancelled { return false }
        guard let fresh = trackCtx,
              fresh.mode == "station",
              fresh.routeId == latest.routeId,
              fresh.trainId == latest.trainId,
              let active = trackingActivity else { return false }

        if let seg = MetroRealtimeService.liveSegment(for: raw, routeId: fresh.routeId, now: now) {
            ArrivalNotifier.shared.cancelArrival()
            await applyLineSegment(seg, latest: fresh, now: now, activity: active)
            return true
        }

        // 完整时刻表已经没有后续区间：若目标站就是终点站，则本趟追踪正常结束
        let terminal = MetroRealtimeService.terminalStationName(for: raw, routeId: fresh.routeId)
        guard let terminal = terminal, terminal == station else { return false }
        var updated = fresh
        updated.mode = "line"
        if var last = updated.lastState {
            last.status = "finished"
            last.message = "已到达终点站 \(station)"
            last.atStation = false
            last.segmentEnd = now
            last.updatedAt = now
            last.updatedText = MetroTime.hms(now)
            updated.lastState = last
            trackCtx = updated
            trackedInfo = TrackedTrainInfo(routeId: fresh.routeId, trainId: fresh.trainId, trainNo: fresh.trainNo, state: last)
            ArrivalNotifier.shared.cancelArrival()
            await active.update(Self.trackingContent(last, staleAfter: 60))
        }
        return true
    }

    /// 到站追踪刷新：每 12 秒拉一次站点实时数据；到站后不再停在“已到站”，自动续跟下一站
    private func refreshStationTrack() async {
        guard let ctx = trackCtx,
              ctx.mode == "station",
              let index = ctx.stationIndex,
              let station = ctx.stationName,
              let active = trackingActivity else { return }

        let startNow = Date()
        if let last = ctx.lastState, last.status == "arrived" || last.segmentEnd <= startNow.addingTimeInterval(0.5) {
            if await continueTrackingAfterArrival(latest: ctx, station: station, now: startNow) {
                return
            }
            // 暂时拿不到完整时刻表（断网等）：保留“已到站”，稍后继续重试续跟
            guard let latest = trackCtx,
                  latest.mode == "station",
                  latest.trainId == ctx.trainId,
                  var arrivedState = latest.lastState else { return }
            arrivedState.status = "arrived"
            arrivedState.atStation = false
            arrivedState.message = "已到达 \(station) · 正在继续追踪下一站…"
            arrivedState.updatedAt = startNow
            arrivedState.updatedText = MetroTime.hms(startNow)
            var updated = latest
            updated.lastState = arrivedState
            trackCtx = updated
            trackedInfo = TrackedTrainInfo(routeId: latest.routeId, trainId: latest.trainId, trainNo: latest.trainNo, state: arrivedState)
            ArrivalNotifier.shared.cancelArrival()
            await active.update(Self.trackingContent(arrivedState, staleAfter: 45))
            return
        }

        let live = await MetroRealtimeService.fetchStationLive(routeId: ctx.routeId, index: index, dir: ctx.dir)
        if Task.isCancelled { return }
        guard let latest = trackCtx,
              latest.mode == "station",
              latest.routeId == ctx.routeId,
              latest.trainId == ctx.trainId,
              latest.trainNo == ctx.trainNo,
              let act = trackingActivity,
              var last = latest.lastState else { return }

        let now = Date()
        var updated = latest
        let nextState: TrainTrackState

        if live.supported && live.error == nil {
            let sameTrain = live.trains.first(where: { $0.id == latest.trainId })
                ?? live.trains.first(where: { !latest.trainNo.isEmpty && $0.trainNo == latest.trainNo })
            if let train = sameTrain {
                updated.emptyStreak = 0
                let arrived = now >= train.arrival
                last.status = arrived ? "arrived" : "run"
                last.atStation = false
                last.segmentEnd = train.arrival
                last.terminal = train.terminal
                last.isExpress = train.isExpress
                last.isShortTurn = train.isShortTurn
                last.message = arrived ? "已到达 \(station) · 正在继续追踪下一站…" : ""
                last.updatedAt = now
                last.updatedText = MetroTime.hms(now)
            } else if last.segmentEnd <= now.addingTimeInterval(10) {
                // 已过到达时刻且列表中不再有这班车：判定为已到站，下一轮续跟
                updated.emptyStreak = 0
                last.status = "arrived"
                last.atStation = false
                last.message = "已到达 \(station) · 正在继续追踪下一站…"
                last.updatedAt = now
                last.updatedText = MetroTime.hms(now)
            } else {
                updated.emptyStreak += 1
                last.atStation = false
                last.status = "lost"
                last.message = updated.emptyStreak >= 2
                    ? "暂时查询不到这趟列车 · 正在重试"
                    : "正在重新定位列车…"
                last.updatedAt = now
                last.updatedText = MetroTime.hms(now)
            }
        } else {
            // 网络失败 / 未取到有效数据：保留目标到达时刻，倒计时继续走，同时提示断线并重试
            if last.segmentEnd <= now {
                last.status = "arrived"
                last.atStation = false
                last.message = "已到达 \(station) · 正在继续追踪下一站…"
            } else if last.status == "arrived" {
                last.message = "已到达 \(station) · 正在继续追踪下一站…"
            } else {
                last.status = "run"
                last.message = "实时连接中断 · 正在重试"
            }
            last.updatedAt = now
            last.updatedText = MetroTime.hms(now)
        }

        updated.lastState = last
        nextState = last
        trackCtx = updated
        trackedInfo = TrackedTrainInfo(routeId: latest.routeId, trainId: latest.trainId, trainNo: latest.trainNo, state: nextState)
        if nextState.status == "arrived" {
            ArrivalNotifier.shared.cancelArrival()
        } else {
            let lineName = TransitData.shared.routeById[latest.routeId]?.name ?? "地铁"
            ArrivalNotifier.shared.scheduleStationArrival(
                routeId: latest.routeId,
                lineName: lineName,
                station: station,
                arrival: nextState.segmentEnd,
                now: now
            )
        }
        await act.update(Self.trackingContent(nextState, staleAfter: 45))
    }

    /// 灵动岛 / 锁屏上的「停止追踪」按钮经 Intent 结束后，同步清理 App 内状态
    private func handleExternalStop() {
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil
        trackCtx = nil
        trackedInfo = nil
        activity = nil
        ArrivalNotifier.shared.cancelArrival()
    }

    func end() {
        refreshTask?.cancel()
        refreshTask = nil
        dualContext = nil
        trackCtx = nil
        trackedInfo = nil
        ArrivalNotifier.shared.cancelArrival()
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
            message: message,
            mode: "line",
            targetStation: nil
        )
    }

    /// 站点「近五班列车」单班到站追踪的初始状态
    private static func makeStationTrackState(
        route: MetroRoute,
        dir: Int,
        directionLabel: String,
        station: String,
        train: StationTrainArrival,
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
            from: station,
            to: station,
            atStation: false,
            isExpress: train.isExpress,
            isShortTurn: train.isShortTurn,
            terminal: terminalLabel,
            segmentStart: train.arrival.addingTimeInterval(-1),
            segmentEnd: train.arrival,
            progress: 0,
            updatedAt: now,
            updatedText: MetroTime.hms(now),
            message: message,
            mode: "station",
            targetStation: station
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
            note = "实时接口不可用"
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
        } else if a.metaText.contains("（备用接口）") {
            note = "备用接口 · " + (note.isEmpty ? "实时" : note)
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