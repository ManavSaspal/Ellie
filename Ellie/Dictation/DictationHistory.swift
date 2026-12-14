import Foundation
import Observation

/// Your recent dictations, on this Mac only, so nothing you say is ever
/// lost: each keeps exactly what you said and what Ellie typed, so you can
/// copy either one later (Wispr calls this "Undo AI edit").
///
/// Stored as a small file in ~/Library/Application Support/Ellie. Keeps the
/// latest 500. Can be turned off or cleared in Settings.
@Observable
final class DictationHistory {
    struct Entry: Codable, Identifiable, Hashable {
        var id = UUID()
        var date: Date
        /// The app you dictated into, like "WhatsApp".
        var app: String?
        /// Exactly what the speech engine heard.
        var original: String
        /// What Ellie typed after cleanup, style and dictionary.
        var final: String

        var wasEdited: Bool { original.trimmingCharacters(in: .whitespacesAndNewlines) != final }
    }

    static let shared = DictationHistory()

    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "keepDictationHistory") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "keepDictationHistory")
            if !newValue { shared.clear() }
        }
    }

    /// Newest first.
    private(set) var entries: [Entry] = []
    private let limit = 500

    private var fileURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ellie", isDirectory: true)
        return folder.appendingPathComponent("dictations.json")
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = (try? decoder.decode([Entry].self, from: data)) ?? []
        }
    }

    /// Adds a dictation. Returns its id, so the final text can be filled in later.
    @discardableResult
    func add(original: String, final: String, app: String?) -> Entry.ID? {
        guard Self.isEnabled, !final.isEmpty || !original.isEmpty else { return nil }
        let entry = Entry(date: .now, app: app, original: original, final: final)
        entries.insert(entry, at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
        save()
        return entry.id
    }

    /// Fills in what Ellie typed, once cleanup has finished.
    func update(_ id: Entry.ID?, final: String) {
        guard let id, let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].final = final
        save()
    }

    func delete(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }
}
