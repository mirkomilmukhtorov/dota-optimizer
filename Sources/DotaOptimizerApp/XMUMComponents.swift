import DotaOptimizerCore
import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case launch = "Launch"
    case apps = "Apps"
    case system = "Settings"

    var id: String { rawValue }
}

// MARK: - Custom Forged Crimson Dota 2 Emblem

struct DotaEmblemShape: Shape {
    private static let facets: [[(CGFloat, CGFloat)]] = [
        // Diagonal river slash
        [
            (0.11, 0.21),
            (0.19, 0.10),
            (0.31, 0.13),
            (0.60, 0.41),
            (0.90, 0.67),
            (0.87, 0.87),
            (0.69, 0.90),
            (0.41, 0.61),
            (0.12, 0.34)
        ],
        // Top-right Dire bastion
        [
            (0.65, 0.11),
            (0.89, 0.11),
            (0.89, 0.36),
            (0.76, 0.34),
            (0.63, 0.21)
        ],
        // Bottom-left Radiant bastion
        [
            (0.11, 0.64),
            (0.24, 0.67),
            (0.36, 0.79),
            (0.34, 0.89),
            (0.11, 0.89)
        ]
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for facet in Self.facets {
            guard let first = facet.first else { continue }
            path.move(to: CGPoint(x: rect.minX + first.0 * rect.width, y: rect.minY + first.1 * rect.height))
            for pt in facet.dropFirst() {
                path.addLine(to: CGPoint(x: rect.minX + pt.0 * rect.width, y: rect.minY + pt.1 * rect.height))
            }
            path.closeSubpath()
        }
        return path
    }
}

struct BrandAppIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x22232C), Color(hex: 0x101116)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            RadialGradient(
                colors: [Color(hex: 0xE62E22, opacity: 0.28), .clear],
                center: .center,
                startRadius: 1,
                endRadius: 17
            )
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            DotaEmblemShape()
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0xFF5640), Color(hex: 0xDF261D), Color(hex: 0xA81410)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color(hex: 0xFF3B30, opacity: 0.42), radius: 3, x: 0, y: 1)
                .frame(width: 18, height: 18)
        }
        .frame(width: 32, height: 32)
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
    }
}

// MARK: - Minimal Thermal Pill (Dot + 1 Word)

struct ThermalStatusChip: View {
    let severity: ThermalSeverity
    let isPulsing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulseOn = false

    var body: some View {
        let colors = XMUMTokens.pillColors(for: severity.tone)
        HStack(spacing: 6) {
            Circle()
                .fill(colors.fg)
                .frame(width: 6, height: 6)
                .opacity(isPulsing && !reduceMotion ? (pulseOn ? 1.0 : 0.35) : 1.0)
                .animation(
                    isPulsing && !reduceMotion
                        ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true)
                        : .default,
                    value: pulseOn
                )

            Text(severity.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(XMUMTokens.ink)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(XMUMTokens.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(XMUMTokens.hairline, lineWidth: 1))
        .onAppear { pulseOn = true }
    }
}

// MARK: - 3-Tab Sliding Segmented Control

struct MinimalSegmentedControl: View {
    @Binding var selection: MainTab
    @Namespace private var thumbNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases) { tab in
                let isSelected = selection == tab
                Button {
                    withAnimation(reduceMotion ? XMUMTokens.fade : XMUMTokens.standard) {
                        selection = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.footnote.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? XMUMTokens.ink : XMUMTokens.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(XMUMTokens.thumb)
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                                    .shadow(color: Color.black.opacity(0.25), radius: 3, x: 0, y: 1)
                                    .matchedGeometryEffect(id: "mainSegThumb", in: thumbNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(XMUMTokens.platter, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.05), lineWidth: 1))
    }
}

// MARK: - Inline FPS Cap Selector (60 · 75 · 100 · 144 FPS)

struct ProfilePillPicker: View {
    let selected: ThermalProfile
    let onSelect: (ThermalProfile) -> Void
    @Namespace private var pillNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ThermalProfile.allCases) { profile in
                let active = profile == selected
                Button {
                    withAnimation(reduceMotion ? XMUMTokens.fade : XMUMTokens.standard) {
                        onSelect(profile)
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text(profile.badgeText)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(active ? XMUMTokens.ink : XMUMTokens.muted)
                        Text(profile.title)
                            .font(.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(active ? XMUMTokens.muted : XMUMTokens.subtle)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(XMUMTokens.thumb)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
                                )
                                .matchedGeometryEffect(id: "fpsPillThumb", in: pillNamespace)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(XMUMTokens.platter, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
        )
    }
}

// MARK: - Animated Checkmark Stroke

struct AnimatedCheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.20, y: rect.minY + rect.height * 0.52))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY + rect.height * 0.74))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.80, y: rect.minY + rect.height * 0.28))
        return path
    }
}

struct CompactActiveRibbon: View {
    let text: String
    let tone: PillTone

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draw: CGFloat = 0

    var body: some View {
        let colors = XMUMTokens.pillColors(for: tone)
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(colors.bg)
                    .frame(width: 22, height: 22)
                if tone == .danger {
                    Image(systemName: "exclamationmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(colors.fg)
                } else {
                    AnimatedCheckmarkShape()
                        .trim(from: 0, to: reduceMotion ? 1 : draw)
                        .stroke(colors.fg, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        .frame(width: 11, height: 11)
                }
            }

            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(colors.fg)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(colors.bg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(colors.border, lineWidth: 1)
        )
        .onAppear {
            if reduceMotion {
                draw = 1
            } else {
                draw = 0
                withAnimation(.easeOut(duration: 0.34).delay(0.05)) {
                    draw = 1
                }
            }
        }
    }
}

// MARK: - Subtle Status Pill

struct StatusPill: View {
    let text: String
    let tone: PillTone

    var body: some View {
        let colors = XMUMTokens.pillColors(for: tone)
        Text(text)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(colors.fg)
            .padding(.horizontal, 9)
            .frame(height: 23)
            .background(colors.bg, in: Capsule())
    }
}

// MARK: - Sleek Indeterminate Progress Sweep

struct ProgressSweepBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animate = false

    var body: some View {
        GeometryReader { geo in
            let barW = geo.size.width * 0.38
            ZStack(alignment: .leading) {
                Capsule().fill(XMUMTokens.progressTrack)
                if reduceMotion {
                    Capsule().fill(XMUMTokens.ink.opacity(0.6))
                } else {
                    Capsule()
                        .fill(XMUMTokens.ink)
                        .frame(width: barW)
                        .offset(x: animate ? geo.size.width : -barW)
                        .animation(
                            .easeInOut(duration: 1.2).repeatForever(autoreverses: false),
                            value: animate
                        )
                }
            }
        }
        .frame(width: 210, height: 4)
        .clipShape(Capsule())
        .onAppear { animate = true }
    }
}

// MARK: - Minimal Single-Line Metric Bar

struct MetricBarRow: View {
    let title: String
    let valueText: String
    let fraction: Double
    let tone: PillTone

    var body: some View {
        let colors = XMUMTokens.pillColors(for: tone)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(XMUMTokens.ink)
                Spacer()
                Text(valueText)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(colors.fg)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(XMUMTokens.platter)
                    Capsule()
                        .fill(colors.bar)
                        .frame(width: max(5, geo.size.width * min(1, max(0, fraction))))
                        .animation(XMUMTokens.standard, value: fraction)
                }
            }
            .frame(height: 4)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Compact iOS Toggle Switch

struct MinimalToggleSwitch: View {
    let label: String
    @Binding var isOn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPressing = false

    var body: some View {
        Button {
            withAnimation(reduceMotion ? XMUMTokens.fade : XMUMTokens.standard) {
                isOn.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? XMUMTokens.switchOn : XMUMTokens.switchOff)
                        .frame(width: 34, height: 20)

                    Capsule()
                        .fill(Color.white)
                        .frame(width: isPressing && !reduceMotion ? 17 : 14, height: 14)
                        .shadow(color: Color.black.opacity(0.28), radius: 1.5, x: 0, y: 1)
                        .padding(3)
                }
                .animation(reduceMotion ? XMUMTokens.fade : XMUMTokens.standard, value: isOn)
                .animation(reduceMotion ? nil : XMUMTokens.press, value: isPressing)

                if !label.isEmpty {
                    Text(label)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(XMUMTokens.muted)
                        .lineLimit(1)
                }
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onLongPressGesture(minimumDuration: 0, maximumDistance: 20, pressing: { pressing in
            isPressing = pressing
        }, perform: {})
    }
}

// MARK: - Tactile Pill Buttons (Crisp White Primary + Matte Graphite Secondary)

struct MinimalPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font((compact ? Font.caption : Font.subheadline).weight(.semibold))
            .foregroundStyle(XMUMTokens.primaryInk)
            .padding(.horizontal, compact ? 13 : 18)
            .frame(maxWidth: compact ? nil : .infinity)
            .frame(height: compact ? 30 : 38)
            .background(
                configuration.isPressed ? XMUMTokens.primaryBgActive : XMUMTokens.primaryBg,
                in: Capsule()
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed && isEnabled && !reduceMotion ? 0.965 : 1.0)
            .animation(
                reduceMotion ? XMUMTokens.fade : (configuration.isPressed ? XMUMTokens.press : XMUMTokens.release),
                value: configuration.isPressed
            )
    }
}

struct MinimalSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var destructive: Bool = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let bg = destructive && configuration.isPressed
            ? XMUMTokens.dangerBg
            : (configuration.isPressed ? XMUMTokens.secondaryActive : XMUMTokens.secondaryBg)
        let fg = destructive ? XMUMTokens.dangerFg : XMUMTokens.ink

        configuration.label
            .font((compact ? Font.caption : Font.subheadline).weight(.semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, compact ? 11 : 14)
            .frame(height: compact ? 28 : 38)
            .background(bg, in: Capsule())
            .overlay(Capsule().strokeBorder(XMUMTokens.hairline, lineWidth: 1))
            .opacity(isEnabled ? 1.0 : 0.42)
            .scaleEffect(configuration.isPressed && isEnabled && !reduceMotion ? 0.965 : 1.0)
            .animation(
                reduceMotion ? XMUMTokens.fade : (configuration.isPressed ? XMUMTokens.press : XMUMTokens.release),
                value: configuration.isPressed
            )
    }
}

// MARK: - Hairline Divider & Settings Selectors

struct MinimalDivider: View {
    var body: some View {
        Rectangle()
            .fill(XMUMTokens.divider)
            .frame(height: 1)
    }
}

struct SettingsSectionHeader: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
                .font(.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(XMUMTokens.subtle)
            Spacer()
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

/// Reusable Obsidian segmented pill selector with sliding `matchedGeometryEffect` thumb.
struct MinimalOptionSelector<Option: Hashable & Identifiable>: View {
    let options: [Option]
    let selected: Option
    let label: (Option) -> String
    let onSelect: (Option) -> Void

    @Namespace private var thumbNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let selAnim = reduceMotion ? XMUMTokens.fade : XMUMTokens.standard
        HStack(spacing: 2) {
            ForEach(options) { option in
                let active = option == selected
                Button {
                    withAnimation(selAnim) {
                        onSelect(option)
                    }
                } label: {
                    Text(label(option))
                        .font(.caption.weight(active ? .semibold : .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(active ? XMUMTokens.ink : XMUMTokens.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(XMUMTokens.thumb)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
                                    )
                                    .matchedGeometryEffect(id: "optThumb", in: thumbNamespace)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(XMUMTokens.platter, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
        )
    }
}
