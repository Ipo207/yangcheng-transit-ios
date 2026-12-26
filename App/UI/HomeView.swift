import SwiftUI

struct HomeView: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore
    @State private var showAbout = false
    @StateObject private var weather = WeatherService.shared

    var body: some View {
        let d = TransitData.shared
        let stats = d.homeStats
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HeroHeader()

                    NearestStationCard(app: app)
                    DeparturePlanCard(app: app)
                    if favs.favs.contains(where: { $0.type == "station" }) {
                        NextTrainCard(app: app, favs: favs)
                    }
                    WeatherCard(weather: weather)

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
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
                    }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAbout) {
            AboutSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.card)
        }
    }
}

// MARK: - 顶部：日期 + 大标题 + 简洁时钟

struct HeroHeader: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let dp = daypartInfo(now)
            let c = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
            let hm = Fmt.pad2(c.hour ?? 0) + ":" + Fmt.pad2(c.minute ?? 0)
            let sec = c.second ?? 0
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("羊城出行")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 8)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(hm)
                            .font(.system(size: 17, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                        Text(Fmt.pad2(sec))
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.accent)
                            .frame(width: 22, alignment: .leading)
                            .contentTransition(.numericText(countsDown: false))
                            .animation(.snappy(duration: 0.3), value: sec)
                    }
                }
                HStack(spacing: 6) {
                    LiveDot(kind: dp.cls)
                    Text("\(dayLabel(now)) · \(dp.text)")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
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
                    Text("已开通")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.green)
                } else {
                    Text("还有 \(info.days) 天")
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.amber)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(14)
            .glassCard()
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
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: colorHex))
            )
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
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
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
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Theme.card2))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}

// MARK: - 数据说明

struct AboutSheet: View {
    @Environment(\.openURL) private var openURL
    @AppStorage(StreetViewService.keyDefaults) private var tencentKey: String = ""
    @AppStorage(ArrivalChime.enabledKey) private var chimeOn: Bool = true

    var body: some View {
        let d = TransitData.shared
        let stats = d.homeStats
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("数据说明").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                    Text("羊城出行 · iOS 原生版 v1.11.1（SwiftUI + MapKit + 腾讯街景 + ActivityKit + WidgetKit）")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                AboutRow(label: "数据截至", value: "\(d.metro.updated)（离线内置）")
                AboutRow(label: "覆盖范围", value: "\(stats.lines) 条地铁线 · \(stats.routes) 条运行路径 · \(stats.stations) 座已开通车站\n\(d.busData.lines.count) 条公交线路（\(d.busData.updated)）")
                AboutRow(label: "到站时间", value: "地铁：根据首末班车、行车间隔与站间运行时间离线推算，不是列车实时位置；公交：线路详情页每站右侧显示实时到站（分钟 / 即将到站 / 预计发车），附近公交站可查看站台各线路实时到站，每 15 秒自动刷新，数据来自车来了公开接口，仅供参考。")
                AboutRow(label: "最近地铁站", value: "首页最上方自动定位并显示最近地铁站：距你多少米 / 公里、该站两个方向的到站倒计时（整圈收缩 + 秒针旋转 + 数字逐秒滚动动画），点「导航去这里」直接用 Apple 地图步行导航到该站。")
                AboutRow(label: "出发规划", value: "在首页「出发规划」里预约几点出门、选择车站与方向：到了预约时刻，卡片会显示那一刻最近一班列车几点到站、出门后要等几分钟，以及后两班时间；今天的时间已过会自动顺延到明天，已收车时提示首班时间。按离线时刻表推算，不是列车实时位置。")
                AboutRow(label: "到站提示音", value: "首页最近地铁站或「下一班」两个方向中任一方向剩余 30 秒内时，播放内置「叮咚」提示音并伴随触感反馈，每班车只响一次。")
                chimeToggleRow
                AboutRow(label: "灵动岛", value: "打开 App 时先申请定位，按当前位置找到最近地铁站，自动在灵动岛 / 锁屏显示该站两个方向的到达剩余时间（含后两班 / 首班时间、距你多远），前台每 20 秒刷新一次；也可在站点详情页手动为单个方向开启倒计时。")
                AboutRow(label: "预留站点", value: "12 号线中段（景泰—东湖）与 13 号线二期西段（鸦岗—天河公园）已预留，12 月 30 日开通当日自动启用，换乘关系与首末班倒计时同步生效。")
                AboutRow(label: "出入口详情", value: "已收录 \(d.exitsStationCount) 座车站、\(d.exitsTotal) 个出入口的周边道路 / 地标 / 设施（更新于 \(d.exitsUpdated)，离线内置），在站点详情页查看。点出口右侧相机按钮可看该出口实景街景：Apple 街景（Look Around）不覆盖中国大陆，广州改用腾讯地图街景（下方填 Key 后可用，支持北 / 东 / 南 / 西转向查看）。")
                streetViewKeyCard
                AboutRow(label: "列车状态", value: "地图页按离线时刻表（首末班、行车间隔、站间时长）实时推算每一列车的当前位置：沿线显示线路色列车图标（每 2 秒刷新），底部卡片显示两个方向的在线列车数与最远一列所在区间；「全市」模式一次画出 19 条线路全网折线与换乘站并统计全网在线列车数。这是时刻表推算，不是列车实时定位。换乘选站页采用广州地铁站牌样式「药丸」车站编号（白底 + 线路色描边与竖线 + 深色文字，线路号｜官方车站编号，如 3|08 客村、8|23 客村、6|22 长湴）；按线路筛选时左侧显示当前线路的编号，右侧显示换乘线路编号。")
                AboutRow(label: "快慢车", value: "14 号线（快车 13 站）、21 号线（快车 10 站）、18 号线（快车 6 站）开行快车与慢车：线路详情页、站点详情页与地图均同时标注「快」快车停靠站与「慢」慢车停靠站。")
                AboutRow(label: "地图坐标", value: "地铁站点坐标改为高德地图公开地铁数据（GCJ-02，与 Apple 地图中国大陆底图同源，316 站直接使用），预留的 17 座未开通站用 OpenStreetMap WGS-84 → GCJ-02 纠偏；出入口仍为 OSM 坐标并做纠偏；定位得到的用户坐标同样先转 GCJ-02 再与站点算距离，站点标记、线路折线与出口都不再偏移。换乘规划按坐标估算里程与票价（广州地铁按里程计价，羊城通 / 乘车码 9.5 折）。")
                AboutRow(label: "苹果官方 API", value: "SwiftUI + Liquid Glass（iOS 26 glassEffect 卡片 / 玻璃按钮 / 系统悬浮标签栏）· MapKit（Apple 地图站点检索、折线、站点导航与步行路线）· CoreLocation（定位）· ActivityKit（灵动岛 / 锁屏倒计时）· WidgetKit（主屏小组件）· AVFoundation（到站提示音）")
                AboutRow(label: "公开数据接口", value: "地铁站点坐标：高德地图公开地铁数据（map.amap.com 地铁 JSON，免密钥）；公交线路与实时到站：车来了（chelaile）公开 H5 接口（cityId=040，免密钥）；天气：Open-Meteo；出口街景：腾讯地图街景静态图 API（腾讯位置服务 Key）；出口坐标底图数据：OpenStreetMap（Overpass）。")
                AboutRow(label: "关于本版", value: "v1.11.1：① 地铁线路数字徽标严格按广州地铁官方站牌 1:1 重绘：2:1 纯色圆角牌（160×80 比例、圆角 10），彻底去掉渐变、描边、投影，Arial 下沉大数字 + 官方「号线 / Line N」排版，覆盖 1–22 号线（含双位数）、广佛线、APM 线；同步官方线路色与字色（1 号线黄底白字、9 / 11 号线黑字），线路列表与线路详情页全部替换；
v1.11.0：① 地铁线路数字徽标改为「下沉式」设计，线路列表与线路详情页整体精简；② 线路详情新增「实时列车」卡片，显示列车当前所在区间（如 体育西路 → 林和西）并可标出快车；③ 等待时间改为联网实时到站（metro-trace，每 20 秒刷新），线路各站、站点详情、首页最近站 / 下一班、到站提示音和灵动岛统一使用实时数据，无数据线路显示「暂无实时 / 连接失败 / 已收车」，不再用离线时刻表推算；④ 首页删除硬编码的淘金站，没有收藏站点时不再显示「下一班」卡片。\nv1.10.2：公交线路详情页瘦身重做 —— 去掉顶部重复的线路名与装饰性假巴士轨道动画，四个信息胶囊合并为一行小字（首班 · 末班 · 票价），实时到站状态与刷新按钮并入列表标题行，站点列表去掉多余序号、改用细线小圆点 + 行间分隔线，整体更紧凑清爽。\nv1.10.1：① 广州地铁「药丸」改为官方站牌样式：白底胶囊 + 线路色粗描边 + 深色文字 + 线路色竖线（如 11 号线金黄色描边、3 号线橙色描边、5 号线红色描边），选站页、首页最近地铁站 / 下一班、线路站表换乘、站点详情直达、出发规划与灵动岛 / 锁屏全部同步；② 选站页按线路筛选时，左侧主药丸固定显示当前筛选线路的车站编号，右侧显示其余换乘线路编号（如 11 号线筛选下：员村 11|03｜换乘 5|16，华师 11|06｜换乘 3|14，广州东站 11|08｜换乘 1|16、3|18）。\nv1.10.0：修复换乘药丸车站编号错误：统一使用广州地铁官方车站编号（客村 3|08 / 8|23、石牌桥 3|12、体育西路 1|14 / 3|11、机场北 3|30、3 号线东延段海傍 3|01-4 等），覆盖 19 条线 431 个站点条目，全部核对无误。\nv1.9.0：① 新增「出发规划」：在首页预约几点出门（选车站、方向、时/分），卡片实时显示那一刻到站的列车时刻、出门后等待分钟数与后两班；今天已过自动算明天，收车时提示首班；② 修复药丸标识：线路筛选胶囊不再重复显示「1 1」，改为「药丸 + 线路名」，药丸字体 / 边框 / 竖线重绘，首页最近地铁站、下一班、换乘直达、线路站表里的换乘线路都统一为广州地铁药丸编号；③ 灵动岛紧凑态 / 展开态 / 最小态与锁屏卡片左侧线路方块全部换成药丸车站编号（如 5|03 淘金）。\nv1.8.0：① 首页最上方新增「最近地铁站」卡片：定位后显示距离、两个方向的到站倒计时，带「导航去这里」Apple 地图步行导航；② 新增列车快到达提示音（剩余 30 秒内「叮咚」一声 + 触感，可在下方开关）；③ 广州地铁「药丸」标识改为官方配色（白底黑描边黑字）；④ 地图站点改用高德公开地铁数据 GCJ-02 坐标（修正站点与隧道折线偏移）；⑤ 倒计时整体动画：圆环逐帧平滑收缩 + 秒针逐帧旋转 + 数字逐秒滚动 + 冒号呼吸闪烁 + 最后 10 秒脉冲发光。\nv1.7.0：修复地图站点偏移（WGS-84 → GCJ-02 纠偏）；地图新增列车运行状态（实时列车图标 + 双方向在线列车数与运行区间）；地图新增「全市」全网地图；换乘选站页换成广州地铁「药丸」车站编号标识。\nv1.6.0：① 修复出口街景加载 —— Apple 街景不覆盖中国大陆，改用腾讯地图街景（App 内粘贴一次免费 Key 即可，支持北 / 东 / 南 / 西四向与左右转动，自动缓存）；② 打开 App 先定位，按最近地铁站自动上灵动岛 / 锁屏，同时显示两个方向的到达剩余时间，前台每 20 秒刷新；③ 灵动岛紧凑态显示较快方向的倒计时，展开态与锁屏卡片显示双方向 + 后两班 / 首班时间。")
                AboutRow(label: "开源地址", value: "GitHub · Ipo207/yangcheng-transit-ios")
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
    }

    private var chimeToggleRow: some View {
        HStack(spacing: 12) {
            Text("到站提示音")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text(chimeOn ? "已开启 · 剩余 30 秒内响铃" : "已关闭")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 4)
            Toggle("", isOn: $chimeOn)
                .labelsHidden()
                .tint(Theme.green)
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }

    private var streetViewKeyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("腾讯地图街景 Key")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField("粘贴腾讯位置服务 Key（lbs.qq.com 免费申请）", text: $tencentKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card2))
            HStack(spacing: 8) {
                Text("保存即生效，无需手动点保存")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                Spacer(minLength: 4)
                Button {
                    if let u = URL(string: StreetViewService.applyKeyURL) {
                        openURL(u)
                    }
                } label: {
                    Text("去申请 Key")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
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
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
    }
}