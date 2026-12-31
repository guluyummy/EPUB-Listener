import EpubCoreBindings
import SwiftUI

/// Floating Liquid Glass playback capsule docked above the bottom reading area.
struct GlassPlayerBar: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject var store: LibraryStore
    let onShowChapters: () -> Void

    private let speeds: [Float] = [0.8, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        let shape = Capsule(style: .continuous)
        let total = store.currentChapter?.sentences.count ?? 0
        let current = total > 0 ? Int(store.currentSentenceIndex) + 1 : 0

        HStack(spacing: LGToken.space3) {
            #if os(macOS)
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6, height: 6)
                    .shadow(color: statusDotColor.opacity(0.65), radius: 3)
                Text(engineLabel)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(LGToken.inkPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: LGToken.controlSm)
            .background(
                RoundedRectangle(cornerRadius: LGToken.radiusSm, style: .continuous)
                    .fill(LGToken.statusPill)
            )
            #endif

            Text("\(current)/\(total)")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(LGToken.inkSecondary)
                .glassTextLegibility(reduceTransparency: reduceTransparency)

            Spacer(minLength: 4)

            LiquidGlassGroup(spacing: LGToken.glassGroupSpacing) {
                HStack(spacing: LGToken.glassGroupSpacing) {
                    CircularGlassIconButton(
                        systemImage: "backward.fill",
                        accessibilityLabel: "上一句",
                        size: LGToken.controlMd,
                        action: store.previousSentence
                    )

                    if store.isSynthesizing {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: LGToken.controlLg, height: LGToken.controlLg)
                    } else {
                        CircularGlassIconButton(
                            systemImage: store.isPlaying ? "pause.fill" : "play.fill",
                            accessibilityLabel: store.isPlaying ? "暂停" : "播放",
                            size: LGToken.controlLg,
                            prominent: true,
                            action: store.togglePlayPause
                        )
                    }

                    CircularGlassIconButton(
                        systemImage: "forward.fill",
                        accessibilityLabel: "下一句",
                        size: LGToken.controlMd,
                        action: store.nextSentence
                    )
                }
            }

            Spacer(minLength: 4)

            Menu {
                ForEach(speeds, id: \.self) { sp in
                    Button(String(format: "%.2gx", sp)) {
                        store.setSpeed(sp)
                    }
                }
            } label: {
                Text(String(format: "%.2gx", store.settings.defaultSpeed))
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(LGToken.inkPrimary)
                    .padding(.horizontal, 10)
                    .frame(height: LGToken.controlSm)
                    .background(
                        RoundedRectangle(cornerRadius: LGToken.radiusSm, style: .continuous)
                            .fill(LGToken.statusPill)
                    )
            }
            #if os(macOS)
            .menuStyle(.borderlessButton)
            #endif
            .fixedSize()

            #if os(macOS)
            CircularGlassIconButton(
                systemImage: "list.bullet",
                accessibilityLabel: "章节目录",
                size: LGToken.controlSm,
                action: onShowChapters
            )
            #endif
        }
        .padding(.horizontal, LGToken.space4)
        .padding(.vertical, LGToken.space2_5)
        .frame(maxWidth: 680)
        .background {
            shape.fill(Color(white: 0.06).opacity(reduceTransparency ? 0.96 : 0.64))
        }
        .liquidGlassSurface(
            in: shape,
            tint: Color.white.opacity(0.06),
            solidFallback: Color(white: 0.08).opacity(0.96),
            interactive: false
        )
    }

    private var statusDotColor: Color {
        if store.isPlaying { return LGToken.accentEmerald }
        switch store.settings.tts.mode {
        case .offlineKokoro: return LGToken.accentEmerald
        case .system: return LGToken.accentBlue
        case .onlineApi: return LGToken.accentAmber
        }
    }

    private var engineLabel: String {
        switch store.settings.tts.mode {
        case .offlineKokoro: return "Kokoro CoreML"
        case .system: return "系统语音"
        case .onlineApi:
            return store.settings.tts.provider == .qwen ? "Qwen API" : "OpenAI API"
        }
    }
}
