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
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("地铁线路")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("\(d.metro.lines.count) 条线 · \(d.metro.routes.count) 条运行路径 · 预留 \(reservedTotal) 站 · 更新 \(d.metro.updated)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)

                    HStack(spacing: 7) {
                        ForEach(MetroFilter.allCases, id: \.self) { f in
                            FilterChip(title: f.rawValue, active: filter == f) {
                                withAnimation(.snappy(duration: 0.22)) { filter = f }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.bottom, 2)

                    LazyVStack(spacing: 8) {
                        ForEach(filtered(summaries)) { s in
                            Button {
                                app.openLine(s.id)
                            } label: {
                                RouteCard(summary: s)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 112)
            }
            .scrollIndicators(.hidden)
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
                .font(.system(size: 12.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.white : Theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    Capsule()
                        .fill(active ? Theme.accent : Theme.card2)
                }
        }
        .buttonStyle(PressableStyle())
    }
}

struct RouteCard: View {
    let summary: RouteSummary

    /// 普通数字线路的牌面已包含「号线 / Line N」；支线再补一行名称
    private var showsNameLine: Bool {
        if summary.name == "\(summary.badge)号线" { return false }
        if summary.badge == "GF" || summary.badge == "APM" { return false }
        return true
    }

    var body: some View {
        HStack(spacing: 11) {
            MetroSignBadge(badge: summary.badge, name: summary.name, color: summary.color, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                if showsNameLine {
                    Text(summary.name)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                Text("\(summary.from) → \(summary.to)")
                    .font(.system(size: showsNameLine ? 12.5 : 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                HStack(spacing: 6) {
                    Text("\(summary.openCount)/\(summary.total) 站")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                    if summary.reserved > 0 {
                        Text("预留 \(summary.reserved) 站")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.amber)
                    }
                    if summary.ring {
                        Text("环线")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.cyan)
                    }
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassCard(corner: 20, tint: Color(hex: summary.color), radius: 12)
    }
}