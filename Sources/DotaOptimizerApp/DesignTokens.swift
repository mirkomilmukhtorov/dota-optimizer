import DotaOptimizerCore
import SwiftUI

/// Minimalist Monochrome Obsidian palette with native Apple dark-mode semantic indicators.
/// Keeps critically damped Apple-Craft spring physics across every interaction.
enum XMUMTokens {
    static let ground = Color(hex: 0x0B0C0F)
    static let surface = Color(hex: 0x14151A)
    static let surfaceAlt = Color(hex: 0x1A1C23)
    static let platter = Color(hex: 0x1B1D24)
    static let thumb = Color(hex: 0x2A2D37)
    static let hairline = Color.white.opacity(0.08)
    static let divider = Color.white.opacity(0.065)

    static let ink = Color(hex: 0xF5F5F7)
    static let muted = Color(hex: 0x8E929F)
    static let subtle = Color(hex: 0x696D7A)

    // Pure high-contrast white primary action (18.4:1 with obsidian ink)
    static let primaryBg = Color(hex: 0xF5F5F7)
    static let primaryBgActive = Color(hex: 0xDCDCE0)
    static let primaryInk = Color(hex: 0x0B0C0F)

    static let secondaryBg = Color(hex: 0x20222B)
    static let secondaryActive = Color(hex: 0x2B2E39)

    // Native Apple Dark Mode semantic tints
    static let successBg = Color(hex: 0x30D158, opacity: 0.13)
    static let successBorder = Color(hex: 0x30D158, opacity: 0.26)
    static let successFg = Color(hex: 0x30D158)

    static let warnBg = Color(hex: 0xFF9F0A, opacity: 0.13)
    static let warnBorder = Color(hex: 0xFF9F0A, opacity: 0.28)
    static let warnFg = Color(hex: 0xFF9F0A)

    static let dangerBg = Color(hex: 0xFF453A, opacity: 0.14)
    static let dangerBorder = Color(hex: 0xFF453A, opacity: 0.30)
    static let dangerFg = Color(hex: 0xFF6961)

    static let neutralBg = Color.white.opacity(0.065)
    static let neutralFg = Color(hex: 0xB4B8C5)
    static let switchOff = Color(hex: 0x323542)
    static let switchOn = Color(hex: 0x30D158)

    static let progressTrack = Color.white.opacity(0.10)

    // Critically damped Apple-Craft motion grammar
    static let press = Animation.spring(response: 0.18, dampingFraction: 1.0)
    static let release = Animation.spring(response: 0.30, dampingFraction: 1.0)
    static let standard = Animation.spring(response: 0.30, dampingFraction: 1.0)
    static let fade = Animation.easeOut(duration: 0.18)

    static func pillColors(for tone: PillTone) -> (bg: Color, fg: Color, border: Color, bar: Color) {
        switch tone {
        case .success:
            return (successBg, successFg, successBorder, successFg)
        case .warn:
            return (warnBg, warnFg, warnBorder, warnFg)
        case .danger:
            return (dangerBg, dangerFg, dangerBorder, dangerFg)
        case .neutral:
            return (neutralBg, neutralFg, hairline, Color(hex: 0x8E929F))
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}
