import SwiftUI

struct BusListView: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        let d = TransitData.shared
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(
                        kicker: "GUANGZHOU BUS",
                        title: "公交线路",
                        sub: "\(d.busData.lines.count) 条线路 · 首末班与站点 · 数据 \(d.busData.updated)"
                    )
                    LazyVStack(spacing: 12) {
                        ForEach(d.busData.lines) { line in
                            Button {
                                app.openBus(line.id)
                            } label: {
                                BusRouteCard(line: line, fav: favs.isFav(id: line.id, name: line.name))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    Text("公交站点与首末班为离线整理数据，发车时刻以现场为准。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 92) }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct BusRouteCard: View {
    let line: BusLine
    let fav: Bool

    var body: some View {
        let d = line.dirs.first
        let loop = d?.loop == true
        HStack(spacing: 12) {
            LineBadge(text: line.id, color: "#12a36d", fg: "#ffffff", size: 46)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(line.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    if fav { Pill(text: "已收藏", style: .green) }
                }
                if let d = d {
                    Text(loop ? "环线 · \(d.from)" : "\(d.from) → \(d.to)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 6) {
                Pill(text: line.dirs.count > 1 ? "双向" : "环线")
                if let d = d {
                    Text("\(d.first)–\(d.last)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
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

// MARK: - 公交详情

struct BusDetailView: View {
    let lineId: String
    @ObservedObject var favs: FavoritesStore
    @Environment(\.dismiss) private var dismiss
    @State private var dirIdx: Int = 0
    @State private var feedback: Int = 0

    var body: some View {
        Group {
            if let line = TransitData.shared.busData.lines.first(where: { $0.id == lineId }) {
                content(line: line)
            } else {
                NotFoundView()
            }
        }
    }

    private func content(line: BusLine) -> some View {
        let dirs = line.dirs
        let safeIdx = min(max(0, dirIdx), max(0, dirs.count - 1))
        let dir = dirs[safeIdx]
        let loop = dir.loop == true
        let isFav = favs.isFav(id: line.id, name: line.name)

        return ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    busHero(line: line, dir: dir, dirs: dirs, safeIdx: safeIdx, loop: loop)

                    HStack(alignment: .firstTextBaseline) {
                        Text("站点顺序")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(loop ? "环线循环运行" : "共 \(dir.stops.count) 站")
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
                                loop: loop
                            )
                        }
                    }
                    .padding(.vertical, 4)
                    .glassCard(corner: 28, tint: Color(hex: "#12a36d"), radius: 16)

                    Text("首末班为首站发车时间，中途站顺延；发车时刻以现场为准。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 92) }
            .safeAreaInset(edge: .top) {
                GlassNavBar(
                    title: line.name,
                    badge: { LineBadge(text: line.id, color: "#12a36d", fg: "#ffffff", size: 24) },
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
                                .background(Circle().fill(.ultraThinMaterial))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.7))
                        }
                        .buttonStyle(PressableStyle())
                    },
                    onBack: { dismiss() }
                )
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func busHero(line: BusLine, dir: BusDir, dirs: [BusDir], safeIdx: Int, loop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                LineBadge(text: line.id, color: "#12a36d", fg: "#ffffff", size: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.name)
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text(loop ? "环线 · \(dir.from)" : "\(dir.from) → \(dir.to)")
                        .font(.system(size: 13.5, weight: .medium))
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

            HStack(spacing: 6) {
                MetaChip(text: "首车 \(dir.first)")
                MetaChip(text: "末车 \(dir.last)")
                MetaChip(text: "共 \(dir.stops.count) 站")
                if loop { MetaChip(text: "环线循环") }
                Spacer(minLength: 0)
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
                    .fill(Color.white.opacity(0.10))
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
                    .shadow(color: Color(hex: "#12a36d").opacity(active ? 0.7 : 0.0), radius: 8)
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
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 24, alignment: .leading)

            Text(name)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 4)

            if !loop && isFirst {
                Pill(text: "起点站", style: .ring)
            }
            if !loop && isLast {
                Pill(text: "终点站", style: .ring)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
    }
}