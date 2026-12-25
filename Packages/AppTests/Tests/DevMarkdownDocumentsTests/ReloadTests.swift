import AppKit
import XCTest

@testable import DevMarkdownDocuments

/// A file changed by another program is reloaded, but never over unsaved edits.
@MainActor
final class ReloadTests: XCTestCase {
    private var file: OpenFile?

    override func tearDown() async throws {
        try file?.close()
        file = nil
    }

    private func open(_ text: String) throws -> OpenFile {
        let opened = try OpenFile(text)
        file = opened
        return opened
    }

    /// Longer than the monitor needs to notice a change and act on it.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }

    func testOutsideChangeIsReloaded() async throws {
        let file = try open("one")
        try file.writeOutside("two")
        try await waitUntil("reload") { file.document.text == "two" }
        XCTAssertFalse(file.document.isDocumentEdited)
    }

    func testReplacedFileIsReloadedAndStillFollowed() async throws {
        let file = try open("one")
        try file.writeOutside("two", atomically: true)
        try await waitUntil("first reload") { file.document.text == "two" }
        try await settle()
        try Data("three".utf8).write(to: file.url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: file.url.path)
        try await waitUntil("second reload") { file.document.text == "three" }
    }

    func testUnsavedEditsAreNeverReplaced() async throws {
        let file = try open("one")
        file.document.text = "mine"
        file.document.updateChangeCount(.changeDone)
        try file.writeOutside("theirs")
        try await settle()
        NotificationCenter.default.post(
            name: NSApplication.didBecomeActiveNotification, object: NSApp)
        try await settle()
        XCTAssertEqual(file.document.text, "mine")
        XCTAssertTrue(file.document.isDocumentEdited)
    }

    /// The text of the last keystrokes is still in the page, but they already count as an edit.
    func testEditStillInThePageIsNeverReplaced() async throws {
        let file = try open("one")
        let editor = try await file.loadEditor()
        try await file.editWithoutDelivering(editor)
        try file.writeOutside("theirs")
        try await settle()
        XCTAssertEqual(file.document.text, "one")
        XCTAssertTrue(editor.hasPendingEdit)
    }

    func testOwnSaveIsNotReloaded() async throws {
        let file = try open("one")
        let reads = file.document.readCount
        file.document.text = "two"
        file.document.updateChangeCount(.changeDone)
        file.document.save(nil)
        try await waitUntil("save") { file.onDisk == "two" }
        try await settle()
        XCTAssertEqual(file.document.readCount, reads)
    }

    func testClosedWindowStopsFollowing() async throws {
        let file = try open("one")
        file.model.close()
        try file.writeOutside("two")
        try await settle()
        XCTAssertEqual(file.document.text, "one")
    }

    /// Reloaded text reaches an open editor and doesn't count as an edit.
    func testReloadReachesTheEditor() async throws {
        let file = try open("one")
        let editor = try await file.loadEditor()
        file.model.documentTextChanged("two")
        XCTAssertEqual(editor.text, "two")
        try await waitUntil("the page shows it") {
            let text = try await editor.webView.evaluateJavaScript(
                "document.querySelector('.cm-content').textContent")
            return text as? String == "two"
        }
        XCTAssertFalse(editor.hasPendingEdit)
        XCTAssertFalse(file.document.isDocumentEdited)
    }
}
