#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Native iOS document picker using `asCopy: true` so iOS copies the selected
/// `.epub` / `.txt` / `.html` directly into the app's sandbox from Recents,
/// On My iPhone, iCloud Drive, or any third-party File Provider without
/// open-in-place permission failures.
struct DocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    static var supportedTypes: [UTType] {
        var types: [UTType] = [.epub, .plainText, .html, .text, .data, .item]
        if let extEpub = UTType(filenameExtension: "epub"), !types.contains(extEpub) {
            types.insert(extEpub, at: 0)
        }
        return types
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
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
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                onPick(url)
            } else {
                onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}
#endif
