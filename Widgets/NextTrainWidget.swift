import WidgetKit
import SwiftUI

// MARK: - 主屏小组件：常用站点下一班倒计时（WidgetKit，使用系统 Text(timerInterval:) 自动跳动）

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
}

struct NextTrainProvider: TimelineProvider {
    private let routeId = "5"
    private let station = "淘金"

    func placeholder(in context: Context) -> NextTrainEntry {
        sample(now: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (NextTrainEntry) -> Void) {
        completion(entry(for: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextTrainEntry>) -> Void) {
        let now = Date()
        let e = entry(for: now)
        let next = Calendar.current.date(byAdding: .minute, value: 1, to: now) ?? now.addingTimeInterval(60)
        completion(Timeline(entries: [e], policy: .after(next)))
    }

    private func sample(now: Date) -> NextTrainEntry {
        NextTrainEntry(
            date: now, station: "淘金", direction: "往 黄埔新港", badge: "5",
            colorHex: "#e2231a", fgHex: "#ffffff", status: "run", waitSec: 125,
            targetDate: now.addingTimeInterval(125), clockTimes: ["12:31", "12:36", "12:41"], subText: ""
        )
    }

    private func entry(for now: Date) -> NextTrainEntry {
        let d = TransitData.shared
        let r = d.routeById[routeId]
        let rows = d.routeRows(routeId, now: now)
        guard let idx = rows.firstIndex(where: { $0.name == station && $0.open }) else {
            return NextTrainEntry(
                date: now, station: station, direction: "—", badge: r?.badge ?? "5",
                colorHex: r?.color ?? "#e2231a", fgHex: r?.fg ?? "#ffffff", status: "closed",
                waitSec: 0, targetDate: now, clockTimes: [], subText: "暂无数据"
            )
        }
        let dm = ScheduleEngine.dirInfo(routeId, idx, now: now)
        let info = ScheduleEngine.arrInfo(routeId, idx, 0, now)
        return NextTrainEntry(
            date: now,
            station: station,
            direction: dm?.labels.first ?? "",
            badge: r?.badge ?? "5",
            colorHex: r?.color ?? "#e2231a",
            fgHex: r?.fg ?? "#ffffff",
            status: info.status,
            waitSec: info.waitSec,
            targetDate: now.addingTimeInterval(max(1, info.waitSec)),
            clockTimes: info.clockTimes,
            subText: info.subText
        )
    }
}

struct NextTrainWidgetView: View {
    let entry: NextTrainEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                LineBadgeView(text: entry.badge, colorHex: entry.colorHex, fgHex: entry.fgHex, size: 20)
                Text(entry.station)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                Text("羊城出行")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Text(entry.direction)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 0)

            if entry.status == "run" && entry.waitSec > 5 {
                Text(timerInterval: entry.date...max(entry.targetDate, entry.date.addingTimeInterval(1)), countsDown: true, showsHours: false)
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            } else if entry.status == "run" {
                Text("即将到站")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.orange)
            } else if entry.status == "before" {
                Text(Fmt.longApp(entry.waitSec))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.primary)
            } else {
                Text("今日已收车")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            if !entry.clockTimes.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(entry.clockTimes.prefix(3).enumerated()), id: \.offset) { i, t in
                        Text(t)
                            .font(.system(size: 11, weight: i == 0 ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(i == 0 ? (scheme == .dark ? Color(hex: "#30D158") : Color(hex: "#1B9A48")) : Color.secondary)
                    }
                }
            } else if !entry.subText.isEmpty {
                Text(entry.subText)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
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
}

struct NextTrainWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextTrainWidget", provider: NextTrainProvider()) { entry in
            NextTrainWidgetView(entry: entry)
        }
        .configurationDisplayName("下一班到站")
        .description("主屏查看常用站点（5 号线淘金）下一班列车倒计时。")
        .supportedFamilies([.systemSmall])
    }
}