import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 主屏小组件：车站总览（大号，双方向实时到站 + 首末班）

struct StationOverviewEntry: TimelineEntry {
    let date: Date
    let station: String
    let routeName: String
    let badge: String
    let colorHex: String
    let fgHex: String
    let dirLabels: [String]
    let infos: [ArrInfo]
    let firstTexts: [String]
    let lastTexts: [String]
    let isLive: Bool
    let sourceText: String
}

struct StationOverviewProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StationOverviewEntry {
        entry(for: Date(), configuration: SelectWidgetStationIntent(station: nil), live0: nil, live1: nil)
    }

    func snapshot(for configuration: SelectWidgetStationIntent, in context: Context) async -> StationOverviewEntry {
        let now = Date()
        if context.isPreview {
            return entry(for: now, configuration: configuration, live0: nil, live1: nil)
        }
        let lives = await fetchLives(configuration, now: now)
        return entry(for: now, configuration: configuration, live0: lives.0, live1: lives.1)
    }

    func timeline(for configuration: SelectWidgetStationIntent, in context: Context) async -> Timeline<StationOverviewEntry> {
        let now = Date()
        let lives = await fetchLives(configuration, now: now)
        let dates = WidgetRealtimeHelper.transitionDates(live0: lives.0, live1: lives.1, now: now, limitPerDir: 4)
        let entries = dates.map { entry(for: $0, configuration: configuration, live0: lives.0, live1: lives.1) }
        let hasLive = (lives.0?.supported == true && lives.0?.error == nil) || (lives.1?.supported == true && lives.1?.error == nil)
        return Timeline(entries: entries, policy: WidgetRealtimeHelper.reloadPolicy(now: now, hasLive: hasLive))
    }

    private func resolve(_ configuration: SelectWidgetStationIntent, now: Date) -> (routeId: String, idx: Int)? {
        let selection = configuration.station
        let routeId = selection?.routeId ?? "5"
        let station = selection?.station ?? "淘金"
        let rows = TransitData.shared.routeRows(routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == station && $0.open }) else { return nil }
        return (routeId, idx)
    }

    private func fetchLives(_ configuration: SelectWidgetStationIntent, now: Date) async -> (StationLive?, StationLive?) {
        guard let sel = resolve(configuration, now: now) else { return (nil, nil) }
        async let a = MetroRealtimeService.fetchStationLive(routeId: sel.routeId, index: sel.idx, dir: 0, now: now)
        async let b = MetroRealtimeService.fetchStationLive(routeId: sel.routeId, index: sel.idx, dir: 1, now: now)
        let (l0, l1) = await (a, b)
        return (l0, l1)
    }

    private func makeInfo(routeId: String, idx: Int, dir: Int, live: StationLive?, now: Date) -> ArrInfo {
        if let live = live {
            return MetroRealtimeArr.arrInfo(routeId: routeId, index: idx, dir: dir, live: live, loading: false, now: now)
        }
        return ScheduleEngine.arrInfo(routeId, idx, dir, now)
    }

    private func hmText(_ s: String) -> String { s.isEmpty ? "--:--" : s }

    private func entry(for now: Date, configuration: SelectWidgetStationIntent, live0: StationLive?, live1: StationLive?) -> StationOverviewEntry {
        let selection = configuration.station
        let routeId = selection?.routeId ?? "5"
        let station = selection?.station ?? "淘金"

        let d = TransitData.shared
        let r = d.routeById[routeId]
        let rows = d.routeRows(routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == station && $0.open }) else {
            var i0 = ArrInfo()
            i0.status = "closed"
            i0.subText = "暂无数据"
            var i1 = ArrInfo()
            i1.status = "closed"
            i1.subText = "暂无数据"
            return StationOverviewEntry(
                date: now, station: station, routeName: r?.name ?? "地铁",
                badge: r?.badge ?? "5", colorHex: r?.color ?? "#e2231a", fgHex: r?.fg ?? "#ffffff",
                dirLabels: ["方向一", "方向二"], infos: [i0, i1],
                firstTexts: ["--:--", "--:--"], lastTexts: ["--:--", "--:--"],
                isLive: false, sourceText: "时刻表"
            )
        }
        let labels = ScheduleEngine.dirInfo(routeId, idx, now: now)?.labels ?? ["方向一", "方向二"]
        let base0 = ScheduleEngine.arrInfo(routeId, idx, 0, now)
        let base1 = ScheduleEngine.arrInfo(routeId, idx, 1, now)
        let i0 = makeInfo(routeId: routeId, idx: idx, dir: 0, live: live0, now: now)
        let i1 = makeInfo(routeId: routeId, idx: idx, dir: 1, live: live1, now: now)
        let isLive = !i0.isTimetable || !i1.isTimetable
        let sourceText = WidgetRealtimeHelper.sourceText(infos: [i0, i1], live: live0 ?? live1)
        return StationOverviewEntry(
            date: now,
            station: station,
            routeName: r?.name ?? "地铁",
            badge: r?.badge ?? "5",
            colorHex: r?.color ?? "#e2231a",
            fgHex: r?.fg ?? "#ffffff",
            dirLabels: labels,
            infos: [i0, i1],
            firstTexts: [hmText(base0.firstText), hmText(base1.firstText)],
            lastTexts: [hmText(base0.lastText), hmText(base1.lastText)],
            isLive: isLive,
            sourceText: sourceText
        )
    }
}

struct StationOverviewWidgetView: View {
    let entry: StationOverviewEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                LineBadgeView(text: entry.badge, colorHex: entry.colorHex, fgHex: entry.fgHex, size: 26)
                Text(entry.station)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(entry.routeName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                sourceTag
            }

            directionBlock(index: 0)
            directionBlock(index: 1)

            Spacer(minLength: 0)

            Text(entry.isLive ? "联网实时数据 · 实际以站台显示屏为准" : "离线时刻表估算 · 联网实时到达后自动切换")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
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

    private var accent: Color {
        scheme == .dark ? Color(hex: "#30D158") : Color(hex: "#1B9A48")
    }

    private func directionBlock(index: Int) -> some View {
        let label = index < entry.dirLabels.count ? entry.dirLabels[index] : "方向\(index + 1)"
        let info = index < entry.infos.count ? entry.infos[index] : ArrInfo()
        let first = index < entry.firstTexts.count ? entry.firstTexts[index] : "--:--"
        let last = index < entry.lastTexts.count ? entry.lastTexts[index] : "--:--"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("首班 \(first) · 末班 \(last)")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if info.status == "run" && info.waitSec > 5 {
                    Text(timerInterval: entry.date...max(entry.date.addingTimeInterval(max(1, info.waitSec)), entry.date.addingTimeInterval(1)), countsDown: true, showsHours: false)
                        .font(.system(size: 28, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                } else if info.status == "run" {
                    Text("即将到站")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.orange)
                } else if info.status == "before" {
                    Text(Fmt.longApp(info.waitSec))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.primary)
                } else {
                    Text("已收车")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                if !info.clockTimes.isEmpty {
                    Text("近三班")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    ForEach(Array(info.clockTimes.prefix(3).enumerated()), id: \.offset) { i, t in
                        Text(t)
                            .font(.system(size: 11, weight: i == 0 ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(i == 0 ? accent : Color.secondary)
                    }
                } else if !info.subText.isEmpty {
                    Text(info.subText)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(scheme == .dark ? 0.08 : 0.04))
        )
    }
}

struct StationOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "StationOverviewWidget", intent: SelectWidgetStationIntent.self, provider: StationOverviewProvider()) { entry in
            StationOverviewWidgetView(entry: entry)
        }
        .configurationDisplayName("车站总览")
        .description("选择地铁站，大号查看双方向实时到站倒计时、近三班时刻与首末班车。")
        .supportedFamilies([.systemLarge])
    }
}