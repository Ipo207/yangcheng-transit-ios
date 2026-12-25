import ActivityKit
import Foundation
import SwiftUI

/// 灵动岛 / 锁屏实时活动：使用 Apple 官方 ActivityKit（Live Activities）
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var activity: Activity<ArrivalActivityAttributes>?

    private init() {}

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func isActive(station: String) -> Bool {
        guard let a = activity else { return false }
        return a.attributes.stationName == station && a.activityState == .active
    }

    func start(route: MetroRoute, station: String, direction: String, info: ArrInfo, now: Date) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if let old = activity {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
            activity = nil
        }
        let attrs = ArrivalActivityAttributes(
            lineId: route.id,
            lineName: route.name,
            lineBadge: route.badge,
            lineColorHex: route.color,
            lineFgHex: route.fg,
            stationName: station,
            directionLabel: direction
        )
        let state = ArrivalActivityAttributes.ContentState(
            status: info.status,
            waitSeconds: info.waitSec,
            targetDate: now.addingTimeInterval(max(0, info.waitSec)),
            label: info.waitLabel.isEmpty ? "下一班到站" : info.waitLabel,
            subText: info.subText,
            nextTimes: info.clockTimes
        )
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(max(60, info.waitSec + 30)))
        do {
            activity = try Activity.request(attributes: attrs, content: content, pushType: nil)
        } catch {
            activity = nil
        }
    }

    func end() {
        if let a = activity {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
    }
}