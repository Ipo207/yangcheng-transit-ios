import SwiftUI
import MapKit
import UIKit

// MARK: - 首页顶部：最近地铁站（蓝色 Hero 卡：距离 + 双方向到站倒计时 + 导航）

struct NearestStationCard: View {
    @ObservedObject var app: AppState
    @ObservedObject private var coord = LaunchStationCoordinator.shared
    @ObservedObject private var realtime = MetroRealtimeStore.shared

    private var stationKey: String {
        guard let st = coord.nearestStation,
              let pr = LaunchStationCoordinator.primaryRoute(for: st) else { return "none" }
        return "\(pr.routeId)#\(pr.index)#\(st)"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .task(id: stationKey) {
            guard let st = coord.nearestStation,
                  let pr = LaunchStationCoordinator.primaryRoute(for: st) else { return }
            while !Task.isCancelled {
                await realtime.refreshStation(routeId: pr.routeId, index: pr.index, dir: 0)
                if Task.isCancelled { break }
                await realtime.refreshStation(routeId: pr.routeId, index: pr.index, dir: 1)
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let d = TransitData.shared
        if let st = coord.nearestStation,
           let pr = LaunchStationCoordinator.primaryRoute(for: st),
           let meta = d.stationMeta(st) {
            let labels = ScheduleEngine.dirInfo(pr.routeId, pr.index)?.labels ?? ["—", "—"]
            let live0 = realtime.stationLive(routeId: pr.routeId, index: pr.index, dir: 0)
            let live1 = realtime.stationLive(routeId: pr.routeId, index: pr.index, dir: 1)
            let loading = realtime.isStationLoading(routeId: pr.routeId, index: pr.index, dir: 0)
                || realtime.isStationLoading(routeId: pr.routeId, index: pr.index, dir: 1)
            let a0 = MetroRealtimeArr.arrInfo(routeId: pr.routeId, index: pr.index, dir: 0, live: live0, loading: loading, now: now)
            let a1 = MetroRealtimeArr.arrInfo(routeId: pr.routeId, index: pr.index, dir: 1, live: live1, loading: loading, now: now)
            let distText = coord.nearestDistanceText.isEmpty ? "—" : coord.nearestDistanceText
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    app.openLine(pr.routeId, station: st)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.white.opacity(0.18)))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("最近地铁站")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.8))
                                Text("距你 \(distText)")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.white.opacity(0.18)))
                            }
                            HStack(spacing: 7) {
                                Text(st)
                                    .font(.system(size: 25, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.68)
                                ForEach(Array(meta.lines.prefix(3))) { l in
                                    StationCodePill(
                                        lineBadge: l.badge,
                                        color: l.color,
                                        fg: l.fg,
                                        code: d.stationCode(routeId: l.routeId, station: st),
                                        height: 22
                                    )
                                }
                            }
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.78))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())

                Rectangle().fill(Color.white.opacity(0.16)).frame(height: 1)

                VStack(spacing: 10) {
                    directionRow(label: labels[0], info: a0)
                    directionRow(label: labels[1], info: a1)
                }

                Button {
                    openWalkingNavigation(station: st)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("导航去这里")
                            .font(.system(size: 15, weight: .bold))
                        Text("Apple 地图步行")
                            .font(.system(size: 11.5, weight: .medium))
                            .opacity(0.72)
                        Spacer(minLength: 4)
                        Text(distText)
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(Color(hex: "#0050C8"))
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.white))
                }
                .buttonStyle(PressableStyle())
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#0A84FF"), Color(hex: "#0050C8")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
            )
            .shadow(color: Color(hex: "#0050C8").opacity(0.24), radius: 16, x: 0, y: 8)
            .accessibilityElement(children: .contain)
        } else if coord.authDenied {
            promptCard(
                icon: "location.slash.fill",
                title: "未获得定位权限",
                sub: "开启定位后，这里显示最近地铁站的距离、两个方向的到站时间和导航",
                button: "去设置开启"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        } else {
            promptCard(
                icon: "location.fill",
                title: "定位查看最近地铁站",
                sub: coord.locating ? "正在获取你的位置…" : "允许定位后，这里显示最近地铁站距离、两个方向到站时间和导航去这里",
                button: coord.locating ? "定位中…" : "允许定位"
            ) {
                LaunchStationCoordinator.shared.bootstrap()
            }
        }
    }

    @ViewBuilder
    private func directionRow(label: String, info: ArrInfo) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor(info))
                .frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.86))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if info.isTimetable {
                Text("时刻表")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
                    .fixedSize()
            }
            Spacer(minLength: 6)
            if info.status == "run" {
                if info.waitSec > 5 {
                    StopwatchRing(
                        remaining: info.waitSec,
                        size: 24,
                        color: info.waitSec <= 10 ? Color(hex: "#FFD60A") : Color.white.opacity(0.92)
                    )
                    CountdownTimerText(seconds: info.waitSec, size: 25, weight: .semibold, color: .white)
                        .frame(minWidth: 64, alignment: .trailing)
                } else {
                    Text("即将到站")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color(hex: "#FFE066"))
                }
            } else if info.status == "before" {
                Text(info.firstText.isEmpty ? "首班车未发车" : "首班 \(info.firstText)")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.92))
            } else if info.status == "closed" {
                Text(info.lastText.isEmpty ? "今日已收车" : "已收车 · 末班 \(info.lastText)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
            } else {
                Text(info.waitBig.isEmpty ? "暂无实时" : info.waitBig)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .lineLimit(1)
            }
        }
        .frame(minHeight: 28)
    }

    private func dotColor(_ info: ArrInfo) -> Color {
        switch info.status {
        case "run": return info.waitSec <= 10 ? Color(hex: "#FFD60A") : Color.white
        case "before": return Color.white.opacity(0.85)
        default: return Color.white.opacity(0.45)
        }
    }

    private func promptCard(icon: String, title: String, sub: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "#0A84FF"), Color(hex: "#0050C8")],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(sub)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            Button(action: action) {
                HStack(spacing: 6) {
                    Text(button)
                        .font(.system(size: 15, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(Theme.accent))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, tint: Theme.accent, radius: 16)
    }

    /// 在 Apple 地图中打开到该站的步行导航（目的地坐标为 GCJ-02，与 Apple 地图中国大陆底图一致）
    private func openWalkingNavigation(station: String) {
        guard let c = coord.nearestCoord ?? TransitData.shared.stationCoord(station) else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: c))
        item.name = station + "站"
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking
        ])
    }
}

// MARK: - 常用站点 · 下一班（逐帧动画倒计时）

struct NextTrainCard: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    @ObservedObject private var realtime = MetroRealtimeStore.shared

    /// 只在有收藏地铁站时显示；没有收藏就不显示这一栏（不再硬编码淘金站）
    private var target: (routeId: String, station: String)? {
        guard let f = favs.favs.first(where: { $0.type == "station" }) else { return nil }
        return (f.routeId, f.name)
    }

    private var targetKey: String {
        guard let t = target else { return "none" }
        return "\(t.routeId)#\(t.station)"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if target != nil {
                card(now: context.date)
            }
        }
        .task(id: targetKey) {
            guard let t = target else { return }
            let rows = TransitData.shared.routeRows(t.routeId)
            guard let idx = rows.firstIndex(where: { $0.name == t.station && $0.open }) else { return }
            while !Task.isCancelled {
                await realtime.refreshStation(routeId: t.routeId, index: idx, dir: 0)
                if Task.isCancelled { break }
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    @ViewBuilder
    private func card(now: Date) -> some View {
        if let t = target {
            let d = TransitData.shared
            if let route = d.routeById[t.routeId] {
                let rows = d.routeRows(t.routeId)
                if let idx = rows.firstIndex(where: { $0.name == t.station && $0.open }) {
                    let dm = ScheduleEngine.dirInfo(t.routeId, idx)
                    let labels = dm?.labels ?? ["—", "—"]
                    let live = realtime.stationLive(routeId: t.routeId, index: idx, dir: 0)
                    let loading = realtime.isStationLoading(routeId: t.routeId, index: idx, dir: 0)
                    let info = MetroRealtimeArr.arrInfo(routeId: t.routeId, index: idx, dir: 0, live: live, loading: loading, now: now)
                    let running = info.status == "run" && info.waitSec > 5
                    Button {
                        app.openLine(t.routeId, station: t.station)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                StationCodePill(
                                    lineBadge: route.badge,
                                    color: route.color,
                                    fg: route.fg,
                                    code: d.stationCode(routeId: t.routeId, station: t.station),
                                    height: 24
                                )
                                Text(t.station)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer(minLength: 4)
                                Text(info.isTimetable ? "下一班 · 时刻表" : "下一班")
                                    .font(.system(size: 12))
                                    .foregroundStyle(info.isTimetable ? Theme.amber : Theme.textTertiary)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.textTertiary)
                            }

                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if running {
                                    HStack(alignment: .center, spacing: 8) {
                                        StopwatchRing(remaining: info.waitSec, size: 34, color: Theme.green)
                                        CountdownTimerText(seconds: info.waitSec, size: 46, weight: .semibold, color: Theme.textPrimary)
                                    }
                                } else if info.status == "run" {
                                    Text("即将到站")
                                        .font(.system(size: 30, weight: .bold))
                                        .foregroundStyle(Theme.amber)
                                } else {
                                    Text(info.waitBig.isEmpty ? "暂无实时" : info.waitBig)
                                        .font(.system(size: 28, weight: .semibold))
                                        .foregroundStyle(Theme.textSecondary)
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
                                    .lineLimit(2)
                            }
                            if !info.metaText.isEmpty {
                                Text(info.metaText)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textTertiary)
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
                    HStack(spacing: 13) {
                        Image(systemName: w.symbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 34))
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(Int(w.temp.rounded()))°")
                                    .font(.system(size: 27, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textPrimary)
                                Text(w.desc)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer(minLength: 4)
                                Text("广州")
                                    .font(.system(size: 12, weight: .medium))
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
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .glassCard(corner: 24, radius: 16)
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
                .glassCard(corner: 24, radius: 16)
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(Theme.accent)
                    Text("正在获取广州天气…")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(corner: 24, radius: 16)
            }
        }
        .task { await weather.refresh() }
    }
}