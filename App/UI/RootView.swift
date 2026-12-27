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
    @Environment(\.scenePhase) private var scenePhase

    private var skipLaunchLocation: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-skipLocation") || args.contains("-liveStation")
        #else
        return false
        #endif
    }

    var body: some View {
        TabView(selection: $app.tab) {
            HomeTab(app: app, favs: favs)
                .tabItem { Label(Tab.home.title, systemImage: "house.fill") }
                .tag(Tab.home)
            MetroTab(app: app, favs: favs)
                .tabItem { Label(Tab.metro.title, systemImage: "tram.fill") }
                .tag(Tab.metro)
            PlanTab(app: app, favs: favs)
                .tabItem { Label(Tab.plan.title, systemImage: "arrow.triangle.swap") }
                .tag(Tab.plan)
            BusTab(app: app, favs: favs)
                .tabItem { Label(Tab.bus.title, systemImage: "bus.fill") }
                .tag(Tab.bus)
            MapTab(app: app, favs: favs)
                .tabItem { Label(Tab.map.title, systemImage: "map.fill") }
                .tag(Tab.map)
        }
        .tint(Theme.accent)
        .onAppear {
            applyLaunchArguments()
            Task { @MainActor in ArrivalChime.shared.start() }
            LiveActivityManager.shared.appBecameActive()
            if !skipLaunchLocation {
                // 打开应用先申请定位 → 最近地铁站上灵动岛（双方向到达剩余时间）
                LaunchStationCoordinator.shared.bootstrap()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                LiveActivityManager.shared.appBecameActive()
                if !skipLaunchLocation {
                    LaunchStationCoordinator.shared.refreshIfAuthorized()
                }
            }
        }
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
        if let st = value(after: "-liveStation") {
            LaunchStationCoordinator.shared.debugStart(station: st)
        }
        // 仅 Debug：预置出发规划，例如 -departure "5,淘金,0,08:10"
        if let dep = value(after: "-departure") {
            let parts = dep.components(separatedBy: ",")
            if parts.count == 4 {
                let hm = parts[3].components(separatedBy: ":")
                if let d = Int(parts[2]), hm.count == 2, let h = Int(hm[0]), let m = Int(hm[1]) {
                    DeparturePlanStore.shared.plan = DeparturePlan(routeId: parts[0], station: parts[1], dir: d, hour: h, minute: m)
                }
            }
        }
        #endif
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
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        NavigationStack {
            MapExplorerView(initialRouteId: app.mapRouteId ?? "1", app: app, favs: favs)
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}