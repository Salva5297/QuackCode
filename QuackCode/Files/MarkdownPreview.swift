import SwiftUI
import UIKit

/// Preview of a Markdown file. It covers the usual parts of a README
/// (headings, paragraphs, lists, quotes and code blocks) without external
/// libraries; the inline text is interpreted with `AttributedString`'s own
/// Markdown and code blocks are highlighted with the viewer's highlighter.
struct MarkdownPreview: View {
    let text: String

    private let blocks: [MarkdownBlock]

    init(text: String) {
        self.text = text
        self.blocks = MarkdownBlock.parse(text)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { item in
                    MarkdownBlockView(block: item.element)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .textSelection(.enabled)
        }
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
        (try? AttributedString(
            markdown: value,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        )) ?? AttributedString(value)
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
