import AppKit
import XCTest

@testable import DevMarkdownDocuments

/// Whatever starts a save, the file must get the editor's last keystrokes.
@MainActor
final class SaveFlushTests: XCTestCase {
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

    func testSaveIncludesTheLastEdit() async throws {
        let file = try open("text")
        let editor = try await file.loadEditor()
        try await file.editWithoutDelivering(editor)
        XCTAssertEqual(file.document.text, "text", "the edit is still in the page")
        XCTAssertTrue(file.document.isDocumentEdited, "marked edited before the text arrives")

        file.document.save(nil)
        try await waitUntil("the file is saved") { file.onDisk != "text" }
        XCTAssertEqual(file.onDisk, "****text")
        try await waitUntil("the document is clean") { !file.document.isDocumentEdited }
    }

    func testAutosaveIncludesTheLastEdit() async throws {
        let file = try open("text")
        let editor = try await file.loadEditor()
        try await file.editWithoutDelivering(editor)

        let saved = expectation(description: "autosaved")
        file.document.autosave(withImplicitCancellability: false) { error in
            XCTAssertNil(error)
            saved.fulfill()
        }
        await fulfillment(of: [saved], timeout: 10)
        XCTAssertEqual(file.onDisk, "****text")
    }

    func testClosingIncludesTheLastEdit() async throws {
        let file = try open("text")
        let editor = try await file.loadEditor()
        try await file.editWithoutDelivering(editor)

        let answer = CloseAnswer()
        file.document.canClose(
            withDelegate: answer,
            shouldClose: #selector(CloseAnswer.document(_:shouldClose:contextInfo:)),
            contextInfo: nil)
        try await waitUntil("closing is decided") { answer.shouldClose != nil }
        XCTAssertEqual(answer.shouldClose, true)
        XCTAssertEqual(file.onDisk, "****text")
    }

    /// AppKit writes the file later in the quit; by then the document must have the edit.
    func testQuittingHandsOverTheLastEdit() async throws {
        let file = try open("text")
        let editor = try await file.loadEditor()
        try await file.editWithoutDelivering(editor)

        let answer = CloseAnswer()
        NSDocumentController.shared.reviewUnsavedDocuments(
            withAlertTitle: nil, cancellable: false, delegate: answer,
            didReviewAllSelector: #selector(
                CloseAnswer.controller(_:didReviewAll:contextInfo:)),
            contextInfo: nil)
        try await waitUntil("quitting is decided") { answer.shouldClose != nil }
        XCTAssertEqual(answer.shouldClose, true)
        XCTAssertEqual(file.document.text, "****text")
        XCTAssertFalse(editor.hasPendingEdit)
        XCTAssertTrue(file.document.isDocumentEdited)
    }

    /// Another window's unfinished edit is left alone.
    func testSaveOnlyWaitsForItsOwnDocument() async throws {
        let file = try open("text")
        let other = try OpenFile("other")
        defer { try? other.close() }
        let editor = try await other.loadEditor()
        try await other.editWithoutDelivering(editor)

        file.document.text = "changed"
        file.document.updateChangeCount(.changeDone)
        file.document.save(nil)
        try await waitUntil("the file is saved") { file.onDisk == "changed" }
        XCTAssertTrue(editor.hasPendingEdit)
        XCTAssertEqual(other.onDisk, "other")
    }

    /// A page that has stopped responding must not block the save for good.
    func testSaveGoesAheadWhenThePageHangs() async throws {
        let file = try open("text")
        let editor = try await file.loadEditor()
        try await file.editWithoutDelivering(editor)
        _ = try await editor.webView.evaluateJavaScript(
            """
            window.mdeditTakePending = () => {
                const end = Date.now() + 8000;
                while (Date.now() < end) {}
                return null;
            };
            null
            """)
        file.document.text = "typed earlier"
        file.document.save(nil)
        try await waitUntil("the file is saved", timeout: 6) { file.onDisk != "text" }
        XCTAssertEqual(file.onDisk, "typed earlier")
    }
}

private final class CloseAnswer: NSObject {
    var shouldClose: Bool?

    @objc func document(
        _ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?
    ) { self.shouldClose = shouldClose }

    @objc func controller(
        _ controller: NSDocumentController, didReviewAll: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) { shouldClose = didReviewAll }
}
