import Foundation

/// Column alignment of a Markdown table, taken from its delimiter row
/// (`:---`, `:---:`, `---:`).
enum MarkdownTableAlignment: Equatable {
    case leading
    case center
    case trailing
}

/// A GFM pipe table: header, alignments and body rows, already trimmed to the
/// header's column count.
struct MarkdownTable: Equatable {
    let header: [String]
    let alignments: [MarkdownTableAlignment]
    let rows: [[String]]
}

/// Markdown in blocks, without SwiftUI: both the file preview and the agent's
/// answer in the chat interpret it. It covers the usual parts of a README and
/// of an answer (headings, paragraphs, lists, task lists, quotes, tables and
/// code blocks); the inline text is interpreted afterwards by `AttributedString`.
enum MarkdownBlock: Equatable {
    case heading(Int, String)
    case paragraph(String)
    case bullet(Int, String)
    case taskItem(Int, Bool, String)
    case numbered(Int, String, String)
    case rule
    case quote(String)
    case table(MarkdownTable)
    case code(String?, String)

    static func parse(_ text: String) -> [MarkdownBlock] {
        let lines = text.components(separatedBy: "\n").map { line in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
        var blocks: [MarkdownBlock] = []
        var paragraph: [(text: String, hardBreak: Bool)] = []
        var code: [String] = []
        var codeLanguage = ""
        var fence: MarkdownFence?
        var index = 0

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            var joined = ""
            for (offset, piece) in paragraph.enumerated() {
                joined += piece.text
                if offset < paragraph.count - 1 {
                    joined += piece.hardBreak ? "\n" : " "
                }
            }
            blocks.append(.paragraph(joined))
            paragraph.removeAll(keepingCapacity: true)
        }

        func flushCode() {
            guard !code.isEmpty else { return }
            let language = codeLanguage.trimmingCharacters(in: .whitespaces)
            blocks.append(.code(language.isEmpty ? nil : language, code.joined(separator: "\n")))
            code.removeAll(keepingCapacity: true)
            codeLanguage = ""
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let activeFence = fence {
                if closesFence(trimmed, fence: activeFence) {
                    flushCode()
                    fence = nil
                } else {
                    code.append(line)
                }
                index += 1
                continue
            }

            if let opening = openingFence(trimmed) {
                flushParagraph()
                fence = opening.fence
                codeLanguage = opening.language
                index += 1
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            if let heading = heading(from: trimmed) {
                flushParagraph()
                blocks.append(heading)
                index += 1
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }

            if let item = numbered(from: line) {
                flushParagraph()
                blocks.append(item)
                index += 1
                continue
            }

            if let item = bullet(from: line) {
                flushParagraph()
                blocks.append(item)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoted: [String] = []
                while index < lines.count {
                    let quoteLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard quoteLine.hasPrefix(">") else { break }
                    var content = String(quoteLine.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoted.append(content)
                    index += 1
                }
                blocks.append(.quote(quoted.joined(separator: "\n")))
                continue
            }

            if let parsed = table(at: index, in: lines) {
                flushParagraph()
                blocks.append(.table(parsed.table))
                index = parsed.next
                continue
            }

            // An indented line under a list item belongs to that item instead
            // of becoming a separate paragraph.
            let indented = line.hasPrefix(" ") || line.hasPrefix("\t")
            if paragraph.isEmpty, indented, appendContinuation(trimmed, to: &blocks) {
                index += 1
                continue
            }

            paragraph.append(paragraphPiece(trimmed: trimmed, raw: line))
            index += 1
        }

        flushParagraph()
        flushCode()
        return blocks
    }

    // MARK: - Lines

    private struct MarkdownFence {
        let character: Character
        let length: Int
    }

    private static func openingFence(
        _ trimmed: String
    ) -> (fence: MarkdownFence, language: String)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let marker = trimmed.prefix { $0 == first }
        guard marker.count >= 3 else { return nil }
        let info = trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
        // A backtick fence's info string cannot carry another backtick.
        if first == "`", info.contains("`") { return nil }
        let language = info.split(whereSeparator: { $0 == " " || $0 == "\t" })
            .first
            .map(String.init) ?? ""
        return (MarkdownFence(character: first, length: marker.count), language)
    }

    private static func closesFence(_ trimmed: String, fence: MarkdownFence) -> Bool {
        guard trimmed.first == fence.character else { return false }
        let marker = trimmed.prefix { $0 == fence.character }
        guard marker.count >= fence.length else { return false }
        return trimmed.dropFirst(marker.count).allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// Two trailing spaces or a trailing backslash break the paragraph line
    /// instead of joining it with the next one.
    private static func paragraphPiece(
        trimmed: String,
        raw: String
    ) -> (text: String, hardBreak: Bool) {
        let trailingSpaces = raw.reversed().prefix { $0 == " " }.count
        if trailingSpaces >= 2 {
            return (trimmed, true)
        }
        if trimmed.hasSuffix("\\"), !trimmed.hasSuffix("\\\\") {
            let text = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
            return (text, true)
        }
        return (trimmed, false)
    }

    private static func appendContinuation(
        _ text: String,
        to blocks: inout [MarkdownBlock]
    ) -> Bool {
        guard let last = blocks.last else { return false }
        switch last {
        case .bullet(let level, let existing):
            blocks[blocks.count - 1] = .bullet(level, joinContinuation(existing, text))
            return true
        case .taskItem(let level, let checked, let existing):
            blocks[blocks.count - 1] = .taskItem(level, checked, joinContinuation(existing, text))
            return true
        case .numbered(let level, let marker, let existing):
            blocks[blocks.count - 1] = .numbered(level, marker, joinContinuation(existing, text))
            return true
        default:
            return false
        }
    }

    private static func joinContinuation(_ existing: String, _ text: String) -> String {
        existing.isEmpty ? text : existing + " " + text
    }

    // MARK: - Blocks

    private static func heading(from line: String) -> MarkdownBlock? {
        let hashes = line.prefix { $0 == "#" }
        guard !hashes.isEmpty, hashes.count <= 6 else { return nil }
        let rest = line.dropFirst(hashes.count)
        guard rest.first == " " else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return .heading(hashes.count, title)
    }

    /// Ordered lists: `1. text` or `1) text`.
    private static func numbered(from line: String) -> MarkdownBlock? {
        var indent = 0
        var index = line.startIndex
        while index < line.endIndex, line[index] == " " {
            indent += 1
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return nil }

        let rest = line[index...]
        let digits = rest.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }

        let after = rest.dropFirst(digits.count)
        guard after.hasPrefix(". ") || after.hasPrefix(") ") else { return nil }

        let text = String(after.dropFirst(2))
        return .numbered(indent / 2, String(digits) + ".", text)
    }

    /// Unordered lists: `-`, `*` or `+`, with `- [ ]` / `- [x]` task items.
    private static func bullet(from line: String) -> MarkdownBlock? {
        var indent = 0
        var index = line.startIndex
        while index < line.endIndex, line[index] == " " {
            indent += 1
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return nil }

        let rest = line[index...]
        let markers = ["- ", "* ", "+ "]
        for marker in markers where rest.hasPrefix(marker) {
            let level = indent / 2
            let text = String(rest.dropFirst(marker.count))
            if let task = taskItem(level: level, text: text) {
                return task
            }
            return .bullet(level, text)
        }
        return nil
    }

    private static func taskItem(level: Int, text: String) -> MarkdownBlock? {
        for (marker, checked) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)]
        where text.hasPrefix(marker) {
            return .taskItem(level, checked, String(text.dropFirst(marker.count)))
        }
        return nil
    }

    // MARK: - Tables

    /// Recognises a header row followed by its delimiter row, then collects
    /// body rows until a blank line or a line without pipes.
    private static func table(
        at index: Int,
        in lines: [String]
    ) -> (table: MarkdownTable, next: Int)? {
        guard index + 1 < lines.count else { return nil }
        guard let header = tableCells(lines[index]), !header.isEmpty else { return nil }
        guard let delimiter = tableCells(lines[index + 1]),
              let alignments = tableAlignments(delimiter),
              alignments.count == header.count else { return nil }

        var rows: [[String]] = []
        var cursor = index + 2
        while cursor < lines.count {
            let line = lines[cursor]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { break }
            if openingFence(trimmed) != nil { break }
            guard let cells = tableCells(line) else { break }
            rows.append(normalized(cells, columns: header.count))
            cursor += 1
        }
        return (MarkdownTable(header: header, alignments: alignments, rows: rows), cursor)
    }

    /// Splits a table row on pipes outside code spans and escaped `\|`, then
    /// drops the optional outer pipes.
    private static func tableCells(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        let characters = Array(trimmed)
        var cells: [String] = []
        var current = ""
        var sawPipe = false
        var endedWithPipe = false
        var codeTicks = 0
        var index = 0

        while index < characters.count {
            let character = characters[index]

            if character == "\\", index + 1 < characters.count {
                let next = characters[index + 1]
                if next == "|" {
                    current.append("|")
                    endedWithPipe = false
                    index += 2
                    continue
                }
                if next == "\\" {
                    current.append("\\\\")
                    endedWithPipe = false
                    index += 2
                    continue
                }
            }

            if character == "`" {
                var run = 0
                while index + run < characters.count, characters[index + run] == "`" {
                    run += 1
                }
                if codeTicks == 0 {
                    codeTicks = run
                } else if codeTicks == run {
                    codeTicks = 0
                }
                current.append(String(repeating: "`", count: run))
                endedWithPipe = false
                index += run
                continue
            }

            if character == "|", codeTicks == 0 {
                sawPipe = true
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                endedWithPipe = true
                index += 1
                continue
            }

            current.append(character)
            endedWithPipe = false
            index += 1
        }

        guard sawPipe else { return nil }
        cells.append(current.trimmingCharacters(in: .whitespaces))

        if trimmed.hasPrefix("|"), let first = cells.first, first.isEmpty {
            cells.removeFirst()
        }
        if endedWithPipe, let last = cells.last, last.isEmpty {
            cells.removeLast()
        }
        return cells.isEmpty ? nil : cells
    }

    private static func tableAlignments(_ cells: [String]) -> [MarkdownTableAlignment]? {
        guard !cells.isEmpty else { return nil }
        var alignments: [MarkdownTableAlignment] = []
        for cell in cells {
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }

            let leading = trimmed.hasPrefix(":")
            let trailing = trimmed.hasSuffix(":")
            var dashes = trimmed
            if leading { dashes = String(dashes.dropFirst()) }
            if trailing { dashes = String(dashes.dropLast()) }
            guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }

            if leading && trailing {
                alignments.append(.center)
            } else if trailing {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    private static func normalized(_ cells: [String], columns: Int) -> [String] {
        if cells.count >= columns {
            return Array(cells.prefix(columns))
        }
        return cells + Array(repeating: "", count: columns - cells.count)
    }
}
