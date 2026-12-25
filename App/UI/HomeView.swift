import SwiftUI

struct HomeView: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    @State private var showAbout = false

    var body: some View {
        let d = TransitData.shared
        let stats = d.homeStats
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HeroHeader()

                    if let i12 = d.lineOpenInfo("12") {
                        OpenBanner(info: i12, routeId: "12", title: "12号线中段", sub: "7 站已预留") {
                            app.openLine("12")
                        }
                    }
                    if let i13 = d.lineOpenInfo("13") {
                        OpenBanner(info: i13, routeId: "13", title: "13号线二期西段", sub: "19 站已预留") {
                            app.openLine("13")
                        }
                    }

                    QuickGrid(app: app, stats: stats, busCount: d.busData.lines.count)

                    if !favs.favs.isEmpty {
                        FavPanel(app: app, favs: favs)
                    }
                    if !favs.recents.isEmpty {
                        RecentPanel(app: app, recents: favs.recents)
                    }

                    Button {
                        showAbout = true
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "info.circle")
                            Text("数据说明 · \(stats.lines) 线 \(stats.routes) 路径 \(stats.stations) 站")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 92) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAbout) {
            AboutSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
    }
}

// MARK: - 顶部：日期 + 大标题 + 玻璃时钟

struct HeroHeader: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let dp = daypartInfo(now)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(dayLabel(now))
                            .font(.system(size: 12.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(Theme.textSecondary)
                        Text("羊城出行")
                            .font(.system(size: 37, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    Spacer(minLength: 6)
                    ClockPill(date: now)
                }
                HStack(spacing: 7) {
                    LiveDot(kind: dp.cls)
                    Text(dp.text + " · 广州地铁公交离线助手")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
}

struct ClockPill: View {
    let date: Date

    var body: some View {
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let hm = Fmt.pad2(c.hour ?? 0) + ":" + Fmt.pad2(c.minute ?? 0)
        let ss = ":" + Fmt.pad2(c.second ?? 0)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(hm)
                .font(.system(size: 23, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(ss)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .glassCard(corner: 22, radius: 10)
    }
}

// MARK: - 新线开通倒计时横幅

struct OpenBanner: View {
    let info: OpenInfo
    let routeId: String
    let title: String
    let sub: String
    let action: () -> Void

    var body: some View {
        let r = TransitData.shared.routeById[routeId]
        Button(action: action) {
            HStack(spacing: 12) {
                LineBadge(text: r?.badge ?? routeId, color: r?.color ?? "#3f7bff", fg: r?.fg ?? "#ffffff", size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    if info.open {
                        Text("\(title) 已开通")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(.white)
                        Text("\(info.label)起自动启用")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        Text(title)
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(.white)
                        Text("\(sub) · \(info.label)开通")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                if info.open {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill")
                        Text("通车")
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(hex: "#34d399"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color(hex: "#34d399").opacity(0.16)))
                    .overlay(Capsule().strokeBorder(Color(hex: "#34d399").opacity(0.45), lineWidth: 0.6))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("还有").font(.system(size: 11, weight: .semibold))
                        Text("\(info.days)")
                            .font(.system(size: 21, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                        Text("天").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color(hex: "#ffc266"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(hex: "#ffb648").opacity(0.16)))
                    .overlay(Capsule().strokeBorder(Color(hex: "#ffb648").opacity(0.45), lineWidth: 0.6))
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(14)
            .glassCard(corner: 24, tint: Color(hex: r?.color ?? "#ffb648"), radius: 14)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - 快捷入口

struct QuickGrid: View {
    @ObservedObject var app: AppState
    let stats: HomeStats
    let busCount: Int

    var body: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                QuickCard(icon: "tram.fill", colorHex: "#4f7dff", title: "地铁线路", sub: "\(stats.lines) 条线 · 实时到站") {
                    app.tab = .metro
                }
                QuickCard(icon: "arrow.triangle.swap", colorHex: "#ff9f43", title: "换乘查询", sub: "离线规划 · 分段到站") {
                    app.tab = .plan
                }
                QuickCard(icon: "bus.fill", colorHex: "#12a36d", title: "公交线路", sub: "\(busCount) 条线路 · 首末班") {
                    app.tab = .bus
                }
                QuickCard(icon: "clock.fill", colorHex: "#8a5bff", title: "首末班总表", sub: "\(stats.routes) 条运行路径") {
                    app.homePath.append(.hours)
                }
            }
            QuickCard(icon: "map.fill", colorHex: "#00a6d6", title: "Apple 地图 · 站点探索", sub: "MapKit 实时检索站点坐标 · 定位附近地铁站", wide: true) {
                app.openMap()
            }
        }
    }
}

struct QuickCard: View {
    let icon: String
    let colorHex: String
    let title: String
    let sub: String
    var wide: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if wide {
                    HStack(spacing: 12) {
                        iconBox
                        VStack(alignment: .leading, spacing: 3) {
                            titleText
                            subText
                        }
                        Spacer(minLength: 4)
                        chevron
                    }
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            iconBox
                            Spacer()
                            chevron
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            titleText
                            subText
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .glassCard(corner: 26, tint: Color(hex: colorHex), radius: 14)
        }
        .buttonStyle(PressableStyle())
    }

    private var iconBox: some View {
        Image(systemName: icon)
            .font(.system(size: 19, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: colorHex), Color(hex: colorHex).opacity(0.62)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7)
            )
            .shadow(color: Color(hex: colorHex).opacity(0.55), radius: 10, x: 0, y: 5)
    }

    private var titleText: some View {
        Text(title)
            .font(.system(size: wide ? 16.5 : 16, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    private var subText: some View {
        Text(sub)
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.textTertiary)
    }
}

// MARK: - 我的收藏

struct FavPanel: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("我的收藏").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                Spacer()
                Text("点一下直达").font(.system(size: 11.5)).foregroundStyle(Theme.textTertiary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(favs.favs) { f in
                        Button {
                            if f.type == "bus" {
                                app.openBus(f.routeId)
                            } else {
                                app.openLine(f.routeId, station: f.name)
                            }
                        } label: {
                            HStack(spacing: 7) {
                                LineBadge(
                                    text: f.badge.isEmpty ? (f.type == "bus" ? f.routeId : "·") : f.badge,
                                    color: f.type == "bus" ? "#12a36d" : (f.color.isEmpty ? "#4f7dff" : f.color),
                                    fg: f.type == "bus" ? "#ffffff" : (f.fg.isEmpty ? "#ffffff" : f.fg),
                                    size: 24
                                )
                                Text(f.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.6))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, radius: 12)
    }
}

// MARK: - 最近换乘

struct RecentPanel: View {
    @ObservedObject var app: AppState
    let recents: [RecentEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近换乘").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                Spacer()
                Text("再查一次").font(.system(size: 11.5)).foregroundStyle(Theme.textTertiary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(recents) { r in
                        Button {
                            app.openPlan(from: r.from, to: r.to)
                        } label: {
                            HStack(spacing: 6) {
                                Text(r.from).font(.system(size: 13.5, weight: .semibold))
                                Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.textTertiary)
                                Text(r.to).font(.system(size: 13.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.6))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, radius: 12)
    }
}

// MARK: - 数据说明

struct AboutSheet: View {
    var body: some View {
        let d = TransitData.shared
        let stats = d.homeStats
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("数据说明").font(.system(size: 26, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    Text("羊城出行 · iOS 原生版 v1.0.0（SwiftUI + MapKit + ActivityKit）")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                AboutRow(label: "数据截至", value: "\(d.metro.updated)（离线内置）")
                AboutRow(label: "覆盖范围", value: "\(stats.lines) 条地铁线 · \(stats.routes) 条运行路径 · \(stats.stations) 座已开通车站\n\(d.busData.lines.count) 条公交线路（\(d.busData.updated)）")
                AboutRow(label: "到站时间", value: "根据首末班车、行车间隔与站间运行时间离线推算，不是列车实时位置；换乘步行与候车时间以现场为准。")
                AboutRow(label: "预留站点", value: "12 号线中段（景泰—东湖）与 13 号线二期西段（鸦岗—天河公园）已预留，12 月 30 日开通当日自动启用，换乘关系与首末班倒计时同步生效。")
                AboutRow(label: "苹果官方 API", value: "SwiftUI 界面与动效 · MapKit（Apple 地图站点检索、折线与附近地铁站）· CoreLocation（定位）· ActivityKit（灵动岛 / 锁屏实时倒计时）· UIKit 触感反馈")
                AboutRow(label: "关于本版", value: "为 iPhone 重新设计的原生版本：液态玻璃卡片、流动极光背景、弹簧动效、站点实时到站倒计时、灵动岛倒计时、Apple 地图站点探索。")
                AboutRow(label: "开源地址", value: "GitHub · Ipo207/yangcheng-transit-ios")
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
    }
}

struct AboutRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
    }
}