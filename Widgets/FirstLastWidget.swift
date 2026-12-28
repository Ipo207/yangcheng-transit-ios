import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 主屏小组件：首班车 / 末班车与实时运营状态

struct FirstLastEntry: TimelineEntry {
    let date: Date
    let station: String
    let routeName: String
    let badge: String
    let colorHex: String
    let fgHex: String
    let direction: String
    let firstText: String
    let lastText: String
    let metaText: String
    let lastInfo: String
    let status: String
    let statusLine: String
    let isLive: Bool
    let sourceText: String
}

struct FirstLastProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FirstLastEntry {
        entry(for: Date(), configuration: SelectWidgetStopIntent(stop: nil), live: nil)
    }

    func snapshot(for configuration: SelectWidgetStopIntent, in context: Context) async -> FirstLastEntry {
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

    func timeline(for configuration: SelectWidgetStopIntent, in context: Context) async -> Timeline<FirstLastEntry> {
        let now = Date()
        let sel = resolve(configuration, now: now)
        let live: StationLive?
        if let sel = sel {
            live = await MetroRealtimeService.fetchStationLive(routeId: sel.routeId, index: sel.idx, dir: sel.dir, now: now)
        } else {
            live = nil
        }
        let e = entry(for: now, configuration: configuration, live: live)
        let hasLive = e.isLive
        return Timeline(entries: [e], policy: WidgetRealtimeHelper.reloadPolicy(now: now, hasLive: hasLive))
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

    private func entry(for now: Date, configuration: SelectWidgetStopIntent, live: StationLive?) -> FirstLastEntry {
        // 未配置时默认 5 号线淘金 · 往黄埔新港
        let selection = configuration.stop
        let routeId = selection?.routeId ?? "5"
        let station = selection?.station ?? "淘金"
        let dir = selection?.dir ?? 0

        let d = TransitData.shared
        let r = d.routeById[routeId]
        let rows = d.routeRows(routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == station && $0.open }) else {
            return FirstLastEntry(
                date: now, station: station, routeName: r?.name ?? "地铁",
                badge: r?.badge ?? "5", colorHex: r?.color ?? "#e2231a", fgHex: r?.fg ?? "#ffffff",
                direction: "—", firstText: "--:--", lastText: "--:--", metaText: "",
                lastInfo: "", status: "closed", statusLine: "暂无数据",
                isLive: false, sourceText: "时刻表"
            )
        }
        let labels = ScheduleEngine.dirInfo(routeId, idx, now: now)?.labels ?? []
        let dirLabel: String
        if dir >= 0, dir < labels.count {
            dirLabel = labels[dir]
        } else {
            dirLabel = dir == 0 ? "方向一" : "方向二"
        }
        let base = ScheduleEngine.arrInfo(routeId, idx, dir, now)
        let firstText = base.firstText.isEmpty ? "--:--" : base.firstText
        let lastText = base.lastText.isEmpty ? "--:--" : base.lastText

        let liveInfo: ArrInfo? = live.map {
            MetroRealtimeArr.arrInfo(routeId: routeId, index: idx, dir: dir, live: $0, loading: false, now: now)
        }
        let isLive = (liveInfo != nil) && !(liveInfo?.isTimetable ?? true)
        let statusLine: String
        let status: String
        if let li = liveInfo, !li.isTimetable {
            if li.status == "run" {
                status = "run"
                let clock = li.clockTimes.first ?? ""
                statusLine = clock.isEmpty ? "实时 · 列车即将到站" : "实时 · 下一班 \(clock)"
            } else if li.status == "closed" {
                status = "closed"
                statusLine = "今日已收车 · 明早 \(firstText) 首班"
            } else {
                status = base.status
                statusLine = base.status == "run" ? "运营中 · 下一班 \(base.waitBig)" : "未到首班 · 距首班车 \(base.waitBig)"
            }
        } else if base.status == "run" {
            status = "run"
            statusLine = base.lastInfo.isEmpty ? "运营中" : base.lastInfo
        } else if base.status == "before" {
            status = "before"
            statusLine = "距首班车 \(base.waitBig)"
        } else {
            status = "closed"
            statusLine = "今日已收车 · 明早 \(firstText) 首班"
        }
        let sourceText: String
        if let li = liveInfo {
            sourceText = WidgetRealtimeHelper.sourceText(info: li, live: live)
        } else {
            sourceText = "时刻表"
        }
        return FirstLastEntry(
            date: now,
            station: station,
            routeName: r?.name ?? "地铁",
            badge: r?.badge ?? "5",
            colorHex: r?.color ?? "#e2231a",
            fgHex: r?.fg ?? "#ffffff",
            direction: dirLabel,
            firstText: firstText,
            lastText: lastText,
            metaText: base.metaText,
            lastInfo: base.lastInfo,
            status: status,
            statusLine: statusLine,
            isLive: isLive,
            sourceText: sourceText
        )
    }
}

struct FirstLastWidgetView: View {
    let entry: FirstLastEntry
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemMedium {
                mediumBody
            } else {
                smallBody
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

    private var smallBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                LineBadgeView(text: entry.badge, colorHex: entry.colorHex, fgHex: entry.fgHex, size: 20)
                Text(entry.station)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                sourceTag
            }

            Text(entry.direction)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                timeColumn(title: "首班", time: entry.firstText, size: 22)
                timeColumn(title: "末班", time: entry.lastText, size: 22)
            }

            Text(entry.statusLine)
                .font(.system(size: 10))
                .foregroundStyle(entry.status == "closed" ? Color.secondary : Color.primary)
                .lineLimit(1)
        }
    }

    private var mediumBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                LineBadgeView(text: entry.badge, colorHex: entry.colorHex, fgHex: entry.fgHex, size: 24)
                Text(entry.station)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(entry.routeName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                sourceTag
            }

            Text(entry.direction)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 18) {
                timeColumn(title: "首班车", time: entry.firstText, size: 32)
                timeColumn(title: "末班车", time: entry.lastText, size: 32)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(entry.status == "run" ? "运营中" : (entry.status == "before" ? "未到首班" : "已收车"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(entry.status == "run" ? (scheme == .dark ? Color(hex: "#30D158") : Color(hex: "#1B9A48")) : Color.secondary)
                    if !entry.metaText.isEmpty {
                        Text(entry.metaText)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 0)

            Text(entry.statusLine)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var sourceTag: some View {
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

    private func timeColumn(title: String, time: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(time)
                .font(.system(size: size, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }
}

struct FirstLastWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "FirstLastWidget", intent: SelectWidgetStopIntent.self, provider: FirstLastProvider()) { entry in
            FirstLastWidgetView(entry: entry)
        }
        .configurationDisplayName("首末班车")
        .description("选择地铁站与方向，查看首末班车时间与实时运营状态。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}