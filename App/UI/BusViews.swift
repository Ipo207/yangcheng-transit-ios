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
                .foregroundStyle(.white)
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
                        .foregroundStyle(.white)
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
                        .foregroundStyle(.white)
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

    private var rtStatusText: String {
        if let err = rt.errorText { return err }
        if let t = rt.updatedAt { return "实时到站 · 更新于 \(BusTimeFmt.clock(t))" }
        return rt.loading ? "正在获取实时到站…" : "实时到站准备中"
    }

    private var realtimeBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(rt.errorText != nil ? Theme.amber : (rt.updatedAt != nil ? Theme.green : Theme.textTertiary))
                .frame(width: 7, height: 7)
            Text(rtStatusText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(rt.errorText != nil ? Theme.amber : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button {
                Task { await rt.refreshOnce() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .bold))
                    Text(rt.loading ? "刷新中" : "刷新")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(Color(hex: "#12a36d"))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.card2))
            }
            .buttonStyle(PressableStyle())
            .disabled(rt.loading)
        }
        .padding(.horizontal, 4)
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
                VStack(alignment: .leading, spacing: 14) {
                    busHero(line: line, dir: dir, dirs: dirs, safeIdx: safeIdx, loop: loop)

                    realtimeBar

                    HStack(alignment: .firstTextBaseline) {
                        Text("站点与实时到站")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(loop ? "环线循环运行 · 共 \(dir.stops.count) 站" : "共 \(dir.stops.count) 站")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 4)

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
                        }
                    }
                    .padding(.vertical, 4)
                    .glassCard(corner: 28, tint: Color(hex: "#12a36d"), radius: 16)

                    Text("到站时间实时查询自车来了公开接口，每 15 秒自动刷新；首末班、票价来自离线线路库，发车时刻以现场为准。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .top) {
                GlassNavBar(
                    title: line.name,
                    badge: { LineBadge(text: busBadgeText(line.id), color: "#12a36d", fg: "#ffffff", size: 24) },
                    right: {
                        Button {
                            favs.toggleFav(FavEntry(routeId: line.id, name: line.name, type: "bus", badge: line.id, color: "#12a36d", fg: "#ffffff"))
                            feedback += 1
                        } label: {
                            Image(systemName: isFav ? "star.fill" : "star")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(isFav ? Color(hex: "#ffd166") : Color.white)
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

    private func busHero(line: BusLine, dir: BusDir, dirs: [BusDir], safeIdx: Int, loop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                LineBadge(text: busBadgeText(line.id), color: "#12a36d", fg: "#ffffff", size: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.name)
                        .font(.system(size: 27, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(loop ? "环线 · \(dir.from)" : "\(dir.from) → \(dir.to)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }

            if dirs.count > 1 {
                GlassSegmented(
                    items: [
                        "去程 · 往\(shortStop(dirs[0].to))",
                        "回程 · 往\(shortStop(dirs.count > 1 ? dirs[1].to : dirs[0].to))"
                    ],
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
                HStack(spacing: 7) {
                    LiveDot(kind: st.kind)
                    Text(st.text)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(st.kind == "off" ? Theme.textSecondary : Color.white.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
            }

            BusTrackView(active: isBusRunning(dir))
                .frame(height: 42)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if !dir.first.isEmpty { MetaChip(text: "首车 \(dir.first)") }
                    if !dir.last.isEmpty { MetaChip(text: "末车 \(dir.last)") }
                    if let p = dir.price, !p.isEmpty { MetaChip(text: "票价 \(p)") }
                    MetaChip(text: "共 \(dir.stops.count) 站")
                    if loop { MetaChip(text: "环线循环") }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 28, tint: Color(hex: "#12a36d"), radius: 18)
    }

    private func isBusRunning(_ dir: BusDir) -> Bool {
        let st = ScheduleEngine.busStatus(dir)
        return st.kind != "off"
    }
}

struct BusTrackView: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glide = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let y = h * 0.62
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.card2)
                    .frame(height: 4)
                    .offset(y: y)
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: "#12a36d").opacity(0.8), Color(hex: "#34d399").opacity(0.9)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: w * 0.55, height: 4)
                    .offset(y: y)
                Image(systemName: "bus.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(active ? Color.white : Color.white.opacity(0.35))
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(active ? Color(hex: "#12a36d") : Color.white.opacity(0.16))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.6)
                    )
                    .offset(x: glide ? w - 44 : 0, y: y - 21)
                    .animation(
                        active && !reduceMotion
                            ? .easeInOut(duration: 2.4).repeatForever(autoreverses: true)
                            : .default,
                        value: glide
                    )
            }
            .frame(width: w, height: h, alignment: .leading)
        }
        .onAppear { glide = true }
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
        let lineColor = Color(hex: "#12a36d").opacity(0.55)
        HStack(alignment: .center, spacing: 6) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(lineColor)
                    .frame(width: 3, height: 12)
                    .opacity(index == 0 ? 0 : 1)
                Circle()
                    .fill(isFirst || isLast ? Color(hex: "#12a36d") : Color(hex: "#12a36d").opacity(0.55))
                    .frame(width: 11, height: 11)
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1.6))
                if isLast {
                    Spacer(minLength: 0)
                } else {
                    Rectangle()
                        .fill(lineColor)
                        .frame(width: 3)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 14)

            Text("\(index + 1)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 24, alignment: .leading)

            Text(name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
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
        .padding(.horizontal, 12)
        .frame(minHeight: 56)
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
                                .foregroundStyle(secs <= 180 ? Theme.green : Color(hex: "#34d399"))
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
                            .foregroundStyle(.white)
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
                            .foregroundStyle(.white)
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
                    .foregroundStyle(.white)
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
                    .foregroundStyle(Color(hex: "#34d399"))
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
                                .foregroundStyle(.white)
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
                                .foregroundStyle(.white)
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
                                Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1).padding(.leading, 54)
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
                        .foregroundStyle(.white)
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