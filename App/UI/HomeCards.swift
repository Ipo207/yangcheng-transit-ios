import SwiftUI

// MARK: - 常用站点 · 下一班（苹果原生倒计时 Text(timerInterval:)）

struct NextTrainCard: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    /// 默认站点：第一个收藏的站点；没有收藏时用 5 号线淘金站
    private var target: (routeId: String, station: String) {
        if let f = favs.favs.first(where: { $0.type == "station" }) {
            return (f.routeId, f.name)
        }
        return ("5", "淘金")
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            card(now: context.date)
        }
    }

    @ViewBuilder
    private func card(now: Date) -> some View {
        let t = target
        let d = TransitData.shared
        if let route = d.routeById[t.routeId] {
            let rows = d.routeRows(t.routeId)
            if let idx = rows.firstIndex(where: { $0.name == t.station && $0.open }) {
                let dm = ScheduleEngine.dirInfo(t.routeId, idx)
                let labels = dm?.labels ?? ["—", "—"]
                let info = ScheduleEngine.arrInfo(t.routeId, idx, 0, now)
                let running = info.status == "run" && info.waitSec > 5
                Button {
                    app.openLine(t.routeId, station: t.station)
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            LineBadge(text: route.badge, color: route.color, fg: route.fg, size: 24)
                            Text(t.station)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer(minLength: 4)
                            Text("下一班")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textTertiary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if running {
                                HStack(alignment: .center, spacing: 8) {
                                    StopwatchRing(remaining: info.waitSec, size: 34, color: Theme.green)
                                    CountdownTimerText(seconds: info.waitSec, size: 46, weight: .semibold, color: .white)
                                }
                            } else if info.status == "before" {
                                Text(Fmt.longApp(info.waitSec))
                                    .font(.system(size: 30, weight: .semibold))
                                    .foregroundStyle(.white)
                            } else if info.status == "closed" {
                                Text("今日已收车")
                                    .font(.system(size: 28, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                            } else {
                                Text("即将到站")
                                    .font(.system(size: 30, weight: .semibold))
                                    .foregroundStyle(Theme.amber)
                            }
                            Spacer(minLength: 4)
                            Text(labels[0])
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }

                        if !info.clockTimes.isEmpty {
                            HStack(spacing: 8) {
                                Text("近三班")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textTertiary)
                                ForEach(Array(info.clockTimes.enumerated()), id: \.offset) { i, clock in
                                    Text(clock)
                                        .font(.system(size: 13, weight: i == 0 ? .semibold : .regular))
                                        .monospacedDigit()
                                        .foregroundStyle(i == 0 ? Theme.green : Theme.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                        } else if !info.subText.isEmpty {
                            Text(info.subText)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard()
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}

// MARK: - 广州天气与出行建议（Open-Meteo 公开接口，免密钥）

struct WeatherCard: View {
    @ObservedObject var weather: WeatherService

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let w = weather.now {
                Button {
                    Task { await weather.refresh(force: true) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: w.symbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 34))
                            .frame(width: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(Int(w.temp.rounded()))°")
                                    .font(.system(size: 26, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                Text(w.desc)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.white)
                                Text("广州")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            Text(w.advice)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(2)
                            Text("体感 \(Int(w.feels.rounded()))° · 湿度 \(w.humidity)% · 未来 6 小时降雨概率 \(w.precipProb)%")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .glassCard()
            } else if weather.failed {
                Button {
                    Task { await weather.refresh(force: true) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "cloud.slash")
                            .font(.system(size: 20))
                            .foregroundStyle(Theme.textTertiary)
                        Text("天气加载失败，点按重试")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PressableStyle())
                .glassCard()
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在获取广州天气…")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard()
            }
        }
        .task { await weather.refresh() }
    }
}