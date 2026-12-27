import Foundation

/// The ways Edit ▸ Copy Path can write a file's path. They match DevFiles' copy commands, so a path
/// copied in either app reads the same.
public enum CopiedPath: CaseIterable {
    /// `~/big folder/a.md`
    case tilde
    /// `$HOME/big folder/a.md`
    case home
    /// `~/big\ folder/a.md`, ready to paste in a shell
    case shell

    /// `path` written this way. A path outside `homeFolder` stays absolute.
    public func written(_ path: String, homeFolder: String = NSHomeDirectory()) -> String {
        let sign = self == .home ? "$HOME" : "~"
        // By byte: in a Swift String, "/" plus a combining mark is a single Character.
        let isInHome = path.utf8.starts(with: (homeFolder + "/").utf8)
        guard path == homeFolder || isInHome else {
            return self == .shell ? Self.escaped(path) : path
        }
        let rest = String(Substring(path.utf8.dropFirst(homeFolder.utf8.count)))
        return sign + (self == .shell ? Self.escaped(rest) : rest)
    }

    /// Puts a backslash before each character a shell could treat specially.
    private static func escaped(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                // A shell would drop an escaped line break.
                result += "$'\\n'"
                continue
            }
            let isPlain =
                scalar.properties.isAlphabetic || scalar.properties.numericType != nil
                || scalar.properties.generalCategory == .nonspacingMark
                || "_/.,:=@%+-".unicodeScalars.contains(scalar)
            if !isPlain { result += "\\" }
            result.unicodeScalars.append(scalar)
        }
        return result
    }
}
