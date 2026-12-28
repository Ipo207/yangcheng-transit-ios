import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 主屏小组件：可自选站点与方向，显示首班车 / 末班车与当前运营状态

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
}

struct FirstLastProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FirstLastEntry {
        entry(for: Date(), configuration: SelectWidgetStopIntent(stop: nil))
    }

    func snapshot(for configuration: SelectWidgetStopIntent, in context: Context) async -> FirstLastEntry {
        entry(for: Date(), configuration: configuration)
    }

    func timeline(for configuration: SelectWidgetStopIntent, in context: Context) async -> Timeline<FirstLastEntry> {
        let now = Date()
        let e = entry(for: now, configuration: configuration)
        let next = Calendar.current.date(byAdding: .minute, value: 1, to: now) ?? now.addingTimeInterval(60)
        return Timeline(entries: [e], policy: .after(next))
    }

    private func entry(for now: Date, configuration: SelectWidgetStopIntent) -> FirstLastEntry {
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
                lastInfo: "", status: "closed", statusLine: "暂无数据"
            )
        }
        let labels = ScheduleEngine.dirInfo(routeId, idx, now: now)?.labels ?? []
        let dirLabel: String
        if dir >= 0, dir < labels.count {
            dirLabel = labels[dir]
        } else {
            dirLabel = dir == 0 ? "方向一" : "方向二"
        }
        let info = ScheduleEngine.arrInfo(routeId, idx, dir, now)
        let firstText = info.firstText.isEmpty ? "--:--" : info.firstText
        let lastText = info.lastText.isEmpty ? "--:--" : info.lastText
        let statusLine: String
        if info.status == "run" {
            statusLine = info.lastInfo.isEmpty ? "运营中" : info.lastInfo
        } else if info.status == "before" {
            statusLine = "距首班车 \(info.waitBig)"
        } else {
            statusLine = "今日已收车 · 明早 \(firstText) 首班"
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
            metaText: info.metaText,
            lastInfo: info.lastInfo,
            status: info.status,
            statusLine: statusLine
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
                Text("首末班")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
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
        VStack(alignment: .leading, spacing: 8) {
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
                Text(entry.direction)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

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
        .description("选择地铁站与方向，查看首班车、末班车时间及当前运营状态。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}