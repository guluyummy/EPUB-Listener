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
        WindowGroup("听书") {
            ContentView(store: store)
                .preferredColorScheme(store.preferredColorScheme)
                .tint(LGToken.accent)
                .frame(minWidth: 820, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("导入电子书…") {
                    NotificationCenter.default.post(name: .epubImportRequested, object: nil)
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandMenu("播放") {
                Button(store.isPlaying ? "暂停" : "开始朗读") {
                    store.togglePlayPause()
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("上一句") {
                    store.previousSentence()
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Button("下一句") {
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
