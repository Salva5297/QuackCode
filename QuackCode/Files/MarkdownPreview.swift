import SwiftUI
import UIKit

/// Preview of a Markdown file. It covers the usual parts of a README
/// (headings, paragraphs, lists, task lists, quotes, tables and code blocks)
/// without external libraries; the inline text is interpreted with
/// `AttributedString`'s own Markdown and code blocks are highlighted with the
/// viewer's highlighter.
struct MarkdownPreview: View {
    let text: String

    private let blocks: [MarkdownBlock]
    /// Keeps the block being read in view when the screen rotates.
    @State private var scrollPosition = ScrollPosition(idType: Int.self, edge: .top)

    init(text: String) {
        self.text = text
        self.blocks = MarkdownBlock.parse(text)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { item in
                    MarkdownBlockView(block: item.element)
                        .id(item.offset)
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .textSelection(.enabled)
        }
        .scrollPosition($scrollPosition)
    }
}

/// A Markdown block. Both a file preview and the agent's answer in the chat
/// share it, and the chat draws it without its own container.
struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(OCTheme.mono(headingSize(level), weight: .semibold))
                .foregroundStyle(OCTheme.textBright)
                .padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)

        case .paragraph(let text):
            Text(inline(text))
                .font(OCTheme.mono(12))
                .foregroundStyle(OCTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

        case .bullet(let level, let text):
            HStack(alignment: .top, spacing: 6) {
                Text("•")
                    .font(OCTheme.mono(12))
                    .foregroundStyle(OCTheme.textMuted)
                Text(inline(text))
                    .font(OCTheme.mono(12))
                    .foregroundStyle(OCTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(level) * 14)

        case .taskItem(let level, let checked, let text):
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(checked ? OCTheme.green : OCTheme.textMuted)
                    .frame(width: 14, height: 16, alignment: .center)
                    .accessibilityLabel(checked ? L("Hecho", "Done") : L("Pendiente", "Pending"))
                Text(inline(text))
                    .font(OCTheme.mono(12))
                    .foregroundStyle(checked ? OCTheme.textSecondary : OCTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(level) * 14)

        case .numbered(let level, let marker, let text):
            HStack(alignment: .top, spacing: 6) {
                Text(marker)
                    .font(OCTheme.mono(12, weight: .medium))
                    .foregroundStyle(OCTheme.textMuted)
                Text(inline(text))
                    .font(OCTheme.mono(12))
                    .foregroundStyle(OCTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(level) * 14)

        case .rule:
            Rectangle()
                .fill(OCTheme.border)
                .frame(height: 1)
                .padding(.vertical, 4)

        case .quote(let text):
            Text(inline(text))
                .font(OCTheme.mono(12))
                .italic()
                .foregroundStyle(OCTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(OCTheme.border)
                        .frame(width: 2)
                }

        case .table(let table):
            MarkdownTableView(table: table)

        case .code(let language, let text):
            MarkdownCodeBlock(text: text, language: language)
        }
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 18
        case 2: return 15
        case 3: return 13
        default: return 12
        }
    }

    private func inline(_ value: String) -> AttributedString {
        markdownInline(value)
    }
}

/// Parses inline Markdown for paragraphs, headings, list items and table
/// cells. Links take the accent and inline code the amber of the code blocks,
/// so both stand apart from the running text in the monospaced face.
private func markdownInline(_ value: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace
    )
    var attributed = (try? AttributedString(markdown: markdownImageFallback(value), options: options))
        ?? AttributedString(value)

    var codeRanges: [Range<AttributedString.Index>] = []
    var linkRanges: [Range<AttributedString.Index>] = []
    for run in attributed.runs {
        if run.inlinePresentationIntent?.contains(.code) == true {
            codeRanges.append(run.range)
        } else if run.link != nil {
            linkRanges.append(run.range)
        }
    }
    for range in codeRanges {
        attributed[range].foregroundColor = OCTheme.amber
    }
    for range in linkRanges {
        attributed[range].foregroundColor = OCTheme.accent
    }
    return attributed
}

/// SwiftUI's `Text` cannot draw an image from inline Markdown: turn
/// `![alt](url)` into a link with its description (or its address) so the
/// content stays visible and tappable instead of disappearing.
private func markdownImageFallback(_ value: String) -> String {
    guard value.contains("![") else { return value }
    let characters = Array(value)
    var result = ""
    var index = 0
    var codeTicks = 0

    while index < characters.count {
        let character = characters[index]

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
            result.append(String(characters[index..<(index + run)]))
            index += run
            continue
        }

        if codeTicks == 0, character == "!", index + 1 < characters.count, characters[index + 1] == "[",
           let labelEnd = characters[(index + 2)...].firstIndex(of: "]"),
           labelEnd + 1 < characters.count, characters[labelEnd + 1] == "(",
           let urlEnd = characters[(labelEnd + 2)...].firstIndex(of: ")") {
            let alt = String(characters[(index + 2)..<labelEnd])
            let url = String(characters[(labelEnd + 2)..<urlEnd])
            let label = alt.isEmpty ? url : alt
            result += "[\(label)](\(url))"
            index = urlEnd + 1
            continue
        }

        result.append(character)
        index += 1
    }
    return result
}

/// A pipe table: columns are measured once from their plain text, aligned as
/// the delimiter row asks and wrapped at a readable width, inside a horizontal
/// scroll view so a wide table never cuts its cells off.
private struct MarkdownTableView: View {
    let table: MarkdownTable
    private let widths: [CGFloat]
    private let separators: [CGFloat]

    init(table: MarkdownTable) {
        self.table = table
        let headerFont = UIFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        let bodyFont = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        var widths: [CGFloat] = []
        for column in table.header.indices {
            var widest = MarkdownTableView.textWidth(table.header[column], font: headerFont)
            for row in table.rows where column < row.count {
                widest = max(widest, MarkdownTableView.textWidth(row[column], font: bodyFont))
            }
            widths.append(min(max(widest + 16, 48), 260))
        }
        self.widths = widths

        var separators: [CGFloat] = []
        var running: CGFloat = 0
        for width in widths.dropLast() {
            running += width
            separators.append(running)
        }
        self.separators = separators
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                row(table.header, isHeader: true)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { item in
                    OCDivider()
                    row(item.element, isHeader: false)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .fill(OCTheme.surface)
        )
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .stroke(OCTheme.border, lineWidth: 1)
        )
    }

    private func row(_ cells: [String], isHeader: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(table.header.indices, id: \.self) { column in
                let alignment = column < table.alignments.count
                    ? table.alignments[column]
                    : .leading
                Text(markdownInline(cell(cells, column)))
                    .font(OCTheme.mono(11, weight: isHeader ? .semibold : .regular))
                    .foregroundStyle(isHeader ? OCTheme.textBright : OCTheme.textPrimary)
                    .multilineTextAlignment(textAlignment(alignment))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .frame(width: widths[column], alignment: frameAlignment(alignment))
            }
        }
        .background(isHeader ? OCTheme.surfaceRaised : OCTheme.surface)
        .overlay(alignment: .topLeading) {
            ForEach(Array(separators.enumerated()), id: \.offset) { item in
                Rectangle()
                    .fill(OCTheme.borderSoft)
                    .frame(width: 1)
                    .offset(x: item.element)
            }
        }
    }

    private func cell(_ row: [String], _ column: Int) -> String {
        column < row.count ? row[column] : ""
    }

    private func textAlignment(_ alignment: MarkdownTableAlignment) -> TextAlignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func frameAlignment(_ alignment: MarkdownTableAlignment) -> Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private static func textWidth(_ cell: String, font: UIFont) -> CGFloat {
        plainText(cell)
            .components(separatedBy: "\n")
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
    }

    private static func plainText(_ cell: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        guard let attributed = try? AttributedString(
            markdown: markdownImageFallback(cell),
            options: options
        ) else {
            return cell
        }
        return String(attributed.characters)
    }
}

/// Markdown code block: highlighted by the fence's language, horizontally
/// scrollable and with a copy button so commands can be copied and pasted, as in
/// the rest of the app.
private struct MarkdownCodeBlock: View {
    @EnvironmentObject private var app: AppModel
    let text: String
    let language: String?

    @State private var lines: [SyntaxHighlighter.HighlightedLine] = []
    @State private var copied = false
    @State private var copiedTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(language?.uppercased() ?? app.t("CÓDIGO", "CODE"))
                    .font(OCTheme.mono(9, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(OCTheme.textFaint)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    copy()
                } label: {
                    Label(
                        copied ? app.t("Copiado", "Copied") : app.t("Copiar", "Copy"),
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                    .font(OCTheme.mono(9, weight: .semibold))
                    .foregroundStyle(copied ? OCTheme.green : OCTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                            .fill(copied ? OCTheme.green.opacity(0.12) : OCTheme.surfaceButton)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OCTheme.radiusChip, style: .continuous)
                            .stroke(copied ? OCTheme.green.opacity(0.35) : OCTheme.border, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.t("Copiar el código", "Copy the code"))
            }
            .padding(.horizontal, 10)
            .padding(.top, 7)
            .padding(.bottom, 5)

            OCDivider()

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        Text(line.attributed)
                            .font(OCTheme.mono(10.5))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .fill(OCTheme.surfaceRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OCTheme.radiusControl, style: .continuous)
                .stroke(OCTheme.borderSoft, lineWidth: 1)
        )
        .task(id: text) {
            let name = (language?.isEmpty == false) ? "block.\(language ?? "")" : "block.txt"
            lines = await Task.detached(priority: .userInitiated) {
                SyntaxHighlighter.lines(text, path: name)
            }.value
        }
        .onDisappear {
            copiedTask?.cancel()
        }
    }

    /// Copies the whole block to the clipboard and confirms it for a moment.
    private func copy() {
        UIPasteboard.general.string = text
        Haptics.success()
        copied = true
        copiedTask?.cancel()
        copiedTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
