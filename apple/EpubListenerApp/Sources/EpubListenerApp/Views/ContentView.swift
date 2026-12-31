import EpubCoreBindings
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject var store: LibraryStore
    @State private var showImporter = false
    @State private var showSettingsSheet = false
    @State private var iosNavPath: [String] = []

    var body: some View {
        ZStack {
            backdrop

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
                NavigationStack(path: $iosNavPath) {
                    ZStack {
                        backdrop
                        BookshelfSidebar(
                            store: store,
                            onImport: { showImporter = true },
                            onSelectBook: { book in
                                Task {
                                    await store.openBook(book)
                                    iosNavPath = [book.id]
                                }
                            }
                        )
                    }
                    .navigationTitle("听书 · Rust")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showImporter = true
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("导入电子书")
                        }
                    }
                    .navigationDestination(for: String.self) { _ in
                        ZStack {
                            backdrop
                            ReaderView(store: store)
                        }
                    }
                }
                .tabItem {
                    Label("书架", systemImage: "books.vertical")
                }

                NavigationStack {
                    ZStack {
                        backdrop
                        ReaderView(store: store)
                    }
                }
                .tabItem {
                    Label("正在听", systemImage: "headphones")
                }

                NavigationStack {
                    SettingsView(store: store)
                        .navigationTitle("设置")
                }
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
            }
            #endif
        }
        .overlay(alignment: .top) {
            if let err = store.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(LGToken.accentCoral)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(LGToken.inkPrimary)
                        .lineLimit(2)
                    Button {
                        store.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: LGToken.radiusMd, style: .continuous)
                        .fill(Color.black.opacity(0.82))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: LGToken.radiusMd, style: .continuous)
                        .strokeBorder(LGToken.accentCoral.opacity(0.45), lineWidth: 0.5)
                )
                .padding(.top, 12)
                .padding(.horizontal, 16)
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [
                UTType(filenameExtension: "epub") ?? .data,
                .plainText,
                .html,
            ],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                // Security-scoped access is safely held inside `LibraryStore.importBook` worker task.
                store.importBook(from: url)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .epubImportRequested)) { _ in
            showImporter = true
        }
    }

    private var backdrop: some View {
        LinearGradient(
            colors: reduceTransparency
                ? [LGToken.scrimReducedTransparency, LGToken.scrimReducedTransparency]
                : [LGToken.scrimTop, LGToken.scrimBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

extension Notification.Name {
    static let epubImportRequested = Notification.Name("EpubListener.ImportRequested")
}
