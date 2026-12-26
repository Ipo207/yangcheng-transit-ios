# 羊城出行 · iOS 原生版（羊城腕行 iPhone 版）

真正的 iPhone 原生 App（SwiftUI），不是网页套壳：**SwiftUI + Liquid Glass + MapKit + CoreLocation + ActivityKit（灵动岛 / 锁屏实时活动）+ WidgetKit**，界面按 **苹果人机界面指南（HIG）** 设计；由 **GitHub Actions（macOS Runner + Xcode）** 自动编译并发布 **未签名 `.ipa`** 到 Releases。

> 地铁：19 条线 / 21 条运行路径 / 317 站 + 首末班与全天时刻表，离线内置，地铁到站倒计时由内置时刻表每秒推算；公交：接入车来了（chelaile）公开接口，全市 1345 条公交线路 / 2422 个方向 / 约 5.3 万个站点离线内置，**每站实时到站时间在线查询**（每 15 秒刷新）；地图站点坐标来自高德地图公开地铁数据（GCJ-02，与 Apple 地图同源）；天气来自 Open-Meteo 公开接口；出口街景改用腾讯地图街景（Apple 街景不覆盖中国大陆，在 App 内填一次免费的腾讯位置服务 Key 即可）；打开 App 先定位 → 最近地铁站自动上灵动岛显示双方向到达剩余时间；地图支持列车运行区间与全市地图；首页顶部显示最近地铁站距离、双方向到站与 Apple 地图步行导航，列车快到达时响提示音。

## 下载 IPA

- Releases：<https://github.com/Ipo207/yangcheng-transit-ios/releases/latest>
- 产物：`YangchengTransit-1.9.0-unsigned.ipa`（**未签名**）
- 安装（自签）：Windows / Mac 用 **Sideloadly / AltStore / 爱思助手** 等，用你自己的 Apple ID 签名安装（免费账号 7 天需重签，付费开发者 1 年）；越狱 / TrollStore 设备可直接安装。

## v1.9.0 更新

- **新增「出发规划」**：首页新增出发规划卡片 —— 预约几点出门（可选车站、方向、时 / 分，支持 15 分钟后 / 30 分钟后 / 1 小时后快捷选择）。到预约时刻，卡片实时显示那一刻最近一班列车几点到站、出门后等几分钟、后两班时间，以及「距出门还有 x 小时 x 分 x 秒」倒计时；今天这个时间已经过了会自动顺延到明天，已收车时提示首班时间。按离线时刻表推算，不是列车实时位置。
- **修复「药丸」显示问题**：选站页顶部线路筛选胶囊此前同时显示药丸「1」和文字「1」重复成「1 1」；现在改为「药丸 + 线路名（1号线 / 3号线支线 / 广佛线）」，「全部」保持纯文字。药丸本身按官方站牌重绘（黑字粗细统一、黑色竖线、边框加粗）。首页最近地铁站、下一班、换乘直达、线路详情站表里的换乘线路也统一用广州地铁药丸车站编号（白底黑边黑字，线路号｜两位站号）。
- **灵动岛 / 锁屏左侧换成药丸**：灵动岛紧凑态、展开态左上角、最小态以及锁屏卡片（双方向 / 单方向）左侧的线路方块，全部改为广州地铁药丸车站编号（如 5|03 淘金、6|22 长湴），白底黑边黑字，与选站页样式一致。
- 版本 v1.9.0（build 10）。

## v1.8.0 更新

- **首页顶部「最近地铁站」卡片**：打开 App 定位后，首页最上方显示最近地铁站名称 + 线路徽标、距你多少米 / 公里、两个方向的到站倒计时；点「导航去这里」直接调起 Apple 地图步行导航到该站（MKMapItem，目的地为 GCJ-02）。未授权定位时卡片内提供「允许定位 / 去设置开启」按钮。
- **列车快到达提示音**：最近地铁站卡片与「下一班」卡片所跟踪站点的任一方向剩余 ≤30 秒时，播放内置「叮咚」提示音（`AVAudioPlayer` + `chime.wav`）并触发成功触感反馈，每班车只响一次；可在「数据说明 → 到站提示音」开关（默认开启）。
- **广州地铁药丸配色修正**：按官方站牌样式改为白底 + 黑色描边 + 黑色字 + 竖线分隔（v1.7.0 误用线路色填充 + 白字）。
- **地图站点 / 折线偏移修正**：v1.7.0 的 WGS-84 → GCJ-02 纠偏只解决了整体 300–600 米偏移，OSM 个别站点仍有 100–200 米误差（机场北甚至错位 48 km）。本版 316 座车站改用高德地图公开地铁数据（`map.amap.com/service/subway` 地铁 JSON，本身就是 GCJ-02，与 Apple 地图底图同源），预留未开通的 17 座新站继续用 OSM 纠偏；用户定位也先转 GCJ-02 再与站点算距离。
- **倒计时整体动画**：圆环逐帧平滑收缩 + 渐变描边 + 秒针逐帧旋转（带针尖亮点）+ 数字逐秒滚动（`contentTransition(.numericText)`）+ 冒号呼吸闪烁 + 最后 10 秒琥珀色脉冲发光；「即将到站」呼吸缩放。
- 保留 v1.7.0：地图列车运行状态（实时列车图标 + 双方向运行区间）、全市地图、选站页药丸编号；保留 v1.6.0：腾讯街景出口照片、启动定位最近地铁站双方向灵动岛。

## v1.7.0 更新

- **修复地图站点偏移**：离线站点 / 出口坐标来自 OpenStreetMap（WGS-84），而 Apple 地图在中国大陆使用高德 GCJ-02 底图，直接标注会整体偏 300–600 米。新增 `CoordTransform.wgs2gcj`，统一把上地图的站点标记、线路折线、附近站点、出口街景坐标、跳转 Apple 地图坐标转为 GCJ-02（离线距离 / 票价仍按 WGS-84 计算，不受影响）。
- **地图列车运行状态**：新增 `TrainSimulator`，按时刻表（首末班、行车间隔、站间时长 `unit`）推算每条线路当前每一列车的实时位置 —— 地图上以线路色「列车」胶囊图标沿折线移动，每 2 秒刷新；底部卡片「列车运行状态」列出两个方向的在线列车数与最远一列所在区间（如「坦尾 → 中山八」）。这是按时刻表推算的运行区间，不是车辆实时定位。
- **全市地图**：地图页线路胶囊最前面新增「全市」——一次画出全部 19 条线路折线 + 换乘站（放大后显示站名），底部显示全网在线列车数与车站数，点任一线路回到单线列车视图。
- **广州地铁「药丸」车站编号**：换乘选站页（选择起点 / 终点）左侧线路方块换成广州地铁官方风格「药丸」标识 —— 线路色胶囊内「线路号｜两位车站编号」（如 6|22 为长湴站），右侧换乘线路同样用迷你药丸；顶部线路筛选也从彩色圆点换成药丸线路号。
- 保留 v1.6.0：出口街景改用腾讯地图街景（App 内填一次免费 Key，支持四向与左右转）、打开 App 先定位按最近地铁站自动上灵动岛显示两个方向到达剩余时间。

## v1.6.0 更新

- **修复出口街景加载不出来**：Apple 地图 Look Around 街景只覆盖 87 个国家和地区，**不包含中国大陆**，所以在广州所有出口都取不到街景。本版改为：
  - 优先尝试 Apple Look Around（境外 / 港澳仍可用）；
  - 广州出口改用 **腾讯地图街景静态图 API**（`https://apis.map.qq.com/ws/streetview/v1/image`，`size=960x640&location=纬度,经度&heading=0/90/180/270`），在出口街景页或「数据说明」里粘贴一次 **腾讯位置服务 Key**（lbs.qq.com 控制台免费创建，勾选 WebServiceAPI）即可加载该出口实景照片；
  - 街景页支持 **北 / 东 / 南 / 西** 四向切换与左右转 60°，图片内存缓存，加载失败给出具体原因（Key 无效 / 无覆盖 / 网络异常）并可重试或更换 Key；
  - 未填 Key 时不再只显示一句「暂无街景」，而是页内直接说明原因 + 输入框 + 「去申请 Key」按钮。
- **启动定位 → 最近地铁站 → 灵动岛双方向倒计时**：
  - 打开 App 先申请定位权限（`requestWhenInUseAuthorization`），拿到位置后用离线坐标（333 站）找最近地铁站；
  - 自动以该站主线路开启 **ActivityKit 实时活动**：灵动岛展开态 / 锁屏卡片同时显示 **两个方向的到达剩余时间**（`Text(timerInterval:)` 系统逐秒倒计时；首班前显示距首班倒计时，收车显示已收车），并附「后两班 / 首班」时间、线路首末班与「距你 xxx 米」；
  - 灵动岛紧凑态显示线路徽标 + 较快方向的倒计时，最小态显示线路徽标；
  - App 在前台每 20 秒按时刻表刷新一次，回到前台自动重算；同一站重复启动不会堆叠多个活动；站点详情页手动单方向灵动岛功能保留。
- 版本 v1.6.0（build 7），「数据说明」页新增腾讯街景 Key 输入框并更新接口说明。

## v1.5.0 更新

- **接入广州全市公交**：线路与站点来自车来了（chelaile）公开接口（cityId=040），离线库内置 **1345 条线路、2422 个方向、约 5.3 万个站点**（含夜班、番禺 / 南沙 / 增城 / 从化 / 花都 / BRT / 高校与地铁接驳专线），站点去重后 9667 个站台（9526 个含坐标），可用于附近公交站与距离计算。
- **实时到站**：公交线路详情页每一站右侧显示实时到站时间（「X 分钟」「即将到站」「预计 HH:mm 首站发车」），并显示后续车辆数量或距离；每 15 秒自动刷新，可手动刷新。
- **全城搜公交**：公交页支持按线路号（如 38、B1）、线路名或途经站名搜索，列出全部 1345 条线路（含票价、首末班、双向 / 环线标识）。
- **附近公交站**：按当前位置列出 2.5 km 内最近站台与距离，点站台查看经过的全部线路及每条线路的实时到站，点线路进入线路页。
- **公开接口说明**：`GET https://web.chelaile.net.cn/api/bus/line!encryptedTsfRealInfos.action`（参数 `reqSrc=2&cityId=040&localCityId=040&lineStn=线路方向id,站点id,,站序;…`，MD5 签名 `cryptoSign`，响应 AES-256-ECB 加密）；仅用于查询实时到站，数据版权归原服务方。

## v1.4.0 更新

- **全新 App 图标**：极简纯白地铁车头 + 轨道环线，替代原来的 3D 玻璃列车图标。
- **秒表动画**：站点倒计时旁新增秒表环（秒针每秒扫一圈、圆环随剩余时间平滑收缩，底层仍是苹果 `Text(timerInterval:)`），首页时钟带滚动秒数动画。
- **地图修复**：站点改用离线 OpenStreetMap 坐标（333 站，含 918 个出口坐标），线路不再错位；站名标签自动避让、放大后显示全部站名，换乘站白点、快车停靠站金圈，点按站点可看站名并进入「站点详情」。
- **快慢车标注**：14 号线（快车 13 站）、21 号线（快车 10 站）、18 号线（快车 6 站）在线路页、站点页、地图同时标注「快」快车停靠站与「慢」慢车停靠站；换乘规划页提示该段能否乘快车。
- **出入口照片 / 街景**：每个出口右侧相机按钮，用苹果 **MapKit Look Around**（`MKLookAroundSceneRequest` + `LookAroundPreview`）按出口精确坐标展示街景照片，无街景时显示出口地图位置并可跳转 Apple 地图。
- **更多功能**：换乘规划按坐标估算里程与票价（广州地铁按里程计价 + 羊城通 9.5 折）；附近地铁站改为离线坐标计算（无网也能算距离），公交站仍由 Apple 地图检索。

## v1.3.0 更新

- **每个地铁站加入出入口详情**：站点详情页倒计时卡片下方新增「出入口」玻璃卡片，按出口逐条列出口编号（如 A、D1、市政通道五）和周边道路 / 地标 / 设施；出口较多（广州南站 16 个）时默认收起前 5 个，可一键展开 / 收起。
- 离线内置 `exits.json`：覆盖 **318 座车站、1228 个出入口**（2026-12-26 整理），数据缺失的预留新站（12 号线中段、13 号线二期等）显示「新线开通后公布出入口信息」。
- 数据说明页新增「出入口详情」一项，版本升至 1.3.0。

## v1.2.0 更新

- **按苹果 HIG 重做界面**：保留纯黑背景 + 系统分组卡片（iOS 17–25），iOS 26 起全局原生 **Liquid Glass**：
  - 卡片使用 `.glassEffect(.regular, in: RoundedRectangle)`；返回键用圆形液态玻璃按钮；
  - 主按钮用苹果 `.buttonStyle(.glassProminent)`；
  - 分段控件改回原生 `Picker(.segmented)`（iOS 26 自动玻璃化）；
  - 底部标签栏为原生 `TabView`（iOS 26 自动变为悬浮液态玻璃标签栏）。
  - 通过 `#if compiler(>=6.2)` + `if #available(iOS 26.0, *)` 控制，低版本 Xcode / 低版本 iOS 自动回退。
- **新增功能**
  - 首页「常用站点 · 下一班」实时倒计时卡片（系统 `Text(timerInterval:)`，近三班到站时刻，点按直达站点详情）；
  - 首页「广州天气与出行建议」卡片（Open-Meteo 公开接口：温度、体感、湿度、天气现象、未来 6 小时降雨概率与带伞/防暑建议）；
  - 地图页：站点坐标 Apple 地图优先、缺失时回退 OpenStreetMap Nominatim 补全；附近同时检索地铁站与公交站；点按附近站点调用 **Apple 地图步行导航**；
  - 新增主屏小组件「下一班到站」（WidgetKit，5 号线淘金站倒计时）。
- 构建脚本自动选择带 iOS 26 SDK 的最新 Xcode，模拟器截图优先 iOS 26 运行时的 iPhone 17 Pro。

## 功能

| 标签页 | 内容 |
| --- | --- |
| 首页 | 实时时钟、常用站点下一班倒计时、广州天气、新线开通倒计时、全线路况一览、收藏与最近浏览 |
| 地铁 | 19 条线路网格（含 12 号线东西段、13 号线二期西段预留开通 2026-12-30、未开通站点置灰「预留」）、搜索站点直跳；站点详情页含到站倒计时、换乘直达、**出入口详情（出口 + 周边道路 / 地标）**、灵动岛倒计时 |
| 换乘 | 起点 → 终点换乘规划：最少换乘 / 最少站数、区间首末班校验、每段线路 ETA |
| 公交 | 6 条公交线路（38 / 66 / 124 / 244 / 479 / 424）首末班、发车间隔、站点列表、下一班等待时间 |
| 地图 | **Apple 地图（MapKit）**：按线路检索站点坐标、彩色线路折线 + 站名气泡；**CoreLocation** 定位后查附近地铁站 / 公交站并按距离排序，点按步行导航 |

## 苹果官方 API 使用点

- **SwiftUI**（含 Liquid Glass `glassEffect` / `GlassProminentButtonStyle`、MapKit for SwiftUI 的 `Map` / `MapPolyline` / `Annotation` / `Marker` / `UserAnnotation`）
- **MapKit**：`MKLocalSearch` 站点地理编码、附近地铁站 / 公交站检索、`MKMapItem.openInMaps` 步行导航
- **CoreLocation**：`CLLocationManager` 定位授权与定位
- **ActivityKit + WidgetKit**：到站倒计时「实时活动」+ 主屏「下一班到站」小组件，倒计时用系统 `Text(timerInterval:countsDown:)` 自动跳动
- **UIKit / Foundation / Combine（经 SwiftUI 桥接）**：`sensoryFeedback`、`TimelineView`、`withAnimation` 等

## 公开数据接口

- **Open-Meteo**：`https://api.open-meteo.com/v1/forecast`（免密钥，广州天气与未来 6 小时降雨概率）
- **OpenStreetMap Nominatim**：`https://nominatim.openstreetmap.org/search`（仅本地图 `MKLocalSearch` 无结果时兜底，遵守 1 次/秒限速）

## 工程结构

```
project.yml                     XcodeGen 工程定义（主 App + ArrivalWidgets 扩展）
App/
  YangchengTransitApp / UI/RootView.swift   入口 + 原生 TabView 导航
  Core/                         Models / TransitData / ScheduleEngine / FavoritesStore / AppState / LiveActivityManager / WeatherService
  UI/                           Theme / HomeView / HomeCards / MetroListView / LineDetailView / StationSheetView / PlannerView / BusViews / HoursView / MapExplorerView
  Resources/                    metro.json / timetable.json / bus.json（由腕表版数据转换）+ exits.json（站点出入口）+ coords.json（离线站点 / 出口坐标）+ express.json（快慢车），后三者仅主 App 打包
  Assets.xcassets/              AppIcon（1024）等
Shared/                         ColorHex / ArrivalActivityAttributes
Widgets/                        ArrivalWidgets.swift（Live Activity）+ NextTrainWidget.swift（主屏小组件）
Scripts/build-ipa.sh            macOS + Xcode 构建未签名 ipa 脚本（自动选择最新 Xcode）
Scripts/screenshot-sim.sh       iOS 模拟器逐页截图脚本
.github/workflows/build-ipa.yml GitHub Actions：macos-15 → xcodegen → xcodebuild → 打包 ipa → 发布 Release + 截图
tools/convert.mjs               腕表版数据 → JSON 转换脚本
```

## 本地编译（需 macOS + Xcode 26 以启用 Liquid Glass）

```bash
brew install xcodegen
xcodegen generate
open YangchengTransit.xcodeproj   # 在 Xcode 中选真机 / 模拟器运行
```

构建未签名 ipa 直接跑：`bash Scripts/build-ipa.sh`（产物在 `dist/`）。

## 数据与版权

数据整理自广州地铁 / 广州公交公开线网资料与广州本地宝公开出入口页面，仅供参考，请以现场运营信息为准。代码 MIT。