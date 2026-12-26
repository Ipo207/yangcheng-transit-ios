import SwiftUI
import CoreLocation
import UIKit

func busBadgeText(_ id: String) -> String {
    if id.hasSuffix("路") && id.count > 1 { return String(id.dropLast()) }
    return id
}

// MARK: - 公交线路列表（全市）

struct BusListView: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    @State private var query: String = ""
    @State private var showNearby = false
    @State private var debugCenter: CLLocationCoordinate2D? = nil

    var body: some View {
        let d = TransitData.shared
        let all = d.busData.lines
        let results = d.searchBusLines(query)
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(
                        kicker: "GUANGZHOU BUS",
                        title: "公交线路",
                        sub: "\(all.count) 条线路 · 实时到站 · 离线库 \(d.busData.updated)"
                    )

                    searchBar

                    nearbyCard

                    HStack(alignment: .firstTextBaseline) {
                        Text(searching ? "搜索结果" : "全部线路")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(searching ? "找到 \(results.count) 条" : "共 \(all.count) 条")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 4)

                    if results.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "bus.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(Theme.textTertiary)
                            Text("没有找到匹配的线路")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Text("试试输入线路号（如 38、B1）或站名（如 天河体育中心）")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textTertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(results) { line in
                                Button {
                                    app.openBus(line.id)
                                } label: {
                                    BusRouteCard(line: line, fav: favs.isFav(id: line.id, name: line.name))
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                    }

                    Text("线路与站点来自车来了公开接口离线库；进入线路页可看每站实时到站，或从「附近公交站」查看各线路到站时间。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showNearby) {
            NearbyBusStopsSheet(fixedCenter: debugCenter ?? debugFixedCenter, app: app)
        }
        .onAppear {
            #if DEBUG
            if debugFixedCenter != nil {
                showNearby = true
            }
            #endif
        }
    }

    /// 截图脚本专用：`-nearbyBus` 时固定到天河体育中心附近，不请求系统定位
    private var debugFixedCenter: CLLocationCoordinate2D? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-nearbyBus") {
            return CLLocationCoordinate2D(latitude: 23.1357, longitude: 113.3245)
        }
        #endif
        return nil
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            TextField("搜线路号或站名，如 38 / B1 / 天河体育中心", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .submitLabel(.search)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .glassCard(corner: 22, tint: Color(hex: "#12a36d"), radius: 12)
    }

    private var nearbyCard: some View {
        Button {
            showNearby = true
        } label: {
            HStack(spacing: 11) {
                Image(systemName: "location.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(hex: "#12a36d"))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color(hex: "#12a36d").opacity(0.16)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("附近公交站 · 实时到站")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("定位后查看步行范围内的站台与各线路到站时间")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(14)
            .glassCard(corner: 24, tint: Color(hex: "#12a36d"), radius: 14)
        }
        .buttonStyle(PressableStyle())
    }
}

struct BusRouteCard: View {
    let line: BusLine
    let fav: Bool

    var body: some View {
        let d = line.dirs.first
        let loop = d?.loop == true
        HStack(spacing: 12) {
            LineBadge(text: busBadgeText(line.id), color: "#12a36d", fg: "#ffffff", size: 46)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(line.name)
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if fav { Pill(text: "已收藏", style: .green) }
                }
                if let d = d {
                    Text(loop ? "环线 · \(d.from)" : "\(d.from) → \(d.to)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 6) {
                Pill(text: line.dirs.count > 1 ? "双向" : "环线")
                if let d = d, !d.first.isEmpty {
                    Text("\(d.first)–\(d.last)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(14)
        .glassCard(corner: 26, tint: Color(hex: "#12a36d"), radius: 14)
    }
}

// MARK: - 公交详情（每站实时到站）

struct BusDetailView: View {
    let lineId: String
    @ObservedObject var favs: FavoritesStore
    @Environment(\.dismiss) private var dismiss
    @State private var dirIdx: Int = 0
    @State private var feedback: Int = 0
    @StateObject private var rt = BusRealtimeModel()

    var body: some View {
        Group {
            if let line = TransitData.shared.busLine(id: lineId) {
                content(line: line)
            } else {
                NotFoundView()
            }
        }
    }

    private func bindRealtime(_ dir: BusDir) {
        guard let lid = dir.lineId, !lid.isEmpty,
              let sids = dir.sids, sids.count == dir.stops.count else {
            rt.bind([])
            return
        }
        let pairs = (0..<dir.stops.count).map {
            BusETAQuery(lineId: lid, sid: sids[$0], order: $0 + 1)
        }
        rt.bind(pairs)
    }

    /// 方向切换用的短终点名（去掉括号补充说明，最多 7 字）
    private func dirShortName(_ d: BusDir) -> String {
        var s = d.to
        if let r = s.range(of: "（") ?? s.range(of: "(") { s = String(s[..<r.lowerBound]) }
        if s.count > 7 { s = String(s.prefix(7)) + "…" }
        return s
    }

    private var rtShortStatus: String {
        if let err = rt.errorText { return err }
        if let t = rt.updatedAt { return "更新于 \(BusTimeFmt.clock(t))" }
        return rt.loading ? "获取中…" : "准备中"
    }

    private func content(line: BusLine) -> some View {
        let dirs = line.dirs
        let safeIdx = min(max(0, dirIdx), max(0, dirs.count - 1))
        let dir = dirs[safeIdx]
        let loop = dir.loop == true
        let isFav = favs.isFav(id: line.id, name: line.name)
        let lid = dir.lineId ?? ""

        return ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    busHeader(line: line, dir: dir, dirs: dirs, safeIdx: safeIdx, loop: loop)
                    listHeader(dir: dir, loop: loop)
                    stationList(dir: dir, lid: lid, loop: loop)
                    Text("实时到站来自车来了公开接口，每 15 秒自动刷新；首末班与票价来自离线线路库。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 4)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, 18)
                .padding(.top, 2)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .top) {
                GlassNavBar(
                    title: "",
                    badge: { EmptyView() },
                    right: {
                        Button {
                            favs.toggleFav(FavEntry(routeId: line.id, name: line.name, type: "bus", badge: line.id, color: "#12a36d", fg: "#ffffff"))
                            feedback += 1
                        } label: {
                            Image(systemName: isFav ? "star.fill" : "star")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(isFav ? Theme.amber : Theme.textTertiary)
                                .symbolEffect(.bounce, value: feedback)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    },
                    onBack: { dismiss() }
                )
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { bindRealtime(dir) }
        .onDisappear { rt.stop() }
        .onChange(of: dirIdx) { _, newVal in
            let idx = min(max(0, newVal), max(0, dirs.count - 1))
            if idx < dirs.count { bindRealtime(dirs[idx]) }
        }
    }

    private func busHeader(line: BusLine, dir: BusDir, dirs: [BusDir], safeIdx: Int, loop: Bool) -> some View {
        var metas: [String] = []
        if !dir.first.isEmpty { metas.append("首班 \(dir.first)") }
        if !dir.last.isEmpty { metas.append("末班 \(dir.last)") }
        if let p = dir.price, !p.isEmpty { metas.append("票价 \(p)") }
        let items: [String] = dirs.prefix(2).enumerated().map { i, dd in
            "\(i == 0 ? "去程" : "回程") 往\(dirShortName(dd))"
        }
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                LineBadge(text: busBadgeText(line.id), color: "#12a36d", fg: "#ffffff", size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(line.name)
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(loop ? "环线 · \(dir.from)" : "\(dir.from) → \(dir.to)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                Spacer(minLength: 0)
            }

            if dirs.count > 1 {
                GlassSegmented(
                    items: items,
                    index: Binding(
                        get: { safeIdx },
                        set: { v in
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { dirIdx = v }
                        }
                    )
                )
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let st = ScheduleEngine.busStatus(dir, now: context.date)
                HStack(spacing: 6) {
                    LiveDot(kind: st.kind)
                    Text(st.text)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(st.kind == "off" ? Theme.textSecondary : Theme.textPrimary.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
            }

            if !metas.isEmpty {
                Text(metas.joined(separator: "  ·  "))
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 26, tint: Color(hex: "#12a36d"), radius: 18)
    }

    private func listHeader(dir: BusDir, loop: Bool) -> some View {
        HStack(spacing: 6) {
            Text("共 \(dir.stops.count) 站")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            if loop {
                Text("环线")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 6)
            Circle()
                .fill(rt.errorText != nil ? Theme.amber : (rt.updatedAt != nil ? Theme.green : Theme.textTertiary))
                .frame(width: 6, height: 6)
            Text(rtShortStatus)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(rt.errorText != nil ? Theme.amber : Theme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Button {
                Task { await rt.refreshOnce() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(hex: "#12a36d"))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.card2))
            }
            .buttonStyle(PressableStyle())
            .disabled(rt.loading)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    private func stationList(dir: BusDir, lid: String, loop: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(dir.stops.enumerated()), id: \.offset) { i, name in
                BusStopRow(
                    index: i,
                    name: name,
                    isFirst: i == 0,
                    isLast: i == dir.stops.count - 1,
                    loop: loop,
                    eta: rt.etas["\(lid)#\(i + 1)"],
                    hasRealtime: !lid.isEmpty,
                    loading: rt.loading
                )
                if i < dir.stops.count - 1 {
                    Rectangle()
                        .fill(Theme.separator)
                        .frame(height: 0.5)
                        .padding(.leading, 36)
                }
            }
        }
        .padding(.vertical, 2)
        .glassCard(corner: 24, tint: Color(hex: "#12a36d"), radius: 16)
    }
}

struct BusStopRow: View {
    let index: Int
    let name: String
    let isFirst: Bool
    let isLast: Bool
    let loop: Bool
    var eta: BusStopETA? = nil
    var hasRealtime: Bool = false
    var loading: Bool = false

    var body: some View {
        let green = Color(hex: "#12a36d")
        HStack(alignment: .center, spacing: 8) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(green.opacity(isFirst ? 0 : 0.32))
                    .frame(width: 2, height: 10)
                Circle()
                    .fill(green)
                    .frame(width: isFirst || isLast ? 9 : 7, height: isFirst || isLast ? 9 : 7)
                if isLast {
                    Spacer(minLength: 0)
                } else {
                    Rectangle()
                        .fill(green.opacity(0.32))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 12)

            Text(name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 4)

            if hasRealtime {
                BusETALabel(eta: eta, loading: loading)
            } else {
                if !loop && isFirst { Pill(text: "起点站", style: .ring) }
                if !loop && isLast { Pill(text: "终点站", style: .ring) }
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
    }
}

// MARK: - 实时到站文字（每 5 秒走一次倒计时）

struct BusETALabel: View {
    let eta: BusStopETA?
    let loading: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let now = context.date
            if let eta = eta {
                if let secs = eta.secondsToFirst(from: now) {
                    VStack(alignment: .trailing, spacing: 2) {
                        if secs <= 60 {
                            Text(secs <= -45 ? "刚过站" : "即将到站")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Theme.green)
                        } else {
                            Text("\(Int((secs / 60).rounded(.up))) 分钟")
                                .font(.system(size: 15, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(secs <= 180 ? Theme.green : Theme.green)
                        }
                        if eta.buses.count > 1 {
                            Text("还有 \(eta.buses.count - 1) 辆")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)
                        } else if let b = eta.buses.first, let dist = b.distance, dist > 0 {
                            Text(dist >= 1000 ? String(format: "距 %.1f km", Double(dist) / 1000.0) : "距 \(dist) m")
                                .font(.system(size: 10.5))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .multilineTextAlignment(.trailing)
                } else if let pre = eta.preTime {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("预计 \(pre)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.amber)
                            .lineLimit(1)
                        if let tip = eta.tip {
                            Text(tip)
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }
                    }
                    .multilineTextAlignment(.trailing)
                } else {
                    Text((eta.state ?? 0) == -1 ? "待发车" : "—")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                }
            } else if loading {
                ProgressView()
                    .controlSize(.mini)
                    .tint(Theme.textTertiary)
            } else {
                Text("—")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

// MARK: - 附近公交站

struct NearbyBusStopsSheet: View {
    var fixedCenter: CLLocationCoordinate2D? = nil
    @ObservedObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var loc = LocationManager()
    @State private var stops: [NearbyBusStop] = []
    @State private var statusText = "正在获取定位…"
    @State private var subtitle = "步行范围 2.5 km 内的公交站台"
    @State private var selected: BusStopInfo?

    var body: some View {
        ZStack {
            AuroraBackground()
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("附近公交站")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Theme.card2))
                    }
                    .buttonStyle(PressableStyle())
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 10)

                if stops.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "location.magnifyingglass")
                            .font(.system(size: 34))
                            .foregroundStyle(Theme.textTertiary)
                        Text(statusText)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)
                        if loc.status == .denied || loc.status == .restricted {
                            Button("去系统设置开启定位") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .buttonStyle(PressableStyle())
                        }
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(stops) { s in
                                Button {
                                    selected = s.info
                                } label: {
                                    stopRow(s)
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 28)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
        .sheet(item: $selected) { info in
            BusStopSheet(info: info, app: app)
        }
        .onAppear {
            if let c = fixedCenter {
                subtitle = "模拟位置 · 天河体育中心附近 2.5 km"
                load(lat: c.latitude, lon: c.longitude)
            } else {
                loc.request()
            }
        }
        .onChange(of: loc.location) { _, l in
            guard fixedCenter == nil, let l = l else { return }
            load(lat: l.coordinate.latitude, lon: l.coordinate.longitude)
        }
        .onChange(of: loc.status) { _, s in
            if fixedCenter == nil && (s == .denied || s == .restricted) {
                statusText = "未授权定位，无法获取附近站点"
            }
        }
    }

    private func load(lat: Double, lon: Double) {
        let list = TransitData.shared.nearestBusStops(lat: lat, lon: lon, limit: 14, maxDistance: 2500)
        stops = list
        if list.isEmpty {
            statusText = "附近 2.5 km 内没有找到公交站台"
        }
    }

    private func stopRow(_ s: NearbyBusStop) -> some View {
        let lineCount = Set(s.info.refs.map { $0.lineId }).count
        return HStack(spacing: 11) {
            Image(systemName: "bus.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color(hex: "#12a36d"))
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color(hex: "#12a36d").opacity(0.16)))
            VStack(alignment: .leading, spacing: 3) {
                Text(s.info.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(lineCount) 条线路停靠 · 查看实时到站")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                Text(s.distanceText)
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.green)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(13)
        .glassCard(corner: 24, tint: Color(hex: "#12a36d"), radius: 14)
    }
}

// MARK: - 单个站台：经过线路 + 实时到站

struct BusStopSheet: View {
    let info: BusStopInfo
    @ObservedObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var rt = BusRealtimeModel()

    private var rows: [(ref: BusStopRef, line: BusLine, dir: BusDir)] {
        var out: [(ref: BusStopRef, line: BusLine, dir: BusDir)] = []
        let sorted = info.refs.sorted { a, b in
            a.lineId == b.lineId ? a.order < b.order : a.lineId < b.lineId
        }
        for ref in sorted {
            guard let line = TransitData.shared.busLine(id: ref.lineId),
                  ref.dirIndex < line.dirs.count else { continue }
            out.append((ref, line, line.dirs[ref.dirIndex]))
        }
        return out
    }

    var body: some View {
        let lineCount = Set(info.refs.map { $0.lineId }).count
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.name)
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                            Text("\(lineCount) 条线路停靠 · 实时到站每 15 秒刷新")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer(minLength: 6)
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    }

                    HStack(spacing: 8) {
                        Circle()
                            .fill(rt.errorText != nil ? Theme.amber : (rt.updatedAt != nil ? Theme.green : Theme.textTertiary))
                            .frame(width: 7, height: 7)
                        Text(rt.errorText ?? (rt.updatedAt != nil ? "更新于 \(BusTimeFmt.clock(rt.updatedAt!))" : (rt.loading ? "正在获取实时到站…" : "实时到站准备中")))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(rt.errorText != nil ? Theme.amber : Theme.textSecondary)
                        Spacer(minLength: 4)
                        Button {
                            Task { await rt.refreshOnce() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color(hex: "#12a36d"))
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(rt.loading)
                    }
                    .padding(.horizontal, 2)

                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            rowView(row)
                            if row.ref != rows.last?.ref {
                                Rectangle().fill(Theme.separator).frame(height: 1).padding(.leading, 54)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .glassCard(corner: 28, tint: Color(hex: "#12a36d"), radius: 16)

                    Text("到站时间来自车来了公开接口，仅供参考；点击线路可查看全线各站到站时间。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .onAppear {
            let pairs = dedupPairs()
            rt.bind(pairs)
        }
        .onDisappear { rt.stop() }
    }

    private func dedupPairs() -> [BusETAQuery] {
        var seen = Set<String>()
        var out: [BusETAQuery] = []
        for r in rows {
            let key = "\(r.ref.lineId)#\(r.ref.order)"
            if seen.contains(key) { continue }
            seen.insert(key)
            out.append(BusETAQuery(lineId: r.ref.lineId, sid: info.sid, order: r.ref.order))
        }
        return out
    }

    private func rowView(_ row: (ref: BusStopRef, line: BusLine, dir: BusDir)) -> some View {
        Button {
            let id = row.line.id
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                app.openBus(id)
            }
        } label: {
            HStack(spacing: 10) {
                LineBadge(text: busBadgeText(row.line.id), color: "#12a36d", fg: "#ffffff", size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.line.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("往 \(shortStop(row.dir.to))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                BusETALabel(eta: rt.etas["\(row.ref.lineId)#\(row.ref.order)"], loading: rt.loading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}