import SwiftUI

struct PlannerView: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    @State private var plan: TripPlan? = nil
    @State private var useAlt: Bool = false
    @State private var errText: String = ""
    @State private var pickerTarget: PickerBox? = nil
    @State private var swapAngle: Double = 0
    @State private var feedback: Int = 0

    struct PickerBox: Identifiable {
        let isFrom: Bool
        var id: String { isFrom ? "from" : "to" }
    }

    var body: some View {
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(
                        kicker: "TRIP PLANNER",
                        title: "换乘查询",
                        sub: "纯地铁离线规划 · 同名站按站内换乘计算"
                    )

                    if let current = plan {
                        PlanResultView(plan: current, useAlt: $useAlt) {
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                                plan = nil
                                useAlt = false
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else {
                        formCard
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
                    }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $pickerTarget) { box in
            StationPickerSheet(
                isFrom: box.isFrom,
                other: box.isFrom ? app.planTo : app.planFrom
            ) { name in
                if box.isFrom {
                    app.planFrom = name
                } else {
                    app.planTo = name
                }
                if !app.planFrom.isEmpty && !app.planTo.isEmpty {
                    runPlan(silent: true)
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.card)
        }
        .onAppear {
            if !app.planFrom.isEmpty && !app.planTo.isEmpty && plan == nil {
                runPlan(silent: true)
            }
            #if DEBUG
            // 仅 Debug：供 CI 模拟器截图时直接弹出「选择起点」药丸选站页（-openPicker）
            if ProcessInfo.processInfo.arguments.contains("-openPicker"), plan == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    if pickerTarget == nil { pickerTarget = PickerBox(isFrom: true) }
                }
            }
            #endif
        }
        .onChange(of: app.planNonce) { _, _ in
            plan = nil
            useAlt = false
            runPlan(silent: true)
        }
    }

    // MARK: - 输入表单

    private var formCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    fieldRow(isFrom: true)
                    Rectangle()
                        .fill(Theme.card2)
                        .frame(height: 0.7)
                        .padding(.leading, 22)
                    fieldRow(isFrom: false)
                }
                Button {
                    let tmp = app.planFrom
                    app.planFrom = app.planTo
                    app.planTo = tmp
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) {
                        swapAngle += 180
                    }
                    feedback += 1
                    if !app.planFrom.isEmpty && !app.planTo.isEmpty {
                        runPlan(silent: true)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Theme.card2))
                        .rotationEffect(.degrees(swapAngle))
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.impact(weight: .light), trigger: feedback)
            }

            if !favs.recents.isEmpty {
                recentsRow
            }

            PrimaryButton(title: "规划路线", icon: "arrow.right") {
                runPlan(silent: false)
            }
            .padding(.top, 12)

            if !errText.isEmpty {
                Text(errText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.red)
                    .padding(.top, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .glassCard(corner: 28, radius: 16)
    }

    private func fieldRow(isFrom: Bool) -> some View {
        let name = isFrom ? app.planFrom : app.planTo
        let meta = TransitData.shared.stationMeta(name)
        return Button {
            feedback += 1
            pickerTarget = PickerBox(isFrom: isFrom)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(isFrom ? Theme.green : Theme.red)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text(isFrom ? "起点" : "终点")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    Text(name.isEmpty ? (isFrom ? "点击选择起点" : "点击选择终点") : name)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(name.isEmpty ? Theme.textTertiary : Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                if let m = meta, let first = m.lines.first {
                    LineBadge(text: first.badge, color: first.color, fg: first.fg, size: 28)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var recentsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(favs.recents) { r in
                    Button {
                        app.planFrom = r.from
                        app.planTo = r.to
                        feedback += 1
                        runPlan(silent: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "clock")
                                .font(.system(size: 11, weight: .semibold))
                            Text("\(r.from) → \(r.to)")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(Theme.textPrimary.opacity(0.88))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Theme.card2))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.vertical, 10)
        }
    }

    private func runPlan(silent: Bool) {
        errText = ""
        let from = app.planFrom
        let to = app.planTo
        if from.isEmpty || to.isEmpty {
            errText = "请先选择起点和终点"
            return
        }
        let res = TransitData.shared.planTrip(from: from, to: to)
        if !res.ok {
            errText = res.msg ?? "无法规划"
            withAnimation(.snappy(duration: 0.25)) { plan = nil }
            return
        }
        favs.pushRecent(from: from, to: to)
        feedback += 1
        withAnimation(.spring(response: 0.46, dampingFraction: 0.84)) {
            plan = res
            useAlt = false
        }
    }
}

// MARK: - 规划结果

struct PlanResultView: View {
    let plan: TripPlan
    @Binding var useAlt: Bool
    let onEdit: () -> Void

    private var current: TripPlan {
        if useAlt, let alt = plan.alt {
            return TripPlan(ok: true, msg: nil, legs: alt.legs, totalStops: alt.totalStops, transfers: alt.transfers, from: alt.from, to: alt.to, alt: nil)
        }
        return plan
    }

    var body: some View {
        let p = current
        let fare = TransitData.shared.tripFare(legs: p.legs)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Text(p.from)
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.accent)
                    Text(p.to)
                        .font(.system(size: 22, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(Theme.textPrimary)

                Text("共 \(p.totalStops) 站 · 换乘 \(p.transfers) 次 · 约 \(p.estimateMinutes) 分钟")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)

                if fare.fare > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "yensign.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.green)
                        Text("票价约 ¥\(fare.fare) · 羊城通/乘车码 9.5 折 ¥\(String(format: "%.2f", fare.discount)) · 里程约 \(String(format: "%.1f", fare.km)) 公里")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if plan.alt != nil {
                    GlassSegmented(items: ["少换乘", "少站数"], index: Binding(
                        get: { useAlt ? 1 : 0 },
                        set: { v in
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                                useAlt = (v == 1)
                            }
                        }
                    ))
                    .padding(.top, 3)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(corner: 26, radius: 14)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let now = context.date
                VStack(spacing: 0) {
                    ForEach(Array(p.legs.enumerated()), id: \.element.id) { i, leg in
                        if i > 0 {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Theme.textTertiary.opacity(0.5))
                                    .frame(width: 6, height: 6)
                                Text("\(p.legs[i - 1].name) 换乘 \(leg.name) · 约 4 分钟")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.textSecondary)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)
                            .padding(.leading, 18)
                        }
                        LegCard(
                            leg: leg,
                            info: ScheduleEngine.legETA(leg.routeId, from: leg.from, to: leg.to, now: now)
                        )
                    }
                }
            }

            Text("到站时间为离线推算，换乘步行与候车时间以现场为准")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .frame(maxWidth: .infinity)

            Button(action: onEdit) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                    Text("修改起点终点")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Capsule().fill(Theme.card2))
            }
            .buttonStyle(PressableStyle())
        }
    }
}

struct LegCard: View {
    let leg: PlanLeg
    let info: ArrInfo?

    private func etaInfo() -> (text: String, live: Bool, muted: Bool) {
        guard let info = info, info.ok else {
            return ("暂无时刻数据", false, true)
        }
        if info.status == "run" {
            if info.waitSec <= 5 {
                return ("列车进站中 · 即将到站", true, false)
            }
            return ("下一班 " + Fmt.waitApp(info.waitSec) + "后到站", true, false)
        }
        if info.status == "before" {
            return ("距首班车 " + Fmt.waitApp(info.waitSec), false, true)
        }
        return ("今日已收车 · 明早 \(info.firstText) 首班", false, true)
    }

    var body: some View {
        let e = etaInfo()
        HStack(alignment: .top, spacing: 12) {
            LineBadge(text: leg.badge, color: leg.color, fg: leg.fg, size: 38)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(leg.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 4)
                    Text("\(leg.stops) 站")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.card2))
                }
                Text("\(leg.from) → \(leg.to)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary.opacity(0.9))
                if !leg.via.isEmpty {
                    Text("途经 \(leg.via)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let ex = TransitData.shared.expressInfo(leg.routeId) {
                    let bothExpress = ex.stops.contains(leg.from) && ex.stops.contains(leg.to)
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.amber)
                        Text(bothExpress ? "快慢车混跑 · 起终点均为快车停靠站，可乘快车" : "快慢车混跑 · 本段仅慢车停靠，站站停")
                            .font(.system(size: 11.5))
                            .foregroundStyle(bothExpress ? Theme.amber : Theme.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 6) {
                    LiveDot(kind: e.live ? "" : "off")
                    Text(e.text)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(e.muted ? Theme.textSecondary : Theme.eta)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(e.muted ? Theme.softFill : Color(hex: "#12a36d").opacity(0.18)))
                .padding(.top, 2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, tint: Color(hex: leg.color), radius: 12)
    }
}

// MARK: - 站点选择抽屉

struct StationPickerSheet: View {
    /// 标题：默认按起点/终点显示；出发规划选站时传入自定义标题
    var heading: String? = nil
    let isFrom: Bool
    let other: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""
    @State private var lineFilter: String = "all"

    var body: some View {
        let d = TransitData.shared
        let items = itemsFor(d)
        ZStack {
            Theme.bg.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(heading ?? (isFrom ? "选择起点" : "选择终点"))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("仅列出已开通站点")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Theme.card2))
                    }
                    .buttonStyle(PressableStyle())
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    TextField("搜索站点，如 体育西路", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.textPrimary)
                        .font(.system(size: 15))
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card2))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        lineChip("全部", id: "all", d: d)
                        ForEach(d.metro.routes) { r in
                            lineChip(r.name, id: r.id, d: d)
                        }
                    }
                    .padding(.vertical, 2)
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        if items.isEmpty {
                            Text("没有找到匹配的站点")
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.top, 40)
                                .frame(maxWidth: .infinity)
                        } else {
                            ForEach(items) { it in
                                let primary = primaryLine(for: it)
                                let others = it.lines.filter { l in
                                    guard let p = primary else { return true }
                                    return p.routeId != l.routeId || p.id != l.id
                                }
                                Button {
                                    onPick(it.name)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 10) {
                                        if let first = primary {
                                            // 广州地铁「药丸」：左侧当前线路（筛选线路优先）｜本站官方编号，右侧为换乘线路编号
                                            StationCodePill(
                                                lineBadge: first.badge,
                                                color: first.color,
                                                fg: first.fg,
                                                code: d.stationCode(routeId: first.routeId, station: it.name),
                                                height: 28
                                            )
                                            .frame(minWidth: 74, alignment: .leading)
                                        }
                                        Text(it.name)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                        Spacer(minLength: 4)
                                        HStack(spacing: 4) {
                                            ForEach(Array(others.prefix(3))) { l in
                                                StationCodePill(
                                                    lineBadge: l.badge,
                                                    color: l.color,
                                                    fg: l.fg,
                                                    code: d.stationCode(routeId: l.routeId, station: it.name),
                                                    height: 20
                                                )
                                            }
                                        }
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card2))
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                    }
                    .padding(.bottom, 20)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
        }
        .onAppear {
            #if DEBUG
            // 仅 Debug：供 CI 模拟器截图时直接带搜索词（-pickerQuery 客村）
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-pickerQuery"), i + 1 < args.count {
                query = args[i + 1]
            }
            if let i = args.firstIndex(of: "-pickerLine"), i + 1 < args.count {
                lineFilter = args[i + 1]
            }
            #endif
        }
    }

    /// 列表左侧主药丸：按线路筛选时优先显示被筛选线路的车站编号，右侧再列出换乘线路
    private func primaryLine(for it: StationEntry) -> StationLine? {
        if lineFilter != "all" {
            if let hit = it.lines.first(where: { $0.routeId == lineFilter }) { return hit }
            // 支线（3z / 14z）与其他线路共站时，按所属线路家族（3 / 14）匹配主药丸
            if let r = TransitData.shared.routeById[lineFilter],
               let hit = it.lines.first(where: { $0.id == r.line }) { return hit }
            if let hit = it.lines.first(where: { $0.id == lineFilter }) { return hit }
        }
        return it.lines.first
    }

    private func lineChip(_ title: String, id: String, d: TransitData) -> some View {
        let active = lineFilter == id
        let route = d.routeById[id]
        return Button {
            lineFilter = id
            query = ""
        } label: {
            HStack(spacing: 5) {
                if let r = route {
                    StationCodePill(lineBadge: r.badge, color: r.color, fg: r.fg, height: 20)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? Color.white : Theme.textSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Capsule().fill(active ? Theme.accent : Theme.chipFill))
        }
        .buttonStyle(.plain)
    }

    private func itemsFor(_ d: TransitData) -> [StationEntry] {
        let all = d.stationDirectory
        var res: [StationEntry]
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            res = all.filter { $0.name.contains(q) }
        } else if lineFilter == "all" {
            res = all
        } else if let r = d.routeById[lineFilter] {
            var seen = Set<String>()
            res = []
            for st in r.stations where d.isOpen(st) {
                if seen.contains(st.name) { continue }
                seen.insert(st.name)
                if let e = all.first(where: { $0.name == st.name }) {
                    res.append(e)
                }
            }
        } else {
            res = all
        }
        if !other.isEmpty {
            res = res.filter { $0.name != other }
        }
        return res
    }
}