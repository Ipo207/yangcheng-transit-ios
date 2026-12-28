import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 主屏小组件：联网实时近五班列车列表（中号 / 大号）

struct UpcomingRow: Identifiable {
    let id: Int
    let time: String
    let waitText: String
}

struct UpcomingListEntry: TimelineEntry {
    let date: Date
    let station: String
    let routeName: String
    let badge: String
    let colorHex: String
    let fgHex: String
    let direction: String
    let rows: [UpcomingRow]
    let status: String
    let waitSec: Double
    let targetDate: Date
    let isLive: Bool
    let sourceText: String
    let emptyText: String
}

struct UpcomingListProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> UpcomingListEntry {
        entry(for: Date(), configuration: SelectWidgetStopIntent(stop: nil), live: nil)
    }

    func snapshot(for configuration: SelectWidgetStopIntent, in context: Context) async -> UpcomingListEntry {
        let now = Date()
        if context.isPreview {
            return entry(for: now, configuration: configuration, live: nil)
        }
        let live: StationLive?
        if let sel = resolve(configuration, now: now) {
            live = await MetroRealtimeService.fetchStationLive(routeId: sel.routeId, index: sel.idx, dir: sel.dir, now: now)
        } else {
            live = nil
        }
        return entry(for: now, configuration: configuration, live: live)
    }

    func timeline(for configuration: SelectWidgetStopIntent, in context: Context) async -> Timeline<UpcomingListEntry> {
        let now = Date()
        let sel = resolve(configuration, now: now)
        let live: StationLive?
        if let sel = sel {
            live = await MetroRealtimeService.fetchStationLive(routeId: sel.routeId, index: sel.idx, dir: sel.dir, now: now)
        } else {
            live = nil
        }
        let dates = WidgetRealtimeHelper.transitionDates(live: live, now: now, limit: 5)
        let entries = dates.map { entry(for: $0, configuration: configuration, live: live) }
        let hasLive = (live?.supported == true) && (live?.error == nil)
        return Timeline(entries: entries, policy: WidgetRealtimeHelper.reloadPolicy(now: now, hasLive: hasLive))
    }

    private func resolve(_ configuration: SelectWidgetStopIntent, now: Date) -> (routeId: String, idx: Int, dir: Int)? {
        let selection = configuration.stop
        let routeId = selection?.routeId ?? "5"
        let station = selection?.station ?? "淘金"
        let dir = selection?.dir ?? 0
        let rows = TransitData.shared.routeRows(routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == station && $0.open }) else { return nil }
        return (routeId, idx, dir)
    }

    private func entry(for now: Date, configuration: SelectWidgetStopIntent, live: StationLive?) -> UpcomingListEntry {
        // 未配置时默认 5 号线淘金 · 往黄埔新港
        let selection = configuration.stop
        let routeId = selection?.routeId ?? "5"
        let station = selection?.station ?? "淘金"
        let dir = selection?.dir ?? 0

        let d = TransitData.shared
        let r = d.routeById[routeId]
        let rows = d.routeRows(routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == station && $0.open }) else {
            return UpcomingListEntry(
                date: now, station: station, routeName: r?.name ?? "地铁",
                badge: r?.badge ?? "5", colorHex: r?.color ?? "#e2231a", fgHex: r?.fg ?? "#ffffff",
                direction: "—", rows: [], status: "closed", waitSec: 0, targetDate: now,
                isLive: false, sourceText: "时刻表", emptyText: "暂无数据"
            )
        }
        let labels = ScheduleEngine.dirInfo(routeId, idx, now: now)?.labels ?? []
        let dirLabel: String
        if dir >= 0, dir < labels.count {
            dirLabel = labels[dir]
        } else {
            dirLabel = dir == 0 ? "方向一" : "方向二"
        }
        let info: ArrInfo
        if let live = live {
            info = MetroRealtimeArr.arrInfo(routeId: routeId, index: idx, dir: dir, live: live, loading: false, now: now)
        } else {
            info = ScheduleEngine.arrInfo(routeId, idx, dir, now)
        }

        var list: [UpcomingRow] = []
        if let live = live, live.supported, live.error == nil {
            let future = live.arrivals.filter { $0 >= now.addingTimeInterval(-25) }.sorted()
            for (i, date) in future.prefix(5).enumerated() {
                let wait = max(0, date.timeIntervalSince(now))
                let waitText = wait <= 30 ? "即将到站" : Fmt.wait(wait)
                list.append(UpcomingRow(id: i, time: MetroTime.hm(date), waitText: waitText))
            }
        }
        if list.isEmpty {
            if info.status == "run" || info.status == "before" {
                let t = MetroTime.hm(now.addingTimeInterval(max(0, info.waitSec)))
                let wt: String
                if info.status == "before" {
                    wt = "距首班"
                } else if info.waitSec <= 5 {
                    wt = "即将到站"
                } else {
                    wt = Fmt.wait(info.waitSec)
                }
                list.append(UpcomingRow(id: 0, time: t, waitText: wt))
                let rest = info.clockTimes.first == t ? Array(info.clockTimes.dropFirst()) : info.clockTimes
                for s in rest.prefix(4) {
                    list.append(UpcomingRow(id: list.count, time: s, waitText: ""))
                }
            }
        }
        let emptyText = info.subText.isEmpty ? info.waitBig : info.subText
        return UpcomingListEntry(
            date: now,
            station: station,
            routeName: r?.name ?? "地铁",
            badge: r?.badge ?? "5",
            colorHex: r?.color ?? "#e2231a",
            fgHex: r?.fg ?? "#ffffff",
            direction: dirLabel,
            rows: list,
            status: info.status,
            waitSec: info.waitSec,
            targetDate: now.addingTimeInterval(max(1, info.waitSec)),
            isLive: !info.isTimetable,
            sourceText: WidgetRealtimeHelper.sourceText(info: info, live: live),
            emptyText: emptyText
        )
    }
}

struct UpcomingListWidgetView: View {
    let entry: UpcomingListEntry
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemLarge {
                largeBody
            } else {
                mediumBody
            }
        }
        .padding(2)
        .containerBackground(for: .widget) {
            ZStack {
                (scheme == .dark ? Color(hex: "#0b0b0d") : Color(hex: "#ffffff"))
                LinearGradient(
                    colors: [Color(hex: entry.colorHex).opacity(scheme == .dark ? 0.42 : 0.16), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var mediumBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            header(badgeSize: 22, titleSize: 16)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.direction)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    countdown(size: 28)
                    if let first = entry.rows.first {
                        Text("下一班 \(first.time)")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 96, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    if entry.rows.isEmpty {
                        Text(entry.emptyText)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    } else {
                        ForEach(Array(entry.rows.prefix(5).enumerated()), id: \.offset) { idx, row in
                            HStack(spacing: 6) {
                                Text(row.time)
                                    .font(.system(size: 11, weight: idx == 0 ? .semibold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Text(row.waitText)
                                    .font(.system(size: 10))
                                    .foregroundStyle(idx == 0 ? accent : Color.secondary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var largeBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            header(badgeSize: 26, titleSize: 21)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.direction)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    countdown(size: 50)
                    if let first = entry.rows.first {
                        Text("下一班 \(first.time)")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 140, alignment: .leading)

                VStack(spacing: 0) {
                    if entry.rows.isEmpty {
                        Text(entry.emptyText)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(Array(entry.rows.prefix(5).enumerated()), id: \.offset) { idx, row in
                            HStack(spacing: 6) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 12, alignment: .leading)
                                Text(row.time)
                                    .font(.system(size: 16, weight: idx == 0 ? .semibold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 0)
                                Text(row.waitText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(idx == 0 ? accent : Color.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 6)
                            if idx < min(entry.rows.count, 5) - 1 {
                                Divider()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            Text(entry.isLive ? "联网实时数据 · 实际以站台显示屏为准" : "离线时刻表估算 · 联网实时到达后自动切换")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
    }

    private func header(badgeSize: CGFloat, titleSize: CGFloat) -> some View {
        HStack(spacing: 6) {
            LineBadgeView(text: entry.badge, colorHex: entry.colorHex, fgHex: entry.fgHex, size: badgeSize)
            Text(entry.station)
                .font(.system(size: titleSize, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(entry.routeName)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                if entry.isLive {
                    Circle()
                        .fill(Color(hex: "#30D158"))
                        .frame(width: 5, height: 5)
                }
                Text(entry.sourceText)
                    .font(.system(size: 9, weight: entry.isLive ? .medium : .regular))
                    .foregroundStyle(entry.isLive ? (scheme == .dark ? Color(hex: "#30D158") : Color(hex: "#1B9A48")) : Color.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var accent: Color {
        scheme == .dark ? Color(hex: "#30D158") : Color(hex: "#1B9A48")
    }

    @ViewBuilder
    private func countdown(size: CGFloat) -> some View {
        if entry.status == "run" && entry.waitSec > 5 {
            Text(timerInterval: entry.date...max(entry.targetDate, entry.date.addingTimeInterval(1)), countsDown: true, showsHours: false)
                .font(.system(size: size, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        } else if entry.status == "run" {
            Text("即将到站")
                .font(.system(size: size * 0.66, weight: .semibold))
                .foregroundStyle(.orange)
        } else if entry.status == "before" {
            Text(Fmt.longApp(entry.waitSec))
                .font(.system(size: size * 0.62, weight: .semibold))
                .foregroundStyle(.primary)
        } else {
            Text("已收车")
                .font(.system(size: size * 0.62, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}

struct UpcomingListWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "UpcomingListWidget", intent: SelectWidgetStopIntent.self, provider: UpcomingListProvider()) { entry in
            UpcomingListWidgetView(entry: entry)
        }
        .configurationDisplayName("近五班列车")
        .description("选择地铁站与方向，联网实时查看接下来五班车的到站时刻与等待时间。")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}