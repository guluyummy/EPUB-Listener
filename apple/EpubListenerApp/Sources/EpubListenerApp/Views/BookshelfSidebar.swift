import EpubCoreBindings
import SwiftUI

struct BookshelfSidebar: View {
    @ObservedObject var store: LibraryStore
    let onImport: () -> Void
    var onSelectBook: ((Book) -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            HStack {
                Label("书架", systemImage: "books.vertical")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LGToken.inkPrimary)
                Spacer()
                CircularGlassIconButton(
                    systemImage: "plus",
                    accessibilityLabel: "导入电子书",
                    size: LGToken.controlSm,
                    action: onImport
                )
                .help("导入 EPUB / TXT / HTML（⌘O）")
            }
            .padding(.horizontal, LGToken.space4)
            .padding(.vertical, LGToken.space3)

            HairlineDivider()
            #endif

            if store.books.isEmpty {
                VStack(spacing: LGToken.space3) {
                    Spacer()
                    Image(systemName: "book.closed")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(LGToken.inkTertiary)
                    Text("书架为空")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(LGToken.inkSecondary)
                    Text("支持 EPUB、TXT（含 GBK）与 HTML")
                        .font(.system(size: 12))
                        .foregroundStyle(LGToken.inkTertiary)
                        .multilineTextAlignment(.center)
                    LiquidGlassGroup(spacing: LGToken.glassGroupSpacing) {
                        HStack(spacing: LGToken.glassGroupSpacing) {
                            PrimaryGlassButton("导入电子书", systemImage: "square.and.arrow.down", compact: true, action: onImport)
                            Button("载入示例书") {
                                store.importDemoBook()
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(LGToken.inkPrimary)
                            .padding(.horizontal, 14)
                            .frame(height: LGToken.controlMd)
                            .liquidGlassSurface(
                                in: RoundedRectangle(cornerRadius: LGToken.radiusSm, style: .continuous),
                                tint: Color.white.opacity(0.06),
                                solidFallback: Color.white.opacity(0.08),
                                interactive: true
                            )
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 4)
                    Spacer()
                }
                .padding(LGToken.space4)
            } else {
                #if os(macOS)
                List(selection: Binding<String?>(
                    get: { store.selectedBookId },
                    set: { newId in
                        if let newId, let book = store.books.first(where: { $0.id == newId }) {
                            Task { await store.openBook(book) }
                        }
                    }
                )) {
                    ForEach(store.books, id: \.id) { book in
                        BookRowView(book: book, cover: store.coverCache[book.id])
                            .tag(book.id)
                            .contextMenu {
                                Button(role: .destructive) {
                                    store.removeBook(book)
                                } label: {
                                    Label("从书架移除", systemImage: "trash")
                                }
                            }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                #else
                List {
                    ForEach(store.books, id: \.id) { book in
                        Button {
                            if let onSelectBook {
                                onSelectBook(book)
                            } else {
                                Task { await store.openBook(book) }
                            }
                        } label: {
                            BookRowView(book: book, cover: store.coverCache[book.id])
                        }
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.removeBook(book)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                #endif
            }

            HairlineDivider()

            HStack(spacing: 6) {
                Circle()
                    .fill(LGToken.accentEmerald)
                    .frame(width: 6, height: 6)
                Text("Rust Core v\(store.coreVersion) · UniFFI")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(LGToken.inkTertiary)
                Spacer()
            }
            .padding(.horizontal, LGToken.space4)
            .padding(.vertical, LGToken.space2_5)
        }
    }
}

private struct BookRowView: View {
    let book: Book
    let cover: PlatformImage?

    var body: some View {
        HStack(spacing: LGToken.space3) {
            Group {
                if let cover {
                    Image(platformImage: cover)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                        Text(String(book.title.prefix(1)))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(LGToken.inkSecondary)
                    }
                }
            }
            .frame(width: 38, height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(book.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(LGToken.inkPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if !book.author.isEmpty {
                        Text(book.author)
                            .lineLimit(1)
                    }
                    Text("\(book.chapters.count) 章")
                        .monospacedDigit()
                }
                .font(.system(size: 12))
                .foregroundStyle(LGToken.inkTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }
}
