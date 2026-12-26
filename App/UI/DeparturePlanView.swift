import SwiftUI

// MARK: - 首页「出发规划」卡片：预约几点出门，显示那一刻到站的列车

struct DeparturePlanCard: View {
    @ObservedObject var app: AppState
    @ObservedObject private var store = DeparturePlanStore.shared
    @State private var showSheet = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            content(now: ctx.date)
        }
        .sheet(isPresented: $showSheet) {
            DeparturePlanSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.card)
        }
        .onAppear {
            #if DEBUG
            // 仅 Debug：CI 截图时直接弹出出发规划设置页（-openDeparture）
            if ProcessInfo.processInfo.arguments.contains("-openDeparture") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    if !showSheet { showSheet = true }
                }
            }
            #endif
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if let plan = store.plan, let ev = DeparturePlanStore.evaluate(plan, now: now) {
            savedCard(ev)
        } else {
            emptyCard
        }
    }

    // MARK: 未设置预约

    private var emptyCard: some View {
        Button {
            showSheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock.badge.checkmark.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color(hex: "#8a5bff").opacity(0.92)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("出发规划")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Text("预约几点出门，显示那一刻到站的列车")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                Text("设置")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.accent))
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(corner: 24, tint: Color(hex: "#8a5bff"), radius: 14)
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: 已设置预约

    private func savedCard(_ ev: DepartureEvaluation) -> some View {
        let p = ev.plan
        let hh = Fmt.pad2(p.hour) + ":" + Fmt.pad2(p.minute)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                showSheet = true
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "clock.badge.checkmark.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color(hex: "#8a5bff").opacity(0.92)))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("出发规划")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Text(ev.isTomorrow ? "明天 \(hh) 出门" : "今天 \(hh) 出门")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(ev.isTomorrow ? Theme.amber : Theme.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill((ev.isTomorrow ? Theme.amber : Theme.green).opacity(0.16)))
                        }
                        HStack(spacing: 6) {
                            StationCodePill(
                                lineBadge: ev.route.badge,
                                color: ev.route.color,
                                fg: ev.route.fg,
                                code: ev.stationCode,
                                height: 22
                            )
                            Text(p.station)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("· \(ev.dirLabel)")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

            resultBlock(ev, hh: hh)

            HStack(spacing: 6) {
                Image(systemName: ev.untilDepart <= 0 ? "figure.walk" : "timer")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(ev.untilDepart <= 0 ? Theme.green : Theme.accent)
                Text(departCountdownText(ev.untilDepart))
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ev.untilDepart <= 0 ? Theme.green : Color.white.opacity(0.9))
                Spacer(minLength: 4)
                Text("按离线时刻表推算")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, tint: Color(hex: "#8a5bff"), radius: 16)
    }

    @ViewBuilder
    private func resultBlock(_ ev: DepartureEvaluation, hh: String) -> some View {
        if ev.info.status == "run" {
            let clocks = [ev.arrivalText] + ev.laterClocks
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(ev.arrivalText)
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .fixedSize()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("出门后到站")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.green)
                        Text(ev.waitMinutes <= 0 ? "出门即到" : "\(hh) 出门后等约 \(ev.waitMinutes) 分钟")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    Text(clocks.count >= 2 ? "近三班" : "班次")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    ForEach(Array(clocks.prefix(3).enumerated()), id: \.offset) { i, t in
                        Text(t)
                            .font(.system(size: 13, weight: i == 0 ? .bold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(i == 0 ? Theme.green : Theme.textSecondary)
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                }
            }
        } else if ev.info.status == "before" {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ev.arrivalText)
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(hex: "#64D2FF"))
                VStack(alignment: .leading, spacing: 2) {
                    Text("首班车到站")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(hex: "#64D2FF"))
                    Text("\(hh) 出门时首班还没发车 · 约等 \(ev.waitMinutes) 分钟")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("该时刻已收车")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                    Text(ev.info.firstText.isEmpty ? "请改选其他出门时间" : "首班 \(ev.info.firstText) · 把出门时间改到首班之后即可")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func departCountdownText(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded()))
        if s <= 0 { return "已到出门时间 · 现在出门" }
        if s >= 3600 { return "距出门 \(s / 3600) 小时 \((s % 3600) / 60) 分 \(s % 60) 秒" }
        if s >= 60 { return "距出门 \(s / 60) 分 \(s % 60) 秒" }
        return "距出门 \(s) 秒"
    }
}

// MARK: - 出发规划设置页

struct DeparturePlanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = DeparturePlanStore.shared
    @State private var routeId: String = "1"
    @State private var station: String = "西塱"
    @State private var dir: Int = 0
    @State private var hour: Int = 8
    @State private var minute: Int = 0
    @State private var pickingStation = false
    @State private var loaded = false

    var body: some View {
        let d = TransitData.shared
        let plan = DeparturePlan(routeId: routeId, station: station, dir: dir, hour: hour, minute: minute)
        let ev = DeparturePlanStore.evaluate(plan)
        let rows = d.routeRows(routeId)
        let idx = rows.firstIndex(where: { $0.name == station && $0.open })
        let labels = idx.flatMap { ScheduleEngine.dirInfo(routeId, $0)?.labels } ?? ["—", "—"]
        let route = d.routeById[routeId]
        ZStack {
            Theme.card.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("出发规划")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white)
                            Text("预约几点出门 · 显示那一刻到站的列车")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    }

                    section("预约车站") {
                        Button {
                            pickingStation = true
                        } label: {
                            HStack(spacing: 8) {
                                if let r = route {
                                    StationCodePill(
                                        lineBadge: r.badge,
                                        color: r.color,
                                        fg: r.fg,
                                        code: d.stationCode(routeId: routeId, station: station),
                                        height: 26
                                    )
                                }
                                Text(station)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("更换车站")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    }

                    section("方向") {
                        HStack(spacing: 8) {
                            ForEach(Array(labels.enumerated()), id: \.offset) { i, lab in
                                Button {
                                    dir = i
                                } label: {
                                    Text(lab)
                                        .font(.system(size: 13.5, weight: dir == i ? .bold : .medium))
                                        .foregroundStyle(dir == i ? Color.white : Theme.textSecondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(dir == i ? Theme.accent : Theme.card2)
                                        )
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                    }

                    section("预约出门时间") {
                        VStack(spacing: 6) {
                            HStack(spacing: 0) {
                                Picker("时", selection: $hour) {
                                    ForEach(0..<24, id: \.self) { h in
                                        Text(String(format: "%02d", h)).tag(h)
                                    }
                                }
                                .pickerStyle(.wheel)
                                .labelsHidden()
                                .frame(width: 86, height: 116)
                                .clipped()
                                Text("时")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.8))
                                Picker("分", selection: $minute) {
                                    ForEach(0..<60, id: \.self) { m in
                                        Text(String(format: "%02d", m)).tag(m)
                                    }
                                }
                                .pickerStyle(.wheel)
                                .labelsHidden()
                                .frame(width: 86, height: 116)
                                .clipped()
                                Text("分")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.8))
                            }
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card2))

                            HStack(spacing: 8) {
                                quickTimeChip("15 分钟后", addMinutes: 15)
                                quickTimeChip("30 分钟后", addMinutes: 30)
                                quickTimeChip("1 小时后", addMinutes: 60)
                                Spacer(minLength: 0)
                            }
                        }
                    }

                    if let ev {
                        previewCard(ev)
                    }

                    PrimaryButton(title: "保存预约", icon: "checkmark") {
                        store.plan = plan
                        dismiss()
                    }
                    .padding(.top, 2)

                    if store.plan != nil {
                        Button {
                            store.plan = nil
                            dismiss()
                        } label: {
                            Text("取消当前预约")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color(hex: "#ff6b6b"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(PressableStyle())
                    }

                    Text("到站时间按离线时刻表（首末班、行车间隔、站间运行时间）推算，不是列车实时位置，实际以站台显示屏为准。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
        }
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $pickingStation) {
            StationPickerSheet(heading: "选择出发车站", isFrom: true, other: "") { name in
                applyStation(name)
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.card)
        }
        .onAppear { loadInitial() }
    }

    // MARK: 子视图

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            content()
        }
    }

    private func quickTimeChip(_ title: String, addMinutes: Int) -> some View {
        Button {
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date().addingTimeInterval(Double(addMinutes) * 60))
            hour = c.hour ?? hour
            minute = c.minute ?? minute
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(PressableStyle())
    }

    private func previewCard(_ ev: DepartureEvaluation) -> some View {
        let hh = String(format: "%02d:%02d", ev.plan.hour, ev.plan.minute)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.green)
                Text(ev.isTomorrow ? "明天 \(hh) 出门" : "今天 \(hh) 出门")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.green)
                Spacer(minLength: 4)
                Text(ev.dirLabel)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            if ev.info.status == "run" {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ev.arrivalText)
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ev.route.name) · \(ev.plan.station)站 到站")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(ev.waitMinutes <= 0 ? "出门即到站" : "出门后等约 \(ev.waitMinutes) 分钟")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                let clocks = [ev.arrivalText] + ev.laterClocks
                if clocks.count > 1 {
                    Text("近三班 " + clocks.prefix(3).joined(separator: " / "))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            } else if ev.info.status == "before" {
                Text("预约时刻首班还没发车")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: "#64D2FF"))
                Text("首班 \(ev.arrivalText) 到站 · 出门后约等 \(ev.waitMinutes) 分钟")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            } else {
                Text("该时刻已收车")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.amber)
                Text(ev.info.firstText.isEmpty ? "请改选其他出门时间" : "首班 \(ev.info.firstText) · 可改到首班之后出门")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card2))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: 逻辑

    private func loadInitial() {
        guard !loaded else { return }
        loaded = true
        if let p = store.plan {
            routeId = p.routeId
            station = p.station
            dir = p.dir
            hour = p.hour
            minute = p.minute
        } else {
            let t = DeparturePlanStore.defaultTarget()
            routeId = t.routeId
            station = t.station
            dir = 0
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date().addingTimeInterval(15 * 60))
            hour = c.hour ?? 8
            minute = ((c.minute ?? 0) / 5) * 5
        }
        let d = TransitData.shared
        let valid = d.routeById[routeId] != nil
            && d.routeRows(routeId).contains(where: { $0.name == station && $0.open })
        if !valid {
            let t = DeparturePlanStore.defaultTarget()
            routeId = t.routeId
            station = t.station
            dir = 0
        }
        let labels = ScheduleEngine.dirInfo(routeId, d.routeRows(routeId).firstIndex(where: { $0.name == station }) ?? 0)?.labels ?? []
        if dir < 0 || dir >= labels.count { dir = 0 }
    }

    private func applyStation(_ name: String) {
        let d = TransitData.shared
        guard let line = d.stationMeta(name)?.lines.first else { return }
        routeId = line.routeId
        station = name
        dir = 0
    }
}