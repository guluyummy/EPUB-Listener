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
                .help("导入电子书（⌘O）")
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
                    Text("支持导入 EPUB、TXT 与 HTML 电子书")
                        .font(.system(size: 12))
                        .foregroundStyle(LGToken.inkTertiary)
                        .multilineTextAlignment(.center)
                    HStack(spacing: LGToken.glassGroupSpacing) {
                        PrimaryGlassButton("导入电子书", systemImage: "square.and.arrow.down", compact: true, action: onImport)
                        Button("载入示例书") {
                            store.importDemoBook()
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(LGToken.inkPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: LGToken.controlMd)
                        .background(
                            RoundedRectangle(cornerRadius: LGToken.radiusSm, style: .continuous)
                                .fill(LGToken.panel)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: LGToken.radiusSm, style: .continuous)
                                .strokeBorder(LGToken.cardSubtleBorder, lineWidth: 0.5)
                        )
                        .buttonStyle(.plain)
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
                        .listRowSeparatorTint(LGToken.hairlineDivider)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                store.removeBook(book)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .tint(LGToken.statusError)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                #endif
            }
        }
        .background(LGToken.background)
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
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LGToken.panel)
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(LGToken.cardSubtleBorder, lineWidth: 0.5)
                        Text(String(book.title.prefix(1)))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(LGToken.accent)
                    }
                }
            }
            .frame(width: 40, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(book.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(LGToken.inkPrimary)
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.system(size: 12))
                    .foregroundStyle(LGToken.inkTertiary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }

    private var subtitleText: String {
        let trimmedAuthor = book.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedAuthor.isEmpty {
            return "\(book.chapters.count) 章"
        }
        return "\(trimmedAuthor) · \(book.chapters.count) 章"
    }
}
