import SwiftUI

struct StationSheetView: View {
    let routeId: String
    let index: Int
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    var onDirChange: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sDir: Int
    @State private var feedback: Int = 0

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
                Text("站点不存在").foregroundStyle(.white)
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
                                .foregroundStyle(.white)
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

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        ArrivalHeroCard(route: route, routeId: routeId, index: index, dir: sDir, now: context.date)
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
    }
}

// MARK: - 大号到站倒计时卡片

struct ArrivalHeroCard: View {
    let route: MetroRoute
    let routeId: String
    let index: Int
    let dir: Int
    let now: Date

    var body: some View {
        let info = ScheduleEngine.arrInfo(routeId, index, dir, now)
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
                    .foregroundStyle(Color.white.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }

            ArrivalTrack(progress: prog, color: Color(hex: route.color), near: info.near, active: run)
                .frame(height: 46)

            if !info.clockTimes.isEmpty {
                HStack(spacing: 6) {
                    Text("近三班")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(Array(info.clockTimes.enumerated()), id: \.offset) { i, t in
                        Text(t)
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(i == 0 ? Theme.eta : Color.white.opacity(0.86))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(i == 0 ? Color(hex: "#12a36d").opacity(0.26) : Color.white.opacity(0.08)))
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
        if info.status == "closed" { return "今日已收车" }
        if !info.ok { return "暂无数据" }
        return "下一班到站"
    }
}

struct BigCountdownView: View {
    let info: ArrInfo

    var body: some View {
        Group {
            if info.status == "before" {
                // 距首班车：使用苹果原生倒计时文本 Text(timerInterval:countsDown:)
                CountdownTimerText(seconds: info.waitSec, size: 52, weight: .semibold, color: .white)
            } else if info.status == "closed" {
                Text(info.waitBig.isEmpty ? "已收车" : info.waitBig)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            } else if info.waitSec <= 5 {
                Text("即将到站")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Theme.amber)
            } else {
                CountdownTimerText(seconds: info.waitSec, size: 64, weight: .semibold, color: .white)
            }
        }
    }
}

/// 苹果官方 API 倒计时：SwiftUI Text(timerInterval:countsDown:showsHours:)
/// 由系统时钟驱动逐秒刷新，不依赖视图手动刷新，样式与锁屏计时器一致
struct CountdownTimerText: View {
    let seconds: Double
    var size: CGFloat = 60
    var weight: Font.Weight = .semibold
    var color: Color = .white

    var body: some View {
        let start = Date()
        let end = start.addingTimeInterval(max(1, seconds))
        Text(timerInterval: start...end, countsDown: true, showsHours: false)
            .font(.system(size: size, weight: weight))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(.numericText(countsDown: true))
            .animation(.snappy(duration: 0.25), value: Int(seconds.rounded()))
    }
}

// MARK: - 换乘直达

struct TransferRow: View {
    let transfers: [LineRef]
    let stationName: String
    let onPick: (LineRef) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("换乘直达")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            ForEach(transfers) { t in
                Button {
                    onPick(t)
                } label: {
                    LineBadge(text: t.badge, color: t.color, fg: t.fg, size: 34)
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

    var body: some View {
        let active = LiveActivityManager.shared.isActive(station: station)
        Button {
            let now = Date()
            let info = ScheduleEngine.arrInfo(routeId, index, dir, now)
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
                    .foregroundStyle(active ? Color(hex: "#34d399") : Theme.textTertiary)
            }
            .foregroundStyle(.white)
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

    var body: some View {
        let list = TransitData.shared.exits(for: station)
        let shown = (expanded || list.count <= collapsedCount + 2) ? list : Array(list.prefix(collapsedCount))

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "door.left.hand.open")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("出入口")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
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
                        ExitDetailRow(ex: ex)
                        if i < shown.count - 1 {
                            Divider()
                                .overlay(Color.white.opacity(0.08))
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
                Text("出入口数据更新于 \(updated)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 22, radius: 14)
    }
}

private struct ExitDetailRow: View {
    let ex: StationExit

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
                    .foregroundStyle(.white)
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
        }
        .padding(.vertical, 9)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}