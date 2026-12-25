import SwiftUI
import Combine

enum Tab: Int, CaseIterable, Identifiable {
    case home, metro, plan, bus, map

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "首页"
        case .metro: return "地铁"
        case .plan: return "换乘"
        case .bus: return "公交"
        case .map: return "地图"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .metro: return "tram.fill"
        case .plan: return "arrow.triangle.swap"
        case .bus: return "bus.fill"
        case .map: return "map.fill"
        }
    }
}

enum AppRoute: Hashable {
    case line(String)
    case bus(String)
    case hours
}

struct StationJump: Identifiable, Equatable {
    let id = UUID()
    let routeId: String
    let station: String
}

/// 全局导航状态：五个标签页 + 各标签的导航栈
final class AppState: ObservableObject {
    @Published var tab: Tab = .home

    @Published var homePath: [AppRoute] = []
    @Published var metroPath: [AppRoute] = []
    @Published var planPath: [AppRoute] = []
    @Published var busPath: [AppRoute] = []

    /// 从收藏 / 地图跳到某站点详情
    @Published var pendingStation: StationJump?

    @Published var planFrom: String = ""
    @Published var planTo: String = ""
    /// 外部请求自动规划时自增
    @Published var planNonce: Int = 0

    @Published var mapRouteId: String?

    func openLine(_ id: String, station: String? = nil) {
        if let st = station, !st.isEmpty {
            pendingStation = StationJump(routeId: id, station: st)
        }
        tab = .metro
        metroPath = [.line(id)]
    }

    func openBus(_ id: String) {
        tab = .bus
        busPath = [.bus(id)]
    }

    func openHours() {
        tab = .home
        homePath = [.hours]
    }

    func openPlan(from: String, to: String) {
        planFrom = from
        planTo = to
        planNonce += 1
        tab = .plan
        planPath = []
    }

    func openMap(routeId: String? = nil) {
        if let r = routeId { mapRouteId = r }
        tab = .map
    }
}