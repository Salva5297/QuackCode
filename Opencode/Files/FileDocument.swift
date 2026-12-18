import SwiftUI

/// A file the server could not read: the message carries its name in front,
/// written when read so both follow a change of language.
private struct FileLoadFailure: Error {
    let error: Error
}

/// A viewer line: its number, the highlighted text and the plain text.
struct DocumentLine: Identifiable, Hashable {
    let id: Int
    let number: String
    let attributed: AttributedString
    let plain: String
}

/// A server file loaded into its own tab.
///
/// The file is split into lines and highlighted once per load, off the main
/// thread. The view draws only the visible lines, so a 2,000-line README opens
/// instantly instead of trying to lay out a huge `Text` that leaves the tab
/// blank or stuck.
@MainActor
final class FileDocument: ObservableObject {
    let path: String
    let directory: String

    @Published private(set) var text: String?
    /// The load failure, kept as an error so the message follows a change of
    /// language when it is read.
    @Published private(set) var failure: Error?
    @Published private(set) var isLoading = false

    /// The failure in the app's language, with the file's name when the
    /// server could not read it.
    var error: String? {
        guard let failure else { return nil }
        if let load = failure as? FileLoadFailure {
            return L(
                "No se pudo leer «\(title)»: \(ErrorText.localized(load.error))",
                "Could not read “\(title)”: \(ErrorText.localized(load.error))"
            )
        }
        return ErrorText.localized(failure)
    }

    @Published private(set) var lines: [DocumentLine] = []
    @Published private(set) var lineCount = 0
    @Published private(set) var truncated = false
    @Published private(set) var gutterWidth: CGFloat = 26
    /// `true` if the lines carry syntax highlighting (not just plain text).
    @Published private(set) var highlighted = false
    @Published private(set) var loadSeconds: Double?

    private var isLoaded = false
    private var generation = 0
    /// The load in flight, so two views asking for the file at once share it
    /// instead of one returning while the other is cancelled.
    private var loadTask: Task<Void, Never>?
    private var loadToken = 0

    /// Beyond these limits the text is trimmed: a huge list with highlighting
    /// takes long and adds nothing on a phone screen.
    static let maxLines = 20_000
    static let maxHighlightLines = 6_000

    init(path: String, directory: String) {
        self.path = path
        self.directory = directory
    }

    var title: String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? path : name
    }

    var isMarkdown: Bool {
        SyntaxHighlighter.isMarkdown(path)
    }

    /// File name without the folder, for the header.
    var fileName: String { title }

    func load(client: OpenCodeClient?) async {
        if isLoaded, text != nil { return }

        if let existing = loadTask {
            await existing.value
            if isLoaded, text != nil { return }
            // A failed load leaves its error; the next request (a tab opened
            // again or a reconnect) tries once more. A cancelled one left no
            // error, so this caller takes over.
            if error != nil { return }
        }

        loadToken += 1
        let token = loadToken
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performLoad(client: client)
        }
        loadTask = task
        await task.value
        if loadToken == token {
            loadTask = nil
        }
    }

    private func performLoad(client: OpenCodeClient?) async {
        guard !isLoading else { return }

        guard let client else {
            failure = MessageError(
                spanish: "Sin servidor conectado. Configúralo en Ajustes y vuelve a intentarlo.",
                english: "No server connected. Set it up in Settings and try again."
            )
            return
        }

        isLoading = true
        defer { isLoading = false }

        generation += 1
        let current = generation

        // A transient failure (the network, a timeout or a 5xx) is tried once
        // more by itself, so opening a file does not land on Retry unless the
        // server really cannot reach it. A cancellation is not an error: the
        // next request loads the file.
        for attempt in 0..<2 {
            if Task.isCancelled { return }

            do {
                let started = Date()
                let value = try await client.readFile(path: path, directory: directory)
                guard current == generation else { return }

                loadSeconds = Date().timeIntervalSince(started)
                failure = nil
                isLoaded = true
                text = value
                await prepare(value, generation: current)
                return
            } catch {
                guard current == generation else { return }
                if Task.isCancelled || Self.isCancellation(error) { return }

                if attempt == 0, Self.canRetry(error) {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    if Task.isCancelled { return }
                    continue
                }

                self.failure = FileLoadFailure(error: error)
                return
            }
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        return (error as? URLError)?.code == .cancelled
    }

    private static func canRetry(_ error: Error) -> Bool {
        guard let clientError = error as? OpenCodeClientError else { return false }
        return clientError.isTransient
    }

    func reload(client: OpenCodeClient?) async {
        loadTask?.cancel()
        if let task = loadTask {
            await task.value
        }
        loadTask = nil
        generation += 1

        isLoaded = false
        text = nil
        failure = nil
        lines = []
        lineCount = 0
        truncated = false
        highlighted = false
        await load(client: client)
    }

    // MARK: - Preparation

    private func prepare(_ value: String, generation: Int) async {
        let all = value.components(separatedBy: "\n")
        let isTruncated = all.count > Self.maxLines
        let shown = isTruncated ? Array(all.prefix(Self.maxLines)) : all
        let total = all.count
        let gutter = TextLayout.gutterWidth(for: total)

        guard generation == self.generation else { return }

        lineCount = total
        truncated = isTruncated
        gutterWidth = gutter

        if shown.count > Self.maxHighlightLines {
            highlighted = false
            lines = Self.plainLines(shown)
            return
        }

        let body = shown.joined(separator: "\n")
        let path = self.path
        let pieces = await Task.detached(priority: .userInitiated) {
            SyntaxHighlighter.lines(body, path: path)
        }.value

        guard generation == self.generation else { return }

        highlighted = true
        lines = Self.numbered(pieces)
    }

    private static func plainLines(_ shown: [String]) -> [DocumentLine] {
        let numbers = numberColumn(count: shown.count)
        return shown.enumerated().map { index, line in
            DocumentLine(
                id: index,
                number: numbers[index],
                attributed: AttributedString(line.isEmpty ? " " : line),
                plain: line
            )
        }
    }

    private static func numbered(_ pieces: [SyntaxHighlighter.HighlightedLine]) -> [DocumentLine] {
        let numbers = numberColumn(count: pieces.count)
        return pieces.enumerated().map { index, piece in
            DocumentLine(
                id: index,
                number: numbers[index],
                attributed: piece.attributed,
                plain: piece.plain
            )
        }
    }

    private static func numberColumn(count: Int) -> [String] {
        let width = String(max(count, 1)).count
        return (1...max(count, 1)).map { value in
            let text = String(value)
            return String(repeating: " ", count: max(0, width - text.count)) + text
        }
    }
}
