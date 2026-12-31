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
    @StateObject private var updater = UpdateManager.shared
    @StateObject private var endpointStatus = RealtimeEndpointStatus.shared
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
        .overlay(alignment: .top) {
            if let notice = endpointStatus.notice {
                HStack(spacing: 8) {
                    Image(systemName: notice.isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text(notice.text)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    Capsule().fill(notice.isWarning ? Color(hex: "#8a4b00") : Color(hex: "#0b6b5a"))
                )
                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                .padding(.horizontal, 16)
                .padding(.top, 54)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(notice.id)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: endpointStatus.notice)
        .onAppear {
            applyLaunchArguments()
            Task { @MainActor in ArrivalChime.shared.start() }
            LiveActivityManager.shared.appBecameActive()
            // 打开应用先检查 GitHub 是否有新版：有则先弹窗询问更新，关闭 / 开始下载后再申请定位
            UpdateManager.shared.checkOnLaunch {
                startLaunchLocation()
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
        .alert("发现新版本", isPresented: $updater.showPrompt, presenting: updater.latest) { rel in
            Button("暂不更新", role: .cancel) {
                updater.postponeFromPrompt()
            }
            Button("立即更新") {
                updater.updateFromPrompt()
            }
        } message: { rel in
            Text("当前版本 v\(updater.currentVersion)，最新版本 v\(rel.version)。\n点击「立即更新」会自动下载新版 IPA 到「文件」App 的 羊城出行/Updates 文件夹（iOS 不允许 App 自行安装，下载后需用 AltStore / Sideloadly 等侧载安装）。")
        }
    }

    private func startLaunchLocation() {
        guard !skipLaunchLocation else { return }
        // 打开应用先申请定位 → 最近地铁站上灵动岛（双方向到达剩余时间）
        LaunchStationCoordinator.shared.bootstrap()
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