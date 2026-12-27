import Foundation
import XCTest

@testable import MarkdownCore

final class CopiedPathTests: XCTestCase {
    func testHomeFolderIsWrittenShort() {
        let path = "/Users/me/big folder/a.md"
        XCTAssertEqual(
            CopiedPath.tilde.written(path, homeFolder: "/Users/me"), "~/big folder/a.md")
        XCTAssertEqual(
            CopiedPath.home.written(path, homeFolder: "/Users/me"), "$HOME/big folder/a.md")
        for style in [CopiedPath.tilde, .home] {
            XCTAssertEqual(
                style.written("/Users/men/a b.md", homeFolder: "/Users/me"), "/Users/men/a b.md")
        }
    }

    /// The same cases as DevFiles' own test, each checked in a real shell.
    func testShellPathsSurviveAShell() throws {
        for (path, written) in [
            ("/h", "~"),
            ("/h/Camera Uploads/Pano", "~/Camera\\ Uploads/Pano"),
            ("/h/~a/é (1)'s $x.txt", "~/\\~a/é\\ \\(1\\)\\'s\\ \\$x.txt"),
            ("/h/e\u{301}.md", "~/e\u{301}.md"),
            ("/other/a&b", "/other/a\\&b"),
            ("/~/a\nb", "/\\~/a$'\\n'b"),
        ] {
            XCTAssertEqual(CopiedPath.shell.written(path, homeFolder: "/h"), written)
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
            shell.arguments = ["-f"]
            shell.environment = ["HOME": "/h"]
            // Not as an argument: Process would decompose the accented letters.
            let input = Pipe()
            shell.standardInput = input
            let output = Pipe()
            shell.standardOutput = output
            try shell.run()
            input.fileHandleForWriting.write(Data("printf %s \(written)\n".utf8))
            try input.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            shell.waitUntilExit()
            XCTAssertEqual(data, Data(path.utf8), path)
        }
    }
}
