import SwiftUI

struct LineDetailView: View {
    let routeId: String
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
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
        let labels: [String] = route.ring == true ? ["内环", "外环"] : ["往 \(term.to)", "往 \(term.from)"]
        var note = route.note ?? ""
        if reserved == 0 && route.id == "13" { note = "二期西段已开通 · 全线 \(term.from) ⇄ \(term.to)" }
        if reserved == 0 && route.id == "12" { note = "中段已开通 · 全线 \(term.from) ⇄ \(term.to)" }

        return ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LineHero(route: route, term: term, total: rows.count, openCount: openCount, reserved: reserved, openInfo: openInfo, note: note, express: express)

                    GlassSegmented(items: labels, index: $dirIdx)
                        .sensoryFeedback(.selection, trigger: dirIdx)

                    if let ex = express {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(hex: "#ffb020"))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("快慢车混跑 · 快车停靠 \(ex.stops.count) 站")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                if let n = ex.note {
                                    Text(n)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(corner: 18, tint: Color(hex: "#ffb020"), radius: 10)
                    }

                    HStack(alignment: .firstTextBaseline) {
                        Text("站点与到站时间")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(express == nil ? "右侧为下一班列车到达本站的预估时间" : "「快」快车停靠 ·「慢」慢车停靠")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .padding(.horizontal, 4)

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let now = context.date
                        VStack(spacing: 0) {
                            ForEach(rows) { row in
                                StationRow(
                                    row: row,
                                    isLast: row.index == rows.count - 1,
                                    colorHex: route.color,
                                    info: row.open ? ScheduleEngine.arrInfo(route.id, row.index, dirIdx, now) : nil,
                                    showExpress: express != nil,
                                    isExpressStop: express?.stops.contains(row.name) ?? false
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
                        .glassCard(corner: 28, tint: Color(hex: route.color), radius: 16)
                    }

                    Text("到站时间由首末班车、行车间隔与站间运行时间离线推算，实际以站台显示屏为准 · 点站点查看大号倒计时")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)
                        .safeAreaInset(edge: .top) {
                GlassNavBar(
                    title: route.name,
                    badge: { LineBadge(text: route.badge, color: route.color, fg: route.fg, size: 24) },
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                LineBadge(text: route.badge, color: route.color, fg: route.fg, size: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Text(route.name)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(term.from) → \(term.to)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                MetaChip(text: "共 \(total) 站")
                MetaChip(text: "已运营 \(openCount) 站")
                if reserved > 0 {
                    MetaChip(text: "预留 \(reserved) 站" + (openInfo.map { " · \($0.label)开通" } ?? ""), style: .soon)
                }
                if let ex = express {
                    MetaChip(text: "快慢车 · 快车停靠 \(ex.stops.count) 站", style: .soon)
                }
            }
            if !note.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: "#ffd27a"))
                        .padding(.top, 2)
                    Text(note)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 28, tint: Color(hex: route.color), radius: 18)
    }
}

// MARK: - 站点行（左侧轨道 + 右侧 ETA）

struct StationRow: View {
    let row: RouteRow
    let isLast: Bool
    let colorHex: String
    let info: ArrInfo?
    var showExpress: Bool = false
    var isExpressStop: Bool = false

    private var expressTag: some View {
        Text("快")
            .font(.system(size: 9.5, weight: .heavy))
            .foregroundStyle(Color(hex: "#1c1300"))
            .frame(width: 17, height: 17)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(hex: "#ffb020")))
    }

    private var localTag: some View {
        Text("慢")
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 17, height: 17)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.10)))
    }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            rail
            Text("\(row.index + 1)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(row.name)
                        .font(.system(size: 16, weight: row.open ? .semibold : .medium))
                        .foregroundStyle(row.open ? Color.white : Color.white.opacity(0.4))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if showExpress && row.open {
                        if isExpressStop {
                            expressTag
                        }
                        localTag
                    }
                }
                if !row.transfers.isEmpty || !row.tag.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(row.transfers) { t in
                            StationCodePill(
                                lineBadge: t.badge,
                                color: t.color,
                                fg: t.fg,
                                code: TransitData.shared.stationCode(
                                    routeId: TransitData.shared.resolveTransferRoute(lineId: t.id, stationName: row.name),
                                    station: row.name
                                ),
                                height: 20
                            )
                        }
                        if !row.tag.isEmpty {
                            Pill(text: row.tag, style: row.tagType == "soon" ? .soon : .off)
                        }
                    }
                }
            }
            Spacer(minLength: 4)
            if row.open, let info = info {
                etaView(info)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 58)
    }

    private var rail: some View {
        let lineColor = row.open ? Color(hex: colorHex).opacity(0.55) : Color.white.opacity(0.14)
        return VStack(spacing: 0) {
            Rectangle()
                .fill(lineColor)
                .frame(width: 3, height: 12)
                .opacity(row.index == 0 ? 0 : 1)
            Circle()
                .fill(row.open ? Color(hex: colorHex) : Color.white.opacity(0.18))
                .frame(width: 11, height: 11)
                .overlay(Circle().stroke(Color.white.opacity(row.open ? 0.9 : 0.3), lineWidth: 1.6))
                .overlay(
                    Circle()
                        .stroke(showExpress && isExpressStop && row.open ? Color(hex: "#ffb020") : Color.clear, lineWidth: 2)
                        .padding(-2.5)
                )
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
    }

    @ViewBuilder
    private func etaView(_ info: ArrInfo) -> some View {
        if info.status == "run" {
            if info.waitSec <= 5 {
                Text("即将到站")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.amber)
            } else {
                Text(Fmt.rowWait(info.waitSec))
                    .font(.system(size: 14.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.eta)
                    .contentTransition(.numericText(countsDown: true))
            }
        } else if info.status == "before" {
            Text(Fmt.rowLong(info.waitSec))
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
        } else {
            Text("已收车")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
        }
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
                    .fill(Color(hex: "#16213d"))
                    .frame(width: 9, height: 7)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: "#16213d"))
                    .frame(width: 9, height: 7)
            }
            .offset(y: -2)
            HStack(spacing: 7) {
                Capsule().fill(Color(hex: "#16213d").opacity(0.65)).frame(width: 6, height: 2)
                Capsule().fill(Color(hex: "#16213d").opacity(0.65)).frame(width: 6, height: 2)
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
                            .fill(Color.white.opacity(0.16))
                            .frame(width: 5, height: 3)
                    }
                }
                .frame(width: w, height: 3, alignment: .leading)
                .offset(y: trackY - 1.5)

                Circle()
                    .fill(active ? Color(hex: "#34d399") : Color.white.opacity(0.3))
                    .frame(width: 9, height: 9)
                    .position(x: w - 6, y: trackY)

                TrainIcon(bodyColor: active ? Color(hex: "#dbe7ff") : Color.white.opacity(0.32))
                    .frame(width: 38, height: 22)
                    .position(x: trainX, y: trackY - 2)
                    .animation(.spring(response: 0.9, dampingFraction: 0.85), value: p)
            }
        }
    }
}