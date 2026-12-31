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

/// Birch Paper palette + Liquid Glass converged geometry tokens.
/// - Background: #FAF8F2
/// - Surface/Panel: #EFEADC
/// - Accent: #7A5D0F
/// - Body Ink: #23211B
enum LGToken {
    // MARK: - Birch Paper Palette
    static let background = Color(red: 250.0 / 255.0, green: 248.0 / 255.0, blue: 242.0 / 255.0) // #FAF8F2
    static let panel = Color(red: 239.0 / 255.0, green: 234.0 / 255.0, blue: 220.0 / 255.0)      // #EFEADC
    static let accent = Color(red: 122.0 / 255.0, green: 93.0 / 255.0, blue: 15.0 / 255.0)       // #7A5D0F
    static let accentSoft = Color(red: 122.0 / 255.0, green: 93.0 / 255.0, blue: 15.0 / 255.0).opacity(0.12)
    static let accentHighlight = Color(red: 122.0 / 255.0, green: 93.0 / 255.0, blue: 15.0 / 255.0).opacity(0.16)
    static let statusReady = Color(red: 46.0 / 255.0, green: 125.0 / 255.0, blue: 79.0 / 255.0)
    static let statusWarning = Color(red: 180.0 / 255.0, green: 112.0 / 255.0, blue: 20.0 / 255.0)
    static let statusError = Color(red: 184.0 / 255.0, green: 58.0 / 255.0, blue: 52.0 / 255.0)

    // MARK: - Ink
    static let inkPrimary = Color(red: 35.0 / 255.0, green: 33.0 / 255.0, blue: 27.0 / 255.0)     // #23211B
    static let inkSecondary = Color(red: 35.0 / 255.0, green: 33.0 / 255.0, blue: 27.0 / 255.0).opacity(0.64)
    static let inkTertiary = Color(red: 35.0 / 255.0, green: 33.0 / 255.0, blue: 27.0 / 255.0).opacity(0.46)
    static let onAccent = Color(red: 250.0 / 255.0, green: 248.0 / 255.0, blue: 242.0 / 255.0)

    // MARK: - Borders & Dividers
    static let cardSubtleBorder = Color(red: 35.0 / 255.0, green: 33.0 / 255.0, blue: 27.0 / 255.0).opacity(0.09)
    static let hairlineDivider = Color(red: 35.0 / 255.0, green: 33.0 / 255.0, blue: 27.0 / 255.0).opacity(0.09)
    static let highContrastStroke = Color(red: 35.0 / 255.0, green: 33.0 / 255.0, blue: 27.0 / 255.0).opacity(0.28)
    static let statusPill = Color(red: 35.0 / 255.0, green: 33.0 / 255.0, blue: 27.0 / 255.0).opacity(0.07)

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

/// 4-state Liquid Glass surface modifier tuned for Birch Paper light surfaces.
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
        tint: Color = LGToken.panel.opacity(0.65),
        solidFallback: Color = LGToken.panel,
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

/// Primary accent button in Birch Paper style.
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

/// Circular icon button (accent-filled when prominent, warm paper glass when secondary).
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
                        Circle().fill(LGToken.panel.opacity(isHovering ? 0.95 : 0.72))
                    }
                }
                .liquidGlassSurface(
                    in: Circle(),
                    tint: prominent ? LGToken.accent.opacity(0.25) : LGToken.panel.opacity(0.35),
                    solidFallback: prominent ? LGToken.accent : LGToken.panel,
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

/// Single-layer warm Birch Paper panel card for reading content (No Glass-on-Glass).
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
            .background(shape.fill(LGToken.panel))
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? LGToken.highContrastStroke : LGToken.cardSubtleBorder,
                    lineWidth: 0.5
                )
            )
    }
}

/// Shared clean voice display names (no technical codes or parentheses).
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
