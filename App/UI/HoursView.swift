import SwiftUI

struct HoursItem: Identifiable {
    var id: String { route.id }
    let route: MetroRoute
    let from: String
    let to: String
    let hours: LineHours
    let reserved: Int

    var note: String {
        let rid = route.id
        if rid == "13" {
            if reserved > 0 {
                return "二期西段（鸦岗—天河公园）12 月 30 日开通前，仅 \(from)—\(to) 运营"
            }
            return "二期西段已开通，全线 鸦岗 ⇄ 新沙 贯通运营"
        }
        if rid == "12" {
            if reserved > 0 {
                return "中段 12 月 30 日开通前，西段（\(from)—白云文化广场）与东段（二沙岛—\(to)）独立运营"
            }
            return "中段已开通，全线 \(from) ⇄ \(to) 贯通运营"
        }
        if route.ring == true {
            return "环线运行，内环 / 外环首末班见上表"
        }
        return ""
    }
}

struct HoursView: View {
    @ObservedObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let d = TransitData.shared
        let items: [HoursItem] = d.metro.routes.compactMap { r in
            guard let h = ScheduleEngine.lineHours(r.id) else { return nil }
            let rows = d.routeRows(r.id)
            let reserved = rows.filter { !$0.open }.count
            let term = d.routeTerm(r.id)
            return HoursItem(route: r, from: term.from, to: term.to, hours: h, reserved: reserved)
        }

        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(
                        kicker: "FIRST & LAST TRAIN",
                        title: "首末班总表",
                        sub: "首末班为首站发车时间，中途站按运行时间顺延 · 点卡片看站点"
                    )
                    LazyVStack(spacing: 12) {
                        ForEach(items) { item in
                            Button {
                                app.homePath = []
                                app.openLine(item.route.id)
                            } label: {
                                HourCard(item: item)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    Text("数据整理截至 \(d.metro.updated) · 部分线路时刻为估算值（标注“约”）")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 92) }
            .safeAreaInset(edge: .top) {
                GlassNavBar(title: "首末班总表", onBack: { dismiss() })
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct HourCard: View {
    let item: HoursItem

    var body: some View {
        let r = item.route
        let h = item.hours
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                LineBadge(text: r.badge, color: r.color, fg: r.fg, size: 32)
                Text(r.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
                Text("间隔 \(h.hwText)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }

            hourLine(label: r.ring == true ? "内环" : "往 \(item.to)", value: "\(h.d0First) – \(h.d0Last)")
            hourLine(label: r.ring == true ? "外环" : "往 \(item.from)", value: "\(h.d1First) – \(h.d1Last)")

            let note = item.note
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: "#ffc266").opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, tint: Color(hex: r.color), radius: 12)
    }

    private func hourLine(label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(width: 96, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}