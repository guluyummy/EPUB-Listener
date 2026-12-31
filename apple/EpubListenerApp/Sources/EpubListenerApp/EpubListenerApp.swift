import SwiftUI

#if os(macOS)
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
#endif

@main
struct EpubListenerApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @StateObject private var store = LibraryStore()

    var body: some Scene {
        #if os(macOS)
        WindowGroup(store.l10n.t("听书", "EPUB Listener")) {
            ContentView(store: store)
                .preferredColorScheme(store.preferredColorScheme)
                .tint(LGToken.accent)
                .frame(minWidth: 820, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(store.l10n.t("导入电子书…", "Import Book…")) {
                    NotificationCenter.default.post(name: .epubImportRequested, object: nil)
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandMenu(store.l10n.t("播放", "Playback")) {
                Button(store.isPlaying ? store.l10n.t("暂停", "Pause") : store.l10n.t("开始朗读", "Play")) {
                    store.togglePlayPause()
                }
                .keyboardShortcut(.space, modifiers: [])

                Button(store.l10n.t("上一段", "Previous")) {
                    store.previousSentence()
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Button(store.l10n.t("下一段", "Next")) {
                    store.nextSentence()
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            }
        }

        Settings {
            SettingsView(store: store)
        }
        #else
        WindowGroup("听书") {
            ContentView(store: store)
                .preferredColorScheme(store.preferredColorScheme)
                .tint(LGToken.accent)
        }
        #endif
    }
}
