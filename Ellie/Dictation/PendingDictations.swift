import Foundation

/// Dictations waiting for the internet.
///
/// With AI cleanup on, Ellie cleans your words with Claude. If you dictate
/// while offline, what you said is saved here instead, and cleaned up the
/// same way once you're back online. Kept in a small file on this Mac, so
/// quitting Ellie meanwhile doesn't lose anything.
final class PendingDictations {
    struct Item: Codable, Identifiable {
        var id = UUID()
        var date: Date
        /// Exactly what the speech engine heard.
        var raw: String
        /// The app you dictated into, like "WhatsApp".
        var app: String?
        /// Which writing style to use (`AppKind`).
        var kind: String
        /// Dictated into a chat app with "Split into messages" on.
        var asMessages: Bool
        /// The matching dictation history entry, to fill in the cleaned text.
        var historyEntry: UUID?
    }

    static let shared = PendingDictations()

    /// Oldest first.
    private(set) var items: [Item] = []

    private var fileURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ellie", isDirectory: true)
        return folder.appendingPathComponent("pending-dictations.json")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            items = (try? decoder.decode([Item].self, from: data)) ?? []
        }
    }

    func add(_ item: Item) {
        items.append(item)
        save()
    }

    func remove(_ id: Item.ID) {
        items.removeAll { $0.id == id }
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}
