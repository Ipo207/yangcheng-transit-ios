import SwiftUI

struct LineDetailView: View {
    let routeId: String
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    @ObservedObject private var realtime = MetroRealtimeStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var dirIdx: Int = 0
    @State private var sheetBox: StationIndexBox? = nil
    @State private var toastText: String? = nil

    struct StationIndexBox: Identifiable {
        let index: Int
        var id: Int { index }
    }

    var body: some View {
        Group {
            if let route = TransitData.shared.routeById[routeId] {
                content(route: route)
            } else {
                NotFoundView()
            }
        }
    }

    private func content(route: MetroRoute) -> some View {
        let d = TransitData.shared
        let rows = d.routeRows(route.id)
        let term = d.routeTerm(route.id)
        let openCount = rows.filter { $0.open }.count
        let reserved = rows.count - openCount
        let openInfo = d.lineOpenInfo(route.id)
        let express = d.expressInfo(route.id)
        let labels: [String] = route.ring == true ? ["外环", "内环"] : ["往 \(term.to)", "往 \(term.from)"]
        let note = route.note ?? ""

        return ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    LineHero(route: route, term: term, total: rows.count, openCount: openCount, reserved: reserved, openInfo: openInfo, note: note, express: express)

                    GlassSegmented(items: labels, index: $dirIdx)
                        .sensoryFeedback(.selection, trigger: dirIdx)

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let now = context.date
                        let live = realtime.lineLive(routeId: route.id, dir: dirIdx)
                        let loading = realtime.isLineLoading(routeId: route.id, dir: dirIdx)
                        let status = liveStatus(live: live, loading: loading, now: now)
                        let markersByRow = trackMarkers(route: route, rows: rows, live: live, now: now)
                        let hasShortTurn = live?.trains.contains(where: { $0.isShortTurn }) ?? false
                        let hasLiveTrains = !(live?.trains.isEmpty ?? true)

                        VStack(alignment: .leading, spacing: 9) {
                            LiveTrainsCard(
                                route: route,
                                dir: dirIdx,
                                directionLabel: labels[dirIdx],
                                live: live,
                                loading: loading,
                                now: now,
                                showExpress: express != nil,
                                onToast: { toastText = $0 }
                            )

                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("站点与到站时间")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer(minLength: 4)
                                Circle()
                                    .fill(status.color)
                                    .frame(width: 6, height: 6)
                                Text(status.text)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 4)

                            if hasLiveTrains && (express != nil || hasShortTurn) {
                                Text(trackLegend(showExpress: express != nil, hasShortTurn: hasShortTurn))
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(Theme.textTertiary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 4)
                            }

                            LazyVStack(spacing: 0) {
                                ForEach(rows) { row in
                                    StationRow(
                                        row: row,
                                        isLast: row.index == rows.count - 1,
                                        colorHex: route.color,
                                        lineFgHex: route.fg,
                                        eta: etaState(routeId: route.id, row: row, now: now),
                                        showExpress: express != nil,
                                        isExpressStop: express?.stops.contains(row.name) ?? false,
                                        markers: markersByRow[row.index] ?? []
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if !row.open {
                                            withAnimation(.snappy) {
                                                toastText = row.tag.isEmpty ? "\(row.name) 暂未开通" : "\(row.name) · \(row.tag)"
                                            }
                                        } else {
                                            sheetBox = StationIndexBox(index: row.index)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                            .glassCard(corner: 22, tint: Color(hex: route.color), radius: 14)
                        }
                    }

                    Text("实时获取中或获取失败时，站点等待时间先显示时刻表估算；实时数据到达后自动切换 · 实际以站台显示屏为准")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .top) {
                GlassNavBar(
                    title: route.name,
                    onBack: { dismiss() }
                )
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $sheetBox) { box in
            StationSheetView(routeId: routeId, index: box.index, initialDir: dirIdx, app: app, favs: favs, onDirChange: { newDir in
                if dirIdx != newDir { dirIdx = newDir }
            })
            .presentationDetents([.height(640), .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.card)
        }
        .overlay(alignment: .bottom) {
            ToastView(text: $toastText)
                .padding(.bottom, 104)
        }
        .task(id: "\(routeId)#\(dirIdx)") {
            while !Task.isCancelled {
                await realtime.refreshLine(routeId: routeId, dir: dirIdx)
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
        .onAppear { consumePending(app.pendingStation) }
        .onChange(of: app.pendingStation) { _, newValue in
            consumePending(newValue)
        }
    }

    private func consumePending(_ pending: StationJump?) {
        guard let p = pending, p.routeId == routeId else { return }
        let rows = TransitData.shared.routeRows(routeId)
        if let idx = rows.firstIndex(where: { $0.name == p.station }), rows[idx].open {
            sheetBox = StationIndexBox(index: idx)
        }
        app.pendingStation = nil
    }

    private func liveStatus(live: LineLive?, loading: Bool, now: Date) -> (color: Color, text: String) {
        if let live = live {
            if !live.supported { return (Theme.textTertiary, "该线路暂未接入实时") }
            if live.error != nil { return (Theme.amber, "实时接口不可用 · 用时刻表") }
            if loading && live.trains.isEmpty { return (Theme.textTertiary, "联网获取中…") }
            if MetroRealtimeArr.isOutsideServiceHours(routeId: routeId, now: now) {
                let prefix = live.source == .backup ? "备用接口" : "已收车"
                return (Theme.textTertiary, "\(prefix) · \(MetroTime.hms(live.fetchedAt))")
            }
            if live.source == .backup {
                return (Theme.amber, "备用接口 · \(MetroTime.hms(live.fetchedAt))")
            }
            return (Theme.green, "联网实时 · \(MetroTime.hms(live.fetchedAt))")
        }
        return (Theme.textTertiary, loading ? "联网获取中…" : "等待联网数据")
    }

    private func etaState(routeId: String, row: RouteRow, now: Date) -> StationEtaState {
        guard row.open else { return .muted("未开通") }
        let mapped = MetroRealtimeMap.stationNos[row.name] != nil
            && !MetroRealtimeMap.lineIds(routeId: routeId, station: row.name, dir: dirIdx).isEmpty
        let sLive = realtime.stationLive(routeId: routeId, index: row.index, dir: dirIdx)
        let lLive = realtime.lineLive(routeId: routeId, dir: dirIdx)

        func firstFuture(_ dates: [Date]) -> Date? {
            dates.filter { $0 >= now.addingTimeInterval(-25) }.min()
        }

        // 1) 单站联网到站 / 整线列车时刻汇总的联网到站
        if mapped, let sLive = sLive, sLive.supported, sLive.error == nil,
           let first = firstFuture(sLive.arrivals) {
            return .live(max(0, first.timeIntervalSince(now)))
        }
        if let lineDates = lLive?.arrivalsByStation[row.index], let first = firstFuture(lineDates) {
            return .live(max(0, first.timeIntervalSince(now)))
        }

        // 2) 实时还没回来 / 获取失败 / 暂无实时：先显示本地时刻表估算，实时到了自动切换
        let sched = ScheduleEngine.arrInfo(routeId, row.index, dirIdx, now)
        if sched.status == "run" || sched.status == "before" {
            return .timetable(max(0, sched.waitSec))
        }
        if sched.status == "closed" {
            return .muted("已收车")
        }
        return .muted("暂无实时")
    }

    private func trackLegend(showExpress: Bool, hasShortTurn: Bool) -> String {
        var parts: [String] = ["左侧轨道上的标记为列车当前位置"]
        if showExpress { parts.append("快 / 慢为快慢车") }
        if hasShortTurn { parts.append("小交路为区间短线车") }
        return parts.joined(separator: " · ")
    }

    /// 把当前方向实时列车映射到站表左侧轨道上：区间中按时间进度插值，停站时落在站点圆点上
    private func trackMarkers(route: MetroRoute, rows: [RouteRow], live: LineLive?, now: Date) -> [Int: [TrackTrainMarker]] {
        guard let live = live, live.supported, live.error == nil, !live.trains.isEmpty, !rows.isEmpty else { return [:] }
        let h = StationRow.rowHeight
        var idx: [String: Int] = [:]
        for (i, r) in rows.enumerated() { idx[r.name] = i }

        var pending: [Int: [PendingTrackMarker]] = [:]
        for train in live.trains {
            guard let a = idx[train.from] else { continue }
            let y: CGFloat
            if train.atStation {
                y = (CGFloat(a) + 0.5) * h
            } else {
                guard let b = idx[train.to], b != a else { continue }
                let p = CGFloat(train.position(at: now))
                y = (CGFloat(a) + 0.5 + (CGFloat(b) - CGFloat(a)) * p) * h
            }
            let total = CGFloat(rows.count) * h
            let clamped = max(0, min(total - 1, y))
            let row = max(0, min(rows.count - 1, Int((clamped / h).rounded(.down))))
            let local = clamped - CGFloat(row) * h
            pending[row, default: []].append(PendingTrackMarker(id: train.id, train: train, localY: local))
        }

        var result: [Int: [TrackTrainMarker]] = [:]
        for (row, items) in pending {
            var list = items.sorted { $0.localY < $1.localY }
            if list.count == 1 {
                list[0].localY = max(11, min(h - 11, list[0].localY))
            } else {
                let gap: CGFloat = 19
                for i in 1..<list.count {
                    if list[i].localY - list[i - 1].localY < gap {
                        list[i].localY = list[i - 1].localY + gap
                    }
                }
                if let last = list.last?.localY, last > h - 11 {
                    let shift = last - (h - 11)
                    for i in list.indices { list[i].localY -= shift }
                }
                if let first = list.first?.localY, first < 11 {
                    let shift = 11 - first
                    for i in list.indices { list[i].localY += shift }
                }
            }
            result[row] = list.map { TrackTrainMarker(id: $0.id, localY: $0.localY, train: $0.train) }
        }
        return result
    }
}

// MARK: - 线路头图卡片

struct LineHero: View {
    let route: MetroRoute
    let term: (from: String, to: String)
    let total: Int
    let openCount: Int
    let reserved: Int
    let openInfo: OpenInfo?
    let note: String
    var express: ExpressRouteInfo? = nil

    private var showsName: Bool {
        if route.name == "\(route.badge)号线" { return false }
        if route.badge == "GF" || route.badge == "APM" { return false }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 12) {
                MetroSignBadge(badge: route.badge, name: route.name, color: route.color, height: 54)
                VStack(alignment: .leading, spacing: 3) {
                    if showsName {
                        Text(route.name)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                    }
                    Text("\(term.from) → \(term.to)")
                        .font(.system(size: showsName ? 14.5 : 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary.opacity(0.94))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    Text(metaText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                Spacer(minLength: 0)
            }
            if !note.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.amber)
                        .padding(.top, 2)
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let ex = express {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.amber)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("快慢车混跑 · 快车停靠 \(ex.stops.count) 站")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary.opacity(0.9))
                        if let n = ex.note {
                            Text(n)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, tint: Color(hex: route.color), radius: 14)
    }

    private var metaText: String {
        var parts: [String] = ["共 \(total) 站", "已运营 \(openCount) 站"]
        if reserved > 0 {
            var s = "预留 \(reserved) 站"
            if let oi = openInfo { s += " · \(oi.label)开通" }
            parts.append(s)
        }
        return parts.joined(separator: " · ")
    }
}

struct TrackTrainMarker: Identifiable {
    let id: String
    var localY: CGFloat
    let train: LiveTrainSegment
}

private struct PendingTrackMarker {
    let id: String
    let train: LiveTrainSegment
    var localY: CGFloat
}

// MARK: - 实时运行列车区间卡片

struct LiveTrainsCard: View {
    let route: MetroRoute
    let dir: Int
    let directionLabel: String
    let live: LineLive?
    let loading: Bool
    let now: Date
    var showExpress: Bool = false
    var onToast: (String) -> Void = { _ in }
    @ObservedObject private var tracker = LiveActivityManager.shared

    private var lineColor: Color { Color(hex: route.color) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                Text("实时列车")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                if let live = live, live.supported, live.error == nil, live.source == .backup {
                    Text("备用接口")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Theme.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.amber.opacity(0.18)))
                }
                if let live = live, live.supported, live.error == nil, !live.trains.isEmpty {
                    Text("\(directionLabel) · \(live.trains.count) 列")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let live = live, live.supported, live.error == nil, !(loading && live.trains.isEmpty) {
                    Text((live.source == .backup ? "备用 · " : "") + "更新 \(MetroTime.hms(live.fetchedAt))")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if let info = tracker.trackedInfo, info.routeId == route.id, !info.state.isStationMode {
                trackingBanner(info)
            }

            if let live = live, live.supported {
                if let err = live.error {
                    placeholder("\(err)，已回退离线时刻表")
                } else if live.trains.isEmpty {
                    if loading {
                        placeholder("正在联网获取列车位置…")
                    } else {
                        placeholder(MetroRealtimeArr.isOutsideServiceHours(routeId: route.id, now: now) ? "当前已收车，暂无运行中列车" : "当前暂无运行中列车")
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(live.trains) { train in
                                trainChip(train)
                            }
                        }
                    }
                }
            } else if let live = live, !live.supported {
                placeholder("该线路暂未接入实时列车位置")
            } else {
                placeholder(loading ? "正在联网获取列车位置…" : "暂无实时列车位置")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 18, tint: lineColor, radius: 12)
    }

    private func trackingBanner(_ info: TrackedTrainInfo) -> some View {
        let t = info.state
        let summary: String = {
            if t.status == "finished" { return "本趟列车已结束运营" }
            if t.status == "lost" { return "正在重新定位列车…" }
            if !t.message.isEmpty { return "\(t.headline) · \(t.message)" }
            return t.headline
        }()
        return HStack(spacing: 7) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(lineColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("灵动岛追踪中 · \(info.trainNo)")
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
                onToast("已停止追踪 \(info.trainNo)")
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

    private var dotColor: Color {
        if let live = live, live.supported, live.error == nil, !live.trains.isEmpty { return Theme.green }
        return Theme.textTertiary
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 1)
    }

    private func trainChip(_ train: LiveTrainSegment) -> some View {
        let isTracking = tracker.isTracking(routeId: route.id, trainId: train.id)
            || tracker.isTracking(routeId: route.id, trainNo: train.trainNo)
        return Button {
            handleTrackTap(train, isTracking: isTracking)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "tram.fill")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(lineColor)
                Text(train.text)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary.opacity(0.94))
                    .lineLimit(1)
                if train.isShortTurn {
                    Text("小交路 · 终到\(train.terminal)")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(hex: "#0a84ff")))
                }
                if showExpress {
                    Text(train.isExpress ? "快车" : "慢车")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(train.isExpress ? Color(hex: "#1c1300") : Theme.textSecondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(train.isExpress ? Color(hex: "#ffb020") : Theme.softFill)
                        )
                }
                Rectangle()
                    .fill(lineColor.opacity(0.26))
                    .frame(width: 0.8, height: 13)
                    .padding(.horizontal, 1)
                HStack(spacing: 2) {
                    Image(systemName: isTracking ? "dot.radiowaves.left.and.right" : "scope")
                        .font(.system(size: 9, weight: .bold))
                    Text(isTracking ? "追踪中" : "追踪")
                        .font(.system(size: 10.5, weight: .heavy))
                        .lineLimit(1)
                }
                .foregroundStyle(isTracking ? Color.white : lineColor)
                .padding(.horizontal, 5)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isTracking ? lineColor : lineColor.opacity(0.13))
                )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isTracking ? lineColor.opacity(0.12) : Theme.softFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isTracking ? lineColor : lineColor.opacity(0.42), lineWidth: isTracking ? 1.4 : 0.8)
            )
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isTracking)
    }

    private func handleTrackTap(_ train: LiveTrainSegment, isTracking: Bool) {
        if isTracking {
            tracker.stopTracking()
            onToast("已停止追踪 \(train.trainNo)")
            return
        }
        guard tracker.isSupported else {
            onToast("请先在 设置 > 羊城出行 中开启「实时活动」")
            return
        }
        if tracker.startTracking(route: route, dir: dir, directionLabel: directionLabel, train: train, now: Date()) {
            onToast("已开始追踪 \(train.trainNo) · 灵动岛实时显示")
        } else {
            onToast("开启追踪失败，请稍后重试")
        }
    }
}

// MARK: - 站点行（左侧轨道 + 右侧联网实时等待时间）

enum StationEtaState {
    case live(Double)
    case timetable(Double)
    case muted(String)
    case loading
}

struct StationRow: View {
    static let rowHeight: CGFloat = 50
    private static let railWidth: CGFloat = 44
    private static let railCenterX: CGFloat = 20

    let row: RouteRow
    let isLast: Bool
    let colorHex: String
    var lineFgHex: String = "#1c1c1e"
    let eta: StationEtaState
    var showExpress: Bool = false
    var isExpressStop: Bool = false
    var markers: [TrackTrainMarker] = []

    private var expressTag: some View {
        Text("快")
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(Color(hex: "#1c1300"))
            .frame(width: 15, height: 15)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(hex: "#ffb020")))
    }

    private var localTag: some View {
        Text("慢")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 15, height: 15)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.softFill))
    }

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            rail
            HStack(spacing: 4) {
                Text(row.name)
                    .font(.system(size: 15.5, weight: row.open ? .semibold : .medium))
                    .foregroundStyle(row.open ? Theme.textPrimary : Theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                if row.open && !row.transfers.isEmpty {
                    ForEach(row.transfers) { t in
                        StationCodePill(
                            lineBadge: t.badge,
                            color: t.color,
                            fg: t.fg,
                            code: TransitData.shared.stationCode(
                                routeId: TransitData.shared.resolveTransferRoute(lineId: t.id, stationName: row.name),
                                station: row.name
                            ),
                            height: 18
                        )
                    }
                }
                if !row.tag.isEmpty {
                    Text(row.tag)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(row.tagType == "soon" ? Theme.amber : Theme.textTertiary)
                        .lineLimit(1)
                }
                if showExpress && row.open {
                    if isExpressStop { expressTag } else { localTag }
                }
            }
            Spacer(minLength: 4)
            etaView
        }
        .padding(.horizontal, 12)
        .frame(height: Self.rowHeight)
    }

    private var rail: some View {
        let lineColor = row.open ? Color(hex: colorHex).opacity(0.55) : Theme.textTertiary.opacity(0.25)
        let dotColor = row.open ? Color(hex: colorHex) : Theme.textTertiary.opacity(0.25)
        let ringColor = row.open ? Theme.card : Theme.card.opacity(0.5)
        let h = Self.rowHeight
        let cx = Self.railCenterX
        return ZStack(alignment: .topLeading) {
            if row.index > 0 {
                Rectangle()
                    .fill(lineColor)
                    .frame(width: 2, height: h / 2 - 4)
                    .position(x: cx, y: h / 4 - 2)
            }
            if !isLast {
                Rectangle()
                    .fill(lineColor)
                    .frame(width: 2, height: h / 2 - 4)
                    .position(x: cx, y: h * 3 / 4 + 2)
            }
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .overlay(Circle().stroke(ringColor, lineWidth: 1.3))
                .overlay(
                    Circle()
                        .stroke(showExpress && isExpressStop && row.open ? Color(hex: "#ffb020") : Color.clear, lineWidth: 1.6)
                        .padding(-2)
                )
                .position(x: cx, y: h / 2)
            ForEach(markers) { marker in
                TrackTrainMarkerView(
                    train: marker.train,
                    lineColor: Color(hex: colorHex),
                    lineFg: Color(hex: lineFgHex),
                    showExpress: showExpress
                )
                .position(x: cx, y: marker.localY)
            }
        }
        .frame(width: Self.railWidth, height: h)
    }

    @ViewBuilder
    private var etaView: some View {
        switch eta {
        case .live(let waitSec):
            if waitSec <= 5 {
                Text("即将到站")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.amber)
            } else {
                Text(Fmt.rowWait(waitSec))
                    .font(.system(size: 13.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.eta)
                    .contentTransition(.numericText(countsDown: true))
            }
        case .timetable(let waitSec):
            VStack(alignment: .trailing, spacing: 0) {
                Text(waitSec <= 5 ? "即将到站" : Fmt.rowWait(waitSec))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .contentTransition(.numericText(countsDown: true))
                Text("时刻表")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
        case .muted(let text):
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
        case .loading:
            Text("获取中")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

// MARK: - 左侧轨道上的实时列车标记（所在区间 + 快慢车 / 小交路）

struct TrackTrainMarkerView: View {
    let train: LiveTrainSegment
    let lineColor: Color
    let lineFg: Color
    let showExpress: Bool

    var body: some View {
        HStack(spacing: 2) {
            if showExpress {
                Text(train.isExpress ? "快" : "慢")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(train.isExpress ? Color(hex: "#1c1300") : lineFg)
                    .frame(height: 13)
                    .padding(.horizontal, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(train.isExpress ? Color(hex: "#ffb020") : lineColor)
                    )
            } else {
                Image(systemName: "tram.fill")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(lineColor)
                    .frame(width: train.isShortTurn ? 13 : 16, height: 13)
            }
            if train.isShortTurn {
                Text("小交路")
                    .font(.system(size: 7.5, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(height: 13)
                    .padding(.horizontal, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Color(hex: "#0a84ff"))
                    )
            }
        }
        .padding(2)
        .background(Capsule(style: .continuous).fill(Theme.card.opacity(0.97)))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(lineColor.opacity(0.55), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.12), radius: 1.5, y: 0.5)
        .fixedSize()
    }
}

// MARK: - 到站轨道动画

struct TrainIcon: View {
    let bodyColor: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [bodyColor, bodyColor.opacity(0.72)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Theme.card)
                    .frame(width: 9, height: 7)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Theme.card)
                    .frame(width: 9, height: 7)
            }
            .offset(y: -2)
            HStack(spacing: 7) {
                Capsule().fill(Theme.card.opacity(0.65)).frame(width: 6, height: 2)
                Capsule().fill(Theme.card.opacity(0.65)).frame(width: 6, height: 2)
            }
            .offset(y: 6)
        }
    }
}

struct ArrivalTrack: View {
    let progress: CGFloat
    let color: Color
    let near: Bool
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let trackY = h * 0.64
            let p = max(0, min(1, progress))
            let trainX: CGFloat = 20 + (w - 42) * p

            ZStack(alignment: .topLeading) {
                HStack(spacing: 6) {
                    ForEach(0..<24, id: \.self) { _ in
                        Capsule()
                            .fill(Theme.textTertiary.opacity(0.28))
                            .frame(width: 5, height: 3)
                    }
                }
                .frame(width: w, height: 3, alignment: .leading)
                .offset(y: trackY - 1.5)

                Circle()
                    .fill(active ? Theme.green : Theme.textTertiary.opacity(0.35))
                    .frame(width: 9, height: 9)
                    .position(x: w - 6, y: trackY)

                TrainIcon(bodyColor: active ? Theme.textPrimary : Theme.textTertiary.opacity(0.45))
                    .frame(width: 38, height: 22)
                    .position(x: trainX, y: trackY - 2)
                    .animation(.spring(response: 0.9, dampingFraction: 0.85), value: p)
            }
        }
    }
}