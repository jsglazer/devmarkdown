import Foundation
import XCTest

@testable import MarkdownCore

/// Saving an edited file with mixed line endings must change only the edited lines.
final class LineEndingTests: XCTestCase {
    private func save(_ source: String, as edited: String) throws -> String {
        var file = try XCTUnwrap(MarkdownText(data: Data(source.utf8)))
        file.text = edited
        // swiftlint:disable:next optional_data_string_conversion - always valid UTF-8
        return String(decoding: file.encoded(), as: UTF8.self)
    }

    private func check(
        _ source: String, _ edited: String, _ expected: String, line: UInt = #line
    ) throws {
        // As bytes: `String` equality is by Character, and "\r\n" is a single one.
        XCTAssertEqual(
            Array(try save(source, as: edited).utf8), Array(expected.utf8),
            "\(source.debugDescription) → \(edited.debugDescription)", line: line)
    }

    func testUneditedMixedFilesRoundTrip() throws {
        for source in [
            "a\nb\r\nc\rd", "\r\n\n\r\r\n", "\n\r", "\r\r\n\n", "a\rb\nc\n", "\u{FEFF}a\r\nb\n",
        ] {
            let data = Data(source.utf8)
            XCTAssertEqual(
                MarkdownText(data: data)?.encoded(), data, source.debugDescription)
        }
    }

    func testEditsKeepTheOtherLines() throws {
        let source = "a\r\nb\nc\rd\r\ne"
        try check(source, "a\nB\nc\nd\ne", "a\r\nB\nc\rd\r\ne")  // change
        try check(source, "a\nc\nd\ne", "a\r\nc\rd\r\ne")  // delete
        try check(source, "a\nb\nnew\nc\nd\ne", "a\r\nb\nnew\nc\rd\r\ne")  // insert
        try check(source, "new\na\nb\nc\nd\ne", "new\r\na\r\nb\nc\rd\r\ne")  // insert at the top
        try check(source, "a\nb\nc\nd\ne\nf\n", "a\r\nb\nc\rd\r\ne\r\nf\r\n")  // add at the end
        try check(source, "a\nbc\nd\ne", "a\r\nbc\rd\r\ne")  // join
        try check("ab\r\nc\nd", "a\nb\nc\nd", "a\r\nb\r\nc\nd")  // split
        try check(source, "", "")
    }

    func testEditsFarApartKeepTheLinesBetween() throws {
        let count = 20_000
        var old = (0..<count).map { "line \($0)" }
        let ends = (0..<count).map { ["\n", "\r\n", "\r"][$0 % 3] }
        let source = zip(old, ends).map { $0 + $1 }.joined()
        var expected = zip(old, ends).map { $0 + $1 }
        // Insert near the top, delete near the bottom: every line between moves by one.
        old.remove(at: count - 5)
        old.insert("new", at: 4)
        expected.remove(at: count - 5)
        expected.insert("new\n", at: 4)  // line 3 ends in "\n"
        let start = Date()
        XCTAssertEqual(
            Array(try save(source, as: old.map { $0 + "\n" }.joined()).utf8),
            Array(expected.joined().utf8))
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    /// A lone CR and an LF that end up side by side must not turn into one CRLF.
    func testSaveNeverMergesLineBreaks() throws {
        try check("a\rb\nc", "a\n\nc", "a\r\rc")
    }

    /// Random edits of random mixed files: reopening always gives the text that was saved.
    func testReopenedTextIsTheSavedText() throws {
        var generator = SystemRandomNumberGenerator()
        let pieces = ["a", "b", "", "\n", "\r\n", "\r", "\u{34D}", "é"]
        func random(_ length: Int) -> String {
            (0..<length).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
        }
        for _ in 0..<5_000 {
            let source = random(12)
            let edited = MarkdownText.normalized(random(12))
            let saved = try save(source, as: edited)
            let reopened = MarkdownText(data: Data(saved.utf8))?.text
            XCTAssertEqual(
                reopened.map { Array($0.utf8) }, Array(edited.utf8),
                "\(source.debugDescription) → \(edited.debugDescription)")
        }
    }
}
