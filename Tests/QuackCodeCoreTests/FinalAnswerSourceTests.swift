import XCTest
@testable import QuackCodeCore

/// The agent's final answer must stay outside the foldable process, be
/// interpreted as Markdown and keep every code block copyable in all chats.
final class FinalAnswerSourceTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(
        _ relativePath: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        let url = repoRoot.appendingPathComponent(relativePath)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            XCTFail("No se pudo leer \(relativePath) en \(url.path)", file: file, line: line)
            return ""
        }
        return text
    }

    private func block(
        startingAt marker: String,
        in source: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        guard let markerRange = source.range(of: marker) else {
            XCTFail("No se encontró el bloque \(marker)", file: file, line: line)
            return ""
        }
        guard let open = source[markerRange.lowerBound...].firstIndex(of: "{") else {
            XCTFail("El bloque \(marker) no abre llaves", file: file, line: line)
            return ""
        }
        var depth = 0
        var index = open
        while index < source.endIndex {
            let character = source[index]
            if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(source[markerRange.lowerBound...index])
                }
            }
            index = source.index(after: index)
        }
        XCTFail("El bloque \(marker) no cierra llaves", file: file, line: line)
        return ""
    }

    func testOpenCodeAnswerAndStepTextStayOutsideTheFoldableProcess() throws {
        let pane = source("QuackCode/Chat/ChatPane.swift")
        let row = block(startingAt: "struct ChatMessageRow: View, Equatable {", in: pane)

        let assistant = block(startingAt: "private var assistantRow: some View {", in: row)
        let steps = try XCTUnwrap(assistant.range(of: "ForEach(message.steps)"))
        let answer = try XCTUnwrap(assistant.range(of: "ChatAnswerBlock(text: answerText"))
        XCTAssertLessThan(steps.lowerBound, answer.lowerBound)
        XCTAssertFalse(assistant.contains("ChatStepView(block: ChatAnswerBlock"))
        XCTAssertFalse(assistant.contains("ChatAnswerBlock(text: message.text"))

        let stepRow = block(startingAt: "private var stepRow: some View {", in: row)
        XCTAssertTrue(stepRow.contains("ForEach(stepProcessBlocks) { block in"))
        XCTAssertFalse(stepRow.contains("ForEach(blocks) { block in"))
        XCTAssertTrue(stepRow.contains("ChatAnswerBlock(text: stepAnswerText, isFinished: true)"))

        let process = block(startingAt: "private var stepProcessBlocks: [ChatBlock] {", in: row)
        XCTAssertTrue(process.contains("blocks.filter { $0.kind != .text }"))
        let stepAnswer = block(startingAt: "private var stepAnswerText: String {", in: row)
        XCTAssertTrue(stepAnswer.contains(".filter { $0.kind == .text }"))
        XCTAssertTrue(stepAnswer.contains(".joined(separator: \"\\n\\n\")"))

        let answerBlock = block(startingAt: "struct ChatAnswerBlock: View, Equatable {", in: pane)
        XCTAssertTrue(answerBlock.contains("ChatAnswerMarkdown(text: text, isFinished: isFinished)"))
        XCTAssertFalse(answerBlock.contains("ChatStepView"))
        XCTAssertFalse(answerBlock.contains("toggled"))
        XCTAssertFalse(answerBlock.contains("isExpanded"))
        XCTAssertFalse(answerBlock.contains("frame(width: 2)"))
        XCTAssertFalse(answerBlock.contains("HStack(alignment: .top"))
        XCTAssertTrue(answerBlock.contains("OCTheme.radiusPanel"))
        XCTAssertTrue(answerBlock.contains("OCTheme.accent.opacity(0.45)"))
    }

    func testHarnessAnswerAndLiveTextAreNeverInsideAFoldControl() throws {
        let pane = source("QuackCode/Chat/HarnessChatPane.swift")
        let assistant = block(
            startingAt: "private func assistantRow(_ message: HarnessMessage) -> some View {",
            in: pane
        )
        XCTAssertTrue(assistant.contains("ChatAnswerBlock(text: message.text, isFinished: true)"))
        XCTAssertFalse(assistant.contains("DisclosureGroup"))
        XCTAssertFalse(assistant.contains("ChatStepView"))

        let live = block(startingAt: "private var liveRow: some View {", in: pane)
        XCTAssertTrue(live.contains("ChatAnswerBlock(text: chat.streamingText, isFinished: false)"))
        XCTAssertFalse(live.contains("DisclosureGroup"))
        XCTAssertFalse(live.contains("ChatStepView"))
    }

    func testLocalAnswerIsOutsideTheReasoningBlock() throws {
        let pane = source("QuackCode/Chat/LocalChatPane.swift")
        let row = block(startingAt: "private struct LocalChatMessageRow: View {", in: pane)
        let reasoning = try XCTUnwrap(row.range(of: "LocalChatReasoningBlock(text: reasoning"))
        let answer = try XCTUnwrap(row.range(of: "ChatAnswerBlock(text: message.text, isFinished: true)"))
        XCTAssertLessThan(reasoning.lowerBound, answer.lowerBound)

        let reasoningBlock = block(startingAt: "private struct LocalChatReasoningBlock: View {", in: pane)
        XCTAssertFalse(reasoningBlock.contains("ChatAnswerMarkdown"))
        let streaming = block(startingAt: "private struct LocalStreamingAnswerRow: View {", in: pane)
        XCTAssertTrue(streaming.contains("ChatAnswerBlock(text: text, isFinished: false)"))
    }

    func testMarkdownCodeBlocksKeepCommandsAndCopyThem() throws {
        let pane = source("QuackCode/Chat/ChatPane.swift")
        let markdown = block(startingAt: "struct ChatAnswerMarkdown: View, Equatable {", in: pane)
        XCTAssertTrue(markdown.contains("MarkdownBlockView(block: item.element)"))
        XCTAssertTrue(markdown.contains(".textSelection(.enabled)"))

        let preview = source("QuackCode/Files/MarkdownPreview.swift")
        let codeBlock = block(startingAt: "private struct MarkdownCodeBlock: View {", in: preview)
        XCTAssertTrue(codeBlock.contains("ScrollView(.horizontal, showsIndicators: false)"))
        XCTAssertTrue(codeBlock.contains("Text(line.attributed)"))
        XCTAssertTrue(codeBlock.contains("UIPasteboard.general.string = text"))
        XCTAssertTrue(codeBlock.contains("app.t(\"Copiar\", \"Copy\")"))
        XCTAssertTrue(codeBlock.contains("app.t(\"Copiar el código\", \"Copy the code\")"))
    }
}
