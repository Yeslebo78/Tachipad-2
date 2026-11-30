import Foundation

enum ReaderMode: Int {
    case vertical = 0, pagedLTR, pagedRTL

    static let all: [ReaderMode] = [.pagedRTL, .pagedLTR, .vertical]

    var title: String {
        switch self {
        case .vertical: return "Vertical (webtoon)"
        case .pagedLTR: return "Pages – gauche à droite"
        case .pagedRTL: return "Pages – droite à gauche (manga)"
        }
    }
}

final class Settings {
    static let shared = Settings()
    static let changed = Notification.Name("TachiPadSettingsChanged")

    static let languages: [(code: String, name: String)] = [
        ("fr", "Français"), ("en", "English"), ("es", "Español"), ("es-la", "Español (Latam)"),
        ("pt-br", "Português (BR)"), ("it", "Italiano"), ("de", "Deutsch"), ("ar", "العربية"),
        ("ru", "Русский"), ("tr", "Türkçe"), ("id", "Indonesia"), ("vi", "Tiếng Việt")
    ]

    static func languageName(_ code: String) -> String {
        return languages.first(where: { $0.code == code })?.name ?? code
    }

    private let d = UserDefaults.standard

    var language: String {
        get { return d.string(forKey: "language") ?? "fr" }
        set { d.set(newValue, forKey: "language"); notify() }
    }

    var readerMode: ReaderMode {
        get {
            guard d.object(forKey: "readerMode") != nil else { return .pagedRTL }
            return ReaderMode(rawValue: d.integer(forKey: "readerMode")) ?? .pagedRTL
        }
        set { d.set(newValue.rawValue, forKey: "readerMode") }
    }

    var dataSaver: Bool {
        get { return d.bool(forKey: "dataSaver") }
        set { d.set(newValue, forKey: "dataSaver") }
    }

    var showSuggestive: Bool {
        get { return (d.object(forKey: "showSuggestive") as? Bool) ?? true }
        set { d.set(newValue, forKey: "showSuggestive"); notify() }
    }

    private func notify() {
        NotificationCenter.default.post(name: Settings.changed, object: nil)
    }
}

struct ReadProgress: Codable {
    var chapterId: String
    var page: Int
}

/// Pour rouvrir un dossier d'une source personnalisée depuis l'historique.
struct OPDSHistoryRef: Codable {
    let sourceId: String
    let feedURL: String
    let feedTitle: String
}

struct HistoryEntry: Codable {
    let manga: MangaSummary
    let chapterId: String
    let chapterLabel: String
    let date: Date
    var opds: OPDSHistoryRef?
}

/// Bibliothèque, chapitres lus, progression et historique (sauvegardés sur l'iPad).
final class Store {
    static let shared = Store()
    static let changed = Notification.Name("TachiPadStoreChanged")

    private struct StoreData: Codable {
        var library: [MangaSummary]
        var read: [String: [String]]
        var progress: [String: ReadProgress]
        var history: [HistoryEntry]
    }

    private var data: StoreData
    private let key = "tachipad.store.v1"

    private init() {
        if let raw = UserDefaults.standard.data(forKey: key),
           let d = try? JSONDecoder().decode(StoreData.self, from: raw) {
            data = d
        } else {
            data = StoreData(library: [], read: [:], progress: [:], history: [])
        }
    }

    private func save(notify: Bool = true) {
        if let raw = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(raw, forKey: key)
        }
        if notify { NotificationCenter.default.post(name: Store.changed, object: nil) }
    }

    // Bibliothèque
    var library: [MangaSummary] { return data.library }

    func isInLibrary(_ id: String) -> Bool {
        return data.library.contains(where: { $0.id == id })
    }

    @discardableResult
    func toggleLibrary(_ m: MangaSummary) -> Bool {
        if let i = data.library.firstIndex(where: { $0.id == m.id }) {
            data.library.remove(at: i)
            save()
            return false
        }
        data.library.insert(m, at: 0)
        save()
        return true
    }

    func updateSummary(_ m: MangaSummary) {
        if let i = data.library.firstIndex(where: { $0.id == m.id }), data.library[i] != m {
            data.library[i] = m
            save()
        }
    }

    // Lecture
    func readChapters(_ mangaId: String) -> Set<String> {
        return Set(data.read[mangaId] ?? [])
    }

    func setRead(_ chapterId: String, mangaId: String, read: Bool) {
        var s = readChapters(mangaId)
        if read { s.insert(chapterId) } else { s.remove(chapterId) }
        data.read[mangaId] = Array(s)
        save()
    }

    func progress(_ mangaId: String) -> ReadProgress? {
        return data.progress[mangaId]
    }

    func setProgress(mangaId: String, chapterId: String, page: Int) {
        data.progress[mangaId] = ReadProgress(chapterId: chapterId, page: page)
        save(notify: false)
    }

    // Historique
    var history: [HistoryEntry] { return data.history }

    func addHistory(manga: MangaSummary, chapter: Chapter, opds: OPDSHistoryRef? = nil) {
        data.history.removeAll { $0.manga.id == manga.id }
        data.history.insert(HistoryEntry(manga: manga, chapterId: chapter.id,
                                         chapterLabel: chapter.shortLabel, date: Date(), opds: opds), at: 0)
        if data.history.count > 300 { data.history.removeLast(data.history.count - 300) }
        save()
    }

    func removeHistory(at index: Int) {
        guard data.history.indices.contains(index) else { return }
        data.history.remove(at: index)
        save()
    }

    func clearHistory() {
        data.history.removeAll()
        save()
    }
}
