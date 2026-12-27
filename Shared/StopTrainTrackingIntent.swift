import ActivityKit
import AppIntents
import Foundation

extension Notification.Name {
    /// 灵动岛 / 锁屏上的「停止追踪」按钮被点击时发出
    static let stopTrainTrackingRequested = Notification.Name("com.ipo207.yangchengtransit.stopTrainTracking")
}

/// 在灵动岛 / 锁屏直接结束列车追踪，无需打开 App
struct StopTrainTrackingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "停止列车追踪"
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        for activity in Activity<ArrivalActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        NotificationCenter.default.post(name: .stopTrainTrackingRequested, object: nil)
        return .result()
    }
}