import Foundation
import Combine

struct FavEntry: Codable, Identifiable, Hashable {
    /// 站点所在路径 id（或公交线路 id）
    var routeId: String
    var name: String
    /// station | bus
    var type: String
    var badge: String
    var color: String
    var fg: String

    var id: String { type + "|" + routeId + "|" + name }

    enum CodingKeys: String, CodingKey {
        case routeId = "id"
        case name, type, badge, color, fg
    }
}

struct RecentEntry: Codable, Identifiable, Hashable {
    var from: String
    var to: String
    var ts: Double
    var id: String { from + "→" + to }
}

/// 本地持久化：收藏（最多 8 个）与最近换乘（最多 5 条）
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    @Published private(set) var favs: [FavEntry] = []
    @Published private(set) var recents: [RecentEntry] = []

    private let favKey = "ycwx_favs_v1"
    private let recentKey = "ycwx_recent_v1"
    private let maxFavs = 8
    private let maxRecents = 5

    private init() {
        favs = Self.read([FavEntry].self, key: favKey) ?? []
        recents = Self.read([RecentEntry].self, key: recentKey) ?? []
    }

    private static func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func isFav(id: String, name: String) -> Bool {
        favs.contains { $0.routeId == id && $0.name == name }
    }

    @discardableResult
    func toggleFav(_ entry: FavEntry) -> Bool {
        if let idx = favs.firstIndex(where: { $0.routeId == entry.routeId && $0.name == entry.name }) {
            favs.remove(at: idx)
            write(favs, key: favKey)
            return false
        }
        favs.append(entry)
        while favs.count > maxFavs { favs.removeFirst() }
        write(favs, key: favKey)
        return true
    }

    func removeFav(id: String, name: String) {
        favs.removeAll { $0.routeId == id && $0.name == name }
        write(favs, key: favKey)
    }

    @discardableResult
    func pushRecent(from: String, to: String) -> [RecentEntry] {
        var list = recents.filter { !($0.from == from && $0.to == to) }
        list.insert(RecentEntry(from: from, to: to, ts: Date().timeIntervalSince1970 * 1000), at: 0)
        if list.count > maxRecents { list = Array(list.prefix(maxRecents)) }
        recents = list
        write(recents, key: recentKey)
        return list
    }
}