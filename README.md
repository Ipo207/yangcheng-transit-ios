# 羊城出行 · iOS 原生版（羊城腕行 iPhone / iPad 版）

真正的 iPhone 原生 App（SwiftUI），不是网页套壳：**SwiftUI + MapKit + CoreLocation + ActivityKit（灵动岛 / 锁屏实时活动）+ WidgetKit**，全部使用苹果官方框架与官方 API；由 **GitHub Actions（macOS Runner + Xcode）** 自动编译并发布 **未签名 `.ipa`** 到 Releases。

> 数据来自「羊城腕行」小米手环快应用 v1.6.1：19 条地铁线 / 21 条运行路径 / 317 站 / 6 条公交线路 + 首末班与全天时刻表，离线内置，到站倒计时由内置时刻表每秒推算；站点坐标、地图折线与附近地铁站由 Apple 地图（MapKit）实时检索（需要网络）。

## 下载 IPA

- Releases：<https://github.com/Ipo207/yangcheng-transit-ios/releases/latest>
- 产物：`YangchengTransit-1.1.0-unsigned.ipa`（**未签名**）
- 安装（自签）：Windows / Mac 用 **Sideloadly / AltStore / 爱思助手** 等，用你自己的 Apple ID 签名安装（免费账号 7 天需重签，付费开发者 1 年）；越狱 / TrollStore 设备可直接安装。

## 功能

| 标签页 | 内容 |
| --- | --- |
| 首页 | 实时时钟、默认站点卡片（最近三班到站 + 首末班 + 到站倒计时）、全线路况一览、收藏站点 |
| 地铁 | 19 条线路网格（含 12 号线东西段、13 号线二期西段预留开通 2026-12-30、未开通站点置灰「预留」）、搜索站点直跳 |
| 换乘 | 起点 → 终点换乘规划：最少换乘 / 最少站数、区间首末班校验、每段线路 ETA |
| 公交 | 6 条公交线路（38 / 66 / 124 / 244 / 479 / 424）首末班、发车间隔、站点列表、下一班等待时间 |
| 地图 | **Apple 地图（MapKit）**：按线路检索站点坐标、彩色线路折线 + 自绘玻璃站名气泡；**CoreLocation** 定位后 `MKLocalSearch` 查附近地铁站并按距离排序 |

界面风格：iOS 原生简约风——纯黑背景 + 系统分组卡片（#1C1C1E，连续圆角，无描边无阴影）、原生系统标签栏（SwiftUI `TabView`）、系统蓝强调色、系统风格分段控件。保留的细节动效：站点右侧 ETA 数字滚动（`.contentTransition(.numericText(countsDown:))`）、SF Symbols `.symbolEffect`、`.sensoryFeedback` 触感反馈。大号到站倒计时使用苹果官方倒计时文本 `Text(timerInterval:countsDown:showsHours:)`（与锁屏计时器同一套系统实现，由系统时钟驱动逐秒跳动）。

> v1.1.0 改版：去掉流动极光背景、液态玻璃描边卡片、流光按钮与自定义悬浮底栏，改为 Apple 原生简约界面。

## 苹果官方 API 使用点

- **SwiftUI**（含 MapKit for SwiftUI 的 `Map` / `MapPolyline` / `Annotation` / `Marker` / `UserAnnotation`）
- **MapKit**：`MKLocalSearch` 站点地理编码、附近地铁站检索
- **CoreLocation**：`CLLocationManager` 定位授权与定位
- **ActivityKit + WidgetKit**：到站倒计时「实时活动」——灵动岛展开 / 紧凑 / 最小三态 + 锁屏卡片，倒计时用系统 `Text(timerInterval:countsDown:)` 自动跳动
- **Foundation / Combine / UIKit（经 SwiftUI 桥接）**：`sensoryFeedback`、`TimelineView`、`withAnimation(.bouncing)` 等

## 工程结构

```
project.yml                     XcodeGen 工程定义（主 App + ArrivalWidgets 扩展）
App/
  YangchengTransitApp / UI/RootView.swift   入口 + 五标签玻璃导航
  Core/                         Models / TransitData / ScheduleEngine / FavoritesStore / AppState / LiveActivityManager
  UI/                           Theme / HomeView / MetroListView / LineDetailView / StationSheetView / PlannerView / BusViews / HoursView / MapExplorerView
  Resources/                    metro.json / timetable.json / bus.json（由腕表版数据转换）
  Assets.xcassets/              AppIcon（1024）等
Shared/                         ColorHex / ArrivalActivityAttributes
Widgets/                        ArrivalWidgets.swift（Live Activity 扩展）
Scripts/build-ipa.sh            macOS + Xcode 构建未签名 ipa 脚本
.github/workflows/build-ipa.yml GitHub Actions：macos-15 → xcodegen → xcodebuild → 打包 ipa → 发布 Release
tools/convert.mjs               腕表版数据 → JSON 转换脚本
```

## 本地编译（需 macOS + Xcode 15+）

```bash
brew install xcodegen
xcodegen generate
open YangchengTransit.xcodeproj   # 在 Xcode 中选真机 / 模拟器运行
```

构建未签名 ipa 直接跑：`bash Scripts/build-ipa.sh`（产物在 `dist/`）。

## 数据与版权

数据整理自广州地铁 / 广州公交公开线网资料，仅供参考，请以现场运营信息为准。代码 MIT。