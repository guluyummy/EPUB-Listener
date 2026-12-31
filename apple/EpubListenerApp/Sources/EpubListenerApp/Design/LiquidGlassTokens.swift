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

/// Adaptive dual-theme tokens:
/// - Light (Birch Paper):   bg #FAF8F2, card #FFFFFF, accent #7A5D0F, text #23211B
/// - Dark  (Midnight Pine): bg #0E1714, card #172420, accent #5FC79A, text #E3EEE8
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
    /// Page canvas background (#FAF8F2 light / #0E1714 dark)
    static let background = dynamicColor(
        light: (250/255, 248/255, 242/255, 1.0),
        dark:  (14/255,  23/255,  20/255,  1.0)
    )

    /// Elevated card & grouped list surface (#FFFFFF light / #172420 dark)
    static let card = dynamicColor(
        light: (1.0,    1.0,    1.0,    1.0),
        dark:  (23/255, 36/255, 32/255, 1.0)
    )

    /// Subtle secondary surface for pills & cover placeholders
    static let panel = dynamicColor(
        light: (239/255, 234/255, 220/255, 1.0),
        dark:  (28/255,  44/255,  39/255,  1.0)
    )

    // MARK: - Accent & Semantic
    /// Brand accent (#7A5D0F light / #5FC79A dark)
    static let accent = dynamicColor(
        light: (122/255, 93/255,  15/255,  1.0),
        dark:  (95/255,  199/255, 154/255, 1.0)
    )

    static let accentSoft = dynamicColor(
        light: (122/255, 93/255,  15/255,  0.10),
        dark:  (95/255,  199/255, 154/255, 0.14)
    )

    static let accentHighlight = dynamicColor(
        light: (122/255, 93/255,  15/255,  0.14),
        dark:  (95/255,  199/255, 154/255, 0.18)
    )

    static let onAccent = dynamicColor(
        light: (250/255, 248/255, 242/255, 1.0),
        dark:  (14/255,  23/255,  20/255,  1.0)
    )

    static let statusReady = dynamicColor(
        light: (46/255, 125/255, 79/255,  1.0),
        dark:  (95/255, 199/255, 154/255, 1.0)
    )

    static let statusWarning = dynamicColor(
        light: (180/255, 112/255, 20/255, 1.0),
        dark:  (245/255, 190/255, 82/255, 1.0)
    )

    static let statusError = dynamicColor(
        light: (184/255, 58/255,  52/255,  1.0),
        dark:  (242/255, 139/255, 130/255, 1.0)
    )

    // MARK: - Ink (#23211B light / #E3EEE8 dark)
    static let inkPrimary = dynamicColor(
        light: (35/255,  33/255,  27/255,  1.0),
        dark:  (227/255, 238/255, 232/255, 1.0)
    )

    static let inkSecondary = dynamicColor(
        light: (35/255,  33/255,  27/255,  0.62),
        dark:  (227/255, 238/255, 232/255, 0.65)
    )

    static let inkTertiary = dynamicColor(
        light: (35/255,  33/255,  27/255,  0.45),
        dark:  (227/255, 238/255, 232/255, 0.45)
    )

    // MARK: - Borders & Dividers
    static let cardSubtleBorder = dynamicColor(
        light: (35/255,  33/255,  27/255,  0.08),
        dark:  (227/255, 238/255, 232/255, 0.08)
    )

    static let hairlineDivider = dynamicColor(
        light: (35/255,  33/255,  27/255,  0.08),
        dark:  (227/255, 238/255, 232/255, 0.08)
    )

    static let highContrastStroke = dynamicColor(
        light: (35/255,  33/255,  27/255,  0.28),
        dark:  (227/255, 238/255, 232/255, 0.28)
    )

    static let statusPill = dynamicColor(
        light: (35/255,  33/255,  27/255,  0.06),
        dark:  (227/255, 238/255, 232/255, 0.09)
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
        default: return id
        }
    }
}
