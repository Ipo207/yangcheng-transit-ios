import Foundation
import CoreLocation
import Combine

/// App 启动定位 → 找最近地铁站 → 打开双方向灵动岛实时活动
final class LaunchStationCoordinator: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LaunchStationCoordinator()

    private let manager = CLLocationManager()
    @Published private(set) var nearestStation: String?
    @Published private(set) var nearestDistance: CLLocationDistance?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// App 启动时调用：还没授权就先弹出定位申请；已授权则立刻取一次位置
    func bootstrap() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }

    /// 回到前台时刷新一次（位置变了或倒计时需要重算）
    func refreshIfAuthorized() {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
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

    /// 仅 Debug：截图脚本 `-liveStation 淘金` 时跳过定位直接按站名开启双方向灵动岛
    func debugStart(station: String) {
        guard let pr = Self.primaryRoute(for: station) else { return }
        nearestStation = station
        Task { @MainActor in
            LiveActivityManager.shared.startDual(routeId: pr.routeId, station: station, distanceMeters: 320)
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let st = manager.authorizationStatus
        if st == .authorizedWhenInUse || st == .authorizedAlways {
            manager.requestLocation()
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
    }

    /// 主线程：用坐标找最近地铁站并更新灵动岛
    private func handle(lat: Double, lon: Double) {
        let center = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        guard let near = TransitData.shared.nearestStations(to: center, limit: 1).first else { return }
        nearestStation = near.name
        nearestDistance = near.distance
        guard let pr = Self.primaryRoute(for: near.name) else { return }
        Task { @MainActor in
            LiveActivityManager.shared.startDual(routeId: pr.routeId, station: near.name, distanceMeters: near.distance)
        }
    }
}