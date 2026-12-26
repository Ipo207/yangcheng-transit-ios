import SwiftUI
import Foundation
import UIKit

// MARK: - 设计规范（Apple HIG：自动适配浅色 / 深色模式，系统分组卡片 + 系统蓝强调色）

enum Theme {
    static let accent = dynamic(light: "#007AFF", dark: "#0A84FF")
    static let green = dynamic(light: "#1B9A48", dark: "#30D158")
    static let eta = dynamic(light: "#1B9A48", dark: "#30D158")
    static let amber = dynamic(light: "#C77400", dark: "#FF9F0A")
    static let red = dynamic(light: "#D92D20", dark: "#FF6B6B")
    static let cyan = dynamic(light: "#0077CC", dark: "#64D2FF")
    static let textPrimary = dynamic(light: "#000000", dark: "#FFFFFF")
    static let textSecondary = dynamic(light: "#6B6B70", dark: "#98989F")
    static let textTertiary = dynamic(light: "#8E8E93", dark: "#636366")
    static let bg = dynamic(light: "#F2F2F7", dark: "#000000")
    static let card = dynamic(light: "#FFFFFF", dark: "#1C1C1E")
    static let card2 = dynamic(light: "#EFEFF4", dark: "#2C2C2E")
    static let fill = dynamic(light: "#E5E5EA", dark: "#3A3A3C")

    /// 卡片内细分割线：浅色为黑色 8%，深色为白色 10%
    static let separator = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor.black.withAlphaComponent(0.08)
    })

    /// 卡片内极浅填充（标签、按钮底）
    static let softFill = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.06)
            : UIColor.black.withAlphaComponent(0.055)
    })

    /// 胶囊 / 筛选条填充
    static let chipFill = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor.black.withAlphaComponent(0.07)
    })

    private static func uiColor(_ hex: String) -> UIColor {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        return UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    static func dynamic(light: String, dark: String) -> Color {
        Color(UIColor { trait in
            Theme.uiColor(trait.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

// MARK: - 背景：系统浅色 / 深色底 + 顶部柔和光晕

struct AuroraBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(
                colors: [Color(hex: "#4F7DFF").opacity(scheme == .dark ? 0.16 : 0.13), .clear],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 430
            )
            RadialGradient(
                colors: [Color(hex: "#30D158").opacity(scheme == .dark ? 0.05 : 0.08), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 360
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - 卡片表面：iOS 26+ 使用苹果官方 Liquid Glass（glassEffect），低版本回退系统分组卡片

struct GlassCardModifier: ViewModifier {
    var corner: CGFloat = 16
    var tint: Color? = nil
    var radius: CGFloat = 16

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(max(corner, 12), 22), style: .continuous)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(shape.fill(Theme.card)).clipShape(shape)
        }
        #else
        content.background(shape.fill(Theme.card)).clipShape(shape)
        #endif
    }
}

extension View {
    func glassCard(corner: CGFloat = 16, tint: Color? = nil, radius: CGFloat = 16) -> some View {
        modifier(GlassCardModifier(corner: corner, tint: tint, radius: radius))
    }

    /// 胶囊形液态玻璃（iOS 26+ 原生 glassEffect，低版本卡片色胶囊）
    @ViewBuilder
    func liquidGlassCapsule(interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                self.glassEffect(.regular, in: Capsule())
            }
        } else {
            self.background(Capsule().fill(Theme.card2))
        }
        #else
        self.background(Capsule().fill(Theme.card2))
        #endif
    }

    /// 圆形液态玻璃按钮（返回键等）
    @ViewBuilder
    func liquidGlassCircle(interactive: Bool = true) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: Circle())
            } else {
                self.glassEffect(.regular, in: Circle())
            }
        } else {
            self.background(Circle().fill(Theme.card2))
        }
        #else
        self.background(Circle().fill(Theme.card2))
        #endif
    }
}

// MARK: - 按钮按压反馈

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - 线路徽标（纯色圆角方块）

struct LineBadge: View {
    let text: String
    let color: String
    let fg: String
    var size: CGFloat = 34

    private var fontSize: CGFloat {
        let count = text.count
        let ratio: CGFloat = count >= 3 ? 0.34 : (count == 2 ? 0.44 : 0.54)
        return size * ratio
    }

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(Color(hex: fg))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(Color(hex: color))
            )
    }
}

// MARK: - 广州地铁官方「下沉式」线路吊牌
/// 按官方站牌 / 线网图 1:1 重绘：160×80、圆角 10 的纯色线路牌（无渐变、无描边、无投影），
/// 左侧 Arial 大数字下沉，右侧「号线 / Line N」；牌面以 4x 资产内置，避免 iOS 字体度量造成偏差。
/// 广佛线 / APM 线使用官方专用排版；公交仍使用 LineBadge。

struct MetroSignBadge: View {
    let badge: String
    let name: String
    let color: String
    /// 牌面高度；官方比例 2:1，宽度 = 2 × 高度
    var height: CGFloat = 46

    private var isNumeric: Bool {
        !badge.isEmpty && badge.allSatisfy { $0.isNumber }
    }

    private var assetKey: String? {
        let key = badge.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if key == "GF" || key == "APM" { return key }
        if !key.isEmpty && key.allSatisfy({ $0.isNumber }) { return key }
        return nil
    }

    /// 牌面 PNG 以 Base64 打包在 metro_badges.json 中，运行时一次解码并缓存，
/// 避免 Xcode 26.3 的 actool / copypng 在处理新 PNG 资源时崩溃。
    private static let badgeImages: [String: UIImage] = {
        guard let url = Bundle.main.url(forResource: "metro_badges", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        var result: [String: UIImage] = [:]
        for (key, base64) in payload {
            if let raw = Data(base64Encoded: base64), let image = UIImage(data: raw) {
                result[key] = image
            }
        }
        return result
    }()

    private var badgeImage: UIImage? {
        guard let key = assetKey else { return nil }
        return Self.badgeImages[key]
    }

    var body: some View {
        Group {
            if let badgeImage {
                Image(uiImage: badgeImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: height * 2, height: height)
            } else {
                fallback
            }
        }
        .accessibilityLabel(isNumeric ? "\(badge)号线 Line \(badge)" : name)
    }

    private var fallbackNumberSize: CGFloat {
        if !isNumeric { return height * 0.34 }
        if badge.count >= 2 { return height * 0.60 }
        return height * 0.72
    }

    /// 后续新增线路（无内置牌面）时的兜底：同样保持 2:1 比例与纯色牌面
    private var fallback: some View {
        ZStack {
            RoundedRectangle(cornerRadius: height * 0.125, style: .circular)
                .fill(Color(hex: color))
            HStack(spacing: height * 0.05) {
                Text(isNumeric ? badge : name)
                    .font(.system(size: fallbackNumberSize, weight: .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if isNumeric {
                    VStack(spacing: 0) {
                        Text("号线")
                            .font(.system(size: height * 0.35, weight: .medium))
                        Text("Line \(badge)")
                            .font(.custom("Arial", fixedSize: height * 0.24))
                    }
                }
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, height * 0.10)
        }
        .frame(width: height * 2, height: height)
    }
}

// MARK: - 广州地铁「药丸」标识（线路号｜车站编号，如 6|22 为长湴）
/// 广州地铁官方站牌样式：白底胶囊 + 线路色粗描边 + 深色文字 + 线路色竖线分隔线路号与官方车站编号

struct StationCodePill: View {
    let lineBadge: String
    let color: String
    let fg: String
    /// 官方车站编号（如 "22"、"08"、"01-4"）；为空时只显示线路号（线路筛选胶囊）
    var code: String = ""
    var height: CGFloat = 26

    private var tint: Color { Color(hex: color) }
    private var ink: Color { Color(hex: "#1A1A1A") }

    private var lineFont: CGFloat {
        let c = lineBadge.count
        let r: CGFloat = c >= 3 ? 0.38 : (c == 2 ? 0.44 : 0.52)
        return height * r
    }

    /// 普通两位编号用大号数字；"01-4" 这类带后缀的编号适当缩小，保证药丸不臃肿
    private var codeFont: CGFloat {
        code.count >= 4 ? height * 0.37 : height * 0.48
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(lineBadge)
                .font(.system(size: lineFont, weight: .heavy, design: .default))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.leading, height * (code.isEmpty ? 0.32 : 0.26))
                .padding(.trailing, height * (code.isEmpty ? 0.32 : 0.12))
            if !code.isEmpty {
                Rectangle()
                    .fill(tint)
                    .frame(width: max(1.5, height * 0.075), height: height * 0.62)
                Text(code)
                    .font(.system(size: codeFont, weight: .heavy, design: .default))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.leading, height * 0.16)
                    .padding(.trailing, height * (code.count >= 4 ? 0.22 : 0.28))
            }
        }
        .foregroundStyle(ink)
        .frame(height: height)
        .fixedSize(horizontal: true, vertical: false)
        .background(Capsule().fill(Color.white))
        .overlay(Capsule().strokeBorder(tint, lineWidth: max(1.8, height * 0.095)))
    }
}

// MARK: - 标签

enum PillStyle {
    case normal, soon, off, ring, green
}

struct Pill: View {
    let text: String
    var style: PillStyle = .normal

    private var fg: Color {
        switch style {
        case .normal: return Theme.textSecondary
        case .soon: return Theme.amber
        case .off: return Theme.textTertiary
        case .ring: return Theme.cyan
        case .green: return Theme.green
        }
    }

    private var bg: Color {
        switch style {
        case .normal: return Theme.card2
        case .soon: return Theme.amber.opacity(0.16)
        case .off: return Theme.card2
        case .ring: return Theme.cyan.opacity(0.16)
        case .green: return Theme.green.opacity(0.16)
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(fg)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(bg))
    }
}

struct MetaChip: View {
    let text: String
    var style: PillStyle = .normal

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(style == .soon ? Theme.amber : Theme.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Capsule().fill(Theme.card2))
    }
}

// MARK: - 系统分段控件（使用原生 UISegmentedControl，iOS 26 自动呈现液态玻璃）

struct GlassSegmented: View {
    let items: [String]
    @Binding var index: Int

    var body: some View {
        Picker("", selection: Binding(
            get: { index },
            set: { v in
                if index != v {
                    withAnimation(.easeOut(duration: 0.2)) { index = v }
                }
            }
        )) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, title in
                Text(title).tag(i)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .sensoryFeedback(.selection, trigger: index)
    }
}

// MARK: - 状态圆点（静态）

struct LiveDot: View {
    var kind: String = ""

    private var color: Color {
        switch kind {
        case "warn": return Theme.amber
        case "off": return Theme.textTertiary
        case "night": return Theme.cyan
        default: return Theme.green
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
    }
}

// MARK: - 主按钮（iOS 26+ 原生 glassProminent 玻璃按钮；低版本系统蓝实心）

struct PrimaryButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    private var label: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 16, weight: .semibold))
            Image(systemName: icon).font(.system(size: 14, weight: .semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Button(action: action) { label }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
        } else {
            fallbackButton
        }
        #else
        fallbackButton
        #endif
    }

    private var fallbackButton: some View {
        Button(action: action) {
            label
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accent)
                )
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: - 页面大标题

struct PageHeader: View {
    let kicker: String
    let title: String
    let sub: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            if !sub.isEmpty {
                Text(sub)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

// MARK: - 导航条（返回 + 标题）

struct GlassNavBar<Badge: View, Right: View>: View {
    let title: String
    let badge: Badge
    let right: Right
    let onBack: () -> Void

    init(title: String, @ViewBuilder badge: () -> Badge, @ViewBuilder right: () -> Right, onBack: @escaping () -> Void) {
        self.title = title
        self.badge = badge()
        self.right = right()
        self.onBack = onBack
    }

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
                    .liquidGlassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            badge
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            right
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.bg.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.card2).frame(height: 0.5)
        }
    }
}

extension GlassNavBar where Badge == EmptyView, Right == EmptyView {
    init(title: String, onBack: @escaping () -> Void) {
        self.init(title: title, badge: { EmptyView() }, right: { EmptyView() }, onBack: onBack)
    }
}

extension GlassNavBar where Right == EmptyView {
    init(title: String, @ViewBuilder badge: @escaping () -> Badge, onBack: @escaping () -> Void) {
        self.init(title: title, badge: badge, right: { EmptyView() }, onBack: onBack)
    }
}

// MARK: - 轻提示

struct ToastView: View {
    @Binding var text: String?

    var body: some View {
        if let t = text {
            Text(t)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(Theme.card2))
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: t) {
                    try? await Task.sleep(nanoseconds: 1_900_000_000)
                    if text == t {
                        withAnimation(.easeOut(duration: 0.25)) { text = nil }
                    }
                }
        }
    }
}

struct NotFoundView: View {
    var body: some View {
        ZStack {
            AuroraBackground()
            VStack(spacing: 8) {
                Image(systemName: "tram").font(.system(size: 36)).foregroundStyle(Theme.textTertiary)
                Text("页面不存在").font(.system(size: 19, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                Text("这条线路或页面可能已经调整").font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

// MARK: - 日期 / 时段文案

struct DaypartInfo {
    let text: String
    let cls: String
}

func daypartInfo(_ d: Date) -> DaypartInfo {
    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
    let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
    if m < 6 * 60 { return DaypartInfo(text: "凌晨 · 首班车前", cls: "night") }
    if m >= 23 * 60 { return DaypartInfo(text: "深夜 · 末班车时段", cls: "warn") }
    return DaypartInfo(text: "运营时段", cls: "")
}

func dayLabel(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.month, .day, .weekday], from: d)
    let wk = ["日", "一", "二", "三", "四", "五", "六"]
    let idx = max(0, min(6, (c.weekday ?? 1) - 1))
    return "\(c.month ?? 0)月\(c.day ?? 0)日 星期\(wk[idx])"
}

func shortStop(_ name: String) -> String {
    var s = name
    if let r = s.range(of: "（") ?? s.range(of: "(") {
        s = String(s[..<r.lowerBound])
    }
    if s.count > 7 {
        return String(s.prefix(6)) + "…"
    }
    return s
}