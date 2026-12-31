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

// MARK: - 站点坐标补全（离线高德 GCJ-02 坐标优先，缺失时用 Apple 地图 MKLocalSearch）

@MainActor
final class StationGeocoder: ObservableObject {
    static let shared = StationGeocoder()

    private var cache: [String: CLLocationCoordinate2D] = [:]
    private let guangzhou = CLLocationCoordinate2D(latitude: 23.1291, longitude: 113.2644)

    private init() {}

    private func inGuangzhou(_ c: CLLocationCoordinate2D) -> Bool {
        c.latitude >= 22.5 && c.latitude <= 23.6 && c.longitude >= 112.8 && c.longitude <= 113.9
    }

    /// 返回可直接放到 Apple 地图上的坐标（GCJ-02）：离线站点坐标本身就是高德 GCJ-02，无需再转换；Apple 检索结果同样为 GCJ-02
    func coordinate(for name: String) async -> CLLocationCoordinate2D? {
        if let c = TransitData.shared.stationCoord(name) {
            return c
        }
        if let c = cache[name] { return c }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = "\(name)地铁站 广州"
        req.region = MKCoordinateRegion(center: guangzhou, span: MKCoordinateSpan(latitudeDelta: 0.9, longitudeDelta: 0.9))
        if let resp = try? await mkLocalSearchAsync(req), let item = resp.mapItems.first {
            let c = item.placemark.coordinate
            if inGuangzhou(c) {
                cache[name] = c
                return c
            }
        }
        return nil
    }
}

// MARK: - 地图标注模型

struct MapPin: Identifiable {
    let index: Int
    let name: String
    let coordinate: CLLocationCoordinate2D
    let colorHex: String
    var isExpress: Bool = false
    var isInterchange: Bool = false
    var isOpen: Bool = true
    var id: String { name }
}

struct NearbyStation: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
    let distance: CLLocationDistance
    var kind: String = "地铁站"
    var routeId: String? = nil
}

private struct MapStationTarget: Identifiable {
    let routeId: String
    let index: Int
    var id: String { "\(routeId)-\(index)" }
}

/// 全市地图模式：一条线路的折线
struct AllLinePolyline: Identifiable {
    let id: String
    let colorHex: String
    let coords: [CLLocationCoordinate2D]
}

// MARK: - 地图页（Apple 地图 + 定位）

struct MapExplorerView: View {
    let initialRouteId: String?
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    @StateObject private var loc = LocationManager()
    @State private var camera: MapCameraPosition
    @State private var region: MKCoordinateRegion
    @State private var selectedRouteId: String
    @State private var pins: [MapPin] = []
    @State private var selectedName: String? = nil
    @State private var nearby: [NearbyStation] = []
    @State private var loading: Bool = false
    @State private var nearbyLoading: Bool = false
    @State private var statusText: String = "选择线路后，用内置离线坐标在 Apple 地图上标注全线站点"
    @State private var resolveTask: Task<Void, Never>? = nil
    @State private var didAutoResolve: Bool = false
    @State private var stationSheet: MapStationTarget? = nil
    // 列车运行状态（按时刻表实时推算）+ 全市地图
    static let allId = "__all__"
    @State private var trains: [SimTrain] = []
    @State private var trainStatus: [TrainDirStatus] = []
    @State private var trainTimer: Task<Void, Never>? = nil
    @State private var allPolylines: [AllLinePolyline] = []
    @State private var allPins: [MapPin] = []
    @State private var allOnlineCount: Int = 0

    init(initialRouteId: String?, app: AppState, favs: FavoritesStore) {
        self.initialRouteId = initialRouteId
        _app = ObservedObject(wrappedValue: app)
        _favs = ObservedObject(wrappedValue: favs)
        let rid = (initialRouteId == "all" ? Self.allId : initialRouteId) ?? "1"
        _selectedRouteId = State(initialValue: rid)
        let r = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 23.1291, longitude: 113.2644),
            span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
        )
        _camera = State(initialValue: .region(r))
        _region = State(initialValue: r)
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
        .sheet(item: $stationSheet) { t in
            StationSheetView(routeId: t.routeId, index: t.index, initialDir: 0, app: app, favs: favs)
                .presentationDetents([.height(640), .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.card)
        }
        .onDisappear {
            trainTimer?.cancel()
            resolveTask?.cancel()
        }
    }

    private var isAllCity: Bool { selectedRouteId == Self.allId }

    private var currentPins: [MapPin] { isAllCity ? allPins : pins }

    private var selectedPin: MapPin? {
        guard let n = selectedName else { return nil }
        return currentPins.first { $0.name == n }
    }

    private var visibleLabels: Set<String> {
        var out = Set<String>()
        let list = currentPins
        if let s = selectedName, list.contains(where: { $0.name == s }) { out.insert(s) }
        let lonSpan = max(region.span.longitudeDelta, 0.0008)
        let latSpan = max(region.span.latitudeDelta, 0.0008)
        // 全市模式站点很密：放大到一定级别、或点选了换乘站时才显示站名
        let allowLabels = !isAllCity || lonSpan < 0.16
        let ordered = list.sorted { a, b in
            priority(a) > priority(b)
        }
        var placed: [CLLocationCoordinate2D] = []
        for p in ordered where p.isOpen {
            if out.contains(p.name) { placed.append(p.coordinate); continue }
            if !allowLabels { continue }
            let clash = placed.contains { q in
                abs(q.longitude - p.coordinate.longitude) < lonSpan * 0.19 &&
                abs(q.latitude - p.coordinate.latitude) < latSpan * 0.034
            }
            if !clash {
                out.insert(p.name)
                placed.append(p.coordinate)
            }
        }
        return out
    }

    private func priority(_ p: MapPin) -> Int {
        var s = 0
        if p.name == selectedName { s += 8 }
        if p.isInterchange { s += 4 }
        if p.isExpress { s += 2 }
        return s
    }

    private var mapLayer: some View {
        let labels = visibleLabels
        return Map(position: $camera) {
            UserAnnotation()

            if isAllCity {
                ForEach(allPolylines) { pl in
                    MapPolyline(coordinates: pl.coords)
                        .stroke(Color(hex: pl.colorHex), lineWidth: 3.2)
                }
                ForEach(allPins) { pin in
                    Annotation(pin.name, coordinate: pin.coordinate, anchor: .center) {
                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                selectedName = (selectedName == pin.name) ? nil : pin.name
                            }
                        } label: {
                            pinView(pin, labeled: labels.contains(pin.name))
                        }
                        .buttonStyle(.plain)
                    }
                    .annotationTitles(.hidden)
                }
            } else {
                if pins.count >= 2, let route = TransitData.shared.routeById[selectedRouteId] {
                    MapPolyline(coordinates: pins.map { $0.coordinate })
                        .stroke(Color(hex: route.color), lineWidth: 4.5)
                }

                ForEach(pins) { pin in
                    Annotation(pin.name, coordinate: pin.coordinate, anchor: .bottom) {
                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                selectedName = (selectedName == pin.name) ? nil : pin.name
                            }
                        } label: {
                            pinView(pin, labeled: labels.contains(pin.name))
                        }
                        .buttonStyle(.plain)
                    }
                    .annotationTitles(.hidden)
                }

                ForEach(trains) { t in
                    Annotation("", coordinate: t.coordinate, anchor: .center) {
                        trainMarker(t)
                    }
                    .annotationTitles(.hidden)
                }
            }

            ForEach(nearby) { n in
                Marker(n.name, coordinate: n.coordinate)
                    .tint(n.kind == "地铁站" ? .orange : .green)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .continuous) { ctx in
            region = ctx.region
        }
        .ignoresSafeArea()
    }

    /// 地图上的列车位置标记（按时刻表推算，不是实时列车定位）
    private func trainMarker(_ t: SimTrain) -> some View {
        let c = TransitData.shared.routeById[t.routeId]?.color ?? "#0A84FF"
        return Image(systemName: "tram.fill")
            .font(.system(size: 9, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 20, height: 16)
            .background(Capsule().fill(Color(hex: c)))
            .overlay(Capsule().stroke(Color.white.opacity(0.95), lineWidth: 1.3))
            .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
    }

    @ViewBuilder
    private func pinView(_ pin: MapPin, labeled: Bool) -> some View {
        let selected = selectedName == pin.name
        let lineColor = Color(hex: pin.colorHex)
        VStack(spacing: 1) {
            if labeled {
                HStack(spacing: 3) {
                    if pin.isExpress {
                        Text("快")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Color(hex: "#1c1300"))
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color(hex: "#ffb020")))
                    }
                    Text(pin.name)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(selected ? lineColor : Color.black.opacity(0.72))
                )
                .overlay(
                    Capsule().stroke(selected ? Color.white : lineColor.opacity(0.9), lineWidth: selected ? 1.6 : 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            }

            ZStack {
                if pin.isExpress && pin.isOpen {
                    Circle()
                        .stroke(Color(hex: "#ffb020"), lineWidth: 1.8)
                        .frame(width: 15, height: 15)
                }
                Circle()
                    .fill(pin.isOpen ? (pin.isInterchange ? Color.white : lineColor) : Color.black.opacity(0.55))
                    .frame(width: selected ? 12 : (pin.isInterchange ? 10 : 7.5),
                           height: selected ? 12 : (pin.isInterchange ? 10 : 7.5))
                    .overlay(
                        Circle().stroke(
                            pin.isOpen ? (pin.isInterchange ? lineColor : Color.white) : Color.white.opacity(0.55),
                            lineWidth: 2
                        )
                    )
                    .overlay(
                        Circle()
                            .stroke(Color.white, lineWidth: selected ? 2 : 0)
                            .padding(-3)
                    )
            }
            .frame(height: 15)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text("地图")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            if isAllCity {
                HStack(spacing: 4) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text("全市")
                        .font(.system(size: 13, weight: .heavy))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.accent))
            } else if let r = TransitData.shared.routeById[selectedRouteId] {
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
                Button {
                    selectRoute(Self.allId)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "map.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text("全市")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(isAllCity ? Color.white : Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(isAllCity ? Theme.accent : Theme.card.opacity(0.94)))
                }
                .buttonStyle(.plain)
                ForEach(TransitData.shared.metro.routes) { r in
                    let hasEx = TransitData.shared.hasExpress(r.id)
                    Button {
                        selectRoute(r.id)
                    } label: {
                        HStack(spacing: 6) {
                            LineBadge(text: r.badge, color: r.color, fg: r.fg, size: 20)
                            Text(r.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(selectedRouteId == r.id ? Color.white : Theme.textPrimary)
                            if hasEx {
                                Text("快")
                                    .font(.system(size: 8.5, weight: .heavy))
                                    .foregroundStyle(Color(hex: "#1c1300"))
                                    .padding(.horizontal, 3)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color(hex: "#ffb020")))
                            }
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
        let d = TransitData.shared
        let expr = isAllCity ? nil : d.expressInfo(selectedRouteId)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                if loading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.accent)
                }
                Text(statusText)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }

            if let pin = selectedPin {
                selectedStationRow(pin)
            }

            if isAllCity {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "tram.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.green)
                        .padding(.top, 1)
                    Text("全网当前约 \(allOnlineCount) 列列车运行中（按时刻表推算）；点选上方任一线路可查看列车位置与运行区间。")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !trainStatus.isEmpty {
                trainStatusBlock
            }

            if let ex = expr, let note = ex.note {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(hex: "#ffb020"))
                        .padding(.top, 2)
                    Text(note)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
                                    .foregroundStyle(Theme.textPrimary)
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

            Text("站点坐标为高德地图公开地铁数据（GCJ-02，与 Apple 地图底图同源，已修正此前 OSM 站点 100–200 米的偏差；新开通站点用 OSM / 公开资料纠偏），线路折线按站点顺序连接；出口为 OSM 坐标已做 WGS-84 → GCJ-02 纠偏；换乘站为白点，金色「快」为快车停靠站；彩色列车图标为按时刻表推算的当前运行位置（不是实时列车定位）；点按站点可看站名与站点详情。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .glassCard()
        .padding(.bottom, 8)
    }

    private var currentRouteColor: String {
        TransitData.shared.routeById[selectedRouteId]?.color ?? "#0A84FF"
    }

    /// 列车运行状态卡片：两个方向在线列车数与最远一列所在区间
    private var trainStatusBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "tram.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.green)
                Text("列车运行状态（按时刻表实时推算）")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                Text("\(trains.count) 列在线")
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(trains.isEmpty ? Theme.textTertiary : Theme.green)
            }
            ForEach(trainStatus) { st in
                HStack(alignment: .center, spacing: 6) {
                    Circle()
                        .fill(Color(hex: currentRouteColor))
                        .frame(width: 6, height: 6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(st.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text(st.count > 0 ? "最近区间 " + st.nearestSeg : st.nearestSeg)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text("\(st.count) 列")
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(st.count > 0 ? Theme.eta : Theme.textTertiary)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
    }

    @ViewBuilder
    private func selectedStationRow(_ pin: MapPin) -> some View {
        let d = TransitData.shared
        let expr = d.expressInfo(selectedRouteId)
        let meta = d.stationMeta(pin.name)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(pin.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if expr != nil {
                        if pin.isExpress {
                            Text("快车停靠")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color(hex: "#1c1300"))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(hex: "#ffb020")))
                        } else {
                            Pill(text: "仅慢车停靠", style: .off)
                        }
                    }
                }
                HStack(spacing: 4) {
                    ForEach(meta?.lines ?? []) { sl in
                        LineBadge(text: sl.badge, color: sl.color, fg: sl.fg, size: 16)
                    }
                    if d.exits(for: pin.name).isEmpty == false {
                        Text("\(d.exits(for: pin.name).count) 个出入口")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }
            Spacer(minLength: 4)
            Button {
                if let m = meta, let line = m.lines.first(where: { $0.routeId == selectedRouteId }) ?? m.lines.first {
                    let rid = d.resolveTransferRoute(lineId: line.id, stationName: pin.name)
                    if let route = d.routeById[rid], let idx = route.stations.firstIndex(where: { $0.name == pin.name }) {
                        stationSheet = MapStationTarget(routeId: rid, index: idx)
                    }
                }
            } label: {
                Text("站点详情")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
    }

    private func distanceText(_ d: CLLocationDistance) -> String {
        if d < 1000 { return "\(Int(d.rounded())) 米" }
        return String(format: "%.1f 公里", d / 1000.0)
    }

    // MARK: - 线路站点解析（离线坐标优先）

    private func selectRoute(_ id: String) {
        selectedRouteId = id
        selectedName = nil
        nearby = []
        resolveTask?.cancel()
        trainTimer?.cancel()
        trains = []
        trainStatus = []
        if id == Self.allId {
            pins = []
            selectAllCity()
            return
        }
        allPolylines = []
        allPins = []
        guard let route = TransitData.shared.routeById[id] else { return }
        let rows = TransitData.shared.routeRows(id)
        let total = rows.count
        loading = true
        pins = []
        statusText = "正在标注 \(route.name) 站点坐标…"
        resolveTask = Task { @MainActor in
            var out: [MapPin] = []
            var missing = 0
            for (i, row) in rows.enumerated() {
                if Task.isCancelled { return }
                if let c = await StationGeocoder.shared.coordinate(for: row.name) {
                    let openSt = TransitData.shared.routeById[id]?.stations[row.index]
                    let openNow = openSt.map { TransitData.shared.isOpen($0) } ?? row.open
                    let pin = MapPin(
                        index: row.index,
                        name: row.name,
                        coordinate: c,
                        colorHex: route.color,
                        isExpress: TransitData.shared.isExpressStop(routeId: id, station: row.name),
                        isInterchange: !row.transfers.isEmpty,
                        isOpen: openNow
                    )
                    out.append(pin)
                } else {
                    missing += 1
                }
                if i == total - 1 || (i + 1) % 4 == 0 {
                    pins = out
                    statusText = "正在标注 \(route.name) 站点 \(i + 1)/\(total)"
                }
            }
            pins = out
            loading = false
            if out.isEmpty {
                statusText = "未能获取该线路站点坐标，请检查网络后重试"
            } else {
                let openCount = out.filter { $0.isOpen }.count
                let offline = out.filter { TransitData.shared.stationCoord($0.name) != nil }.count
                var s = "\(route.name) · 已标注 \(openCount) 站（离线坐标 \(offline) 站"
                s += missing > 0 ? "，\(missing) 站暂缺坐标）" : "）"
                statusText = s
                fitCamera(out.map { $0.coordinate })
                startTrainLoop(routeId: id, pins: out)
            }
        }
    }

    /// 全市地铁图：一次性画出所有线路折线 + 换乘站，并统计全网在线列车数
    private func selectAllCity() {
        let d = TransitData.shared
        loading = true
        statusText = "正在加载全市地铁图…"
        var polylines: [AllLinePolyline] = []
        var stationMap: [String: MapPin] = [:]
        for r in d.metro.routes {
            var coords: [CLLocationCoordinate2D] = []
            for st in r.stations {
                guard let c = d.stationCoord(st.name) else { continue }
                coords.append(c)
                if stationMap[st.name] == nil {
                    let meta = d.stationMeta(st.name)
                    stationMap[st.name] = MapPin(
                        index: 0,
                        name: st.name,
                        coordinate: c,
                        colorHex: r.color,
                        isExpress: d.isExpressStop(routeId: r.id, station: st.name),
                        isInterchange: (meta?.lines.count ?? 0) > 1,
                        isOpen: d.isOpen(st)
                    )
                }
            }
            if coords.count >= 2 {
                polylines.append(AllLinePolyline(id: r.id, colorHex: r.color, coords: coords))
            }
        }
        allPolylines = polylines
        allPins = stationMap.values.filter { $0.isInterchange }.sorted { $0.name < $1.name }
        let now = Date()
        var online = 0
        for r in d.metro.routes {
            online += TrainSimulator.onlineCount(routeId: r.id, now: now)
        }
        allOnlineCount = online
        loading = false
        statusText = "全市地铁图 · \(d.metro.routes.count) 条线路 · \(stationMap.count) 座车站（标出 \(allPins.count) 座换乘站）"
        if !allPolylines.isEmpty {
            fitCamera(allPolylines.flatMap { $0.coords })
        }
    }

    /// 每 2 秒按时刻表重算一次列车当前位置与两个方向的运行状态
    private func startTrainLoop(routeId: String, pins: [MapPin]) {
        trainTimer?.cancel()
        var map: [String: CLLocationCoordinate2D] = [:]
        for p in pins where map[p.name] == nil { map[p.name] = p.coordinate }
        let coordMap = map
        let now0 = Date()
        let ts0 = TrainSimulator.trains(routeId: routeId, now: now0, coord: { coordMap[$0] })
        trains = ts0
        trainStatus = TrainSimulator.status(routeId: routeId, trains: ts0, now: now0)
        trainTimer = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { break }
                if selectedRouteId != routeId { return }
                let now = Date()
                let ts = TrainSimulator.trains(routeId: routeId, now: now, coord: { coordMap[$0] })
                trains = ts
                trainStatus = TrainSimulator.status(routeId: routeId, trains: ts, now: now)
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
        // 竖屏：纬度跨度放大 2.2 倍，避免线路被上下卡片挡住
        let latSpan = max(0.05, (maxLat - minLat) * 2.25)
        let lonSpan = max(0.04, (maxLon - minLon) * 1.45)
        let span = MKCoordinateSpan(
            latitudeDelta: max(latSpan, lonSpan * 1.55),
            longitudeDelta: max(lonSpan, latSpan / 1.55)
        )
        let reg = MKCoordinateRegion(center: center, span: span)
        withAnimation(.easeInOut(duration: 0.6)) {
            camera = .region(reg)
            region = reg
        }
    }

    // MARK: - 附近站点（地铁站离线坐标 + Apple 地图公交站检索）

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
        statusText = "正在查找附近地铁站与公交站…"
        Task { @MainActor in
            let d = TransitData.shared
            var list: [NearbyStation] = []
            // 用户定位为 WGS-84，先转 GCJ-02 再与站点坐标（GCJ-02）算距离
            let here = CoordTransform.wgs2gcj(l.coordinate)
            // 地铁站：离线坐标直接算距离（无网络也可用）
            for m in d.nearestStations(to: here, limit: 3) {
                let rid = d.stationMeta(m.name)?.lines.first?.routeId
                list.append(NearbyStation(name: m.name, coordinate: m.coord, distance: m.distance, kind: "地铁站", routeId: rid))
            }
            // 公交站：Apple 地图检索
            var busOK = false
            let req = MKLocalSearch.Request()
            req.naturalLanguageQuery = "公交站"
            req.region = MKCoordinateRegion(center: here, latitudinalMeters: 3500, longitudinalMeters: 3500)
            if let resp = try? await mkLocalSearchAsync(req) {
                busOK = true
                var seen = Set<String>()
                var buses: [NearbyStation] = []
                for item in resp.mapItems {
                    let c = item.placemark.coordinate
                    let nm = item.name ?? "公交站"
                    if seen.contains(nm) { continue }
                    seen.insert(nm)
                    let dist = CLLocation(latitude: here.latitude, longitude: here.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                    buses.append(NearbyStation(name: nm, coordinate: c, distance: dist, kind: "公交站"))
                }
                buses.sort { $0.distance < $1.distance }
                list.append(contentsOf: buses.prefix(3))
            }
            list.sort { $0.distance < $1.distance }
            nearby = Array(list.prefix(6))
            if nearby.isEmpty {
                statusText = busOK ? "附近暂时没有检索到地铁站或公交站" : "附近站点检索失败，请检查网络"
            } else {
                let mc = nearby.filter { $0.kind == "地铁站" }.count
                let bc = nearby.count - mc
                statusText = "已找到附近 \(mc) 座地铁站、\(bc) 个公交站，点按条目可在 Apple 地图中导航"
                let reg = MKCoordinateRegion(center: here, span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
                withAnimation(.easeInOut(duration: 0.6)) {
                    camera = .region(reg)
                    region = reg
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