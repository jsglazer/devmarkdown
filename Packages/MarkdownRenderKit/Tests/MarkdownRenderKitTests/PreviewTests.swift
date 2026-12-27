import SwiftUI
import WebKit
import XCTest

@testable import MarkdownRenderKit

/// Renders documents through the real page in a WebView.
@MainActor
final class PreviewTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var window: NSWindow?

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mdview-kit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let png = try XCTUnwrap(
            Data(
                base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk"
                    + "+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        for name in ["a.png", "my image.png", "100%25.png"] {
            try png.write(to: folder.appendingPathComponent(name))
        }
        let outside = folder.appendingPathExtension("outside.png")
        try png.write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("leak.png"), withDestinationURL: outside)
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.removeItem(at: folder.appendingPathExtension("outside.png"))
    }

    private func waitUntil(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<200 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("timed out")
    }

    /// Shows `markdown` in a MarkdownView and returns its WebView once rendered.
    private func render(_ markdown: String) async throws -> WKWebView {
        let controller = MarkdownController()
        let view = MarkdownView(
            markdown: markdown, controller: controller, autoScrollMode: .none, customCSS: "",
            showLineNumbers: false, baseDir: folder)
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: 0, width: 600, height: 400), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        self.window = window
        var webView: WKWebView?
        try await waitUntil {
            webView = controller.coordinator?.webView
            guard let webView, !webView.isLoading else { return false }
            return try await self.bool(
                "!!window.setMarkdown && document.getElementById('content').children.length > 0",
                in: webView)
        }
        return try XCTUnwrap(webView)
    }

    private func bool(_ script: String, in webView: WKWebView) async throws -> Bool {
        try await webView.evaluateJavaScript("!!(\(script))") as? Bool ?? false
    }

    private func string(_ script: String, in webView: WKWebView) async throws -> String {
        try await webView.evaluateJavaScript("String(\(script))") as? String ?? ""
    }

    func testDocumentScriptsNeverRun() async throws {
        let webView = try await render(
            """
            <img src="x" onerror="window.pwned = 1"> <b onclick="window.pwned = 1">bold</b>

            <script>window.pwned = 1</script><iframe srcdoc="x"></iframe>
            <style>body { display: none }</style><form action="https://a.com"><input></form>
            <a href="javascript:window.pwned=1">js</a> <a href="file:///bin/ls">file</a>
            <a href="mdview-img://local/x.svg">img</a> <a href="https://a.com">web</a>

            <details><summary>More</summary>kept</details>
            """)
        try await Task.sleep(for: .milliseconds(300))
        let pwned = try await bool("window.pwned", in: webView)
        XCTAssertFalse(pwned)
        let bad = try await string(
            "document.querySelectorAll('#content :is(script, iframe, style, form, [onerror], "
                + "[onclick])').length", in: webView)
        XCTAssertEqual(bad, "0")
        let links = try await string(
            "Array.from(document.querySelectorAll('#content a[href]'), a => a.href)", in: webView)
        XCTAssertEqual(links, "https://a.com/")
        let kept = try await bool("document.querySelector('#content details summary')", in: webView)
        XCTAssertTrue(kept)
    }

    /// The policy must hold even if something got past the sanitizer.
    func testContentSecurityPolicyBlocksInlineScriptAndTheNetwork() async throws {
        let webView = try await render("text")
        _ = try await webView.evaluateJavaScript(
            """
            window.blocked = [];
            document.addEventListener('securitypolicyviolation',
                e => window.blocked.push(e.effectiveDirective));
            document.getElementById('content').innerHTML =
                '<img src="data:," onerror="window.pwned = 1"><img src="https://example.invalid/a.png">';
            const remote = document.createElement('script');
            remote.src = 'https://example.invalid/a.js';
            document.head.append(remote);
            0
            """)
        try await waitUntil {
            try await self.bool(
                "['script-src-attr', 'script-src-elem', 'img-src']"
                    + ".every(d => window.blocked.includes(d))", in: webView)
        }
        let pwned = try await bool("window.pwned", in: webView)
        XCTAssertFalse(pwned)
    }

    func testImagesLoadFromTheDocumentFolderOnly() async throws {
        let webView = try await render(
            """
            ![ok](a.png) ![ok](<my image.png>) ![ok](my%20image.png) ![ok](100%2525.png)
            <img alt="ok" src="a.png"> <img alt="ok" srcset="a.png 1x">
            ![no](leak.png)

            `![code](a.png)`
            """)
        try await waitUntil {
            try await self.bool("Array.from(document.images).every(i => i.complete)", in: webView)
        }
        let loaded = try await string(
            "Array.from(document.images, i => i.alt + (i.naturalWidth > 0))", in: webView)
        XCTAssertEqual(loaded, "oktrue,oktrue,oktrue,oktrue,oktrue,oktrue,nofalse")
        let code = try await string(
            "document.querySelector('#content code').textContent", in: webView)
        XCTAssertEqual(code, "![code](a.png)")
    }

    func testRenderingFeaturesSurviveSanitizing() async throws {
        let long = String(repeating: "let value = 1;\n", count: 2000)
        let webView = try await render(
            """
            ---
            title: T
            ---
            # Head

            - [x] done

            > [!note]- Title
            > body

            ==mark== $x^2$ and $$\\frac{a}{b}$$ and `<div>`

            ```
            \(long)```

            ```swift
            let value = 1
            ```
            """)
        for selector in [
            "pre.md-frontmatter strong", "h1#h-head[data-md-line]",
            "li input[type=checkbox][checked][disabled]",
            ".callout.callout-collapsed[data-callout=note] .callout-content", "mark",
            ".katex math semantics annotation", ".katex-display",
            "code.language-swift .hljs-keyword",
        ] {
            let found = try await bool(
                "document.querySelector('#content ' + \(jsLiteral(selector)))", in: webView)
            XCTAssertTrue(found, selector)
        }
        // Too long for language guessing: shown as plain text, complete.
        let plain = try await string(
            "Array.from(document.querySelectorAll('pre:not(.md-frontmatter) code'))"
                + ".filter(c => c.textContent.length > 20000 && !c.children.length).length",
            in: webView)
        XCTAssertEqual(plain, "1")
    }

    /// markdown-it 15 turned both of these off by default; render.js turns them back on.
    func testAddressesWithoutASchemeOrWithAUserNameAreLinked() async throws {
        let webView = try await render("See example.com and http://user:pw@host.com/p here.")
        let links = try await string(
            "Array.from(document.querySelectorAll('#content a'), a => a.getAttribute('href')).join(' ')",
            in: webView)
        XCTAssertEqual(links, "http://example.com http://user:pw@host.com/p")
    }

    func testEditorLoadsUnderItsPolicyAndKeepsText() async throws {
        let editor = EditorController(
            options: EditorOptions(
                lineNumbers: true, lineWrapping: true, fontFamily: "Menlo", fontSize: 14))
        let text = "# Hi\n<img src=x onerror=\"window.pwned = 1\">\n</script>'\"\\"
        editor.load(text: text)
        try await waitUntil {
            try await self.bool(
                "document.querySelector('.cm-content')?.textContent.includes('onerror')",
                in: editor.webView)
        }
        let pwned = try await bool("window.pwned", in: editor.webView)
        XCTAssertFalse(pwned)
        // CodeMirror's own styles must not be blocked.
        let display = try await string(
            "getComputedStyle(document.querySelector('.cm-editor')).display", in: editor.webView)
        XCTAssertEqual(display, "flex")
        let inline = try await bool(
            "(() => { const s = document.createElement('script'); s.textContent = 'window.pwned = 1';"
                + " document.body.append(s); return window.pwned; })()", in: editor.webView)
        XCTAssertFalse(inline)
    }

    /// What the highlight covers for each source line, as "TAG text", or "" for nothing.
    func testTheCurrentLineIsHighlighted() async throws {
        let markdown = """
            ---
            title: T
            ---
            # Head

            text
            - one
              - two
            - three

            | a | b |
            |---|---|
            | c | d |

            > [!note] Title
            > body

            ```swift
            let a = 1

            let b = 2
            ```
            """
        let webView = try await render(markdown)
        let covered = """
            (line => {
                window.setCurrentLine(line);
                const all = document.querySelectorAll('.md-current-line');
                if (all.length !== 1) return all.length ? 'several' : '';
                const el = all[0], css = getComputedStyle(el), box = el.getBoundingClientRect();
                const part = el.style.getPropertyValue('--md-current-height');
                if (!part) return el.tagName + ' ' + el.textContent.trim().replace(/\\s+/g, ' ');
                const top = parseFloat(el.style.getPropertyValue('--md-current-top'));
                const middle = box.top + el.clientTop + top + parseFloat(part) / 2;
                const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
                const range = document.createRange();
                let text = '', n;
                while ((n = walker.nextNode())) {
                    for (let i = 0; i < n.length; i++) {
                        range.setStart(n, i); range.setEnd(n, i + 1);
                        const r = range.getBoundingClientRect();
                        if (r.top <= middle && middle <= r.bottom) text += n.data[i];
                    }
                }
                return el.tagName + ' part ' + text.trim();
            })
            """
        let expected = [
            1: "PRE part title:T", 3: "H1 Head", 4: "", 5: "P text", 6: "LI part one",
            7: "LI two", 8: "LI three", 9: "", 10: "TR a b", 11: "", 12: "TR c d",
            14: "DIV 📝Title", 15: "P body", 17: "PRE let a = 1 let b = 2",
            18: "PRE part let a = 1", 19: "PRE part", 20: "PRE part let b = 2", 99: "", -1: "",
        ]
        for lineNumbers in [false, true] {
            _ = try await webView.evaluateJavaScript("window.setLineNumbers(\(lineNumbers)); 0")
            for (line, text) in expected.sorted(by: { $0.key < $1.key }) {
                // The gutter numbers are part of the text once they are on.
                if lineNumbers, !text.hasPrefix("PRE part") || line == 1 || line == 18 { continue }
                let found = try await string("(\(covered))(\(line))", in: webView)
                    .trimmingCharacters(in: .whitespaces)
                XCTAssertEqual(found, text, "line \(line), line numbers \(lineNumbers)")
            }
        }
        // It survives a re-render.
        _ = try await webView.evaluateJavaScript(
            "window.setLineNumbers(false); window.setCurrentLine(3);"
                + " window.setMarkdown('a\\n\\nb\\nc'); 0")
        let after = try await string(
            "document.querySelector('.md-current-line').textContent", in: webView)
        XCTAssertEqual(after, "b\nc")
    }

    func testEditorMovesLinesReportsTheCursorAndTogglesWrapping() async throws {
        var options = EditorOptions(
            lineNumbers: false, lineWrapping: true, fontFamily: "Menlo", fontSize: 14)
        let editor = EditorController(options: options)
        var cursorLines: [Int] = []
        editor.onCursorLine = { cursorLines.append($0) }
        editor.load(text: "a\nb\nc")
        try await waitUntil { cursorLines == [0] }
        editor.format(.moveLineDown)
        try await waitUntil { editor.text == "b\na\nc" }
        editor.format(.moveLineDown)
        try await waitUntil { editor.text == "b\nc\na" }
        editor.format(.moveLineUp)
        try await waitUntil { editor.text == "b\na\nc" }
        XCTAssertEqual(cursorLines, [0, 1, 2, 1])

        let wraps = "document.querySelector('.cm-content').classList.contains('cm-lineWrapping')"
        let before = try await bool(wraps, in: editor.webView)
        XCTAssertTrue(before)
        options.lineWrapping = false
        editor.setOptions(options)
        try await waitUntil { try await !self.bool(wraps, in: editor.webView) }
    }

    /// Real key events, which carry the arrow keys' extra flags; each must move the line once.
    func testControlOptionArrowsMoveTheLine() async throws {
        let editor = EditorController(
            options: EditorOptions(
                lineNumbers: false, lineWrapping: true, fontFamily: "Menlo", fontSize: 14))
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: 0, width: 300, height: 200), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = editor.webView
        window.orderBack(nil)
        self.window = window
        editor.load(text: "a\nb\nc")
        try await waitUntil {
            try await self.bool("document.querySelector('.cm-content')", in: editor.webView)
        }
        editor.focus()
        func press(_ key: Int, _ code: UInt16) throws -> Bool {
            let characters = String(try XCTUnwrap(UnicodeScalar(key)))
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero,
                    modifierFlags: [.control, .option, .numericPad, .function], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
            return window.performKeyEquivalent(with: event)
        }
        XCTAssertTrue(try press(NSDownArrowFunctionKey, 125))
        try await waitUntil { editor.text == "b\na\nc" }
        XCTAssertTrue(try press(NSUpArrowFunctionKey, 126))
        try await waitUntil { editor.text == "a\nb\nc" }
    }

    func testOnlyTheBundledPageMayBeNavigatedTo() throws {
        let page = try XCTUnwrap(RenderResources.templateURL)
        let anchor = try XCTUnwrap(URL(string: page.absoluteString + "#part"))
        let query = try XCTUnwrap(URL(string: page.absoluteString + "?x"))
        XCTAssertTrue(RenderResources.isPage(page, page))
        XCTAssertTrue(RenderResources.isPage(anchor, page))
        XCTAssertFalse(RenderResources.isPage(query, page))
        XCTAssertFalse(
            RenderResources.isPage(URL(fileURLWithPath: "/tmp/render-template.html"), page))
    }
}
