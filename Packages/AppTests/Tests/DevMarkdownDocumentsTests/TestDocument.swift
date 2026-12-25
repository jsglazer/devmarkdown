import AppKit
import XCTest

@testable import DevMarkdownDocuments
@testable import MarkdownRenderKit

/// A stand-in for the document SwiftUI creates for the app, saving in place like it.
@objc(DevMarkdownTestDocument)
final class TestDocument: NSDocument {
    nonisolated static let type = "net.daringfireball.markdown"

    nonisolated(unsafe) var text = ""
    nonisolated(unsafe) var readCount = 0

    override static var autosavesInPlace: Bool { true }
    override static var readableTypes: [String] { [type] }
    override static var writableTypes: [String] { [type] }
    override static func isNativeType(_ type: String) -> Bool { type == self.type }

    override nonisolated func data(ofType typeName: String) throws -> Data { Data(text.utf8) }

    override nonisolated func read(from data: Data, ofType typeName: String) throws {
        // swiftlint:disable:next optional_data_string_conversion - test files are valid UTF-8
        text = String(decoding: data, as: UTF8.self)
        readCount += 1
    }
}

/// A file, its document, and a window whose model has the real editor page loaded.
@MainActor
final class OpenFile {
    let folder: URL
    let url: URL
    let document: TestDocument
    let window: NSWindow
    let model: DocumentWindowModel

    init(_ text: String) throws {
        SaveFlush.install()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("devmarkdown-app-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("note.md")
        try Data(text.utf8).write(to: url)

        let document = try TestDocument(contentsOf: url, ofType: TestDocument.type)
        self.document = document
        window = NSWindow(
            contentRect: NSRect(x: -5000, y: 0, width: 400, height: 300), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        document.addWindowController(NSWindowController(window: window))
        NSDocumentController.shared.addDocument(document)

        // Joined up as ContentView does it.
        model = DocumentWindowModel(fileURL: url)
        model.onEditorText = { document.text = $0 }
        model.documentText = { document.text }
        model.window = window
    }

    func close() throws {
        model.close()
        document.updateChangeCount(.changeCleared)
        document.close()
        window.close()
        try FileManager.default.removeItem(at: folder)
    }

    var onDisk: String { (try? String(contentsOf: url, encoding: .utf8)) ?? "(unreadable)" }

    /// Changes the file the way another program would.
    func writeOutside(_ text: String, atomically: Bool = false) throws {
        try Data(text.utf8).write(to: url, options: atomically ? .atomic : [])
        // Later than anything the document has seen, whatever the disk's time resolution.
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(2)], ofItemAtPath: url.path)
    }

    func loadEditor() async throws -> EditorController {
        let editor = model.makeEditorIfNeeded()
        window.contentView = editor.webView
        window.orderBack(nil)
        try await waitUntil("the editor page loads") {
            let ready = try? await editor.webView.evaluateJavaScript(
                "document.querySelector('.cm-content') !== null")
            return ready as? Bool == true
        }
        return editor
    }

    /// Makes one edit in the page and returns while its text is still on its way to the document.
    /// The page normally waits 100 ms; that is stretched so that a slow computer can't miss it.
    func editWithoutDelivering(_ editor: EditorController) async throws {
        _ = try await editor.webView.evaluateJavaScript(
            """
            window.realSetTimeout = window.realSetTimeout || window.setTimeout;
            window.setTimeout = (run, delay) => realSetTimeout(run, delay === 100 ? 60000 : delay);
            mdeditFormat('bold');
            null
            """)
        try await waitUntil("the edit is reported") { editor.hasPendingEdit }
    }
}

@MainActor
func waitUntil(
    _ what: String, timeout: Double = 10, _ condition: () async throws -> Bool
) async throws {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if try await condition() { return }
        try await Task.sleep(for: .milliseconds(20))
    }
    XCTFail("timed out: \(what)")
}
