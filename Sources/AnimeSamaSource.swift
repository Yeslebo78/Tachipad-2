import Foundation

struct AnimeSamaManga: Identifiable, Hashable {
    let id: String // slug (ex: "one-piece")
    let title: String
    let url: URL
    let coverURL: URL?
    let anchor: String? // ex: "#couleur", "#year1", "#year2", "#horikita"
}

struct AnimeSamaChapter: Identifiable, Hashable {
    let id: String
    let number: String
    let title: String
    let pageCount: Int
    let url: URL
}

final class AnimeSamaSource {
    static let shared = AnimeSamaSource()

    private let cdnThumbBase = "https://cdn.jsdelivr.net/gh/Anime-Sama/IMG@img/contenu/thumb"
    private var sitemapCache: [AnimeSamaManga] = []
    private var mangaDataCache: [String: (nom: String, chapters: [String: Int])] = [:]

    private init() {}

    var defaultBaseURL: URL {
        URL(string: "https://anime-sama.to")!
    }

    private func makeRequest(url: URL, baseURL: URL, referer: URL? = nil, ajaxJSON: Bool = false) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue((referer ?? baseURL).absoluteString, forHTTPHeaderField: "Referer")
        if ajaxJSON {
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        } else {
            req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        }
        return req
    }

    // 1. Chargement du sitemap
    func loadSitemap(baseURL: URL? = nil, completion: @escaping ([AnimeSamaManga]) -> Void) {
        let root = baseURL ?? defaultBaseURL
        if !sitemapCache.isEmpty {
            completion(sitemapCache)
            return
        }

        let sitemapURL = root.appendingPathComponent("sitemap.xml")
        let req = makeRequest(url: sitemapURL, baseURL: root)

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self,
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let xml = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            let pattern = #"<loc>(https?://[^<]+/catalogue/[^/]+/?)</loc>"#
            let regex = try? NSRegularExpression(pattern: pattern)
            let nsRange = NSRange(xml.startIndex..<xml.endIndex, in: xml)
            let matches = regex?.matches(in: xml, range: nsRange) ?? []

            var seen = Set<String>()
            var items: [AnimeSamaManga] = []

            for m in matches {
                guard m.numberOfRanges >= 2,
                      let r = Range(m.range(at: 1), in: xml) else { continue }
                let rawURL = String(xml[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanURLStr = rawURL.hasSuffix("/") ? rawURL : rawURL + "/"
                guard let url = URL(string: cleanURLStr) else { continue }

                let slug = url.pathComponents.last(where: { !$0.isEmpty && $0 != "/" }) ?? ""
                guard !slug.isEmpty, slug != "catalogue", !seen.contains(slug) else { continue }
                seen.insert(slug)

                let title = slug.replacingOccurrences(of: "-", with: " ").capitalized
                let cover = URL(string: "\(self.cdnThumbBase)/\(slug).webp")
                items.append(AnimeSamaManga(id: slug, title: title, url: url, coverURL: cover, anchor: nil))
            }

            self.sitemapCache = items
            DispatchQueue.main.async { completion(items) }
        }.resume()
    }

    // 2. Recherche
    func search(query: String, baseURL: URL? = nil, completion: @escaping ([AnimeSamaManga]) -> Void) {
        let root = baseURL ?? defaultBaseURL
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if q == "one piece" || q == "one-piece" || q == "op" {
            let base = root.appendingPathComponent("catalogue/one-piece/")
            let thumb = URL(string: "\(cdnThumbBase)/one-piece.webp")
            completion([
                AnimeSamaManga(id: "one-piece#normal", title: "One Piece (Édition Classique)", url: URL(string: base.absoluteString + "#normal")!, coverURL: thumb, anchor: "#normal"),
                AnimeSamaManga(id: "one-piece#couleur", title: "One Piece (Scans Couleur)", url: URL(string: base.absoluteString + "#couleur")!, coverURL: thumb, anchor: "#couleur")
            ])
            return
        }

        loadSitemap(baseURL: root) { items in
            guard !q.isEmpty else {
                completion(Array(items.prefix(25)))
                return
            }
            let filtered = items.filter {
                $0.title.lowercased().contains(q) || $0.id.lowercased().contains(q.replacingOccurrences(of: " ", with: "-"))
            }
            completion(Array(filtered.prefix(25)))
        }
    }

    // 3. Récupération des chapitres et du nombre de pages via l'API PHP
    func getChapters(for manga: AnimeSamaManga, baseURL: URL? = nil, completion: @escaping ([AnimeSamaChapter]) -> Void) {
        let root = baseURL ?? defaultBaseURL
        let cleanSlug = manga.id.components(separatedBy: "#").first ?? manga.id
        let anchor = manga.anchor ?? ""

        if let cached = mangaDataCache[manga.id] {
            completion(buildChapters(slug: cleanSlug, anchor: anchor, map: cached.chapters, baseURL: root))
            return
        }

        var candidates: [String] = []
        if cleanSlug.contains("one-piece") {
            candidates.append(anchor == "#couleur" ? "One Piece Couleur" : "One Piece")
        }
        let fallbackTitle = cleanSlug.replacingOccurrences(of: "-", with: " ").capitalized
        candidates.append(fallbackTitle)

        tryCandidates(candidates, index: 0, slug: cleanSlug, anchor: anchor, baseURL: root) { [weak self] foundNom, map in
            guard let self = self else { return }
            self.mangaDataCache[manga.id] = (nom: foundNom ?? fallbackTitle, chapters: map)
            let list = self.buildChapters(slug: cleanSlug, anchor: anchor, map: map, baseURL: root)
            DispatchQueue.main.async { completion(list) }
        }
    }

    private func tryCandidates(_ candidates: [String], index: Int, slug: String, anchor: String, baseURL: URL,
                               done: @escaping (String?, [String: Int]) -> Void) {
        guard index < candidates.count else {
            done(nil, [:])
            return
        }
        let nom = candidates[index]
        callAPI(nom: nom, slug: slug, baseURL: baseURL) { [weak self] result in
            if let map = result, !map.isEmpty {
                done(nom, map)
            } else {
                self?.tryCandidates(candidates, index: index + 1, slug: slug, anchor: anchor, baseURL: baseURL, done: done)
            }
        }
    }

    private func callAPI(nom: String, slug: String, baseURL: URL, completion: @escaping ([String: Int]?) -> Void) {
        var comps = URLComponents(url: baseURL.appendingPathComponent("s2/scans/get_nb_chap_et_img.php"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "oeuvre", value: nom)]
        guard let apiURL = comps?.url else { completion(nil); return }

        let referer = baseURL.appendingPathComponent("catalogue/\(slug)/scan/vf/")
        let req = makeRequest(url: apiURL, baseURL: baseURL, referer: referer, ajaxJSON: true)

        URLSession.shared.dataTask(with: req) { data, resp, _ in
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let rawObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  rawObj["error"] == nil else {
                completion(nil)
                return
            }

            var parsed: [String: Int] = [:]
            for (k, v) in rawObj {
                if let n = v as? Int {
                    parsed[k] = n
                } else if let s = v as? String, let n = Int(s) {
                    parsed[k] = n
                }
            }
            completion(parsed)
        }.resume()
    }

    private func buildChapters(slug: String, anchor: String, map: [String: Int], baseURL: URL) -> [AnimeSamaChapter] {
        let sortedKeys = map.keys.sorted { a, b in
            (Double(a) ?? 0) < (Double(b) ?? 0)
        }

        return sortedKeys.compactMap { chapStr in
            guard let count = map[chapStr], count > 0 else { return nil }
            let urlStr = "\(baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/catalogue/\(slug)/scan/vf/?chap=\(chapStr)\(anchor)"
            guard let url = URL(string: urlStr) else { return nil }
            return AnimeSamaChapter(
                id: "\(slug)-chap-\(chapStr)\(anchor)",
                number: chapStr,
                title: "Chapitre \(chapStr)",
                pageCount: count,
                url: url
            )
        }
    }

    // 4. Construction des URLs d'images d'un chapitre
    func pageURLs(for chapter: AnimeSamaChapter, mangaID: String, baseURL: URL? = nil) -> [(url: URL, referer: URL)] {
        let root = baseURL ?? defaultBaseURL
        let cleanSlug = mangaID.components(separatedBy: "#").first ?? mangaID
        let nom = mangaDataCache[mangaID]?.nom ?? cleanSlug.replacingOccurrences(of: "-", with: " ").capitalized
        let encodedNom = nom.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? nom
        let referer = root.appendingPathComponent("catalogue/\(cleanSlug)/scan/vf/")
        let baseRootStr = root.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        var result: [(URL, URL)] = []
        for p in 1...max(0, chapter.pageCount) {
            if let imgURL = URL(string: "\(baseRootStr)/s2/scans/\(encodedNom)/\(chapter.number)/\(p).jpg") {
                result.append((imgURL, referer))
            }
        }
        return result
    }
}