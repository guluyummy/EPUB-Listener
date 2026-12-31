#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Native iOS document picker using `asCopy: true` AND synchronous local staging
/// inside `didPickDocumentsAt` before the picker dismisses (iOS may purge the
/// system Inbox copy as soon as the delegate callback returns).
struct DocumentPicker: UIViewControllerRepresentable {
    let onPickStaged: (Result<URL, Error>) -> Void
    let onCancel: () -> Void

    static var supportedTypes: [UTType] {
        var types: [UTType] = [.item, .data, .epub, .plainText, .html, .text]
        if let extEpub = UTType(filenameExtension: "epub"), !types.contains(extEpub) {
            types.insert(extEpub, at: 0)
        }
        return types
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPickStaged: onPickStaged, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: Self.supportedTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPickStaged: (Result<URL, Error>) -> Void
        let onCancel: () -> Void

        init(onPickStaged: @escaping (Result<URL, Error>) -> Void, onCancel: @escaping () -> Void) {
            self.onPickStaged = onPickStaged
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onCancel()
                return
            }

            // Copy synchronously BEFORE didPickDocumentsAt returns so iOS cannot purge the Inbox file.
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let stageDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("epub_picked_\(UUID().uuidString)", isDirectory: true)
            let fileName = url.lastPathComponent.isEmpty ? "imported.epub" : url.lastPathComponent
            let stagedURL = stageDir.appendingPathComponent(fileName)

            do {
                try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
                do {
                    try FileManager.default.copyItem(at: url, to: stagedURL)
                } catch {
                    let raw = try Data(contentsOf: url)
                    try raw.write(to: stagedURL, options: .atomic)
                }
                onPickStaged(.success(stagedURL))
            } catch {
                try? FileManager.default.removeItem(at: stageDir)
                onPickStaged(.failure(error))
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
#endif
