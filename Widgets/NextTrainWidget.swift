import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 主屏小组件：联网实时下一班到站，支持小号 / 中号

struct NextTrainEntry: TimelineEntry {
    let date: Date
    let station: String
    let direction: String
    let badge: String
    let colorHex: String
    let fgHex: String
    let status: String
    let waitSec: Double
    let targetDate: Date
    let clockTimes: [String]
    let subText: String
    let isLive: Bool
    let sourceText: String
}

struct NextTrainProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NextTrainEntry {
        sample(now: Date())
    }

    func snapshot(for configuration: SelectWidgetStopIntent, in context: Context) async -> NextTrainEntry {
        let now = Date()
        // 小组件库预览直接用本地时刻表即时渲染，不等网络，避免一直显示骨架占位
        if context.isPreview {
            return entry(for: now, configuration: configuration, live: nil)
        }
        if let sel = resolve(configuration, now: now) {
            let live = await MetroRealtimeService.fetchStationLive(routeId: sel.routeId, index: sel.idx, dir: sel.dir, now: now)
            return entry(for: now, configuration: configuration, live: live)
        }
        return entry(for: now, configuration: configuration, live: nil)
    }

    func timeline(for configuration: SelectWidgetStopIntent, in context: Context) async -> Timeline<NextTrainEntry> {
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

    private func sample(now: Date) -> NextTrainEntry {
        NextTrainEntry(
            date: now, station: "淘金", direction: "往 黄埔新港", badge: "5",
            colorHex: "#e2231a", fgHex: "#ffffff", status: "run", waitSec: 125,
            targetDate: now.addingTimeInterval(125), clockTimes: ["12:31", "12:36", "12:41"], subText: "",
            isLive: true, sourceText: "实时 12:30"
        )
    }

    private func entry(for now: Date, configuration: SelectWidgetStopIntent, live: StationLive?) -> NextTrainEntry {
        // 未配置时默认：5 号线淘金 · 往黄埔新港
        let selection = configuration.stop
        let routeId = selection?.routeId ?? "5"
        let station = selection?.station ?? "淘金"
        let dir = selection?.dir ?? 0

        let d = TransitData.shared
        let r = d.routeById[routeId]
        let rows = d.routeRows(routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == station && $0.open }) else {
            return NextTrainEntry(
                date: now, station: station, direction: "—", badge: r?.badge ?? "5",
                colorHex: r?.color ?? "#e2231a", fgHex: r?.fg ?? "#ffffff", status: "closed",
                waitSec: 0, targetDate: now, clockTimes: [], subText: "暂无数据",
                isLive: false, sourceText: "时刻表"
            )
        }
        let dm = ScheduleEngine.dirInfo(routeId, idx, now: now)
        let labels = dm?.labels ?? []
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
        return NextTrainEntry(
            date: now,
            station: station,
            direction: dirLabel,
            badge: r?.badge ?? "5",
            colorHex: r?.color ?? "#e2231a",
            fgHex: r?.fg ?? "#ffffff",
            status: info.status,
            waitSec: info.waitSec,
            targetDate: now.addingTimeInterval(max(1, info.waitSec)),
            clockTimes: info.clockTimes,
            subText: info.subText,
            isLive: !info.isTimetable,
            sourceText: WidgetRealtimeHelper.sourceText(info: info, live: live)
        )
    }
}

struct NextTrainWidgetView: View {
    let entry: NextTrainEntry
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

            countdown(bigSize: 34, smallSize: 28, beforeSize: 26, closedSize: 22)

            if !entry.clockTimes.isEmpty {
                clockRow(size: 11)
            } else if !entry.subText.isEmpty {
                Text(entry.subText)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private var mediumBody: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    LineBadgeView(text: entry.badge, colorHex: entry.colorHex, fgHex: entry.fgHex, size: 24)
                    Text(entry.station)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                Text(entry.direction)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    sourceTag
                    Text("· 羊城出行")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                countdown(bigSize: 42, smallSize: 32, beforeSize: 30, closedSize: 24)
                if !entry.clockTimes.isEmpty {
                    clockRow(size: 13)
                } else if !entry.subText.isEmpty {
                    Text(entry.subText)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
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

    @ViewBuilder
    private func countdown(bigSize: CGFloat, smallSize: CGFloat, beforeSize: CGFloat, closedSize: CGFloat) -> some View {
        if entry.status == "run" && entry.waitSec > 5 {
            Text(timerInterval: entry.date...max(entry.targetDate, entry.date.addingTimeInterval(1)), countsDown: true, showsHours: false)
                .font(.system(size: bigSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        } else if entry.status == "run" {
            Text("即将到站")
                .font(.system(size: smallSize, weight: .semibold))
                .foregroundStyle(.orange)
        } else if entry.status == "before" {
            Text(Fmt.longApp(entry.waitSec))
                .font(.system(size: beforeSize, weight: .semibold))
                .foregroundStyle(.primary)
        } else {
            Text("今日已收车")
                .font(.system(size: closedSize, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func clockRow(size: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(entry.clockTimes.prefix(3).enumerated()), id: \.offset) { i, t in
                Text(t)
                    .font(.system(size: size, weight: i == 0 ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(i == 0 ? (scheme == .dark ? Color(hex: "#30D158") : Color(hex: "#1B9A48")) : Color.secondary)
            }
        }
    }
}

struct NextTrainWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NextTrainWidget", intent: SelectWidgetStopIntent.self, provider: NextTrainProvider()) { entry in
            NextTrainWidgetView(entry: entry)
        }
        .configurationDisplayName("下一班到站")
        .description("联网实时显示任意地铁站与方向的下一班列车倒计时。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}