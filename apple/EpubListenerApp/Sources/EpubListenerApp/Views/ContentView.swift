import EpubCoreBindings
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var store: LibraryStore
    @State private var showImporter = false
    @State private var showFullPlayer = false

    var body: some View {
        ZStack {
            LGToken.background.ignoresSafeArea()

            #if os(macOS)
            NavigationSplitView {
                BookshelfSidebar(store: store, onImport: { showImporter = true })
                    .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
            } detail: {
                ReaderView(store: store)
            }
            .navigationSplitViewStyle(.balanced)
            #else
            TabView {
                NavigationStack {
                    BookshelfSidebar(
                        store: store,
                        onImport: { showImporter = true },
                        onSelectBook: { book in
                            Task {
                                await store.openBook(book)
                                showFullPlayer = true
                            }
                        }
                    )
                    .navigationTitle(store.l10n.t("听书", "Listen"))
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showImporter = true
                            } label: {
                                Image(systemName: "plus")
                                    .foregroundStyle(LGToken.inkPrimary)
                            }
                            .accessibilityLabel(store.l10n.t("导入电子书", "Import Book"))
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    MiniPlayerBar(store: store, onExpand: { showFullPlayer = true })
                }
                .tabItem {
                    Label(store.l10n.t("书架", "Library"), systemImage: "books.vertical")
                }

                NavigationStack {
                    SettingsView(store: store)
                        .navigationTitle(store.l10n.t("设置", "Settings"))
                }
                .safeAreaInset(edge: .bottom) {
                    MiniPlayerBar(store: store, onExpand: { showFullPlayer = true })
                }
                .tabItem {
                    Label(store.l10n.t("设置", "Settings"), systemImage: "gearshape")
                }
            }
            .tint(LGToken.accent)
            .fullScreenCover(isPresented: $showFullPlayer) {
                NavigationStack {
                    ReaderView(store: store, onDismiss: { showFullPlayer = false })
                }
                .preferredColorScheme(store.preferredColorScheme)
                .tint(LGToken.accent)
            }
            #endif
        }
        .overlay(alignment: .top) {
            if let err = store.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(LGToken.statusError)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(LGToken.inkPrimary)
                        .lineLimit(2)
                    Button {
                        store.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(LGToken.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: LGToken.radiusMd, style: .continuous)
                        .fill(LGToken.panel)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: LGToken.radiusMd, style: .continuous)
                        .strokeBorder(LGToken.statusError.opacity(0.45), lineWidth: 0.75)
                )
                .shadow(color: LGToken.inkPrimary.opacity(0.10), radius: 8, y: 2)
                .padding(.top, 12)
                .padding(.horizontal, 16)
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showImporter) {
            DocumentPicker(
                onPickStaged: { result in
                    showImporter = false
                    switch result {
                    case .success(let stagedURL):
                        store.importStagedBook(at: stagedURL)
                    case .failure(let error):
                        store.errorMessage = "读取文件失败: \(error.localizedDescription)"
                    }
                },
                onCancel: {
                    showImporter = false
                }
            )
            .ignoresSafeArea()
        }
        #else
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: Self.supportedImportTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    store.importBook(from: url)
                }
            case .failure(let error):
                store.errorMessage = "选择文件失败: \(error.localizedDescription)"
            }
        }
        #endif
        .onOpenURL { url in
            store.importBook(from: url)
        }
        .onReceive(NotificationCenter.default.publisher(for: .epubImportRequested)) { _ in
            showImporter = true
        }
    }

    private static var supportedImportTypes: [UTType] {
        var types: [UTType] = [.epub, .plainText, .html, .text, .data, .item]
        if let extEpub = UTType(filenameExtension: "epub"), !types.contains(extEpub) {
            types.insert(extEpub, at: 0)
        }
        return types
    }
}

extension Notification.Name {
    static let epubImportRequested = Notification.Name("EpubListener.ImportRequested")
}
