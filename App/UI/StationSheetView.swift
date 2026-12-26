import SwiftUI
import MapKit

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
                // 距首班车：苹果原生倒计时文本 Text(timerInterval:) + 秒表环动画
                HStack(alignment: .center, spacing: 12) {
                    StopwatchRing(remaining: info.waitSec, size: 50, color: Color(hex: "#64D2FF"))
                    CountdownTimerText(seconds: info.waitSec, size: 52, weight: .semibold, color: .white)
                }
            } else if info.status == "closed" {
                Text(info.waitBig.isEmpty ? "已收车" : info.waitBig)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            } else if info.waitSec <= 5 {
                HStack(alignment: .center, spacing: 12) {
                    StopwatchRing(remaining: 5, size: 50, color: Theme.amber)
                    Text("即将到站")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(Theme.amber)
                        .contentTransition(.numericText())
                }
            } else {
                HStack(alignment: .center, spacing: 14) {
                    StopwatchRing(remaining: info.waitSec, size: 58, color: Theme.eta)
                    CountdownTimerText(seconds: info.waitSec, size: 64, weight: .semibold, color: .white)
                }
            }
        }
    }
}

/// 秒表环动画：圆环随剩余时间平滑收缩，内圈「秒针」每秒旋转一圈（TimelineView(.animation) 逐帧驱动）
struct StopwatchRing: View {
    let remaining: Double
    var size: CGFloat = 50
    var color: Color = Theme.accent

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: remaining <= 0)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let frac = t - t.rounded(.down)                // 当前这一秒的进度 0 → 1
            let start = max(1, remaining)
            let smoothLeft = max(0, start - frac)         // 平滑递减的剩余秒
            let progress = min(1, max(0, smoothLeft / start))
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0.02, progress)))
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                // 秒针：每秒顺时针扫一圈，模拟秒表
                Capsule()
                    .fill(color)
                    .frame(width: 2.2, height: size * 0.34)
                    .offset(y: -size * 0.17)
                    .rotationEffect(.degrees(frac * 360))
                Circle()
                    .fill(Color.white)
                    .frame(width: 4, height: 4)
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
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
                        ExitDetailRow(ex: ex) {
                            let exact = d.hasExactExitCoord(station: station, exit: ex.e)
                            if let c = d.exitCoord(station: station, exit: ex.e) {
                                photoTarget = ExitPhotoTarget(code: ex.e, coord: c, exact: exact)
                            }
                        }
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
                    photoTarget = ExitPhotoTarget(code: code, coord: c, exact: exact)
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

            Button(action: onPhoto) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("查看 \(ex.e) 出口照片")
        }
        .padding(.vertical, 9)
    }
}

// MARK: - 出口照片（Apple 地图 Look Around 街景）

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
    @State private var scene: MKLookAroundScene? = nil
    @State private var loading = true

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
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(target.exact ? "按出口位置查看 Apple 地图 Look Around 街景" : "该出口暂无精确坐标，按站点位置查看街景")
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

                ZStack {
                    if let s = scene {
                        LookAroundPreview(initialScene: s, allowsMotion: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if loading {
                        VStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("正在获取 Apple 地图街景…")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VStack(spacing: 12) {
                            Map(initialPosition: .region(MKCoordinateRegion(
                                center: target.coord,
                                span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)
                            ))) {
                                Marker("\(station) \(exitTitle)", coordinate: target.coord)
                                    .tint(Theme.accent)
                            }
                            .interactionModes([])
                            .frame(height: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            Text("该位置暂无 Apple 街景照片，已显示出口地图位置；可点下方按钮在 Apple 地图中查看")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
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

                Text("街景照片来自 Apple 地图 Look Around 公开数据，仅供参考，以现场为准")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.bottom, 14)
            }
        }
        .task { await loadScene() }
    }

    private func loadScene() async {
        let req = MKLookAroundSceneRequest(coordinate: target.coord)
        let s = try? await req.scene
        await MainActor.run {
            scene = s
            loading = false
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