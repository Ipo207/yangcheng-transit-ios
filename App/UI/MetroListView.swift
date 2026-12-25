import SwiftUI

struct RouteSummary: Identifiable {
    let id: String
    let badge: String
    let name: String
    let color: String
    let fg: String
    let from: String
    let to: String
    let total: Int
    let openCount: Int
    let reserved: Int
    let ring: Bool

    init(route: MetroRoute) {
        let d = TransitData.shared
        let rows = d.routeRows(route.id)
        let open = rows.filter { $0.open }.count
        let term = d.routeTerm(route.id)
        self.id = route.id
        self.badge = route.badge
        self.name = route.name
        self.color = route.color
        self.fg = route.fg
        self.from = term.from
        self.to = term.to
        self.total = rows.count
        self.openCount = open
        self.reserved = rows.count - open
        self.ring = route.ring == true
    }
}

enum MetroFilter: String, CaseIterable {
    case all = "全部"
    case reserved = "含预留"
    case ring = "环线"
}

struct MetroListView: View {
    @ObservedObject var app: AppState
    @State private var filter: MetroFilter = .all

    var body: some View {
        let d = TransitData.shared
        let summaries = d.metro.routes.map { RouteSummary(route: $0) }
        let reservedTotal = summaries.reduce(0) { $0 + $1.reserved }
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(
                        kicker: "GUANGZHOU METRO",
                        title: "地铁线路",
                        sub: "\(d.metro.lines.count) 条线 · \(d.metro.routes.count) 条运行路径 · 已预留 \(reservedTotal) 站 · 更新 \(d.metro.updated)"
                    )

                    HStack(spacing: 8) {
                        ForEach(MetroFilter.allCases, id: \.self) { f in
                            FilterChip(title: f.rawValue, active: filter == f) {
                                withAnimation(.snappy(duration: 0.22)) { filter = f }
                            }
                        }
                        Spacer()
                    }

                    LazyVStack(spacing: 12) {
                        ForEach(filtered(summaries)) { s in
                            Button {
                                app.openLine(s.id)
                            } label: {
                                RouteCard(summary: s)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }

                    Text("12 号线中段 / 13 号线二期西段预留站将于 12 月 30 日开通当日自动启用（灰标 → 可点击 → 自动生成换乘关系）。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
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

    private func filtered(_ list: [RouteSummary]) -> [RouteSummary] {
        switch filter {
        case .all: return list
        case .reserved: return list.filter { $0.reserved > 0 }
        case .ring: return list.filter { $0.ring }
        }
    }
}

struct FilterChip: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.white : Theme.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    if active {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay(Capsule().fill(Color.white.opacity(0.18)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.7))
                    } else {
                        Capsule()
                            .fill(Color.white.opacity(0.06))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
                    }
                }
        }
        .buttonStyle(PressableStyle())
    }
}

struct RouteCard: View {
    let summary: RouteSummary

    var body: some View {
        HStack(spacing: 12) {
            LineBadge(text: summary.badge, color: summary.color, fg: summary.fg, size: 46)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(summary.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    if summary.ring { Pill(text: "环线", style: .ring) }
                }
                Text("\(summary.from) → \(summary.to)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 6) {
                if summary.reserved > 0 {
                    Pill(text: "预留 \(summary.reserved) 站", style: .soon)
                }
                Text("\(summary.openCount)/\(summary.total) 站")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(14)
        .glassCard(corner: 26, tint: Color(hex: summary.color), radius: 14)
    }
}