import Foundation
import UIKit

struct AnimeSamaManga: Hashable {
    let id: String
    let title: String
    let url: URL
    let coverURL: URL?
    let anchor: String?
}

struct AnimeSamaChapter: Hashable {
    let id: String
    let number: String
    let title: String
    let pageCount: Int
    let url: URL
}

final class AnimeSamaSource {
    static let shared = AnimeSamaSource()

    private let cdnThumbBase = "https://cdn.jsdelivr.net/gh/Anime-Sama/IMG@img/contenu/thumb"
    private let fallbackHosts = [
        "https://anime-sama.to",
        "https://anime-sama.org",
        "https://anime-sama.tv",
        "https://anime-sama.si"
    ]

    private struct CachedMangaInfo {
        let nom: String
        let scanPath: String
        let chapters: [String: Int]
        let imagePrefix: String?
        let imageExt: String
    }

    private var sitemapCache: [String: [AnimeSamaManga]] = [:]
    private var mangaDataCache: [String: CachedMangaInfo] = [:]

    private init() {}

    var defaultBaseURL: URL {
        return URL(string: "https://anime-sama.to")!
    }

    func normalizedRoot(from baseURL: URL?) -> URL {
        let raw = (baseURL ?? defaultBaseURL).absoluteString
        if let range = raw.range(of: "/catalogue/") {
            let rootStr = String(raw[..<range.lowerBound])
            if let u = URL(string: rootStr), u.host != nil {
                return u
            }
        }
        var comps = URLComponents(url: baseURL ?? defaultBaseURL, resolvingAgainstBaseURL: false)
        comps?.path = ""
        comps?.query = nil
        comps?.fragment = nil
        return comps?.url ?? defaultBaseURL
    }

    private func makeRequest(url: URL, baseURL: URL, referer: URL? = nil, ajaxJSON: Bool = false) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(
            "Mozilla/5.0 (iPad; CPU OS 12_5_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        let refString = (referer ?? baseURL).absoluteString
        req.setValue(refString.hasSuffix("/") ? refString : refString + "/", forHTTPHeaderField: "Referer")
        req.setValue("fr-FR,fr;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        if ajaxJSON {
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        } else {
            req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        }
        return req
    }

    private func candidateRoots(startingWith primary: URL) -> [URL] {
        var list: [URL] = [primary]
        for h in fallbackHosts {
            if let u = URL(string: h), !list.contains(where: { $0.absoluteString == u.absoluteString }) {
                list.append(u)
            }
        }
        return list
    }

    // MARK: - Catalogue

    func loadSitemap(baseURL: URL? = nil, completion: @escaping ([AnimeSamaManga]) -> Void) {
        let root = normalizedRoot(from: baseURL)
        let cacheKey = root.absoluteString
        if let cached = sitemapCache[cacheKey], !cached.isEmpty {
            completion(cached)
            return
        }

        let roots = candidateRoots(startingWith: root)
        fetchSitemapFromRoots(roots, index: 0) { [weak self] items in
            guard let self = self else { return }
            if !items.isEmpty {
                self.sitemapCache[cacheKey] = items
            }
            DispatchQueue.main.async {
                completion(items)
            }
        }
    }

    private func fetchSitemapFromRoots(_ roots: [URL], index: Int, completion: @escaping ([AnimeSamaManga]) -> Void) {
        guard index < roots.count else {
            completion(defaultPopularMangas(root: roots.first ?? defaultBaseURL))
            return
        }

        let currentRoot = roots[index]
        let sitemapURL = currentRoot.appendingPathComponent("sitemap.xml")
        let req = makeRequest(url: sitemapURL, baseURL: currentRoot)

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self,
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let xml = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                self?.fetchSitemapFromRoots(roots, index: index + 1, completion: completion)
                return
            }

            let pattern = "<loc>(https?://[^<]+/catalogue/[^/]+/?)</loc>"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                self.fetchSitemapFromRoots(roots, index: index + 1, completion: completion)
                return
            }

            let nsRange = NSRange(xml.startIndex..<xml.endIndex, in: xml)
            let matches = regex.matches(in: xml, range: nsRange)

            var seen = Set<String>()
            var items: [AnimeSamaManga] = []

            for m in matches {
                guard m.numberOfRanges >= 2, let r = Range(m.range(at: 1), in: xml) else { continue }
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

            if items.isEmpty {
                self.fetchSitemapFromRoots(roots, index: index + 1, completion: completion)
            } else {
                completion(items)
            }
        }.resume()
    }

    private func defaultPopularMangas(root: URL) -> [AnimeSamaManga] {
        let slugs: [(String, String)] = [
            ("one-piece", "One Piece"),
            ("one-punch-man", "One Punch-Man"),
            ("jujutsu-kaisen", "Jujutsu Kaisen"),
            ("chainsaw-man", "Chainsaw Man"),
            ("kagurabachi", "Kagurabachi"),
            ("dandadan", "Dandadan"),
            ("sakamoto-days", "Sakamoto Days"),
            ("blue-lock", "Blue Lock"),
            ("berserk", "Berserk"),
            ("kingdom", "Kingdom")
        ]
        return slugs.map { slug, title in
            AnimeSamaManga(
                id: slug,
                title: title,
                url: root.appendingPathComponent("catalogue/\(slug)/"),
                coverURL: URL(string: "\(cdnThumbBase)/\(slug).webp"),
                anchor: nil
            )
        }
    }

    func search(query: String, baseURL: URL? = nil, completion: @escaping ([AnimeSamaManga]) -> Void) {
        let root = normalizedRoot(from: baseURL)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if q == "one piece" || q == "one-piece" || q == "op" {
            let base = root.appendingPathComponent("catalogue/one-piece/")
            let thumb = URL(string: "\(cdnThumbBase)/one-piece.webp")
            if let u1 = URL(string: base.absoluteString + "#normal"),
               let u2 = URL(string: base.absoluteString + "#couleur") {
                completion([
                    AnimeSamaManga(id: "one-piece#normal", title: "One Piece (Scans VF)", url: u1, coverURL: thumb, anchor: "#normal"),
                    AnimeSamaManga(id: "one-piece#couleur", title: "One Piece (Scans Couleur)", url: u2, coverURL: thumb, anchor: "#couleur")
                ])
                return
            }
        }

        loadSitemap(baseURL: root) { items in
            guard !q.isEmpty else {
                completion(Array(items.prefix(40)))
                return
            }
            let slugQuery = q.replacingOccurrences(of: " ", with: "-")
            let filtered = items.filter {
                $0.title.lowercased().contains(q) || $0.id.lowercased().contains(slugQuery)
            }
            if filtered.isEmpty {
                let customSlug = slugQuery.filter { $0.isLetter || $0.isNumber || $0 == "-" }
                if !customSlug.isEmpty {
                    completion([
                        AnimeSamaManga(
                            id: customSlug,
                            title: query.trimmingCharacters(in: .whitespacesAndNewlines).capitalized,
                            url: root.appendingPathComponent("catalogue/\(customSlug)/"),
                            coverURL: URL(string: "\(self.cdnThumbBase)/\(customSlug).webp"),
                            anchor: nil
                        )
                    ])
                    return
                }
            }
            completion(Array(filtered.prefix(40)))
        }
    }

    // MARK: - Chapitres

    func getChapters(for manga: AnimeSamaManga, baseURL: URL? = nil, completion: @escaping ([AnimeSamaChapter]) -> Void) {
        let root = normalizedRoot(from: baseURL)
        let cleanSlug = manga.id.components(separatedBy: "#").first ?? manga.id
        let anchor = manga.anchor ?? ""

        if let cached = mangaDataCache[manga.id], !cached.chapters.isEmpty {
            completion(buildChapters(slug: cleanSlug, anchor: anchor, map: cached.chapters, baseURL: root, scanPath: cached.scanPath))
            return
        }

        // Le titre de l'oeuvre et le dossier des scans sont définis par Anime-Sama
        // dans les appels panneauScan() de la fiche catalogue. On les récupère
        // avant d'interroger get_nb_chap_et_img.php : le nom affiché n'est pas
        // toujours le nom technique attendu par l'API.
        loadScanDefinitions(for: manga, baseURL: root) { [weak self] definitions in
            guard let self = self else { return }
            let selected = self.selectScanDefinition(definitions, anchor: anchor)
            let fallbackNames = [manga.title
                .replacingOccurrences(of: " (Scans VF)", with: "")
                .replacingOccurrences(of: " (Scans Couleur)", with: ""),
                cleanSlug.replacingOccurrences(of: "-", with: " ").capitalized]
            let names = selected.map { [$0.nom] } ?? fallbackNames
            let scanPath = selected?.path ?? ((anchor == "#couleur") ? "scan_couleur/vf" : "scan_noir-et-blanc/vf")

            self.callLegacyAPI(noms: names, idx: 0, slug: cleanSlug, baseURL: root, refererPath: scanPath) { apiNom, apiMap in
                if let apiMap = apiMap, !apiMap.isEmpty {
                    self.mangaDataCache[manga.id] = CachedMangaInfo(
                        nom: apiNom ?? names.first ?? cleanSlug,
                        scanPath: scanPath,
                        chapters: apiMap,
                        imagePrefix: nil,
                        imageExt: ".jpg"
                    )
                    let list = self.buildChapters(slug: cleanSlug, anchor: anchor, map: apiMap, baseURL: root, scanPath: scanPath)
                    DispatchQueue.main.async { completion(list) }
                    return
                }

                // Secours : inspecter directement le HTML de la page de scans.
                let paths = selected.map { [$0.path] } ?? [
                    "scan_noir-et-blanc/vf", "scan/vf", "scan_couleur/vf"
                ]
                self.fetchChaptersViaScanPage(
                    slug: cleanSlug,
                    scanPaths: paths,
                    pathIdx: 0,
                    nomCandidates: names,
                    root: root
                ) { foundNom, foundPath, map, imgPrefix, imgExt in
                    if !map.isEmpty {
                        self.mangaDataCache[manga.id] = CachedMangaInfo(
                            nom: foundNom,
                            scanPath: foundPath,
                            chapters: map,
                            imagePrefix: imgPrefix,
                            imageExt: imgExt
                        )
                    }
                    let list = self.buildChapters(slug: cleanSlug, anchor: anchor, map: map, baseURL: root, scanPath: foundPath)
                    DispatchQueue.main.async { completion(list) }
                }
            }
        }
    }

    private typealias ScanDefinition = (nom: String, path: String)

    private func loadScanDefinitions(for manga: AnimeSamaManga, baseURL: URL,
                                     completion: @escaping ([ScanDefinition]) -> Void) {
        let slug = manga.id.components(separatedBy: "#").first ?? manga.id
        let pageURL = baseURL.appendingPathComponent("catalogue/\(slug)/")
        let request = makeRequest(url: pageURL, baseURL: baseURL)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            let pattern = #"panneauScan\s*\(\s*(["'])(.*?)\1\s*,\s*(["'])(.*?)\3\s*\)"#
            let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            let matches = regex?.matches(in: html, range: range) ?? []
            var found: [ScanDefinition] = []
            var seen = Set<String>()
            for match in matches where match.numberOfRanges >= 5 {
                guard let titleRange = Range(match.range(at: 2), in: html),
                      let pathRange = Range(match.range(at: 4), in: html) else { continue }
                let title = String(html[titleRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                var path = String(html[pathRange]).replacingOccurrences(of: "\\\\/", with: "/")
                path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if path.lowercased().hasSuffix("/vf") { path = String(path.dropLast(3)) }
                path = path + "/vf"
                if !title.isEmpty, !path.isEmpty, seen.insert(title + "|" + path).inserted {
                    found.append((nom: title, path: path))
                }
            }
            DispatchQueue.main.async { completion(found) }
        }.resume()
    }

    private func selectScanDefinition(_ definitions: [ScanDefinition], anchor: String) -> ScanDefinition? {
        if anchor == "#couleur" {
            return definitions.first(where: { $0.path.lowercased().contains("couleur") }) ?? definitions.first
        }
        if anchor == "#normal" {
            return definitions.first(where: {
                let path = $0.path.lowercased()
                return path.contains("noir") || !path.contains("couleur")
            }) ?? definitions.first
        }
        return definitions.first
    }

    private func callLegacyAPI(
        noms: [String], idx: Int, slug: String, baseURL: URL, refererPath: String,
        completion: @escaping (String?, [String: Int]?) -> Void
    ) {
        guard idx < noms.count else { completion(nil, nil); return }
        let nom = noms[idx]
        var comps = URLComponents(url: baseURL.appendingPathComponent("s2/scans/get_nb_chap_et_img.php"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "oeuvre", value: nom)]
        guard let apiURL = comps?.url else {
            callLegacyAPI(noms: noms, idx: idx + 1, slug: slug, baseURL: baseURL, refererPath: refererPath, completion: completion)
            return
        }
        let referer = baseURL.appendingPathComponent("catalogue/\(slug)/\(refererPath)/")
        let req = makeRequest(url: apiURL, baseURL: baseURL, referer: referer, ajaxJSON: true)
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let rawObj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                  rawObj["error"] == nil else {
                self?.callLegacyAPI(noms: noms, idx: idx + 1, slug: slug, baseURL: baseURL, refererPath: refererPath, completion: completion)
                return
            }
            var parsed: [String: Int] = [:]
            for (key, value) in rawObj {
                guard key.range(of: #"^\d+(?:\.\d+)?$"#, options: .regularExpression) != nil else { continue }
                if let number = value as? NSNumber, number.intValue > 0 {
                    parsed[key] = number.intValue
                } else if let string = value as? String, let count = Int(string), count > 0 {
                    parsed[key] = count
                } else if let pages = value as? [Any], !pages.isEmpty {
                    parsed[key] = pages.count
                }
            }
            if parsed.isEmpty {
                self?.callLegacyAPI(noms: noms, idx: idx + 1, slug: slug, baseURL: baseURL, refererPath: refererPath, completion: completion)
            } else {
                completion(nom, parsed)
            }
        }.resume()
    }

    private func fetchChaptersViaScanPage(
        slug: String,
        scanPaths: [String],
        pathIdx: Int,
        nomCandidates: [String],
        root: URL,
        done: @escaping (String, String, [String: Int], String?, String) -> Void
    ) {
        guard pathIdx < scanPaths.count else {
            done(nomCandidates.first ?? slug, "scan/vf", [:], nil, ".jpg")
            return
        }

        let scanPath = scanPaths[pathIdx]
        let pageURL = root.appendingPathComponent("catalogue/\(slug)/\(scanPath)/")
        let req = makeRequest(url: pageURL, baseURL: root, referer: root.appendingPathComponent("catalogue/\(slug)/"))

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let self = self,
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                  !html.isEmpty else {
                self?.fetchChaptersViaScanPage(slug: slug, scanPaths: scanPaths, pathIdx: pathIdx + 1, nomCandidates: nomCandidates, root: root, done: done)
                return
            }

            let parsed = self.parseChaptersFromHTML(html)
            if !parsed.isEmpty {
                let detectedNom = self.extractOeuvreName(from: html) ?? nomCandidates.first ?? slug.replacingOccurrences(of: "-", with: " ").capitalized
                let imgInfo = self.extractImagePrefixAndExt(from: html, root: root)
                done(detectedNom, scanPath, parsed, imgInfo.prefix, imgInfo.ext)
            } else {
                self.fetchChaptersViaScanPage(slug: slug, scanPaths: scanPaths, pathIdx: pathIdx + 1, nomCandidates: nomCandidates, root: root, done: done)
            }
        }.resume()
    }

    private func extractOeuvreName(from html: String) -> String? {
        let patterns = [
            "oeuvre\\s*[:=]\\s*[\"']([^\"']+)[\"']",
            "s2/scans/([^/\"'?]+)/"
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
               let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
               m.numberOfRanges >= 2,
               let r = Range(m.range(at: 1), in: html) {
                let raw = String(html[r]).removingPercentEncoding ?? String(html[r])
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private func extractImagePrefixAndExt(from html: String, root: URL) -> (prefix: String?, ext: String) {
        let pat = "(https?://[^\"'\\s<>]+?/scans/[^\"'\\s<>]+?)/\\d+/\\d+(\\.(?:jpg|jpeg|png|webp))"
        if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
           let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
           m.numberOfRanges >= 3,
           let r1 = Range(m.range(at: 1), in: html),
           let r2 = Range(m.range(at: 2), in: html) {
            return (String(html[r1]), String(html[r2]))
        }
        return (nil, ".jpg")
    }

    private func parseChaptersFromHTML(_ html: String) -> [String: Int] {
        var result: [String: Int] = [:]

        // 1) Dictionnaire JS/JSON chapitres -> nombre de pages
        let dictPattern = "(?:chapitres?|chapters?|scans?)\\s*[:=]\\s*\\{([^\\}]{2,8000})\\}"
        if let rx = try? NSRegularExpression(pattern: dictPattern, options: [.caseInsensitive]),
           let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
           m.numberOfRanges >= 2,
           let r = Range(m.range(at: 1), in: html) {
            let inside = String(html[r])
            if let pairRx = try? NSRegularExpression(pattern: "[\"']?(\\d+(?:\\.\\d+)?)[\"']?\\s*:\\s*(\\d+)", options: []) {
                let matches = pairRx.matches(in: inside, range: NSRange(inside.startIndex..<inside.endIndex, in: inside))
                for pm in matches {
                    if pm.numberOfRanges >= 3,
                       let r1 = Range(pm.range(at: 1), in: inside),
                       let r2 = Range(pm.range(at: 2), in: inside) {
                        let chap = String(inside[r1])
                        let pages = Int(inside[r2]) ?? 0
                        if pages > 0 && pages < 500, let num = Double(chap), num > 0, num < 5000 {
                            result[chap] = pages
                        }
                    }
                }
            }
        }
        if !result.isEmpty { return result }

        // 2) Options d'un menu <select> de chapitres
        if let rx = try? NSRegularExpression(pattern: "<option[^>]*>\\s*(?:Chapitre|Ch\\.?)\\s*(\\d+(?:\\.\\d+)?)", options: [.caseInsensitive]) {
            let matches = rx.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
            for m in matches {
                if m.numberOfRanges >= 2, let r1 = Range(m.range(at: 1), in: html) {
                    let chap = String(html[r1])
                    if let num = Double(chap), num > 0, num < 5000 {
                        result[chap] = 25
                    }
                }
            }
        }

        return result
    }

    private func buildChapters(slug: String, anchor: String, map: [String: Int], baseURL: URL, scanPath: String? = nil) -> [AnimeSamaChapter] {
        let sortedKeys = map.keys.sorted { a, b in
            (Double(a) ?? 0) < (Double(b) ?? 0)
        }
        let rootStr = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        return sortedKeys.compactMap { chapStr in
            guard let count = map[chapStr], count > 0 else { return nil }
            let path = scanPath ?? ((slug == "one-piece") ? ((anchor == "#couleur") ? "scan_couleur/vf" : "scan_noir-et-blanc/vf") : "scan/vf")
            let urlStr = "\(rootStr)/catalogue/\(slug)/\(path)/?chap=\(chapStr)\(anchor)"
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

    func pageURLs(for chapter: AnimeSamaChapter, mangaID: String, baseURL: URL? = nil) -> [(url: URL, referer: URL)] {
        let root = normalizedRoot(from: baseURL)
        let cleanSlug = mangaID.components(separatedBy: "#").first ?? mangaID
        let cached = mangaDataCache[mangaID]
        let nom = cached?.nom ?? cleanSlug.replacingOccurrences(of: "-", with: " ").capitalized
        let scanPath = cached?.scanPath ?? ((cleanSlug == "one-piece") ? "scan_noir-et-blanc/vf" : "scan/vf")
        let referer = root.appendingPathComponent("catalogue/\(cleanSlug)/\(scanPath)/")
        let pageTotal = max(0, chapter.pageCount)
        guard pageTotal > 0 else { return [] }

        // Le nom de dossier est un segment d'URL, pas un chemin complet.
        var segmentAllowed = CharacterSet.alphanumerics
        segmentAllowed.insert(charactersIn: "-._~")
        let encodedNom = nom.addingPercentEncoding(withAllowedCharacters: segmentAllowed) ?? nom
        let rootString = root.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        var result: [(url: URL, referer: URL)] = []
        for page in 1...pageTotal {
            var candidates: [URL] = []
            if let prefix = cached?.imagePrefix {
                let ext = cached?.imageExt ?? ".jpg"
                if let url = URL(string: "\(prefix)/\(chapter.number)/\(page)\(ext)") {
                    candidates.append(url)
                }
            }
            if let url = URL(string: "\(rootString)/s2/scans/\(encodedNom)/\(chapter.number)/\(page)\(cached?.imageExt ?? ".jpg")") {
                candidates.append(url)
            }
            if let url = URL(string: "\(rootString)/s2/scans/\(encodedNom)/\(chapter.number)/\(page).jpg") {
                candidates.append(url)
            }
            if let first = candidates.first {
                result.append((first, referer))
            }
        }
        return result
    }
}
