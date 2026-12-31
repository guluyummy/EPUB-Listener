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
