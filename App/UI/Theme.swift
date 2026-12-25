import SwiftUI
import Foundation

enum Theme {
    static let accent = Color(hex: "#5b8cff")
    static let green = Color(hex: "#12a36d")
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.42)
    static let eta = Color(hex: "#5ee0b5")
    static let amber = Color(hex: "#ffb648")
}

// MARK: - 背景：流动极光（Liquid 光斑）

struct AuroraBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animate = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    colors: [Color(hex: "#070b1a"), Color(hex: "#0a1024"), Color(hex: "#05060c")],
                    startPoint: .top,
                    endPoint: .bottom
                )
                blob(color: Color(hex: "#3d6bff"), size: 380, x: animate ? w * 0.12 : w * 0.02, y: animate ? h * 0.10 : h * 0.22)
                blob(color: Color(hex: "#00c2a8"), size: 330, x: animate ? w * 0.88 : w * 0.72, y: animate ? h * 0.34 : h * 0.44)
                blob(color: Color(hex: "#8a4dff"), size: 320, x: animate ? w * 0.20 : w * 0.52, y: animate ? h * 0.62 : h * 0.52)
                blob(color: Color(hex: "#ff9f43"), size: 250, x: animate ? w * 0.82 : w * 0.92, y: animate ? h * 0.80 : h * 0.72)
                blob(color: Color(hex: "#ff4d8d"), size: 240, x: animate ? w * 0.30 : w * 0.10, y: animate ? h * 0.94 : h * 0.86)
            }
            .frame(width: w, height: h)
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
    }

    private func blob(color: Color, size: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color.opacity(0.40))
            .frame(width: size, height: size)
            .blur(radius: 80)
            .position(x: x, y: y)
    }
}

// MARK: - 液态玻璃卡片

struct GlassCardModifier: ViewModifier {
    var corner: CGFloat = 26
    var tint: Color? = nil
    var radius: CGFloat = 16

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint = tint {
                        shape.fill(
                            LinearGradient(
                                colors: [tint.opacity(0.30), tint.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.12), Color.white.opacity(0.0), Color.white.opacity(0.04)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.45), Color.white.opacity(0.07), Color.white.opacity(0.20)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
            }
            .clipShape(shape)
            .shadow(color: Color.black.opacity(0.38), radius: radius, x: 0, y: radius * 0.5)
    }
}

extension View {
    func glassCard(corner: CGFloat = 26, tint: Color? = nil, radius: CGFloat = 16) -> some View {
        modifier(GlassCardModifier(corner: corner, tint: tint, radius: radius))
    }
}

// MARK: - 按钮按压弹簧

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.955 : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.spring(response: 0.32, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

// MARK: - 线路徽标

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
            .font(.system(size: fontSize, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: fg))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .fill(Color(hex: color))
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6)
            )
            .shadow(color: Color(hex: color).opacity(0.5), radius: size * 0.22, x: 0, y: size * 0.1)
    }
}

// MARK: - 胶囊标签

enum PillStyle {
    case normal, soon, off, ring, green
}

struct Pill: View {
    let text: String
    var style: PillStyle = .normal

    private var fg: Color {
        switch style {
        case .normal: return .white.opacity(0.9)
        case .soon: return Theme.amber
        case .off: return Color.white.opacity(0.55)
        case .ring: return Color(hex: "#59d8ff")
        case .green: return Color(hex: "#34d399")
        }
    }

    private var bg: Color {
        switch style {
        case .normal: return Color.white.opacity(0.14)
        case .soon: return Color(hex: "#ffb648").opacity(0.16)
        case .off: return Color.white.opacity(0.08)
        case .ring: return Color(hex: "#59d8ff").opacity(0.16)
        case .green: return Color(hex: "#34d399").opacity(0.16)
        }
    }

    private var stroke: Color {
        switch style {
        case .soon: return Color(hex: "#ffb648").opacity(0.45)
        case .ring: return Color(hex: "#59d8ff").opacity(0.45)
        case .green: return Color(hex: "#34d399").opacity(0.45)
        default: return Color.white.opacity(0.16)
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(fg)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(bg))
            .overlay(Capsule().strokeBorder(stroke, lineWidth: 0.6))
    }
}

struct MetaChip: View {
    let text: String
    var style: PillStyle = .normal

    private var fg: Color {
        switch style {
        case .soon: return Theme.amber
        default: return .white.opacity(0.85)
        }
    }

    private var bg: Color {
        switch style {
        case .soon: return Color(hex: "#ffb648").opacity(0.14)
        default: return Color.white.opacity(0.10)
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(fg)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(bg))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
    }
}

// MARK: - 玻璃分段控件（滑块用 matchedGeometryEffect 弹性滑动）

struct GlassSegmented: View {
    let items: [String]
    @Binding var index: Int
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, title in
                Button {
                    guard index != i else { return }
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) { index = i }
                } label: {
                    Text(title)
                        .font(.system(size: 13.5, weight: index == i ? .bold : .medium))
                        .foregroundStyle(index == i ? Color.white : Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if index == i {
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .fill(.ultraThinMaterial)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .fill(Color.white.opacity(0.17))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.42), lineWidth: 0.7)
                                    )
                                    .matchedGeometryEffect(id: "segThumb", in: ns)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.18)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
        )
    }
}

// MARK: - 呼吸状态点

struct LiveDot: View {
    var kind: String = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var color: Color {
        switch kind {
        case "warn": return Theme.amber
        case "off": return Color.white.opacity(0.32)
        case "night": return Color(hex: "#7aa2ff")
        default: return Color(hex: "#34d399")
        }
    }

    var body: some View {
        ZStack {
            if kind != "off" && !reduceMotion {
                Circle()
                    .fill(color.opacity(0.55))
                    .frame(width: 14, height: 14)
                    .scaleEffect(pulse ? 1.6 : 0.6)
                    .opacity(pulse ? 0.0 : 0.9)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
            }
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
        }
        .frame(width: 14, height: 14)
        .onAppear { pulse = true }
    }
}

// MARK: - 主按钮（流光扫过）

struct PrimaryButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -0.6

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 16.5, weight: .bold))
                Image(systemName: icon).font(.system(size: 14, weight: .heavy))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background {
                ZStack {
                    Capsule().fill(
                        LinearGradient(
                            colors: [Color(hex: "#4f7dff"), Color(hex: "#7a5bff"), Color(hex: "#b05bff")],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [Color.clear, Color.white.opacity(0.38), Color.clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * 0.42)
                        .offset(x: phase * geo.size.width * 1.8)
                    }
                    .clipShape(Capsule())
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.8
                )
            )
            .shadow(color: Color(hex: "#5b7dff").opacity(0.5), radius: 16, x: 0, y: 8)
        }
        .buttonStyle(PressableStyle())
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: false)) {
                phase = 1.3
            }
        }
    }
}

// MARK: - 页面标题

struct PageHeader: View {
    let kicker: String
    let title: String
    let sub: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(kicker)
                .font(.system(size: 11, weight: .heavy))
                .tracking(2.0)
                .foregroundStyle(Theme.accent.opacity(0.92))
            Text(title)
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
            Text(sub)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
    }
}

// MARK: - 玻璃导航条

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
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(.ultraThinMaterial))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.32), lineWidth: 0.7))
            }
            .buttonStyle(PressableStyle())
            HStack(spacing: 8) {
                badge
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            right
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    LinearGradient(colors: [Color.white.opacity(0.10), Color.clear], startPoint: .top, endPoint: .bottom)
                )
                .opacity(0.92)
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.6)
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
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(.ultraThinMaterial))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.4), radius: 14, x: 0, y: 6)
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
            VStack(spacing: 10) {
                Image(systemName: "tram.fill.tunnel").font(.system(size: 42, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                Text("页面不存在").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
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
    return "\(c.month ?? 0)月\(c.day ?? 0)日 · 星期\(wk[idx])"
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