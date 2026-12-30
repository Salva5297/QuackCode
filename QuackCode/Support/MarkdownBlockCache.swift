import Foundation

/// Parsed Markdown kept in memory, small and bounded, so going back to a chat
/// tab (or rotating the phone) shows its answers formatted at once instead of
/// flashing the raw text while they are parsed again.
final class MarkdownBlockCache {
    static let shared = MarkdownBlockCache()

    private let lock = NSLock()
    private var storage: [String: [MarkdownBlock]] = [:]
    private var order: [String] = []
    private let limit: Int

    init(limit: Int = 160) {
        self.limit = max(1, limit)
    }

    func blocks(for text: String) -> [MarkdownBlock]? {
        lock.lock()
        defer { lock.unlock() }
        guard let blocks = storage[text] else { return nil }
        if let index = order.firstIndex(of: text) {
            order.remove(at: index)
            order.append(text)
        }
        return blocks
    }

    func store(_ blocks: [MarkdownBlock], for text: String) {
        guard !text.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        storage[text] = blocks
        order.removeAll { $0 == text }
        order.append(text)
        while order.count > limit {
            storage.removeValue(forKey: order.removeFirst())
        }
    }

    func removeAll() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
        order.removeAll()
    }
}
