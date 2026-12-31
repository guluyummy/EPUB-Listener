import SwiftUI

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

/// Single-layer elevated card (`#FFFFFF` light / `#1E1F20` dark) with crisp contrast against page background.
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
