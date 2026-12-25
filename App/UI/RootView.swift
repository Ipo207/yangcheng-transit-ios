import SwiftUI

@main
struct YangchengTransitApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    @StateObject private var app = AppState()
    @StateObject private var favs = FavoritesStore.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            AuroraBackground()
            Group {
                switch app.tab {
                case .home:
                    HomeTab(app: app, favs: favs)
                case .metro:
                    MetroTab(app: app, favs: favs)
                case .plan:
                    PlanTab(app: app, favs: favs)
                case .bus:
                    BusTab(app: app, favs: favs)
                case .map:
                    MapTab(app: app)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            GlassTabBar(selection: $app.tab)
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onAppear { applyLaunchArguments() }
    }

    /// 仅 Debug 构建生效：供 CI 模拟器截图时通过启动参数直达指定页面
    private func applyLaunchArguments() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        func value(after key: String) -> String? {
            guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if let t = value(after: "-tab") {
            switch t {
            case "metro": app.tab = .metro
            case "plan": app.tab = .plan
            case "bus": app.tab = .bus
            case "map": app.tab = .map
            default: app.tab = .home
            }
        }
        if let line = value(after: "-line") {
            app.openLine(line, station: value(after: "-station"))
        }
        if let bus = value(after: "-bus") {
            app.openBus(bus)
        }
        if let p = value(after: "-plan") {
            let parts = p.components(separatedBy: ">")
            if parts.count == 2 { app.openPlan(from: parts[0], to: parts[1]) }
        }
        if let m = value(after: "-map") {
            app.openMap(routeId: m == "auto" ? nil : m)
        }
        if value(after: "-hours") != nil {
            app.openHours()
        }
        #endif
    }
}

// MARK: - 悬浮液态玻璃标签栏

struct GlassTabBar: View {
    @Binding var selection: Tab
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases) { t in
                Button {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.74)) {
                        selection = t
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: t.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(height: 20)
                        Text(t.title)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(selection == t ? Color.white : Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if selection == t {
                            RoundedRectangle(cornerRadius: 21, style: .continuous)
                                .fill(Color.white.opacity(0.16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.36), lineWidth: 0.6)
                                )
                                .matchedGeometryEffect(id: "tabPill", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color.black.opacity(0.22)))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.46), Color.white.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
        )
        .shadow(color: Color.black.opacity(0.45), radius: 22, x: 0, y: 10)
    }
}

// MARK: - 各标签页（独立 NavigationStack）

struct RouteDestination: View {
    let route: AppRoute
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        switch route {
        case .line(let id):
            LineDetailView(routeId: id, app: app, favs: favs)
        case .bus(let id):
            BusDetailView(lineId: id, favs: favs)
        case .hours:
            HoursView(app: app)
        }
    }
}

struct HomeTab: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        NavigationStack(path: $app.homePath) {
            HomeView(app: app, favs: favs)
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route, app: app, favs: favs)
                }
        }
    }
}

struct MetroTab: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        NavigationStack(path: $app.metroPath) {
            MetroListView(app: app)
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route, app: app, favs: favs)
                }
        }
    }
}

struct PlanTab: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        NavigationStack(path: $app.planPath) {
            PlannerView(app: app, favs: favs)
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route, app: app, favs: favs)
                }
        }
    }
}

struct BusTab: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        NavigationStack(path: $app.busPath) {
            BusListView(app: app, favs: favs)
                .navigationDestination(for: AppRoute.self) { route in
                    RouteDestination(route: route, app: app, favs: favs)
                }
        }
    }
}

struct MapTab: View {
    @ObservedObject var app: AppState

    var body: some View {
        NavigationStack {
            MapExplorerView(initialRouteId: app.mapRouteId ?? "1")
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}