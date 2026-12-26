import SwiftUI
import Foundation

// MARK: - 设计规范（iOS 原生简约风：纯黑背景 + 系统分组卡片 + 系统蓝强调色）

enum Theme {
    static let accent = Color(hex: "#0A84FF")
    static let green = Color(hex: "#30D158")
    static let textSecondary = Color(hex: "#98989F")
    static let textTertiary = Color(hex: "#636366")
    static let eta = Color(hex: "#30D158")
    static let amber = Color(hex: "#FF9F0A")
    static let bg = Color(hex: "#000000")
    static let card = Color(hex: "#1C1C1E")
    static let card2 = Color(hex: "#2C2C2E")
    static let fill = Color(hex: "#3A3A3C")
}

// MARK: - 背景：系统深色底

struct AuroraBackground: View {
    var body: some View {
        Theme.bg.ignoresSafeArea()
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

// MARK: - 广州地铁官方吊牌式线路牌（线路色底 + 白色大数字 + 号线 / Line N）
/// 参考官方车站吊牌：圆角矩形线路色牌，左侧大号数字，右侧双行「号线 / Line N」；
/// 通过顶部内阴影 + 底部微高光做出「下沉式」金属吊牌质感。公交仍使用 LineBadge。

struct MetroSignBadge: View {
    let badge: String
    let name: String
    let color: String
    /// 牌面高度；宽度按官方吊牌比例自动换算（约 1.9 倍高度）
    var height: CGFloat = 46

    private var isNumeric: Bool {
        !badge.isEmpty && badge.allSatisfy { $0.isNumber }
    }

    private var width: CGFloat {
        height * (badge.count >= 3 ? 2.08 : 1.92)
    }

    private var corner: CGFloat {
        height * 0.17
    }

    private var numberFont: CGFloat {
        if isNumeric {
            if badge.count >= 3 { return height * 0.38 }
            return badge.count == 2 ? height * 0.47 : height * 0.63
        }
        return badge.count >= 3 ? height * 0.28 : height * 0.37
    }

    var body: some View {
        HStack(alignment: .center, spacing: height * 0.075) {
            Text(badge)
                .font(.system(size: numberFont, weight: .heavy, design: .default))
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .frame(minWidth: height * 0.30)
            VStack(alignment: .leading, spacing: height * 0.005) {
                if isNumeric {
                    Text("号线")
                        .font(.system(size: height * 0.245, weight: .bold))
                    Text("Line \(badge)")
                        .font(.system(size: height * 0.185, weight: .semibold))
                        .opacity(0.94)
                } else {
                    Text(name)
                        .font(.system(size: height * 0.225, weight: .bold))
                    Text("Line \(badge)")
                        .font(.system(size: height * 0.16, weight: .semibold))
                        .opacity(0.92)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.white)
        .padding(.leading, height * 0.18)
        .padding(.trailing, height * 0.14)
        .frame(width: width, height: height)
        .background {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color(hex: color))
                .overlay {
                    // 下沉式牌面：顶部内阴影压暗、底部略提亮
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(0.24), location: 0.0),
                                    .init(color: Color.black.opacity(0.06), location: 0.42),
                                    .init(color: Color.clear, location: 0.72),
                                    .init(color: Color.white.opacity(0.12), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .overlay {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.black.opacity(0.28), Color.white.opacity(0.22)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                }
        }
        .shadow(color: Color.black.opacity(0.28), radius: 2, y: 1)
        .accessibilityLabel(isNumeric ? "\(badge)号线 Line \(badge)" : name)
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
        case .ring: return Color(hex: "#64D2FF")
        case .green: return Theme.green
        }
    }

    private var bg: Color {
        switch style {
        case .normal: return Theme.card2
        case .soon: return Theme.amber.opacity(0.16)
        case .off: return Theme.card2
        case .ring: return Color(hex: "#64D2FF").opacity(0.16)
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
        case "night": return Color(hex: "#64D2FF")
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
                .foregroundStyle(.white)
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
                .foregroundStyle(.white)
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
                .foregroundStyle(.white)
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
                Text("页面不存在").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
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