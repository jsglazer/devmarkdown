import Foundation

// build.sh compiles MarkdownCore's sources into the same module, where there is nothing to import.
#if canImport(MarkdownCore)
    import MarkdownCore
#endif

/// Exercises MarkdownText (reading and writing a document) and the WebView handoff.
///
/// Invariants checked:
///   - The text given to the editor never contains a carriage return.
///   - An unedited file is written back byte for byte, whatever its line endings.
///   - Saving and reopening gives the same text, also after an edit.
///   - jsLiteral produces a literal that decodes to the same text (macOS only).
public func fuzzDocument(_ start: UnsafePointer<UInt8>, _ count: Int) -> CInt {
    let data = Data(bytes: start, count: count)
    guard let document = MarkdownText(data: data) else { return 0 }

    precondition(!document.text.utf8.contains(0x0D), "carriage return left in text")
    let saved = document.encoded()
    precondition(saved == data, "round-trip mismatch")

    // Swapping the two halves inserts, deletes, splits and joins lines.
    let middle = document.text.unicodeScalars.count / 2
    var edited = document
    edited.text = String(document.text.unicodeScalars.dropFirst(middle))
    edited.text.unicodeScalars.append(contentsOf: document.text.unicodeScalars.prefix(middle))
    let reopened = MarkdownText(data: edited.encoded())
    // A byte-order mark moved to the front is read as the file's own.
    if edited.hasByteOrderMark || edited.text.unicodeScalars.first != "\u{FEFF}" {
        precondition(
            reopened?.text.utf8.elementsEqual(edited.text.utf8) == true, "reopened text differs")
    }

    // macOS only: on Linux this would test that platform's JSON code, which the app never runs and
    // which fails on a string starting with a combining mark (U+0368).
    #if canImport(Darwin)
        let literal = Data(jsLiteral(document.text).utf8)
        precondition((try? JSONDecoder().decode(String.self, from: literal)) == document.text)
    #endif
    return 0
}
