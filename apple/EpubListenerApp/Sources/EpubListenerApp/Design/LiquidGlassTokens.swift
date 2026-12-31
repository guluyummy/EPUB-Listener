import SwiftUI

#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#elseif os(iOS)
import UIKit
typealias PlatformImage = UIImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: platformImage)
        #else
        self.init(uiImage: platformImage)
        #endif
    }
}

/// Adaptive Apple Books minimal monochrome dual-theme tokens:
/// - Light: bg #F2F2F7, card #FFFFFF, accent #1C1C1E (ink black), switch #34C759
/// - Dark:  bg #131314, card #1E1F20, accent #F5F5F7 (warm white), switch #30D158
enum LGToken {
    private static func dynamicColor(light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Color {
        #if os(iOS)
        return Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
        #else
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
        #endif
    }

    // MARK: - Core Surfaces
    /// Page canvas background (#F2F2F7 light / #131314 dark)
    static let background = dynamicColor(
        light: (242/255, 242/255, 247/255, 1.0),
        dark:  (19/255,  19/255,  20/255,  1.0)
    )

    /// Elevated card & grouped list surface (#FFFFFF light / #1E1F20 dark)
    static let card = dynamicColor(
        light: (1.0,    1.0,    1.0,    1.0),
        dark:  (30/255, 31/255, 32/255, 1.0)
    )

    /// Subtle secondary surface for pills & cover placeholders
    static let panel = dynamicColor(
        light: (229/255, 229/255, 234/255, 1.0),
        dark:  (44/255,  44/255,  46/255,  1.0)
    )

    // MARK: - Accent & Semantic (Apple Books Monochrome)
    /// Ink black (#1C1C1E) in light mode, warm white (#F5F5F7) in dark mode
    static let accent = dynamicColor(
        light: (28/255,  28/255,  30/255,  1.0),
        dark:  (245/255, 245/255, 247/255, 1.0)
    )

    static let accentSoft = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.08),
        dark:  (245/255, 245/255, 247/255, 0.11)
    )

    static let accentHighlight = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.07),
        dark:  (245/255, 245/255, 247/255, 0.11)
    )

    /// Foreground on accent-filled prominent buttons (#FFFFFF light / #131314 dark)
    static let onAccent = dynamicColor(
        light: (1.0,    1.0,    1.0,    1.0),
        dark:  (19/255, 19/255, 20/255, 1.0)
    )

    /// Native Apple soft green for toggles & ready indicator
    static let statusReady = dynamicColor(
        light: (52/255, 199/255, 89/255,  1.0),
        dark:  (48/255, 209/255, 88/255,  1.0)
    )

    static let statusWarning = dynamicColor(
        light: (255/255, 149/255, 0/255,   1.0),
        dark:  (255/255, 159/255, 10/255,  1.0)
    )

    static let statusError = dynamicColor(
        light: (255/255, 59/255,  48/255,  1.0),
        dark:  (255/255, 69/255,  58/255,  1.0)
    )

    // MARK: - Ink (#1C1C1E light / #F5F5F7 dark)
    static let inkPrimary = dynamicColor(
        light: (28/255,  28/255,  30/255,  1.0),
        dark:  (245/255, 245/255, 247/255, 1.0)
    )

    static let inkSecondary = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.60),
        dark:  (152/255, 152/255, 157/255, 1.0)
    )

    static let inkTertiary = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.42),
        dark:  (110/255, 110/255, 115/255, 1.0)
    )

    // MARK: - Borders & Dividers
    static let cardSubtleBorder = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.08),
        dark:  (255/255, 255/255, 255/255, 0.08)
    )

    static let hairlineDivider = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.08),
        dark:  (255/255, 255/255, 255/255, 0.08)
    )

    static let highContrastStroke = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.28),
        dark:  (255/255, 255/255, 255/255, 0.28)
    )

    static let statusPill = dynamicColor(
        light: (28/255,  28/255,  30/255,  0.06),
        dark:  (255/255, 255/255, 255/255, 0.09)
    )

    // MARK: - Radii (continuous)
    static let radiusXs: CGFloat = 8
    static let radiusSm: CGFloat = 10
    static let radiusMd: CGFloat = 12
    static let radiusLg: CGFloat = 14
    static let radiusXl: CGFloat = 16
    static let radius2Xl: CGFloat = 22

    // MARK: - Control Heights
    static let controlSm: CGFloat = 28
    static let controlMd: CGFloat = 36
    static let controlLg: CGFloat = 44

    // MARK: - Spacing
    static let space1: CGFloat = 4
    static let space2: CGFloat = 8
    static let space2_5: CGFloat = 10
    static let space3: CGFloat = 12
    static let space4: CGFloat = 16
    static let space5: CGFloat = 20
    static let space6: CGFloat = 24
    static let glassGroupSpacing: CGFloat = 10
}

/// Groups adjacent Liquid Glass controls on iOS 26+ / macOS 26+ using `GlassEffectContainer`.
struct LiquidGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = LGToken.glassGroupSpacing, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

struct LiquidGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    let shape: S
    let tint: Color
    let solidFallback: Color
    let interactive: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(shape.fill(solidFallback))
                .overlay(
                    shape.strokeBorder(
                        contrast == .increased ? LGToken.highContrastStroke : LGToken.cardSubtleBorder,
                        lineWidth: 0.5
                    )
                )
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, macOS 26.0, *) {
                content
                    .glassEffect(
                        .clear.tint(tint).interactive(interactive),
                        in: shape
                    )
                    .overlay {
                        if contrast == .increased {
                            shape.strokeBorder(LGToken.highContrastStroke, lineWidth: 0.5)
                        }
                    }
            } else {
                fallbackMaterial(content)
            }
            #else
            fallbackMaterial(content)
            #endif
        }
    }

    @ViewBuilder
    private func fallbackMaterial(_ content: Content) -> some View {
        content
            .background(
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(tint)
                }
            )
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? LGToken.highContrastStroke : LGToken.cardSubtleBorder,
                    lineWidth: 0.5
                )
            )
    }
}

extension View {
    func liquidGlassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color = LGToken.card.opacity(0.65),
        solidFallback: Color = LGToken.card,
        interactive: Bool = false
    ) -> some View {
        modifier(
            LiquidGlassSurfaceModifier(
                shape: shape,
                tint: tint,
                solidFallback: solidFallback,
                interactive: interactive
            )
        )
    }
}

private struct GlassPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let pressedScale: CGFloat
    let hoverScale: CGFloat
    let isHovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = reduceMotion ? 1.0 : (configuration.isPressed ? pressedScale : (isHovering ? hoverScale : 1.0))
        configuration.label
            .scaleEffect(scale)
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: configuration.isPressed ? 0.08 : 0.14), value: scale)
    }
}

struct PrimaryGlassButton: View {
    @State private var isHovering = false

    let title: String
    let systemImage: String?
    let compact: Bool
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, compact: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.compact = compact
        self.action = action
    }

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: compact ? LGToken.radiusSm : LGToken.radiusLg,
            style: .continuous
        )

        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: compact ? 12 : 14, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: compact ? 13 : 14, weight: .semibold))
            }
            .foregroundStyle(LGToken.onAccent)
            .padding(.horizontal, compact ? 14 : 18)
            .frame(height: compact ? LGToken.controlMd : LGToken.controlLg)
            .background(shape.fill(LGToken.accent))
            .shadow(color: LGToken.accent.opacity(isHovering ? 0.25 : 0.14), radius: 10, y: 3)
        }
        .buttonStyle(GlassPressButtonStyle(pressedScale: 0.985, hoverScale: 1.01, isHovering: isHovering))
        .onHover { isHovering = $0 }
    }
}

struct CircularGlassIconButton: View {
    @State private var isHovering = false

    let systemImage: String
    let accessibilityLabel: String
    let size: CGFloat
    let prominent: Bool
    let action: () -> Void

    init(
        systemImage: String,
        accessibilityLabel: String,
        size: CGFloat = LGToken.controlMd,
        prominent: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
        self.size = size
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size >= 36 ? 15 : 12, weight: .semibold))
                .foregroundStyle(prominent ? LGToken.onAccent : LGToken.inkPrimary)
                .frame(width: size, height: size)
                .background {
                    if prominent {
                        Circle().fill(LGToken.accent)
                    } else {
                        Circle().fill(LGToken.card.opacity(isHovering ? 0.98 : 0.80))
                    }
                }
                .liquidGlassSurface(
                    in: Circle(),
                    tint: prominent ? LGToken.accent.opacity(0.25) : LGToken.card.opacity(0.35),
                    solidFallback: prominent ? LGToken.accent : LGToken.card,
                    interactive: true
                )
        }
        .buttonStyle(GlassPressButtonStyle(pressedScale: 0.96, hoverScale: 1.04, isHovering: isHovering))
        .accessibilityLabel(accessibilityLabel)
        .onHover { isHovering = $0 }
    }
}

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(LGToken.hairlineDivider)
            .frame(height: 0.5)
            .padding(.horizontal, 12)
    }
}

/// Single-layer elevated card (`#FFFFFF` in Birch Paper, `#172420` in Midnight Pine) with clear contrast against page background.
struct PaperPanelCard<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast

    let cornerRadius: CGFloat
    @ViewBuilder let content: () -> Content

    init(cornerRadius: CGFloat = LGToken.radiusXl, @ViewBuilder content: @escaping () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .background(shape.fill(LGToken.card))
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? LGToken.highContrastStroke : LGToken.cardSubtleBorder,
                    lineWidth: 0.5
                )
            )
    }
}

/// Clean voice display names (no technical codes or parentheses).
enum VoiceLabel {
    static func displayName(_ id: String) -> String {
        switch id {
        case "zf_001": return "中文女声 01"
        case "zf_002": return "中文女声 02"
        case "zf_003": return "中文女声 03"
        case "zf_004": return "中文女声 04"
        case "zf_005": return "中文女声 05"
        case "zm_009": return "中文男声 09"
        case "zm_010": return "中文男声 10"
        case "zm_011": return "中文男声 11"
        case "af_maple": return "英文女声 Maple"
        case "af_sol": return "英文女声 Sol"
        case "news-female": return "播音女声"
        case "news-female-2": return "新闻女声"
        case "leijun-1": return "沉稳男声"
        default: return id
        }
    }
}
