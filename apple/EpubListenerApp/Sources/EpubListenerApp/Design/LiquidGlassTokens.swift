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

/// Converged Liquid Glass design tokens derived directly from `tokens.json`
/// and `liquid-glass.md` (Duoasa/Liquid-Glass-Design-Spec).
enum LGToken {
    // MARK: - Accents
    static let accentBlue = Color(red: 0.36, green: 0.58, blue: 0.98)          // #5C94FA
    static let accentEmerald = Color(red: 0.30, green: 0.86, blue: 0.56)       // #4CDB90
    static let accentEmeraldGlassTint = Color(red: 0.18, green: 0.86, blue: 0.48).opacity(0.40)
    static let accentEmeraldSolid = Color(red: 0.16, green: 0.72, blue: 0.42)  // #29B86B
    static let accentAmber = Color(red: 0.98, green: 0.75, blue: 0.32)         // #FABE52
    static let accentCoral = Color(red: 1.00, green: 0.48, blue: 0.46)         // #FF7A75

    // MARK: - Dark Surfaces
    static let scrimTop = Color(white: 0.062).opacity(0.84)
    static let scrimBottom = Color(white: 0.080).opacity(0.90)
    static let scrimReducedTransparency = Color(white: 0.072).opacity(0.98)
    static let insetCard = Color.black.opacity(0.22)
    static let insetCardReduced = Color.black.opacity(0.40)
    static let inputField = Color.black.opacity(0.36)
    static let statusPill = Color.black.opacity(0.24)

    // MARK: - Dark Ink
    static let inkPrimary = Color.white.opacity(0.96)
    static let inkSecondary = Color.white.opacity(0.62)
    static let inkTertiary = Color.white.opacity(0.46)
    static let onPrimaryGlassButton = Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 15.0 / 255.0)

    // MARK: - Borders
    static let cardSubtleBorder = Color.white.opacity(0.07)
    static let hairlineDivider = Color.white.opacity(0.07)
    static let highContrastStroke = Color.white.opacity(0.30)

    // MARK: - Radii (continuous)
    static let radiusXs: CGFloat = 8
    static let radiusSm: CGFloat = 10
    static let radiusMd: CGFloat = 12
    static let radiusLg: CGFloat = 14
    static let radiusXl: CGFloat = 16
    static let radius2Xl: CGFloat = 22
    static let radius3Xl: CGFloat = 24
    static let radius4Xl: CGFloat = 26

    // MARK: - Control Heights
    static let controlXs: CGFloat = 20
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
    static let space8: CGFloat = 32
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

/// 4-state Liquid Glass surface modifier (iOS 26+ / macOS 26+ clear glass,
/// older OS material fallback, Reduce Transparency solid fill, and Increased Contrast stroke).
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
                        contrast == .increased ? LGToken.highContrastStroke : Color.white.opacity(0.12),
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
                    contrast == .increased ? LGToken.highContrastStroke : Color.white.opacity(0.24),
                    lineWidth: 0.5
                )
            )
    }
}

extension View {
    func liquidGlassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color = Color.white.opacity(0.06),
        solidFallback: Color = Color.white.opacity(0.08),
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

    func glassTextLegibility(reduceTransparency: Bool) -> some View {
        shadow(color: reduceTransparency ? .clear : Color.black.opacity(0.32), radius: 2, y: 0.5)
    }
}

/// Idiomatic press/hover button style (replaces `DragGesture` so iOS touch & scroll never conflict).
private struct GlassPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let pressedScale: CGFloat
    let hoverScale: CGFloat
    let isHovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = reduceMotion ? 1.0 : (configuration.isPressed ? pressedScale : (isHovering ? hoverScale : 1.0))
        configuration.label
            .scaleEffect(scale)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: configuration.isPressed ? 0.08 : 0.14), value: scale)
    }
}

/// Primary Liquid Glass CTA button (`44pt` or `36pt` compact, white glass tint).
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
        let whiteOpacity: Double = isHovering ? 0.98 : 0.92

        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: compact ? 12 : 14, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: compact ? 13 : 14, weight: .semibold))
            }
            .foregroundStyle(LGToken.onPrimaryGlassButton)
            .padding(.horizontal, compact ? 14 : 18)
            .frame(height: compact ? LGToken.controlMd : LGToken.controlLg)
            .liquidGlassSurface(
                in: shape,
                tint: Color.white.opacity(whiteOpacity),
                solidFallback: Color.white,
                interactive: true
            )
            .shadow(color: Color.white.opacity(isHovering ? 0.24 : 0.14), radius: 16, y: 4)
        }
        .buttonStyle(GlassPressButtonStyle(pressedScale: 0.985, hoverScale: 1.01, isHovering: isHovering))
        .onHover { isHovering = $0 }
    }
}

/// Circular Liquid Glass icon button (`28pt`, `36pt`, or `44pt`).
struct CircularGlassIconButton: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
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
        let tintOpacity: Double = prominent
            ? (isHovering ? 0.98 : 0.92)
            : (isHovering ? 0.12 : 0.06)

        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size >= 36 ? 15 : 12, weight: .semibold))
                .foregroundStyle(prominent ? LGToken.onPrimaryGlassButton : LGToken.inkPrimary)
                .glassTextLegibility(reduceTransparency: prominent || reduceTransparency)
                .frame(width: size, height: size)
                .liquidGlassSurface(
                    in: Circle(),
                    tint: Color.white.opacity(tintOpacity),
                    solidFallback: prominent ? Color.white : Color.white.opacity(0.08),
                    interactive: true
                )
        }
        .buttonStyle(GlassPressButtonStyle(pressedScale: 0.96, hoverScale: 1.04, isHovering: isHovering))
        .accessibilityLabel(accessibilityLabel)
        .onHover { isHovering = $0 }
    }
}

/// Hairline 0.5pt divider matching `components.md`.
struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(LGToken.hairlineDivider)
            .frame(height: 0.5)
            .padding(.horizontal, 10)
    }
}

/// Single-layer dark inset card for reading areas (No Glass-on-Glass).
struct DarkInsetCard<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    let cornerRadius: CGFloat
    @ViewBuilder let content: () -> Content

    init(cornerRadius: CGFloat = LGToken.radiusLg, @ViewBuilder content: @escaping () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .background(
                shape.fill(reduceTransparency ? LGToken.insetCardReduced : LGToken.insetCard)
            )
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? LGToken.highContrastStroke : LGToken.cardSubtleBorder,
                    lineWidth: 0.5
                )
            )
    }
}
