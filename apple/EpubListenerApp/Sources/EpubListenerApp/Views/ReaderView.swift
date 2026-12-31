import EpubCoreBindings
import SwiftUI

/// Full-screen / detail reading canvas using warm Birch Paper panels (no pure black, no glass-on-glass).
struct ReaderView: View {
    @ObservedObject var store: LibraryStore
    var onDismiss: (() -> Void)? = nil
    @State private var showChapters = false

    var body: some View {
        ZStack(alignment: .bottom) {
            LGToken.background.ignoresSafeArea()

            VStack(spacing: 0) {
                if let book = store.selectedBook {
                    #if os(macOS)
                    readerHeader(book: book)
                    HairlineDivider()
                    #endif

                    if store.isLoadingChapter {
                        Spacer()
                        ProgressView(store.l10n.t("正在加载章节…", "Loading chapter…"))
                            .tint(LGToken.accent)
                        Spacer()
                    } else if let chapter = store.currentChapter, !chapter.sentences.isEmpty {
                        readingBody(chapter: chapter)
                    } else {
                        Spacer()
                        Text(store.l10n.t("本章暂无可朗读文本", "No readable text in this chapter"))
                            .foregroundStyle(LGToken.inkSecondary)
                        Spacer()
                    }
                } else {
                    emptyDetailState
                }
            }

            if store.selectedBook != nil {
                GlassPlayerBar(store: store, onShowChapters: { showChapters = true })
                    .padding(.horizontal, horizontalPadding)
                    .padding(.bottom, bottomBarPadding)
            }
        }
        #if os(macOS)
        .popover(isPresented: $showChapters, arrowEdge: .bottom) {
            chapterListContent
                .frame(width: 320, height: 380)
        }
        #else
        .navigationTitle(store.currentChapter?.title ?? store.selectedBook?.title ?? store.l10n.t("听书", "Listen"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onDismiss {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onDismiss) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(LGToken.inkPrimary)
                    }
                    .accessibilityLabel(store.l10n.t("收起播放页", "Dismiss Player"))
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    store.toggleReaderMode()
                } label: {
                    Image(systemName: store.settings.readerMode ? "list.number" : "doc.plaintext")
                        .foregroundStyle(LGToken.inkPrimary)
                }
                .accessibilityLabel(store.settings.readerMode
                    ? store.l10n.t("切换到单句列表", "Switch to List View")
                    : store.l10n.t("切换到整篇阅读", "Switch to Reader View"))

                Button {
                    showChapters = true
                } label: {
                    Image(systemName: "list.bullet")
                        .foregroundStyle(LGToken.inkPrimary)
                }
                .accessibilityLabel(store.l10n.t("章节目录", "Chapters"))
            }
        }
        .sheet(isPresented: $showChapters) {
            NavigationStack {
                chapterListContent
                    .navigationTitle(store.l10n.t("章节目录", "Chapters"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(store.l10n.t("关闭", "Close")) { showChapters = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(iOS)
        return LGToken.space4
        #else
        return LGToken.space6
        #endif
    }

    private var bottomBarPadding: CGFloat {
        #if os(iOS)
        return LGToken.space3
        #else
        return LGToken.space5
        #endif
    }

    private func readerHeader(book: Book) -> some View {
        HStack(spacing: LGToken.space3) {
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LGToken.inkPrimary)
                    .lineLimit(1)
                Text(store.currentChapter?.title ?? "未选择章节")
                    .font(.system(size: 12))
                    .foregroundStyle(LGToken.inkSecondary)
                    .lineLimit(1)
            }

            Spacer()

            LiquidGlassGroup(spacing: LGToken.glassGroupSpacing) {
                HStack(spacing: LGToken.glassGroupSpacing) {
                    CircularGlassIconButton(
                        systemImage: store.settings.readerMode ? "list.number" : "doc.plaintext",
                        accessibilityLabel: store.settings.readerMode ? "切换到单句列表" : "切换到整篇阅读",
                        size: LGToken.controlSm,
                        action: store.toggleReaderMode
                    )

                    CircularGlassIconButton(
                        systemImage: "list.bullet",
                        accessibilityLabel: "章节目录",
                        size: LGToken.controlSm,
                        action: { showChapters = true }
                    )
                }
            }
        }
        .padding(.horizontal, LGToken.space6)
        .padding(.vertical, LGToken.space3)
    }

    private func readingBody(chapter: ChapterContent) -> some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    PaperPanelCard(cornerRadius: LGToken.radiusXl) {
                        VStack(alignment: .leading, spacing: LGToken.space4) {
                            if store.settings.readerMode {
                                ForEach(Array(chapter.blocks.enumerated()), id: \.offset) { _, block in
                                    blockView(block)
                                }
                            } else {
                                ForEach(Array(chapter.sentences.enumerated()), id: \.offset) { idx, sentence in
                                    sentenceRow(index: UInt32(idx), text: sentence)
                                        .id(UInt32(idx))
                                }
                            }
                        }
                        .padding(horizontalPadding)
                        .frame(maxWidth: 740, alignment: .leading)
                    }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, LGToken.space3)
                    .padding(.bottom, 112)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: store.currentSentenceIndex) { _, newIdx in
                    withAnimation(.easeOut(duration: 0.24)) {
                        proxy.scrollTo(newIdx, anchor: .center)
                    }
                }

                // Quick-locate floating icon to jump back to the currently playing paragraph.
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(store.currentSentenceIndex, anchor: .center)
                    }
                } label: {
                    Image(systemName: "scope")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(LGToken.inkPrimary)
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(LGToken.card.opacity(0.95))
                                .overlay(Circle().strokeBorder(LGToken.cardSubtleBorder, lineWidth: 0.5))
                                .shadow(color: LGToken.inkPrimary.opacity(0.10), radius: 8, y: 2)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.l10n.t("定位到当前播放", "Locate current playback"))
                .padding(.trailing, horizontalPadding + 4)
                .padding(.bottom, bottomBarPadding + 68)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: ChapterBlock) -> some View {
        VStack(alignment: .leading, spacing: LGToken.space2) {
            ForEach(Array(block.sentences.enumerated()), id: \.offset) { localIdx, sentence in
                let globalIdx = block.startSentenceIndex + UInt32(localIdx)
                let isActive = globalIdx == store.currentSentenceIndex
                Text(sentence)
                    .font(.system(
                        size: block.kind == .heading ? CGFloat(store.settings.fontSize) + 4 : CGFloat(store.settings.fontSize),
                        weight: block.kind == .heading ? .semibold : (isActive ? .medium : .regular)
                    ))
                    .lineSpacing(6)
                    .foregroundStyle(isActive ? LGToken.inkPrimary : LGToken.inkSecondary)
                    .padding(.horizontal, isActive ? 10 : 4)
                    .padding(.vertical, isActive ? 6 : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: LGToken.radiusXs, style: .continuous)
                            .fill(isActive ? LGToken.accentHighlight : Color.clear)
                    )
                    .overlay(alignment: .leading) {
                        if block.kind == .quote {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(LGToken.accent.opacity(0.6))
                                .frame(width: 3)
                                .padding(.vertical, 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.jumpToSentence(globalIdx)
                    }
                    .id(globalIdx)
            }
        }
    }

    private func sentenceRow(index: UInt32, text: String) -> some View {
        let isActive = index == store.currentSentenceIndex
        return HStack(alignment: .firstTextBaseline, spacing: LGToken.space3) {
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(isActive ? LGToken.accent : LGToken.inkTertiary)
                .frame(width: 28, alignment: .trailing)

            Text(text)
                .font(.system(size: CGFloat(store.settings.fontSize), weight: isActive ? .medium : .regular))
                .lineSpacing(5)
                .foregroundStyle(isActive ? LGToken.inkPrimary : LGToken.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: LGToken.radiusSm, style: .continuous)
                .fill(isActive ? LGToken.accentHighlight : LGToken.background.opacity(0.55))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            store.jumpToSentence(index)
        }
    }

    private var emptyDetailState: some View {
        VStack(spacing: LGToken.space3) {
            Spacer()
            Image(systemName: "headphones")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(LGToken.inkTertiary)
            Text(store.l10n.t("选择或导入一本书开始听书", "Select or import a book to start listening"))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(LGToken.inkSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var chapterListContent: some View {
        Group {
            if let chapters = store.selectedBook?.chapters {
                List(chapters, id: \.index) { ch in
                    Button {
                        showChapters = false
                        store.selectChapter(ch.index, autoPlay: store.isPlaying)
                    } label: {
                        HStack {
                            Text(ch.title)
                                .foregroundStyle(ch.index == store.currentChapterIndex ? LGToken.accent : LGToken.inkPrimary)
                                .fontWeight(ch.index == store.currentChapterIndex ? .semibold : .regular)
                                .lineLimit(1)
                            Spacer()
                            if ch.index == store.currentChapterIndex {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(LGToken.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 4)
                    .listRowBackground(ch.index == store.currentChapterIndex ? LGToken.accentSoft : Color.clear)
                }
                .scrollContentBackground(.hidden)
                .background(LGToken.background)
            }
        }
    }
}
