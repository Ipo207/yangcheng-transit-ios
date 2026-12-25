import SwiftUI
import MapKit
import CoreLocation
import Combine

// MARK: - MapKit 异步检索封装

func mkLocalSearchAsync(_ request: MKLocalSearch.Request) async throws -> MKLocalSearch.Response {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<MKLocalSearch.Response, Error>) in
        let search = MKLocalSearch(request: request)
        search.start { response, error in
            if let response = response {
                continuation.resume(returning: response)
            } else {
                continuation.resume(throwing: error ?? NSError(domain: "MapKitSearch", code: -1))
            }
        }
    }
}

// MARK: - CoreLocation：定位

final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager: CLLocationManager
    @Published var location: CLLocation?
    @Published var status: CLAuthorizationStatus

    override init() {
        let m = CLLocationManager()
        self.manager = m
        self.status = m.authorizationStatus
        super.init()
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        DispatchQueue.main.async { self.status = s }
        if s == .authorizedWhenInUse || s == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        DispatchQueue.main.async { self.location = l }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 忽略单次定位失败
    }
}

// MARK: - 站点坐标检索（优先 Apple 地图 MKLocalSearch，失败时回退 OpenStreetMap Nominatim 公开接口）

@MainActor
final class StationGeocoder: ObservableObject {
    static let shared = StationGeocoder()

    private var cache: [String: CLLocationCoordinate2D] = [:]
    private let guangzhou = CLLocationCoordinate2D(latitude: 23.1291, longitude: 113.2644)
    private var lastNominatim: Date = .distantPast

    private init() {}

    private func inGuangzhou(_ c: CLLocationCoordinate2D) -> Bool {
        c.latitude >= 22.5 && c.latitude <= 23.6 && c.longitude >= 112.8 && c.longitude <= 113.9
    }

    func coordinate(for name: String) async -> CLLocationCoordinate2D? {
        if let c = cache[name] { return c }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = "\(name)地铁站 广州"
        req.region = MKCoordinateRegion(center: guangzhou, span: MKCoordinateSpan(latitudeDelta: 0.9, longitudeDelta: 0.9))
        var hit: CLLocationCoordinate2D? = nil
        if let resp = try? await mkLocalSearchAsync(req), let item = resp.mapItems.first {
            let c = item.placemark.coordinate
            if inGuangzhou(c) { hit = c }
        }
        if hit == nil {
            hit = await nominatim(name)
        }
        if let c = hit {
            cache[name] = c
            return c
        }
        return nil
    }

    /// OpenStreetMap Nominatim 公开检索（无需 Key，遵守 1 次/秒 限速，仅限广州范围）
    private func nominatim(_ name: String) async -> CLLocationCoordinate2D? {
        let wait = 1.05 - Date().timeIntervalSince(lastNominatim)
        if wait > 0 {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
        lastNominatim = Date()
        var comps = URLComponents(string: "https://nominatim.openstreetmap.org/search")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: "\(name)站 广州"),
            URLQueryItem(name: "format", value: "jsonv2"),
            URLQueryItem(name: "limit", value: "3"),
            URLQueryItem(name: "accept-language", value: "zh-CN"),
            URLQueryItem(name: "viewbox", value: "112.8,23.6,113.9,22.5"),
            URLQueryItem(name: "bounded", value: "1")
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("YangchengTransit/1.2 (iOS; https://github.com/Ipo207/yangcheng-transit-ios)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        struct Item: Decodable {
            let lat: String
            let lon: String
        }
        guard let items = try? JSONDecoder().decode([Item].self, from: data) else { return nil }
        for it in items {
            guard let lat = Double(it.lat), let lon = Double(it.lon) else { continue }
            let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            if inGuangzhou(c) { return c }
        }
        return nil
    }
}

// MARK: - 地图标注模型

struct MapPin: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
    let colorHex: String
}

struct NearbyStation: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
    let distance: CLLocationDistance
    var kind: String = "地铁站"
}

// MARK: - 地图页（Apple 地图 + 定位）

struct MapExplorerView: View {
    let initialRouteId: String?

    @StateObject private var loc = LocationManager()
    @State private var camera: MapCameraPosition
    @State private var selectedRouteId: String
    @State private var pins: [MapPin] = []
    @State private var nearby: [NearbyStation] = []
    @State private var loading: Bool = false
    @State private var nearbyLoading: Bool = false
    @State private var statusText: String = "选择线路后，用 Apple 地图检索并标注全线站点"
    @State private var resolveTask: Task<Void, Never>? = nil
    @State private var didAutoResolve: Bool = false

    init(initialRouteId: String?) {
        self.initialRouteId = initialRouteId
        let rid = initialRouteId ?? "1"
        _selectedRouteId = State(initialValue: rid)
        _camera = State(initialValue: .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 23.1291, longitude: 113.2644),
            span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
        )))
    }

    var body: some View {
        ZStack(alignment: .top) {
            mapLayer

            VStack(spacing: 10) {
                headerBar
                lineChips
                Spacer(minLength: 0)
                bottomCard
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
        }
        .onAppear {
            if !didAutoResolve {
                didAutoResolve = true
                selectRoute(selectedRouteId)
            }
        }
    }

    private var mapLayer: some View {
        Map(position: $camera) {
            UserAnnotation()

            if pins.count >= 2, let route = TransitData.shared.routeById[selectedRouteId] {
                MapPolyline(coordinates: pins.map { $0.coordinate })
                    .stroke(Color(hex: route.color), lineWidth: 4)
            }

            ForEach(pins) { pin in
                Annotation(pin.name, coordinate: pin.coordinate, anchor: .bottom) {
                    VStack(spacing: 2) {
                        Text(pin.name)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color(hex: pin.colorHex).opacity(0.94)))
                        Circle().fill(Color.white).frame(width: 6, height: 6)
                    }
                }
            }

            ForEach(nearby) { n in
                Marker(n.name, coordinate: n.coordinate)
                    .tint(n.kind == "地铁站" ? .orange : .green)
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .ignoresSafeArea()
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text("地图")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
            Spacer()
            if let r = TransitData.shared.routeById[selectedRouteId] {
                LineBadge(text: r.badge, color: r.color, fg: r.fg, size: 30)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCard(corner: 14)
    }

    private var lineChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TransitData.shared.metro.routes) { r in
                    Button {
                        selectRoute(r.id)
                    } label: {
                        HStack(spacing: 6) {
                            LineBadge(text: r.badge, color: r.color, fg: r.fg, size: 20)
                            Text(r.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(selectedRouteId == r.id ? Theme.accent : Theme.card.opacity(0.94)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var bottomCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                if loading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Text(statusText)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }

            if !nearby.isEmpty {
                VStack(spacing: 6) {
                    ForEach(nearby) { n in
                        Button {
                            openInAppleMaps(n)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: n.kind == "地铁站" ? "tram.fill" : "bus.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(n.kind == "地铁站" ? Theme.amber : Theme.green)
                                Text(n.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(n.kind == "地铁站" ? "地铁" : "公交")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Theme.textTertiary)
                                Spacer(minLength: 4)
                                Text(distanceText(n.distance))
                                    .font(.system(size: 12, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.eta)
                                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }

            Button {
                requestNearby()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(nearbyLoading ? "正在查找附近站点…" : "定位我附近的地铁站 / 公交站")
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent))
            }
            .buttonStyle(PressableStyle())

            Text("站点坐标优先用 Apple 地图检索，缺失时回退 OpenStreetMap 公开接口；点按附近站点可在 Apple 地图中步行导航。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .glassCard()
        .padding(.bottom, 8)
    }

    private func distanceText(_ d: CLLocationDistance) -> String {
        if d < 1000 { return "\(Int(d.rounded())) 米" }
        return String(format: "%.1f 公里", d / 1000.0)
    }

    // MARK: - 线路站点解析

    private func selectRoute(_ id: String) {
        selectedRouteId = id
        resolveTask?.cancel()
        pins = []
        nearby = []
        guard let route = TransitData.shared.routeById[id] else { return }
        let names = route.stations.map { $0.name }
        loading = true
        statusText = "正在通过 Apple 地图解析 \(route.name) 站点坐标 0/\(names.count)"
        resolveTask = Task { @MainActor in
            var out: [MapPin] = []
            for (i, name) in names.enumerated() {
                if Task.isCancelled { return }
                if let c = await StationGeocoder.shared.coordinate(for: name) {
                    out.append(MapPin(name: name, coordinate: c, colorHex: route.color))
                }
                if Task.isCancelled { return }
                if i == names.count - 1 || (i + 1) % 2 == 0 || i == 0 {
                    pins = out
                    statusText = "正在通过 Apple 地图解析 \(route.name) 站点坐标 \(i + 1)/\(names.count)"
                }
            }
            pins = out
            loading = false
            if out.isEmpty {
                statusText = "未能在 Apple 地图中找到该线路站点，请检查网络后重试"
            } else {
                statusText = "\(route.name) · 已用 Apple 地图标注 \(out.count)/\(names.count) 站"
                fitCamera(out.map { $0.coordinate })
            }
        }
    }

    private func fitCamera(_ coords: [CLLocationCoordinate2D]) {
        guard let first = coords.first else { return }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude)
            maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude)
            maxLon = max(maxLon, c.longitude)
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.035, (maxLat - minLat) * 1.45),
            longitudeDelta: max(0.035, (maxLon - minLon) * 1.45)
        )
        withAnimation(.easeInOut(duration: 0.6)) {
            camera = .region(MKCoordinateRegion(center: center, span: span))
        }
    }

    // MARK: - 附近地铁站（CoreLocation + MKLocalSearch）

    private func requestNearby() {
        loc.request()
        if let l = loc.location {
            runNearby(l)
            return
        }
        nearbyLoading = true
        statusText = "正在获取定位…"
        Task { @MainActor in
            for _ in 0..<24 {
                if let l = loc.location {
                    runNearby(l)
                    return
                }
                if loc.status == .denied || loc.status == .restricted {
                    nearbyLoading = false
                    statusText = "未获得定位权限，请在 设置 → 隐私与安全性 → 定位服务 中允许"
                    return
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            nearbyLoading = false
            statusText = "暂时无法获取定位，请稍后重试"
        }
    }

    private func runNearby(_ l: CLLocation) {
        nearbyLoading = true
        statusText = "正在通过 Apple 地图查找附近地铁站与公交站…"
        Task { @MainActor in
            let queries: [(String, String)] = [("地铁站", "地铁站"), ("公交站", "公交站")]
            var list: [NearbyStation] = []
            var seen = Set<String>()
            var anyOK = false
            for (q, kind) in queries {
                let req = MKLocalSearch.Request()
                req.naturalLanguageQuery = q
                req.region = MKCoordinateRegion(center: l.coordinate, latitudinalMeters: 4000, longitudinalMeters: 4000)
                guard let resp = try? await mkLocalSearchAsync(req) else { continue }
                anyOK = true
                for item in resp.mapItems.prefix(12) {
                    let c = item.placemark.coordinate
                    let nm = item.name ?? q
                    let key = "\(kind)|\(nm)"
                    if seen.contains(key) { continue }
                    seen.insert(key)
                    let d = l.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                    list.append(NearbyStation(name: nm, coordinate: c, distance: d, kind: kind))
                }
            }
            list.sort { $0.distance < $1.distance }
            // 优先展示最近的地铁站，同时至少保留 2 个公交站
            var picked: [NearbyStation] = []
            let metros = list.filter { $0.kind == "地铁站" }
            let buses = list.filter { $0.kind == "公交站" }
            picked.append(contentsOf: metros.prefix(3))
            picked.append(contentsOf: buses.prefix(max(2, 5 - picked.count)))
            picked.sort { $0.distance < $1.distance }
            nearby = Array(picked.prefix(6))
            if nearby.isEmpty {
                statusText = anyOK ? "附近暂时没有检索到地铁站或公交站" : "附近站点检索失败，请检查网络"
            } else {
                let mc = nearby.filter { $0.kind == "地铁站" }.count
                let bc = nearby.count - mc
                statusText = "已找到附近 \(mc) 座地铁站、\(bc) 个公交站，点按条目可在 Apple 地图中导航"
                withAnimation(.easeInOut(duration: 0.6)) {
                    camera = .region(MKCoordinateRegion(center: l.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)))
                }
            }
            nearbyLoading = false
        }
    }

    /// 在 Apple 地图 App 中打开步行导航
    private func openInAppleMaps(_ n: NearbyStation) {
        let placemark = MKPlacemark(coordinate: n.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = n.name
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
        ])
    }
}