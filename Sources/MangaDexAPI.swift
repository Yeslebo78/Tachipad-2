import Foundation

enum APIError: LocalizedError {
    case badURL
    case http(Int)
    case empty

    var errorDescription: String? {
        switch self {
        case .badURL: return "Adresse invalide."
        case .http(let code): return "Erreur du serveur (\(code))."
        case .empty: return "Réponse vide."
        }
    }
}

enum BrowseOrder: Int {
    case popular = 0, latest, newest, relevance

    var queryItem: URLQueryItem {
        switch self {
        case .popular: return URLQueryItem(name: "order[followedCount]", value: "desc")
        case .latest: return URLQueryItem(name: "order[latestUploadedChapter]", value: "desc")
        case .newest: return URLQueryItem(name: "order[createdAt]", value: "desc")
        case .relevance: return URLQueryItem(name: "order[relevance]", value: "desc")
        }
    }
}

final class MangaDexAPI {
    static let shared = MangaDexAPI()
    static let pageSize = 30

    private let base = "https://api.mangadex.org"
    private let session: URLSession
    private let decoder = JSONDecoder()
    private static let isoFormatter = ISO8601DateFormatter()

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.httpAdditionalHeaders = ["User-Agent": "TachiPad/1.0 (iOS)"]
        session = URLSession(configuration: cfg)
    }

    private var langPrefs: [String] {
        return [Settings.shared.language, "en", "ja-ro", "ja"]
    }

    private var contentRatingItems: [URLQueryItem] {
        var r = [URLQueryItem(name: "contentRating[]", value: "safe")]
        if Settings.shared.showSuggestive {
            r.append(URLQueryItem(name: "contentRating[]", value: "suggestive"))
        }
        return r
    }

    private func request<T: Decodable>(_ path: String, _ items: [URLQueryItem],
                                       completion: @escaping (Result<T, Error>) -> Void) {
        guard var comps = URLComponents(string: base + path) else {
            completion(.failure(APIError.badURL)); return
        }
        if !items.isEmpty { comps.queryItems = items }
        guard let url = comps.url else { completion(.failure(APIError.badURL)); return }

        session.dataTask(with: url) { [weak self] data, response, error in
            var result: Result<T, Error>
            if let error = error {
                result = .failure(error)
            } else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                result = .failure(APIError.http(http.statusCode))
            } else if let data = data, let self = self {
                do { result = .success(try self.decoder.decode(T.self, from: data)) }
                catch { result = .failure(error) }
            } else {
                result = .failure(APIError.empty)
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    // MARK: Recherche / parcours

    func searchManga(query: String?, order: BrowseOrder, offset: Int,
                     completion: @escaping (Result<(items: [MangaSummary], total: Int), Error>) -> Void) {
        var items = [
            URLQueryItem(name: "limit", value: "\(MangaDexAPI.pageSize)"),
            URLQueryItem(name: "offset", value: "\(offset)"),
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "availableTranslatedLanguage[]", value: Settings.shared.language),
            order.queryItem
        ]
        items += contentRatingItems
        if let q = query, !q.isEmpty {
            items.append(URLQueryItem(name: "title", value: q))
        }
        request("/manga", items) { [weak self] (result: Result<MDResponse<[MDManga]>, Error>) in
            guard let self = self else { return }
            completion(result.map { r -> (items: [MangaSummary], total: Int) in
                return (items: r.data.map { self.convert($0).summary }, total: r.total ?? 0)
            })
        }
    }

    func manga(id: String, completion: @escaping (Result<Manga, Error>) -> Void) {
        let items = [
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "includes[]", value: "author"),
            URLQueryItem(name: "includes[]", value: "artist")
        ]
        request("/manga/\(id)", items) { [weak self] (result: Result<MDResponse<MDManga>, Error>) in
            guard let self = self else { return }
            completion(result.map { self.convert($0.data) })
        }
    }

    /// Tous les chapitres dans la langue choisie, triés du plus ancien au plus récent.
    func chapters(mangaId: String, completion: @escaping (Result<[Chapter], Error>) -> Void) {
        let lang = Settings.shared.language
        let limit = 500

        func fetch(offset: Int, acc: [Chapter]) {
            let items = [
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "offset", value: "\(offset)"),
                URLQueryItem(name: "translatedLanguage[]", value: lang),
                URLQueryItem(name: "order[volume]", value: "asc"),
                URLQueryItem(name: "order[chapter]", value: "asc"),
                URLQueryItem(name: "includes[]", value: "scanlation_group"),
                URLQueryItem(name: "includeExternalUrl", value: "0"),
                URLQueryItem(name: "contentRating[]", value: "safe"),
                URLQueryItem(name: "contentRating[]", value: "suggestive"),
                URLQueryItem(name: "contentRating[]", value: "erotica")
            ]
            request("/manga/\(mangaId)/feed", items) { [weak self] (result: Result<MDResponse<[MDChapter]>, Error>) in
                guard let self = self else { return }
                switch result {
                case .failure(let e):
                    completion(.failure(e))
                case .success(let resp):
                    let all = acc + resp.data.compactMap { self.convertChapter($0) }
                    let total = resp.total ?? 0
                    let next = offset + limit
                    if next < total && next < 10000 && !resp.data.isEmpty {
                        fetch(offset: next, acc: all)
                    } else {
                        let sorted = all.enumerated().sorted { a, b in
                            if a.element.sortKey != b.element.sortKey { return a.element.sortKey < b.element.sortKey }
                            return a.offset < b.offset
                        }.map { $0.element }
                        completion(.success(sorted))
                    }
                }
            }
        }
        fetch(offset: 0, acc: [])
    }

    func pages(chapterId: String, dataSaver: Bool, completion: @escaping (Result<[URL], Error>) -> Void) {
        request("/at-home/server/\(chapterId)", []) { (result: Result<MDAtHome, Error>) in
            completion(result.map { h in
                let files = dataSaver ? h.chapter.dataSaver : h.chapter.data
                let folder = dataSaver ? "data-saver" : "data"
                return files.compactMap { URL(string: "\(h.baseUrl)/\(folder)/\(h.chapter.hash)/\($0)") }
            })
        }
    }

    // MARK: Conversion

    private func convert(_ m: MDManga) -> Manga {
        let prefs = langPrefs
        let a = m.attributes
        let title = a.title?.best(prefs) ?? "Sans titre"
        let lang = Settings.shared.language
        let alt = a.altTitles?.compactMap { $0.values[lang] }.first

        var desc = a.description?.best(prefs) ?? ""
        if let r = desc.range(of: "\n---") { desc = String(desc[..<r.lowerBound]) }
        desc = desc.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "___", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let rels = m.relationships ?? []
        let cover = rels.first(where: { $0.type == "cover_art" })?.attributes?.fileName
        var authors: [String] = []
        for r in rels where r.type == "author" || r.type == "artist" {
            if let n = r.attributes?.name, !authors.contains(n) { authors.append(n) }
        }
        let tags = (a.tags ?? []).compactMap { $0.attributes.name?.best(["en"]) }

        return Manga(id: m.id, title: title, altTitle: alt, description: desc, status: a.status,
                     year: a.year, authors: authors, tags: tags, coverFileName: cover)
    }

    private func convertChapter(_ c: MDChapter) -> Chapter? {
        let a = c.attributes
        guard (a.pages ?? 0) > 0, a.externalUrl == nil else { return nil }
        let group = c.relationships?.first(where: { $0.type == "scanlation_group" })?.attributes?.name
        let date = a.publishAt.flatMap { MangaDexAPI.isoFormatter.date(from: $0) }
        return Chapter(id: c.id, volume: a.volume, number: a.chapter, title: a.title,
                       language: a.translatedLanguage ?? "", pages: a.pages ?? 0,
                       publishAt: date, group: group)
    }
}
