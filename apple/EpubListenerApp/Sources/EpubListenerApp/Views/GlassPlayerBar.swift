import EpubCoreBindings
import SwiftUI

/// Floating playback capsule docked at the bottom of the full-screen reader view.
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
            Text("\(current)/\(total)")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(LGToken.inkSecondary)

            Spacer(minLength: 4)

            LiquidGlassGroup(spacing: LGToken.glassGroupSpacing) {
                HStack(spacing: LGToken.glassGroupSpacing) {
                    CircularGlassIconButton(
                        systemImage: "backward.fill",
                        accessibilityLabel: store.l10n.t("上一段", "Previous"),
                        size: LGToken.controlMd,
                        action: store.previousSentence
                    )

                    if store.isSynthesizing {
                        ProgressView()
                            .tint(LGToken.accent)
                            .controlSize(.small)
                            .frame(width: LGToken.controlLg, height: LGToken.controlLg)
                    } else {
                        CircularGlassIconButton(
                            systemImage: store.isPlaying ? "pause.fill" : "play.fill",
                            accessibilityLabel: store.isPlaying ? store.l10n.t("暂停", "Pause") : store.l10n.t("播放", "Play"),
                            size: LGToken.controlLg,
                            prominent: true,
                            action: store.togglePlayPause
                        )
                    }

                    CircularGlassIconButton(
                        systemImage: "forward.fill",
                        accessibilityLabel: store.l10n.t("下一段", "Next"),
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
            shape.fill(LGToken.card.opacity(reduceTransparency ? 0.98 : 0.92))
        }
        .liquidGlassSurface(
            in: shape,
            tint: LGToken.card.opacity(0.45),
            solidFallback: LGToken.card,
            interactive: false
        )
        .shadow(color: LGToken.inkPrimary.opacity(0.08), radius: 12, y: 4)
    }
}

/// Compact mini player bar docked above the bottom Tab bar.
/// Hidden when not active; tapping expands the full-screen player; swiping horizontally dismisses & stops playback.
struct MiniPlayerBar: View {
    @ObservedObject var store: LibraryStore
    let onExpand: () -> Void
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        if let book = store.selectedBook, (store.isPlaying || store.isSynthesizing || store.hasActiveSession) {
            let totalChapters = book.chapters.count
            let totalSentences = store.currentChapter?.sentences.count ?? 0
            let currentSentence = totalSentences > 0 ? Int(store.currentSentenceIndex) + 1 : 0
            let progressRatio: Double = totalSentences > 0
                ? Double(currentSentence) / Double(totalSentences)
                : 0.0
            let progressText = store.l10n.miniProgress(
                chapter: Int(store.currentChapterIndex) + 1,
                totalChapters: totalChapters,
                current: currentSentence,
                total: totalSentences
            )

            let shape = RoundedRectangle(cornerRadius: LGToken.radiusXl, style: .continuous)
            let dismissProgress = min(1.0, abs(dragOffset) / 160.0)

            VStack(spacing: 0) {
                HStack(spacing: LGToken.space3) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(LGToken.inkPrimary)
                            .lineLimit(1)
                        Text(progressText)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(LGToken.inkSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if store.isSynthesizing {
                        ProgressView()
                            .tint(LGToken.accent)
                            .frame(width: LGToken.controlMd, height: LGToken.controlMd)
                    } else {
                        CircularGlassIconButton(
                            systemImage: store.isPlaying ? "pause.fill" : "play.fill",
                            accessibilityLabel: store.isPlaying ? store.l10n.t("暂停", "Pause") : store.l10n.t("播放", "Play"),
                            size: LGToken.controlMd,
                            prominent: true,
                            action: store.togglePlayPause
                        )
                    }
                }
                .padding(.horizontal, LGToken.space4)
                .padding(.vertical, LGToken.space2_5)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(LGToken.inkPrimary.opacity(0.08))
                        Rectangle()
                            .fill(LGToken.accent)
                            .frame(width: geo.size.width * progressRatio)
                    }
                }
                .frame(height: 2.5)
            }
            .clipShape(shape)
            .background(shape.fill(LGToken.card.opacity(0.96)))
            .overlay(shape.strokeBorder(LGToken.cardSubtleBorder, lineWidth: 0.5))
            .shadow(color: LGToken.inkPrimary.opacity(0.08), radius: 10, y: 3)
            .contentShape(shape)
            .offset(x: dragOffset)
            .opacity(1.0 - dismissProgress * 0.55)
            .onTapGesture(perform: onExpand)
            .gesture(
                DragGesture(minimumDistance: 16, coordinateSpace: .local)
                    .onChanged { value in
                        if abs(value.translation.width) > abs(value.translation.height) {
                            dragOffset = value.translation.width
                        }
                    }
                    .onEnded { value in
                        let shouldDismiss = abs(value.translation.width) > 85
                            || abs(value.predictedEndTranslation.width) > 140
                        if shouldDismiss {
                            let target: CGFloat = value.translation.width >= 0 ? 420 : -420
                            withAnimation(.easeOut(duration: 0.18)) {
                                dragOffset = target
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                                store.stopPlayback()
                                dragOffset = 0
                            }
                        } else {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                dragOffset = 0
                            }
                        }
                    }
            )
            .onAppear { dragOffset = 0 }
            .padding(.horizontal, LGToken.space4)
            .padding(.bottom, LGToken.space2)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
