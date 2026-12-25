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
            LinearGradient(
                colors: [Color(hex: "#0e1730").opacity(0.55), Color(hex: "#060912").opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(route.name) · 第 \(index + 1) 站")
                                .font(.system(size: 12, weight: .bold))
                                .tracking(1.0)
                                .foregroundStyle(Theme.textSecondary)
                            Text(row.name)
                                .font(.system(size: 33, weight: .heavy, design: .rounded))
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
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(isFav ? Color(hex: "#ffd166") : Color.white)
                                .symbolEffect(.bounce, value: feedback)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(.ultraThinMaterial))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.7))
                        }
                        .buttonStyle(PressableStyle())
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
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(i == 0 ? Theme.eta : Color.white.opacity(0.86))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(i == 0 ? Color(hex: "#12a36d").opacity(0.26) : Color.white.opacity(0.08)))
                            .overlay(Capsule().strokeBorder(i == 0 ? Color(hex: "#34d399").opacity(0.5) : Color.white.opacity(0.14), lineWidth: 0.6))
                    }
                }
            } else if !info.clockText.isEmpty {
                Text(info.clockText)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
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
                Text(Fmt.longApp(info.waitSec))
                    .font(.system(size: 36, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy(duration: 0.25), value: info.waitSec)
            } else if info.status == "closed" {
                Text(info.waitBig.isEmpty ? "已收车" : info.waitBig)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.86))
            } else if info.waitSec <= 5 {
                Text("即将到站")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.amber)
            } else {
                runView
            }
        }
    }

    private var runView: some View {
        let total = Int(info.waitSec.rounded())
        let m = total / 60
        let r = total % 60
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            if m > 0 {
                Text("\(m)")
                    .font(.system(size: 62, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                Text("分")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.trailing, 4)
                Text(Fmt.pad2(r))
                    .font(.system(size: 62, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                Text("秒")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("\(r)")
                    .font(.system(size: 62, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                Text("秒")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .foregroundStyle(.white)
        .animation(.snappy(duration: 0.25), value: total)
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