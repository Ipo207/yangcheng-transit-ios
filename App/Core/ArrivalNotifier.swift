import Foundation
import UserNotifications

/// 追踪到站列车的本地通知：在到站前约 3 分钟与到站时各提醒一次。
/// 定时由系统投递，App 被挂起后仍会按时触发。
@MainActor
final class ArrivalNotifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = ArrivalNotifier()
    private static let earlyID = "yangcheng.track.arrival.early"
    private static let arrivedID = "yangcheng.track.arrival.arrived"

    private let center = UNUserNotificationCenter.current()
    /// 每次取消/重新追踪时自增，避免授权弹窗返回时把已停止的追踪又排上通知
    private var generation = 0
    private var lastKey: String?

    private override init() {
        super.init()
        center.delegate = self
    }

    /// 为站点到站追踪排定「到站前 3 分钟」与「到站」两条本地通知；同一班次不重复排程
    func scheduleStationArrival(routeId: String, lineName: String, station: String, arrival: Date, now: Date = Date()) {
        guard arrival.timeIntervalSince(now) > 1 else { return }
        let key = "\(routeId)|\(station)|\(Int(arrival.timeIntervalSince1970))"
        if key == lastKey { return }
        let gen = generation
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let ok = await self.ensureAuthorized()
            guard ok, gen == self.generation else { return }
            self.lastKey = key
            self.center.removePendingNotificationRequests(withIdentifiers: [Self.earlyID, Self.arrivedID])

            let earlyInterval = arrival.addingTimeInterval(-180).timeIntervalSince(now)
            if earlyInterval > 2 {
                let c = UNMutableNotificationContent()
                c.title = "\(lineName) · 即将到站"
                c.body = "开往 \(station) 站的列车还有约 3 分钟到站"
                c.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: earlyInterval, repeats: false)
                try? await self.center.add(UNNotificationRequest(identifier: Self.earlyID, content: c, trigger: trigger))
            }

            let arrivedInterval = max(1, arrival.timeIntervalSince(now))
            let c = UNMutableNotificationContent()
            c.title = "\(lineName) · 列车到站"
            c.body = "所追踪的列车已到达 \(station) 站"
            c.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: arrivedInterval, repeats: false)
            try? await self.center.add(UNNotificationRequest(identifier: Self.arrivedID, content: c, trigger: trigger))
        }
    }

    /// 停止追踪或切换到其他活动时，撤掉尚未触发的到站通知
    func cancelArrival() {
        generation += 1
        lastKey = nil
        center.removePendingNotificationRequests(withIdentifiers: [Self.earlyID, Self.arrivedID])
    }

    private func ensureAuthorized() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        default:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }

    /// App 在前台时也允许到站通知弹出横幅并响铃
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.identifier.hasPrefix("yangcheng.track.arrival") {
            completionHandler([.banner, .sound, .list])
        } else {
            completionHandler([])
        }
    }
}