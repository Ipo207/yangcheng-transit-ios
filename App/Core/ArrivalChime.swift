import Foundation
import AVFoundation
import UIKit

/// 列车快到达提示音：首页「最近地铁站」双方向与「下一班」卡片所跟踪的站点，
/// 任一方向剩余 ≤ 30 秒时播放一声提示音（叮咚）+ 成功触感反馈，每班车只响一次。
@MainActor
final class ArrivalChime: ObservableObject {
    static let shared = ArrivalChime()
    /// 提示音开关（关于页可关，默认开启）
    static let enabledKey = "arrivalChimeOn"
    /// 提前多少秒开始提示
    static let leadSeconds: Double = 30

    private var player: AVAudioPlayer?
    private var playedKeys: Set<String> = []
    private var tickTask: Task<Void, Never>?
    private var started = false

    private init() {}

    var isEnabled: Bool {
        let d = UserDefaults.standard
        if d.object(forKey: Self.enabledKey) == nil { return true }
        return d.bool(forKey: Self.enabledKey)
    }

    /// 由 RootView 启动：常驻前台每 0.5 秒检查一次
    func start() {
        guard !started else { return }
        started = true
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }

    /// 当前需要监听的站点：最近地铁站（优先）+ 首页「下一班」卡片站点
    private func targets() -> [(routeId: String, station: String)] {
        var out: [(String, String)] = []
        if let st = LaunchStationCoordinator.shared.nearestStation,
           let pr = LaunchStationCoordinator.primaryRoute(for: st) {
            out.append((pr.routeId, st))
        }
        let fav = FavoritesStore.shared.favs.first(where: { $0.type == "station" })
        let home = fav.map { ($0.routeId, $0.name) } ?? ("5", "淘金")
        if let route = TransitData.shared.routeById[home.0], route.stations.contains(where: { $0.name == home.1 }) {
            if !out.contains(where: { $0.0 == home.0 && $0.1 == home.1 }) {
                out.append(home)
            }
        }
        return out
    }

    private func check() {
        guard isEnabled else { return }
        let now = Date()
        let d = TransitData.shared
        for t in targets() {
            guard let route = d.routeById[t.routeId],
                  let idx = route.stations.firstIndex(where: { $0.name == t.station }) else { continue }
            for dir in 0...1 {
                let info = ScheduleEngine.arrInfo(t.routeId, idx, dir, now)
                guard info.status == "run", info.waitSec > 1, info.waitSec <= Self.leadSeconds else { continue }
                let arriveAt = now.addingTimeInterval(info.waitSec)
                // 同一班车（到达时刻落在同一个 45 秒桶内）只提示一次
                let bucket = Int(arriveAt.timeIntervalSince1970 / 45)
                let key = "\(t.routeId)|\(t.station)|\(dir)|\(bucket)"
                if playedKeys.contains(key) { continue }
                playedKeys.insert(key)
                if playedKeys.count > 80 { playedKeys.removeAll() }
                play()
            }
        }
    }

    /// 播放内置提示音 + 触感反馈
    func play() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        if player == nil,
           let url = Bundle.main.url(forResource: "chime", withExtension: "wav") {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.prepareToPlay()
        }
        player?.currentTime = 0
        player?.play()
    }
}