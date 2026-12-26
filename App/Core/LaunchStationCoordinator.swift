import Foundation
import CoreLocation
import Combine

/// App 启动定位 → 找最近地铁站 → 打开双方向灵动岛实时活动
/// 同时把最近地铁站、距离、坐标发布给首页「最近地铁站」卡片与到站提示音
final class LaunchStationCoordinator: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LaunchStationCoordinator()

    private let manager = CLLocationManager()
    @Published private(set) var nearestStation: String?
    @Published private(set) var nearestDistance: CLLocationDistance?
    /// 最近地铁站坐标（GCJ-02，可直接用于 Apple 地图导航）
    @Published private(set) var nearestCoord: CLLocationCoordinate2D?
    @Published private(set) var nearestDistanceText: String = ""
    @Published private(set) var authDenied = false
    @Published private(set) var locating = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    /// App 启动时调用：还没授权就先弹出定位申请；已授权则立刻取一次位置
    func bootstrap() {
        switch manager.authorizationStatus {
        case .notDetermined:
            locating = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            locating = true
            manager.requestLocation()
        default:
            authDenied = true
            locating = false
        }
    }

    /// 回到前台时刷新一次（位置变了或倒计时需要重算）
    func refreshIfAuthorized() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            authDenied = false
            manager.requestLocation()
        case .denied, .restricted:
            authDenied = true
        default:
            break
        }
    }

    /// 站点对应的主线路（换乘站取线路列表中第一条）及在线路上的站位
    static func primaryRoute(for station: String) -> (routeId: String, route: MetroRoute, index: Int)? {
        let d = TransitData.shared
        guard let meta = d.stationMeta(station), let line = meta.lines.first,
              let route = d.routeById[line.routeId],
              let idx = route.stations.firstIndex(where: { $0.name == station }) else { return nil }
        return (route.id, route, idx)
    }

    /// 仅 Debug：截图脚本 `-liveStation 淘金` 时跳过定位直接按站名开启双方向灵动岛 + 首页最近地铁站卡片
    func debugStart(station: String) {
        guard let pr = Self.primaryRoute(for: station) else { return }
        nearestStation = station
        nearestDistance = 320
        nearestDistanceText = "320 米"
        nearestCoord = TransitData.shared.stationCoord(station)
        authDenied = false
        Task { @MainActor in
            LiveActivityManager.shared.startDual(routeId: pr.routeId, station: station, distanceMeters: 320)
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let st = manager.authorizationStatus
        if st == .authorizedWhenInUse || st == .authorizedAlways {
            authDenied = false
            locating = true
            manager.requestLocation()
        } else if st == .denied || st == .restricted {
            authDenied = true
            locating = false
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude
        let lon = loc.coordinate.longitude
        DispatchQueue.main.async {
            self.handle(lat: lat, lon: lon)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 单次定位失败忽略，等下一次回调
        DispatchQueue.main.async {
            self.locating = false
        }
    }

    /// 主线程：把用户定位（WGS-84）转成 GCJ-02 后找最近地铁站，并更新灵动岛与首页卡片
    private func handle(lat: Double, lon: Double) {
        let gcj = CoordTransform.wgs2gcj(lat: lat, lon: lon)
        guard let near = TransitData.shared.nearestStations(to: gcj, limit: 1).first else { return }
        nearestStation = near.name
        nearestDistance = near.distance
        nearestCoord = near.coord
        nearestDistanceText = Self.formatDistance(near.distance)
        locating = false
        guard let pr = Self.primaryRoute(for: near.name) else { return }
        Task { @MainActor in
            LiveActivityManager.shared.startDual(routeId: pr.routeId, station: near.name, distanceMeters: near.distance)
        }
    }

    static func formatDistance(_ m: CLLocationDistance) -> String {
        if m < 1000 { return "\(Int(m.rounded())) 米" }
        return String(format: "%.1f 公里", m / 1000.0)
    }
}