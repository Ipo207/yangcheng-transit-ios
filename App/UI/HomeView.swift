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
                VStack(alignment: .leading, spacing: 18) {
                    HomeHeroHeader()

                    NearestStationCard(app: app)

                    QuickGrid(app: app, stats: stats, busCount: d.busData.lines.count)

                    DeparturePlanCard(app: app)

                    WeatherCard(weather: weather)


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
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card2))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.top, 2)
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 28)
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

// MARK: - 顶部：大标题 + 日期状态 + 玻璃时钟

struct HomeHeroHeader: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let dp = daypartInfo(now)
            let c = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
            let hm = Fmt.pad2(c.hour ?? 0) + ":" + Fmt.pad2(c.minute ?? 0)
            let sec = c.second ?? 0
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("羊城出行")
                        .font(.system(size: 34, weight: .heavy))
                        .foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 6) {
                        LiveDot(kind: dp.cls)
                        Text("\(dayLabel(now)) · \(dp.text)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 4)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(hm)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Text(Fmt.pad2(sec))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                        .frame(width: 19, alignment: .leading)
                        .contentTransition(.numericText(countsDown: false))
                        .animation(.snappy(duration: 0.3), value: sec)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .liquidGlassCapsule(interactive: false)
            }
        }
    }
}

// MARK: - 快捷入口

struct QuickGrid: View {
    @ObservedObject var app: AppState
    let stats: HomeStats
    let busCount: Int

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                QuickAction(icon: "tram.fill", colorHex: "#3B82F6", title: "地铁", sub: "\(stats.lines) 条线") {
                    app.tab = .metro
                }
                QuickAction(icon: "arrow.triangle.swap", colorHex: "#FF9500", title: "换乘", sub: "离线规划") {
                    app.tab = .plan
                }
                QuickAction(icon: "bus.fill", colorHex: "#12A36D", title: "公交", sub: "\(busCount) 条") {
                    app.tab = .bus
                }
                QuickAction(icon: "clock.fill", colorHex: "#8A5BFF", title: "首末班", sub: "\(stats.routes) 路径") {
                    app.homePath.append(.hours)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 14)

            Rectangle()
                .fill(Theme.separator)
                .frame(height: 1)
                .padding(.horizontal, 16)

            Button {
                app.openMap()
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: "#00A6D6"))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color(hex: "#00A6D6").opacity(0.14)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple 地图 · 站点探索")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("MapKit 实时检索站点坐标 · 定位附近地铁站")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
        }
        .glassCard(corner: 24, radius: 16)
    }
}

struct QuickAction: View {
    let icon: String
    let colorHex: String
    let title: String
    let sub: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 42, height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Color(hex: colorHex))
                    )
                VStack(spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(sub)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - 我的收藏

struct FavPanel: View {
    @ObservedObject var app: AppState
    @ObservedObject var favs: FavoritesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("我的收藏")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("点一下直达")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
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
                                    .foregroundStyle(Theme.textPrimary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Theme.chipFill))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, radius: 16)
    }
}

// MARK: - 最近换乘

struct RecentPanel: View {
    @ObservedObject var app: AppState
    let recents: [RecentEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("最近换乘")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("再查一次")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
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
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Theme.chipFill))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(corner: 24, radius: 16)
    }
}

// MARK: - 数据说明

struct AboutSheet: View {
    @Environment(\.openURL) private var openURL
    @AppStorage(StreetViewService.keyDefaults) private var tencentKey: String = ""
    @AppStorage(ArrivalChime.enabledKey) private var chimeOn: Bool = true
    @StateObject private var updater = UpdateManager.shared

    var body: some View {
        let d = TransitData.shared
        let stats = d.homeStats
        let appVer = UpdateManager.shared.currentVersion
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("数据说明").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.textPrimary)
                    Text("羊城出行 · iOS 原生版 v\(appVer)（SwiftUI + MapKit + 腾讯街景 + ActivityKit + WidgetKit）")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                updateCard
                AboutRow(label: "数据截至", value: "\(d.metro.updated)（离线内置）")
                AboutRow(label: "覆盖范围", value: "\(stats.lines) 条地铁线 · \(stats.routes) 条运行路径 · \(stats.stations) 座已开通车站\n\(d.busData.lines.count) 条公交线路（\(d.busData.updated)）")
                AboutRow(label: "到站时间", value: "地铁：联网实时到站（metro-trace，每 20 秒刷新），显示列车当前所在区间与两个方向等待时间；无数据时显示「暂无实时 / 连接失败 / 已收车」，不再用离线时刻表推算。公交：线路详情页每站右侧显示实时到站（分钟 / 即将到站 / 预计发车），附近公交站可查看站台各线路实时到站，每 15 秒自动刷新，数据来自车来了公开接口，仅供参考。")
                AboutRow(label: "最近地铁站", value: "首页最上方自动定位并显示最近地铁站：距你多少米 / 公里、该站两个方向的到站倒计时（整圈收缩 + 秒针旋转 + 数字逐秒滚动动画），点「导航去这里」直接用 Apple 地图步行导航到该站。")
                AboutRow(label: "出发规划", value: "在首页「出发规划」里预约几点出门、选择车站与方向：到了预约时刻，卡片会显示那一刻最近一班列车几点到站、出门后要等几分钟，以及后两班时间；今天的时间已过会自动顺延到明天，已收车时提示首班时间。按离线时刻表推算，不是列车实时位置。")
                AboutRow(label: "到站提示音", value: "首页最近地铁站或「下一班」两个方向中任一方向剩余 30 秒内时，播放内置「叮咚」提示音并伴随触感反馈，每班车只响一次。")
                chimeToggleRow
                AboutRow(label: "灵动岛", value: "打开 App 时先申请定位，按当前位置找到最近地铁站，自动在灵动岛 / 锁屏显示该站两个方向的到达剩余时间（含后两班 / 首班时间、距你多远），前台每 20 秒刷新一次；也可在站点详情页手动为单个方向开启倒计时。")
                AboutRow(label: "新线开通", value: "12 号线中段（景泰—东湖）与 13 号线二期西段（鸦岗—天河公园）已于 12 月 30 日开通：12 号线全线贯通（浔峰岗 ⇄ 大学城南，单一交路，全程约 63 分钟）；13 号线全线贯通（大交路 鸦岗 ⇄ 新沙 约 87 分钟，小交路 松洲 ⇄ 新沙 约 73 分钟）；4 号线官桥站同日开通。")
                AboutRow(label: "出入口详情", value: "已收录 \(d.exitsStationCount) 座车站、\(d.exitsTotal) 个出入口的周边道路 / 地标 / 设施（更新于 \(d.exitsUpdated)，离线内置），在站点详情页查看。点出口右侧相机按钮可看该出口实景街景：Apple 街景（Look Around）不覆盖中国大陆，广州改用腾讯地图街景（下方填 Key 后可用，支持北 / 东 / 南 / 西转向查看）。")
                streetViewKeyCard
                AboutRow(label: "列车状态", value: "地图页按离线时刻表（首末班、行车间隔、站间时长）实时推算每一列车的当前位置：沿线显示线路色列车图标（每 2 秒刷新），底部卡片显示两个方向的在线列车数与最远一列所在区间；「全市」模式一次画出 19 条线路全网折线与换乘站并统计全网在线列车数。这是时刻表推算，不是列车实时定位。换乘选站页采用广州地铁站牌样式「药丸」车站编号（白底 + 线路色描边与竖线 + 深色文字，线路号｜官方车站编号，如 3|08 客村、8|23 客村、6|22 长湴）；按线路筛选时左侧显示当前线路的编号，右侧显示换乘线路编号。")
                AboutRow(label: "快慢车", value: "14 号线（快车 13 站）、21 号线（快车 10 站）、18 号线（快车 6 站）开行快车与慢车：线路详情页、站点详情页与地图均同时标注「快」快车停靠站与「慢」慢车停靠站。")
                AboutRow(label: "地图坐标", value: "地铁站点坐标使用高德地图公开地铁数据（GCJ-02，与 Apple 地图中国大陆底图同源），新开通车站用 OpenStreetMap / 公开资料纠偏；出入口为 OSM 坐标并做纠偏；定位得到的用户坐标同样先转 GCJ-02 再与站点算距离，站点标记、线路折线与出口都不再偏移。换乘规划按坐标估算里程与票价（广州地铁按里程计价，羊城通 / 乘车码 9.5 折）。")
                AboutRow(label: "苹果官方 API", value: "SwiftUI + Liquid Glass（iOS 26 glassEffect 卡片 / 玻璃按钮 / 系统悬浮标签栏）· MapKit（Apple 地图站点检索、折线、站点导航与步行路线）· CoreLocation（定位）· ActivityKit（灵动岛 / 锁屏倒计时）· WidgetKit（主屏小组件）· AVFoundation（到站提示音）")
                AboutRow(label: "公开数据接口", value: "地铁站点坐标：高德地图公开地铁数据（map.amap.com 地铁 JSON，免密钥）；公交线路与实时到站：车来了（chelaile）公开 H5 接口（cityId=040，免密钥）；天气：Open-Meteo；出口街景：腾讯地图街景静态图 API（腾讯位置服务 Key）；出口坐标底图数据：OpenStreetMap（Overpass）。")
                AboutRow(label: "关于本版", value: "v1.20.2：① 地铁实时到站新增备用接口：主接口 nmtr.site 连接失败（超时 / 网络 / HTTP 异常 / 解析失败）时自动切换备用接口 api.nmtr.site，主接口正常时不会请求备用接口，主接口恢复后自动切回；② 增加冷却重试：主接口失败 45 秒后重试、备用接口失败 30 秒后重试、主备都失败 20 秒后自动重试，避免每次刷新都等超时才退回时刻表；③ 提示更明确：顶部弹窗提示切换备用接口 / 切回主接口 / 主备均失败，线路页显示「备用接口」标签，到站卡片标注「联网实时（备用接口）」与主接口不可用说明，主备均失败时显示「实时接口暂不可用（主接口、备用接口均连接失败），已回退离线时刻表」。\nv1.20.1：补全 12 号线中段（景泰、柯子岭、麓湖、建设六马路）与 13 号线二期西段（鸦岗、庆丰、凰岗、槎龙、松洲、罗冲围、仓边路、执信、梅东路、花城广场北、石牌南、暨大、员村山顶）新站出入口信息，含周边道路、地标、公交站与无障碍提示；烈士陵园站补充 12 号线 E1 / E2 / E3 / F 口（E2 / E3 直达省人民医院门口）；建设六马路 E / F 与执信 B 口标注建设中；出入口数据覆盖 336 站 / 1287 个出口。\nv1.20.0：① 12 号线中段、13 号线二期西段已于 12 月 30 日开通：12 号线更新为浔峰岗 ⇄ 大学城南全线（25 站，单一交路约 63 分钟），13 号线更新为鸦岗 ⇄ 新沙全线（34 站，大交路约 87 分钟 / 小交路 松洲 ⇄ 新沙约 73 分钟），4 号线官桥站同步开通；② 实时编号映射新增 12 号线景泰 / 柯子岭 / 麓湖与 13 号线鸦岗—员村山顶 13 站，12 号线实时查询统一使用线路号 12（原北段 99 已停用）；③ 首页移除新线开通倒计时卡片，首末班与线路说明更新为全线贯通状态；④ 新增检查更新：打开 App 自动检查 GitHub 最新 Release，有新版时弹窗询问，点「立即更新」自动下载新 IPA 到「文件」App 的 羊城出行/Updates 文件夹（iOS 限制 App 不能自行安装 IPA，下载后请用 AltStore / Sideloadly 等安装）；「数据说明」中可随时手动检查更新与查看下载进度。\nv1.13.2：修复「实时列车」看不到车 / 连接失败：接口高峰期单次请求要 4–5 秒，上一版 4.5 秒超时过紧导致部分站点失败；现在单次请求超时放宽到 9 秒，并且每列车的时刻表一返回就立刻更新界面，不等同批最慢的那列，双向实时列车、轨道区间和各站等待时间几秒内出现；v1.13.0：① 修复 12 号线联网实时：按北段（接口线路号 99：浔峰岗—广州体育馆）与东段（线路号 12：二沙岛—大学城南）分别查询，补齐浔峰岗北、广州白云站、棠涌、广州体育馆、二沙岛、赤岗塔、赤沙北、北山 8 个站号，西洲 / 新市墟等缺少单站编号的站点改用整条线路实时列车时刻表兜底；② 线路详情左侧轨道直接显示列车当前所在区间，每秒平滑推进，停站时落在对应站点圆点；③ 小交路列车（如 3 号线大石 / 体育西路、6 号线黄陂）在卡片标「小交路 · 终到 X」、轨道标「小交路」；14 / 18 / 21 号线逐列标出「快车 / 慢车」，轨道同步标「快 / 慢」并附图例。\nv1.12.1：修复线路详情「实时列车」联网后看不到列车：改为采样站查询 + 列车时刻表缓存 + 并发分批刷新（修复只取前 12 列且逐辆串行请求导致双向缺失 / 长时间加载），修复后双向实时列车区间可正常显示；线路站表等待时间改为按可见站点联网刷新。\nv1.12.0：① 首页全新重设计：顶部大标题 + 日期 / 运营状态 + 玻璃时钟，蓝色渐变「最近地铁站」主卡（距离、双方向到站计时、Apple 地图步行导航），圆形快捷入口 + Apple 地图入口，新线预告横向卡片，天气卡片；② 全 App 适配浅色 / 深色模式自动切换：移除强制深色，动态语义色板 + 系统分组卡片 + 浅色背景，主屏小组件同步适配。\nv1.11.1：① 地铁线路数字徽标严格按广州地铁官方站牌 1:1 重绘：2:1 纯色圆角牌（160×80 比例、圆角 10），彻底去掉渐变、描边、投影，Arial 下沉大数字 + 官方「号线 / Line N」排版，覆盖 1–22 号线（含双位数）、广佛线、APM 线；同步官方线路色与字色（1 号线黄底白字、9 / 11 号线黑字），线路列表与线路详情页全部替换；\nv1.11.0：① 地铁线路数字徽标改为「下沉式」设计，线路列表与线路详情页整体精简；② 线路详情新增「实时列车」卡片，显示列车当前所在区间（如 体育西路 → 林和西）并可标出快车；③ 等待时间改为联网实时到站（metro-trace，每 20 秒刷新），线路各站、站点详情、首页最近站 / 下一班、到站提示音和灵动岛统一使用实时数据，无数据线路显示「暂无实时 / 连接失败 / 已收车」，不再用离线时刻表推算；④ 首页删除硬编码的淘金站，没有收藏站点时不再显示「下一班」卡片。\nv1.10.2：公交线路详情页瘦身重做 —— 去掉顶部重复的线路名与装饰性假巴士轨道动画，四个信息胶囊合并为一行小字（首班 · 末班 · 票价），实时到站状态与刷新按钮并入列表标题行，站点列表去掉多余序号、改用细线小圆点 + 行间分隔线，整体更紧凑清爽。\nv1.10.1：① 广州地铁「药丸」改为官方站牌样式：白底胶囊 + 线路色粗描边 + 深色文字 + 线路色竖线（如 11 号线金黄色描边、3 号线橙色描边、5 号线红色描边），选站页、首页最近地铁站 / 下一班、线路站表换乘、站点详情直达、出发规划与灵动岛 / 锁屏全部同步；② 选站页按线路筛选时，左侧主药丸固定显示当前筛选线路的车站编号，右侧显示其余换乘线路编号（如 11 号线筛选下：员村 11|03｜换乘 5|16，华师 11|06｜换乘 3|14，广州东站 11|08｜换乘 1|16、3|18）。\nv1.10.0：修复换乘药丸车站编号错误：统一使用广州地铁官方车站编号（客村 3|08 / 8|23、石牌桥 3|12、体育西路 1|14 / 3|11、机场北 3|30、3 号线东延段海傍 3|01-4 等），覆盖 19 条线 431 个站点条目，全部核对无误。\nv1.9.0：① 新增「出发规划」：在首页预约几点出门（选车站、方向、时/分），卡片实时显示那一刻到站的列车时刻、出门后等待分钟数与后两班；今天已过自动算明天，收车时提示首班；② 修复药丸标识：线路筛选胶囊不再重复显示「1 1」，改为「药丸 + 线路名」，药丸字体 / 边框 / 竖线重绘，首页最近地铁站、下一班、换乘直达、线路站表里的换乘线路都统一为广州地铁药丸编号；③ 灵动岛紧凑态 / 展开态 / 最小态与锁屏卡片左侧线路方块全部换成药丸车站编号（如 5|03 淘金）。\nv1.8.0：① 首页最上方新增「最近地铁站」卡片：定位后显示距离、两个方向的到站倒计时，带「导航去这里」Apple 地图步行导航；② 新增列车快到达提示音（剩余 30 秒内「叮咚」一声 + 触感，可在下方开关）；③ 广州地铁「药丸」标识改为官方配色（白底黑描边黑字）；④ 地图站点改用高德公开地铁数据 GCJ-02 坐标（修正站点与隧道折线偏移）；⑤ 倒计时整体动画：圆环逐帧平滑收缩 + 秒针逐帧旋转 + 数字逐秒滚动 + 冒号呼吸闪烁 + 最后 10 秒脉冲发光。\nv1.7.0：修复地图站点偏移（WGS-84 → GCJ-02 纠偏）；地图新增列车运行状态（实时列车图标 + 双方向在线列车数与运行区间）；地图新增「全市」全网地图；换乘选站页换成广州地铁「药丸」车站编号标识。\nv1.6.0：① 修复出口街景加载 —— Apple 街景不覆盖中国大陆，改用腾讯地图街景（App 内粘贴一次免费 Key 即可，支持北 / 东 / 南 / 西四向与左右转动，自动缓存）；② 打开 App 先定位，按最近地铁站自动上灵动岛 / 锁屏，同时显示两个方向的到达剩余时间，前台每 20 秒刷新；③ 灵动岛紧凑态显示较快方向的倒计时，展开态与锁屏卡片显示双方向 + 后两班 / 首班时间。")
                AboutRow(label: "开源地址", value: "GitHub · Ipo207/yangcheng-transit-ios")
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
    }

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text("应用更新")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                Text("当前 v\(updater.currentVersion)（\(updater.currentBuild)）")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
            if updater.isDownloading {
                ProgressView(value: updater.downloadProgress)
                    .tint(Theme.accent)
                HStack(spacing: 8) {
                    Text(updater.statusText.isEmpty ? "正在下载…" : updater.statusText)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 4)
                    Button("取消") { updater.cancelDownload() }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.red)
                        .buttonStyle(.plain)
                }
            } else if let file = updater.downloadedFileURL {
                Text("已下载 v\(updater.latest?.version ?? "") IPA：\(file.lastPathComponent)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.green)
                    .fixedSize(horizontal: false, vertical: true)
                Text("保存在「文件」App > 羊城出行 > Updates，请用 AltStore / Sideloadly 等侧载工具安装。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ShareLink(item: file) {
                    Label("用其他应用打开 / 分享", systemImage: "square.and.arrow.up")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card2))
                }
                if updater.updateAvailable {
                    Button {
                        updater.downloadLatest()
                    } label: {
                        Text("重新下载 v\(updater.latest?.version ?? "")")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            } else if updater.updateAvailable, let rel = updater.latest {
                Text(updater.statusText.isEmpty ? "发现新版本 v\(rel.version)" : updater.statusText)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.green)
                if !rel.notes.isEmpty {
                    Text(rel.notes)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    updater.downloadLatest()
                } label: {
                    Text("立即更新 · 下载 v\(rel.version) IPA")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(.plain)
            } else {
                Text(updater.errorText ?? (updater.statusText.isEmpty ? "打开 App 时自动检查新版本，也可手动检查" : updater.statusText))
                    .font(.system(size: 12))
                    .foregroundStyle(updater.errorText == nil ? Theme.textSecondary : Theme.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !updater.isDownloading && !(updater.updateAvailable && updater.downloadedFileURL == nil) {
                Button {
                    updater.checkManual()
                } label: {
                    Text(updater.isChecking ? "正在检查…" : "检查更新")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(updater.isChecking ? Theme.textTertiary : Theme.accent)
                }
                .buttonStyle(.plain)
                .disabled(updater.isChecking)
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
    }

    private var chimeToggleRow: some View {
        HStack(spacing: 12) {
            Text("到站提示音")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text(chimeOn ? "已开启 · 剩余 30 秒内响铃" : "已关闭")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary.opacity(0.9))
            Spacer(minLength: 4)
            Toggle("", isOn: $chimeOn)
                .labelsHidden()
                .tint(Theme.green)
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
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
                .foregroundStyle(Theme.textPrimary)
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
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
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
                .foregroundStyle(Theme.textPrimary.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
    }
}