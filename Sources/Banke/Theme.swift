import SwiftUI
import AppKit

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
    }
}

func dynamicColor(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
    })
}

func dyn(light: UInt32, dark: UInt32, alpha: CGFloat = 1, darkAlpha: CGFloat? = nil) -> Color {
    dynamicColor(light: NSColor(hex: light).withAlphaComponent(alpha),
                 dark: NSColor(hex: dark).withAlphaComponent(darkAlpha ?? alpha))
}

/// 苹果原生毛玻璃质感配色：颜色多为半透明，叠在 NSVisualEffectView 之上。
enum Theme {
    static let ink = dyn(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let secondary = dyn(light: 0x3C3C43, dark: 0xEBEBF5, alpha: 0.62, darkAlpha: 0.6)
    static let tertiary = dyn(light: 0x3C3C43, dark: 0xEBEBF5, alpha: 0.34, darkAlpha: 0.32)
    static let accent = Color(nsColor: .controlAccentColor)
    static let clay = dyn(light: 0xC2542F, dark: 0xFF8A5C)
    static let forest = dyn(light: 0x2E8B57, dark: 0x4CD07D)

    /// 分层卡片底色
    static let cardFill = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.46, darkAlpha: 0.08)
    static let cardFillHover = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.62, darkAlpha: 0.14)
    static let fieldFill = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.55, darkAlpha: 0.09)
    static let hairline = dyn(light: 0x000000, dark: 0xFFFFFF, alpha: 0.08, darkAlpha: 0.12)
    static let highlight = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.55, darkAlpha: 0.22)
    static let separator = dyn(light: 0x000000, dark: 0xFFFFFF, alpha: 0.07, darkAlpha: 0.10)
    static let segmentTrack = dyn(light: 0x000000, dark: 0xFFFFFF, alpha: 0.06, darkAlpha: 0.10)
    static let segmentThumb = dyn(light: 0xFFFFFF, dark: 0xFFFFFF, alpha: 0.85, darkAlpha: 0.20)

    static let panelRadius: CGFloat = 16
    static let cardRadius: CGFloat = 10
    static let buttonRadius: CGFloat = 8
}

/// 原生毛玻璃背景。
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var cornerRadius: CGFloat = 0

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.isEmphasized = true
        if cornerRadius > 0 {
            v.wantsLayer = true
            v.layer?.cornerRadius = cornerRadius
            v.layer?.cornerCurve = .continuous
            v.layer?.masksToBounds = true
        }
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.state = .active
    }
}

extension View {
    /// 半透明分层卡片 + 0.5–1px 柔和高光描边。
    func glassCard(radius: CGFloat = Theme.cardRadius, fill: Color = Theme.cardFill, stroke: Color = Theme.hairline) -> some View {
        self
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Theme.highlight, stroke], startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.75)
            )
    }
}

/// 毛玻璃风格按钮。
struct GlassButtonStyle: ButtonStyle {
    enum Kind { case normal, primary, quiet, tinted }
    var kind: Kind = .normal
    var radius: CGFloat = Theme.buttonRadius

    func makeBody(configuration: Configuration) -> some View {
        let fg: Color
        let bg: Color
        switch kind {
        case .normal:
            fg = Theme.ink; bg = Theme.cardFillHover
        case .primary:
            fg = .white; bg = Theme.accent
        case .quiet:
            fg = Theme.secondary; bg = .clear
        case .tinted:
            fg = Theme.accent; bg = Theme.accent.opacity(0.12)
        }
        return configuration.label
            .font(.system(size: 12, weight: kind == .primary ? .semibold : .regular))
            .foregroundColor(fg)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(bg))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(kind == .quiet ? Color.clear : (kind == .primary ? Color.white.opacity(0.28) : Theme.hairline), lineWidth: 0.75)
            )
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
