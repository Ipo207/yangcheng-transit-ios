import AppIntents
import Foundation

/// 主屏小组件可选的「站点 + 方向」实体（如「5号线 · 淘金 · 往 黄埔新港」）
struct WidgetStopEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "地铁站与方向")
    static var defaultQuery = WidgetStopQuery()

    let id: String
    let routeId: String
    let station: String
    let dir: Int
    let title: String
    let searchKey: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct WidgetStopQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetStopEntity] {
        let set = Set(identifiers)
        return Self.all.filter { set.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [WidgetStopEntity] {
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Self.all }
        return Self.all.filter { $0.searchKey.localizedCaseInsensitiveContains(q) }
    }

    func suggestedEntities() async throws -> [WidgetStopEntity] {
        Self.all
    }

    private static let all: [WidgetStopEntity] = {
        let d = TransitData.shared
        let now = Date()
        var out: [WidgetStopEntity] = []
        for r in d.metro.routes {
            let rows = d.routeRows(r.id, now: now)
            for (idx, row) in rows.enumerated() where row.open {
                let dm = ScheduleEngine.dirInfo(r.id, idx, now: now)
                let labels = dm?.labels ?? ["往 \(r.to)", "往 \(r.from)"]
                for dir in 0...1 {
                    let dirLabel = dir < labels.count ? labels[dir] : (dir == 0 ? "方向一" : "方向二")
                    let title = "\(r.name) · \(row.name) · \(dirLabel)"
                    let searchKey = "\(r.name) \(r.badge)号线 \(row.name) \(dirLabel)"
                    out.append(
                        WidgetStopEntity(
                            id: "\(r.id)|\(idx)|\(dir)",
                            routeId: r.id,
                            station: row.name,
                            dir: dir,
                            title: title,
                            searchKey: searchKey
                        )
                    )
                }
            }
        }
        return out
    }()
}

/// 长按主屏小组件 → 编辑小组件时选择要显示的站点与方向
struct SelectWidgetStopIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "选择地铁站与方向"
    static var description = IntentDescription("选择主屏小组件要显示的地铁站及运行方向。")

    @Parameter(title: "站点与方向", description: "例如：5号线 · 淘金 · 往 黄埔新港")
    var stop: WidgetStopEntity?

    init() {}

    init(stop: WidgetStopEntity?) {
        self.stop = stop
    }
}

/// 主屏小组件可选的「地铁站」实体（不含方向，用于双方向到站等小组件）
struct WidgetStationEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "地铁站")
    static var defaultQuery = WidgetStationQuery()

    let id: String
    let routeId: String
    let station: String
    let title: String
    let searchKey: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct WidgetStationQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetStationEntity] {
        let set = Set(identifiers)
        return Self.all.filter { set.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [WidgetStationEntity] {
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return Self.all }
        return Self.all.filter { $0.searchKey.localizedCaseInsensitiveContains(q) }
    }

    func suggestedEntities() async throws -> [WidgetStationEntity] {
        Self.all
    }

    private static let all: [WidgetStationEntity] = {
        let d = TransitData.shared
        let now = Date()
        var out: [WidgetStationEntity] = []
        for r in d.metro.routes {
            let rows = d.routeRows(r.id, now: now)
            for (idx, row) in rows.enumerated() where row.open {
                let title = "\(r.name) · \(row.name)"
                let searchKey = "\(r.name) \(r.badge)号线 \(row.name)"
                out.append(
                    WidgetStationEntity(
                        id: "\(r.id)|\(idx)",
                        routeId: r.id,
                        station: row.name,
                        title: title,
                        searchKey: searchKey
                    )
                )
            }
        }
        return out
    }()
}

/// 长按主屏小组件 → 编辑小组件时选择要显示的地铁站（双方向）
struct SelectWidgetStationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "选择地铁站"
    static var description = IntentDescription("选择主屏小组件要显示的地铁站。")

    @Parameter(title: "地铁站", description: "例如：5号线 · 淘金")
    var station: WidgetStationEntity?

    init() {}

    init(station: WidgetStationEntity?) {
        self.station = station
    }
}