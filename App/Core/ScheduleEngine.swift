import Foundation

// MARK: - 格式化（网页版 / 手环版文案保持一致）

enum Fmt {
    static func pad2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    /// 秒 → HH:mm（按运营日秒数）
    static func hm(_ sec: Double) -> String {
        var s = Int(sec.rounded()) % 86400
        if s < 0 { s += 86400 }
        return pad2(s / 3600) + ":" + pad2((s % 3600) / 60)
    }

    /// app.js 风格：无空格（列表 / 卡片）
    static func waitApp(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        if s <= 0 { return "即将到站" }
        let m = s / 60
        let r = s % 60
        if m == 0 { return "\(r)秒" }
        if r == 0 { return "\(m)分钟" }
        return "\(m)分\(r)秒"
    }

    /// app.js fmtLong：小时 / 分
    static func longApp(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded()))
        if s < 3600 { return waitApp(Double(s)) }
        return "\(s / 3600)小时\((s % 3600) / 60)分"
    }

    /// 站点行右侧 ETA
    static func rowWait(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        if s <= 5 { return "即将到站" }
        let m = s / 60
        let r = s % 60
        if m == 0 { return "\(r)秒" }
        if r == 0 { return "\(m)分" }
        return "\(m)分\(r)秒"
    }

    static func rowLong(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded()))
        if s < 3600 { return waitApp(Double(s)) }
        return "\(s / 3600)时\((s % 3600) / 60)分"
    }

    /// schedule.js fmtWait：带空格（站点详情大号卡片 / 换乘分段）
    static func wait(_ sec: Double) -> String {
        var s = Int(sec.rounded())
        if s < 0 { s = 0 }
        if s == 0 { return "即将到站" }
        let m = s / 60
        let r = s % 60
        if m == 0 { return "\(r) 秒" }
        if r == 0 { return "\(m) 分钟" }
        return "\(m) 分 \(r) 秒"
    }

    static func short(_ sec: Double) -> String {
        let s = Int(sec.rounded())
        if s <= 0 { return "即将到站" }
        let m = s / 60
        let r = s % 60
        if m == 0 { return "\(r) 秒" }
        if r == 0 { return "\(m) 分" }
        return "\(m) 分 \(r) 秒"
    }

    static func remain(_ sec: Double) -> String {
        let s = max(0, Int(sec.rounded()))
        if s < 3600 { return wait(Double(s)) }
        return "\(s / 3600) 小时 \((s % 3600) / 60) 分"
    }

    static func hw(_ min: Double) -> String {
        let m = Int(min)
        let s = Int(((min - Double(m)) * 60).rounded())
        if s == 0 { return "约 \(m) 分" }
        if m == 0 { return "约 \(s) 秒" }
        return "约 \(m) 分 \(s) 秒"
    }
}

// MARK: - 时刻与到达信息模型

struct DirMeta {
    let ring: Bool
    let labels: [String]
    let open: Bool
}

struct ArrInfo {
    var ok: Bool = false
    var label: String = ""
    /// run / before / closed
    var status: String = "closed"
    var waitSec: Double = 0
    var near: Bool = false
    var trainLeft: Int = 0
    var waitLabel: String = ""
    var waitBig: String = ""
    var subText: String = ""
    var metaText: String = ""
    var lastInfo: String = ""
    var clockText: String = ""
    var clockTimes: [String] = []
    var firstText: String = ""
    var lastText: String = ""
    /// 当前数据是否来自离线时刻表兜底（还没拿到实时数据或实时获取失败）
    var isTimetable: Bool = false
}

struct LineHours {
    let d0First: String
    let d0Last: String
    let d1First: String
    let d1Last: String
    let hwText: String
    let approx: Bool
    let ring: Bool
}

struct BusStatus {
    let text: String
    /// "" / "warn" / "off"
    let kind: String
}

// MARK: - 到站倒计时（离线推算）+ 公交运营状态

enum ScheduleEngine {
    private static var data: TransitData { TransitData.shared }
    private static let nightCutoff: Double = 4 * 3600

    static func parseHM(_ s: String) -> Double {
        let p = s.split(separator: ":")
        let h = p.count > 0 ? (Double(p[0]) ?? 0) : 0
        let m = p.count > 1 ? (Double(p[1]) ?? 0) : 0
        return h * 3600 + m * 60
    }

    /// 运营日时钟：凌晨 0:00–4:00 仍算前一天
    static func serviceClock(_ date: Date) -> (sec: Double, weekday: Bool) {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .weekday], from: date)
        let hh: Int = c.hour ?? 0
        let mm: Int = c.minute ?? 0
        let ss: Int = c.second ?? 0
        let clock: Double = Double(hh * 3600 + mm * 60 + ss)
        var sec = clock
        var day = (c.weekday ?? 1) - 1   // 0 = 周日
        if clock < nightCutoff {
            sec += 86400
            day = (day + 6) % 7
        }
        return (sec, day >= 1 && day <= 5)
    }

    static func pickHw(_ dir: DirTT, weekday: Bool) -> [[Double]] {
        if weekday, let w = dir.hwWk { return w }
        if !weekday, let w = dir.hwWe { return w }
        return dir.hw
    }

    static func intervalAt(_ hw: [[Double]], _ minuteOfDay: Double) -> Double {
        for row in hw where row.count >= 3 {
            if minuteOfDay >= row[0] && minuteOfDay < row[1] { return row[2] }
        }
        return hw.last?[2] ?? 5
    }

    /// 站点所在连续运营区段（线路中间有未开通站时按连续区段独立运营）
    static func segmentOf(_ route: MetroRoute, _ idx: Int, now: Date) -> (s: Int, e: Int)? {
        let n = route.stations.count
        var s = idx
        var e = idx
        while s > 0 && data.isOpen(route.stations[s - 1], now: now) { s -= 1 }
        while e < n - 1 && data.isOpen(route.stations[e + 1], now: now) { e += 1 }
        if s == 0 && e == n - 1 { return nil }
        return (s, e)
    }

    static func dirInfo(_ routeId: String, _ idx: Int, now: Date = Date()) -> DirMeta? {
        guard let r = data.routeById[routeId], idx >= 0, idx < r.stations.count else { return nil }
        if r.ring == true {
            return DirMeta(ring: true, labels: ["外环", "内环"], open: true)
        }
        if !data.isOpen(r.stations[idx], now: now) {
            return DirMeta(ring: false, labels: ["未开通", "未开通"], open: false)
        }
        if let seg = segmentOf(r, idx, now: now) {
            return DirMeta(ring: false, labels: ["往 " + r.stations[seg.e].name, "往 " + r.stations[seg.s].name], open: true)
        }
        let n = r.stations.count
        return DirMeta(ring: false, labels: ["往 " + r.stations[n - 1].name, "往 " + r.stations[0].name], open: true)
    }

    static func arrInfo(_ routeId: String, _ idx: Int, _ dir: Int, _ date: Date = Date()) -> ArrInfo {
        var out = ArrInfo()
        guard let r = data.routeById[routeId], let tt = data.timetable.lines[routeId] else {
            out.waitBig = "暂无"
            out.subText = "暂无时刻表"
            return out
        }
        let di = dirInfo(routeId, idx, now: date)
        if let d = di, dir >= 0, dir < d.labels.count { out.label = d.labels[dir] }
        guard let dmeta = di, dmeta.open else {
            out.waitBig = "暂未开通"
            out.subText = "该站开通后才能查看"
            return out
        }

        let n = r.stations.count
        var dirObj = dir == 0 ? tt.d0 : tt.d1
        var firstStr = dirObj.first
        var lastStr = dirObj.last
        var offsetSec: Double = 0
        let unitSec = (tt.unit ?? 2.0) * 60

        if r.ring == true {
            if dir == 0 {
                offsetSec = Double(idx) * unitSec
            } else {
                offsetSec = Double((n - 1 - idx + n) % n) * unitSec
            }
        } else if let seg = segmentOf(r, idx, now: date) {
            if routeId == "12" {
                if dir == 0 {
                    offsetSec = Double(idx - seg.s) * unitSec
                    if seg.s == 0 { firstStr = "06:00"; lastStr = "23:00" } else { firstStr = "06:00"; lastStr = "23:38" }
                } else {
                    offsetSec = Double(seg.e - idx) * unitSec
                    if seg.e == 8 { firstStr = "06:00"; lastStr = "23:45" } else { firstStr = "06:00"; lastStr = "23:00" }
                }
                dirObj = DirTT(first: firstStr, last: lastStr, hw: dirObj.hw, hwWk: nil, hwWe: nil)
            } else {
                if dir == 0 {
                    offsetSec = Double(idx - seg.s) * unitSec
                } else {
                    offsetSec = Double(seg.e - idx) * unitSec
                }
            }
        } else {
            offsetSec = Double(dir == 0 ? idx : (n - 1 - idx)) * unitSec
        }

        let clk = serviceClock(date)
        let nowSec = clk.sec
        let firstAt = parseHM(firstStr) + offsetSec
        let lastAt = parseHM(lastStr) + offsetSec
        let hw = pickHw(dirObj, weekday: clk.weekday)
        let firstText = Fmt.hm(firstAt)
        let lastText = Fmt.hm(lastAt)
        let ivNowMin = intervalAt(hw, nowSec / 60)
        out.firstText = firstText
        out.lastText = lastText

        // 非运营时间（首班车前）
        if nowSec < firstAt {
            let wait = firstAt - nowSec
            let second = firstAt + (intervalAt(hw, firstAt / 60) * 60).rounded()
            var clockText = "首班 " + firstText
            if second <= lastAt + 20 { clockText += " · 次班约 " + Fmt.hm(second) }
            out.ok = true
            out.status = "before"
            out.waitSec = wait
            out.near = wait <= 30
            out.waitLabel = "距首班车"
            out.waitBig = Fmt.wait(wait)
            out.subText = "首班 " + firstText + " · 末班 " + lastText
            out.metaText = "间隔" + Fmt.hw(intervalAt(hw, firstAt / 60))
            out.lastInfo = "末班车 " + lastText + " · 还有 " + Fmt.remain(lastAt - nowSec)
            out.clockText = clockText
            return out
        }

        // 从首班车起按间隔生成班次
        var trains: [Double] = []
        var t = firstAt
        var guardCount = 0
        while t <= lastAt + 20 && guardCount < 600 {
            if t >= nowSec - 15 { trains.append(t) }
            let iv = max(20, (intervalAt(hw, t / 60) * 60).rounded())
            t += iv
            guardCount += 1
        }

        if trains.isEmpty {
            out.ok = true
            out.status = "closed"
            out.waitLabel = "今日已收车"
            out.waitBig = "明早 " + firstText
            out.subText = "末班 " + lastText + " 已发出"
            out.metaText = "首班 " + firstText + " · 末班 " + lastText
            out.lastInfo = "今日末班车已收车"
            return out
        }

        let next = trains[0]
        let waitSec = max(0, next - nowSec)
        let near = waitSec <= 30
        let ivNext = max(20, (intervalAt(hw, next / 60) * 60).rounded())
        var prog = 1 - waitSec / ivNext
        if prog < 0 { prog = 0 }
        if prog > 1 { prog = 1 }
        let trainLeft = Int((prog * 328).rounded())

        var subText = ""
        if trains.count >= 3 {
            subText = "后两班 " + Fmt.short(trains[1] - nowSec) + " / " + Fmt.short(trains[2] - nowSec)
        } else if trains.count == 2 {
            subText = "下一班之后 " + Fmt.short(trains[1] - nowSec) + "（末班）"
        } else {
            subText = "这是今日本站该方向的末班车"
        }

        var waitLabel = "下一班到站"
        var waitBig = Fmt.wait(waitSec)
        if waitSec <= 5 {
            waitLabel = "列车进站中"
            waitBig = "即将到站"
        }

        var parts: [String] = []
        let cnt = min(trains.count, 3)
        if cnt > 0 {
            for i in 0..<cnt { parts.append(Fmt.hm(trains[i])) }
        }
        let clockText = parts.isEmpty ? "" : "近三班 " + parts.joined(separator: " / ")

        out.ok = true
        out.status = "run"
        out.waitSec = waitSec
        out.near = near
        out.trainLeft = trainLeft
        out.waitLabel = waitLabel
        out.waitBig = waitBig
        out.subText = subText
        out.metaText = "首班 " + firstText + " · 末班 " + lastText + " · 间隔" + Fmt.hw(ivNowMin)
        out.lastInfo = (lastAt - nowSec > 0) ? ("距末班车 " + Fmt.remain(lastAt - nowSec)) : "末班车即将发出"
        out.clockText = clockText
        out.clockTimes = parts
        return out
    }

    // MARK: - 首末班总表 / 换乘分段到站

    static func lineUnit(_ routeId: String) -> Double {
        data.timetable.lines[routeId]?.unit ?? 2
    }

    static func lineHours(_ routeId: String) -> LineHours? {
        guard let tt = data.timetable.lines[routeId] else { return nil }
        var minV = 999.0
        var maxV = 0.0
        func scan(_ hw: [[Double]]?) {
            guard let hw = hw else { return }
            for row in hw where row.count >= 3 {
                if row[2] < minV { minV = row[2] }
                if row[2] > maxV { maxV = row[2] }
            }
        }
        scan(tt.d0.hw); scan(tt.d0.hwWk); scan(tt.d0.hwWe)
        scan(tt.d1.hw); scan(tt.d1.hwWk); scan(tt.d1.hwWe)
        if minV == 999 { return nil }
        let rMin = Int(minV.rounded())
        let rMax = Int(maxV.rounded())
        let hwText = rMin == rMax ? "约 \(rMin) 分" : "约 \(rMin)–\(rMax) 分"
        return LineHours(d0First: tt.d0.first, d0Last: tt.d0.last, d1First: tt.d1.first, d1Last: tt.d1.last, hwText: hwText, approx: tt.approx ?? false, ring: tt.ring ?? false)
    }

    /// 换乘方案某一段在起点站的到站信息
    static func legETA(_ routeId: String, from: String, to: String, now: Date) -> ArrInfo? {
        guard let r = data.routeById[routeId] else { return nil }
        var fi = -1
        var ti = -1
        for (k, st) in r.stations.enumerated() {
            if st.name == from { fi = k }
            if st.name == to { ti = k }
        }
        guard fi >= 0, ti >= 0, fi != ti else { return nil }
        var dir = ti > fi ? 0 : 1
        if r.ring == true {
            let n = r.stations.count
            let fwd = (ti - fi + n) % n
            let back = (fi - ti + n) % n
            dir = fwd <= back ? 0 : 1
        }
        return arrInfo(routeId, fi, dir, now)
    }

    // MARK: - 公交运营状态

    static func busStatus(_ d: BusDir, now: Date = Date()) -> BusStatus {
        if d.first.isEmpty || d.last.isEmpty {
            return BusStatus(text: "运营时间以现场公告为准", kind: "off")
        }
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let hh: Int = c.hour ?? 0
        let mm: Int = c.minute ?? 0
        let ss: Int = c.second ?? 0
        let cur: Double = Double(hh * 3600 + mm * 60 + ss)
        let first = parseHM(d.first)
        let last = parseHM(d.last)
        if cur < first {
            return BusStatus(text: "未到首班 · 首车 \(d.first) · 还有 " + Fmt.longApp(first - cur), kind: "warn")
        }
        if cur <= last {
            return BusStatus(text: "运营中 · 末班 \(d.last) · 还有 " + Fmt.longApp(last - cur), kind: "")
        }
        return BusStatus(text: "今日已收车 · 明早 \(d.first) 首班", kind: "off")
    }
}