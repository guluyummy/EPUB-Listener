import EpubCoreBindings
import SwiftUI

/// Reading canvas built on a single-layer dark inset card (strictly no glass-on-glass).
struct ReaderView: View {
    @ObservedObject var store: LibraryStore
    @State private var showChapters = false

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if let book = store.selectedBook {
                    #if os(macOS)
                    readerHeader(book: book)
                    HairlineDivider()
                    #endif

                    if store.isLoadingChapter {
                        Spacer()
                        ProgressView("正在解析章节…")
                        Spacer()
                    } else if let chapter = store.currentChapter, !chapter.sentences.isEmpty {
                        readingBody(chapter: chapter)
                    } else {
                        Spacer()
                        Text("本章暂无可朗读文本")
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
        .navigationTitle(store.currentChapter?.title ?? store.selectedBook?.title ?? "阅读")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    store.toggleReaderMode()
                } label: {
                    Image(systemName: store.settings.readerMode ? "list.number" : "doc.plaintext")
                }
                .accessibilityLabel(store.settings.readerMode ? "切换到单句列表" : "切换到整篇阅读")

                Button {
                    showChapters = true
                } label: {
                    Image(systemName: "list.bullet")
                }
                .accessibilityLabel("章节目录")
            }
        }
        .sheet(isPresented: $showChapters) {
            NavigationStack {
                chapterListContent
                    .navigationTitle("章节目录")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { showChapters = false }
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
            ScrollView {
                DarkInsetCard(cornerRadius: LGToken.radiusXl) {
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
                            .fill(isActive ? LGToken.accentBlue.opacity(0.20) : Color.clear)
                    )
                    .overlay(alignment: .leading) {
                        if block.kind == .quote {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(LGToken.inkTertiary)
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
                .foregroundStyle(isActive ? LGToken.accentBlue : LGToken.inkTertiary)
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
                .fill(isActive ? LGToken.accentBlue.opacity(0.20) : Color.white.opacity(0.02))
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
            Text("选择或导入一本书开始听书")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(LGToken.inkSecondary)
            Text("解析、分句与语音管线由共享 Rust Core（UniFFI）驱动")
                .font(.system(size: 12))
                .foregroundStyle(LGToken.inkTertiary)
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
                                .lineLimit(1)
                            Spacer()
                            if ch.index == store.currentChapterIndex {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(LGToken.accentBlue)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 4)
                }
            }
        }
    }
}
