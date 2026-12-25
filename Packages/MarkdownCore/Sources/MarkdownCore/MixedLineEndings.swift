/// The line endings of a file that uses more than one kind, so that saving an edit changes only the
/// lines that were edited.
///
/// Endings are matched to the edited text when it is written, always against the file as it was
/// read. An edit that is undone therefore gets its original endings back.
struct MixedLineEndings: Equatable {
    private typealias Line = ArraySlice<UInt8>
    private typealias Ending = MarkdownText.LineEnding

    /// The text as read, with every break turned into `\n`.
    private let original: String
    /// The ending of each line of `original` but the last, which has none.
    private let endings: [MarkdownText.LineEnding]

    /// Nil when every line break in `source` is of the same kind.
    init?(source: String, normalized: String) {
        var found: [MarkdownText.LineEnding] = []
        var afterReturn = false
        for byte in source.utf8 {
            if byte == 0x0D {
                found.append(.cr)
            } else if byte == 0x0A {
                if afterReturn { found[found.count - 1] = .crlf } else { found.append(.lf) }
            }
            afterReturn = byte == 0x0D
        }
        guard let first = found.first, found.contains(where: { $0 != first }) else { return nil }
        original = normalized
        endings = found
    }

    /// The bytes of `text`, each line with the ending it had in the file. A new line gets the
    /// ending of the line above it, and `fallback` when it is the first.
    func encoded(_ text: String, fallback: MarkdownText.LineEnding) -> [UInt8] {
        let lines = Self.lines(of: text)
        let matched = endings(for: lines)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.utf8.count + lines.count)
        var ending = fallback
        for (index, line) in lines.enumerated() {
            bytes += line
            guard index < lines.count - 1 else { break }
            ending = matched[index] ?? ending
            // A lone CR, an empty line and an LF would be read back as a single CRLF.
            if ending == .lf, line.isEmpty, bytes.last == 0x0D { ending = .cr }
            bytes += Array(ending.rawValue.utf8)
        }
        return bytes
    }

    private static func lines(of text: String) -> [ArraySlice<UInt8>] {
        Array(text.utf8).split(separator: 0x0A, omittingEmptySubsequences: false)
    }

    // MARK: - Matching

    /// The original ending of each of `lines`, or nil for a line that wasn't in the file.
    private func endings(for lines: [Line]) -> [Ending?] {
        let old = Self.lines(of: original)
        var result = [Ending?](repeating: nil, count: lines.count)

        // Lines that occur once on each side and in the same order split the text into parts that
        // are matched on their own. This stays fast for a large file with edits far apart.
        let changed = Self.changedRange(
            old, lines, oldRange: old.indices, newRange: lines.indices)
        let (start, oldEnd, newEnd) = (changed.matched, changed.oldEnd, changed.newEnd)
        for index in 0..<start { result[index] = ending(at: index) }
        for offset in 0..<(lines.count - newEnd) {
            result[newEnd + offset] = ending(at: oldEnd + offset)
        }
        var oldStart = start
        var newStart = start
        let anchors = Self.anchors(old, lines, oldRange: start..<oldEnd, newRange: start..<newEnd)
        for anchor in anchors + [(old: oldEnd, new: newEnd)] {
            matchPart(
                old, lines, oldRange: oldStart..<anchor.old, newRange: newStart..<anchor.new,
                into: &result)
            guard anchor.new < newEnd else { break }
            result[anchor.new] = ending(at: anchor.old)
            oldStart = anchor.old + 1
            newStart = anchor.new + 1
        }
        return result
    }

    private func ending(at line: Int) -> Ending? { line < endings.count ? endings[line] : nil }

    /// Matches equal lines at both ends of a part and pairs up the changed ones in between.
    private func matchPart(
        _ old: [Line], _ new: [Line], oldRange: Range<Int>, newRange: Range<Int>,
        into result: inout [Ending?]
    ) {
        let changed = Self.changedRange(
            old, new, oldRange: oldRange, newRange: newRange)
        let (matched, oldEnd, newEnd) = (changed.matched, changed.oldEnd, changed.newEnd)
        for offset in 0..<matched {
            result[newRange.lowerBound + offset] = ending(at: oldRange.lowerBound + offset)
        }
        for offset in 0..<(newRange.upperBound - newEnd) {
            result[newEnd + offset] = ending(at: oldEnd + offset)
        }
        let changedOld = (oldRange.lowerBound + matched)..<oldEnd
        let changedNew = (newRange.lowerBound + matched)..<newEnd
        for (oldLine, newLine) in zip(changedOld, changedNew) {
            result[newLine] = ending(at: oldLine)
        }
        // Joining lines keeps the last one's break; splitting a line gives its break to the end.
        if let oldLast = changedOld.last, let newLast = changedNew.last {
            result[newLast] = ending(at: oldLast)
        }
    }

    /// What is left of two ranges after the lines that are equal at both of their ends.
    private struct ChangedRange {
        /// How many lines are equal at the start.
        let matched: Int
        /// Where the equal lines at the end begin.
        let oldEnd: Int
        let newEnd: Int
    }

    private static func changedRange(
        _ old: [Line], _ new: [Line], oldRange: Range<Int>, newRange: Range<Int>
    ) -> ChangedRange {
        let shorter = min(oldRange.count, newRange.count)
        var matched = 0
        while matched < shorter,
            old[oldRange.lowerBound + matched] == new[newRange.lowerBound + matched]
        { matched += 1 }
        var oldEnd = oldRange.upperBound
        var newEnd = newRange.upperBound
        while oldEnd > oldRange.lowerBound + matched, newEnd > newRange.lowerBound + matched,
            old[oldEnd - 1] == new[newEnd - 1]
        {
            oldEnd -= 1
            newEnd -= 1
        }
        return ChangedRange(matched: matched, oldEnd: oldEnd, newEnd: newEnd)
    }

    /// The longest run of lines, in order on both sides, that occur exactly once in each range.
    private static func anchors(
        _ old: [Line], _ new: [Line], oldRange: Range<Int>, newRange: Range<Int>
    ) -> [(old: Int, new: Int)] {
        guard !oldRange.isEmpty, !newRange.isEmpty else { return [] }
        let oldLines = uniqueLines(old, in: oldRange)
        let newLines = uniqueLines(new, in: newRange)
        let pairs = newRange.compactMap { index -> (old: Int, new: Int)? in
            guard newLines[new[index]] == index, let match = oldLines[new[index]], match >= 0
            else { return nil }
            return (match, index)
        }

        // Longest increasing subsequence of the old positions.
        var tails: [Int] = []
        var previous = [Int](repeating: -1, count: pairs.count)
        for index in pairs.indices {
            var low = 0
            var high = tails.count
            while low < high {
                let middle = (low + high) / 2
                if pairs[tails[middle]].old < pairs[index].old {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            if low > 0 { previous[index] = tails[low - 1] }
            if low == tails.count { tails.append(index) } else { tails[low] = index }
        }
        var run: [(old: Int, new: Int)] = []
        var next = tails.last ?? -1
        while next >= 0 {
            run.append(pairs[next])
            next = previous[next]
        }
        return run.reversed()
    }

    /// Each line's index, or -1 for a line that occurs more than once.
    private static func uniqueLines(_ lines: [Line], in range: Range<Int>) -> [Line: Int] {
        var found: [Line: Int] = [:]
        for index in range { found[lines[index]] = found[lines[index]] == nil ? index : -1 }
        return found
    }
}
