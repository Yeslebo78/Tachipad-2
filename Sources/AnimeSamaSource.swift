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
    private let fallbackHosts = ["https://anime-sama.to", "https://anime-sama.org", "https://anime-sama.tv", "https://anime-sama.si"]
    private var sitemapCache: [String: [AnimeSamaManga]] = [:]
    private var mangaDataCache: [String: (nom: String, scanPath: String, chapters: [String: Int], imageTemplate: String?)] = [:]

    private init() {}

    var defaultBaseURL: URL {
        URL(string: "https://anime-sama.to")!
    }

    private func normalizedRoot(from baseURL: URL?) -> URL {
        let raw = (baseURL ?? defaultBaseURL).absoluteString
        if let range = raw.range(of: "/catalogue/") {
            let rootStr = String(raw[..<range.lowerBound])
            if let u = URL(string: rootStr), u.host != nil { return u }
        }
        var comps = URLComponents(url: baseURL ?? defaultBaseURL, resolvingAgainstBaseURL: false)
        comps?.path = ""
        comps?.query = nil
        comps?.fragment = nil
        return comps?.url ?? defaultBaseURL
    }

    private func makeRequest(url: URL, baseURL: URL, referer: URL? = nil, ajaxJSON: Bool = false) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        req.setValue((referer ?? baseURL).absoluteString + "/", forHTTPHeaderField: "Referer")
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
            DispatchQueue.main.async { completion(items) }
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

            if items.isEmpty {
                self.fetchSitemapFromRoots(roots, index: index + 1, completion: completion)
            } else {
                completion(items)
            }
        }.resume()
    }

    private func defaultPopularMangas(root: URL) -> [AnimeSamaManga] {
        let slugs = [
            ("one-piece", "One Piece"),
            ("jujutsu-kaisen", "Jujutsu Kaisen"),
            ("chainsaw-man", "Chainsaw Man"),
            ("kagurabachi", "Kagurabachi"),
            ("dandadan", "Dandadan"),
            ("sakamoto-days", "Sakamoto Days"),
            ("blue-lock", "Blue Lock"),
            ("spy-x-family", "Spy x Family")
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
            completion([
                AnimeSamaManga(id: "one-piece#normal", title: "One Piece (Scans VF)", url: URL(string: base.absoluteString + "#normal")!, coverURL: thumb, anchor: "#normal"),
                AnimeSamaManga(id: "one-piece#couleur", title: "One Piece (Scans Couleur)", url: URL(string: base.absoluteString + "#couleur")!, coverURL: thumb, anchor: "#couleur")
            ])
            return
        }

        loadSitemap(baseURL: root) { items in
            guard !q.isEmpty else {
                completion(Array(items.prefix(30)))
                return
            }
            let slugQuery = q.replacingOccurrences(of: " ", with: "-")
            let filtered = items.filter {
                $0.title.lowercased().contains(q) || $0.id.lowercased().contains(slugQuery)
            }
            completion(Array(filtered.prefix(30)))
        }
    }

    func getChapters(for manga: AnimeSamaManga, baseURL: URL? = nil, completion: @escaping ([AnimeSamaChapter]) -> Void) {
        let root = normalizedRoot(from: baseURL)
        let cleanSlug = manga.id.components(separatedBy: "#").first ?? manga.id
        let anchor = manga.anchor ?? ""

        if let cached = mangaDataCache[manga.id], !cached.chapters.isEmpty {
            completion(buildChapters(slug: cleanSlug, anchor: anchor, map: cached.chapters, baseURL: root))
            return
        }

        let scanPaths = (anchor == "#couleur")
            ? ["scan_couleur/vf", "scan/vf", "scan_noir-et-blanc/vf"]
            : ["scan/vf", "scan_noir-et-blanc/vf", "scan_couleur/vf"]

        let nomCandidates: [String] = {
            if cleanSlug.contains("one-piece") {
                return anchor == "#couleur"
                    ? ["One Piece Couleur", "One Piece"]
                    : ["One Piece", "One Piece Couleur"]
            }
            return [manga.title, cleanSlug.replacingOccurrences(of: "-", with: " ").capitalized]
        }()

        fetchChaptersViaScanPage(slug: cleanSlug, scanPaths: scanPaths, pathIdx: 0, nomCandidates: nomCandidates, root: root) { [weak self] foundNom, foundPath, map, tpl in
            guard let self = self else { return }
            if !map.isEmpty {
                self.mangaDataCache[manga.id] = (nom: foundNom, scanPath: foundPath, chapters: map, imageTemplate: tpl)
                let list = self.buildChapters(slug: cleanSlug, anchor: anchor, map: map, baseURL: root)
                DispatchQueue.main.async { completion(list) }
                return
            }

            self.callLegacyAPI(noms: nomCandidates, idx: 0, slug: cleanSlug, baseURL: root) { apiNom, apiMap in
                guard let apiMap = apiMap, !apiMap.isEmpty else {
                    DispatchQueue.main.async { completion([]) }
                    return
                }
                self.mangaDataCache[manga.id] = (nom: apiNom ?? nomCandidates.first ?? cleanSlug, scanPath: "scan/vf", chapters: apiMap, imageTemplate: nil)
                let list = self.buildChapters(slug: cleanSlug, anchor: anchor, map: apiMap, baseURL: root)
                DispatchQueue.main.async { completion(list) }
            }
        }
    }

    private func fetchChaptersViaScanPage(
        slug: String,
        scanPaths: [String],
        pathIdx: Int,
        nomCandidates: [String],
        root: URL,
        done: @escaping (String, String, [String: Int], String?) -> Void
    ) {
        guard pathIdx < scanPaths.count else {
            done(nomCandidates.first ?? slug, "scan/vf", [:], nil)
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
                let imgTemplate = self.extractImageTemplate(from: html, root: root)
                done(detectedNom, scanPath, parsed, imgTemplate)
            } else {
                self.fetchChaptersViaScanPage(slug: slug, scanPaths: scanPaths, pathIdx: pathIdx + 1, nomCandidates: nomCandidates, root: root, done: done)
            }
        }.resume()
    }

    private func extractOeuvreName(from html: String) -> String? {
        let patterns = [
            #"(?:oeuvre|manga|titre)\s*[:=]\s*["']([^"']+)["']"#,
            #"s2/scans/([^/'"?]+)/"#
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: .caseInsensitive),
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

    private func extractImageTemplate(from html: String, root: URL) -> String? {
        // Cherche un motif d'image de scan dans le HTML/JS (ex. .../scans/.../1/1.jpg ou .webp)
        let patterns = [
            #"(https?://[^"'\s<>]+?/scans/[^"'\s<>]+?/\d+/\d+\.(?:jpg|jpeg|png|webp))"#,
            #"(/[^"'\s<>]*?scans/[^"'\s<>]+?/\d+/\d+\.(?:jpg|jpeg|png|webp))"#
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: .caseInsensitive),
               let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
               m.numberOfRanges >= 2,
               let r = Range(m.range(at: 1), in: html) {
                var sample = String(html[r])
                if sample.hasPrefix("/") {
                    sample = root.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + sample
                }
                return sample
            }
        }
        return nil
    }

    private func parseChaptersFromHTML(_ html: String) -> [String: Int] {
        var result: [String: Int] = [:]

        // Cible prioritairement les objets/tableaux liés aux chapitres/scans dans le HTML/JS
        let blockPatterns = [
            #"(?:chapitres?|chapters?|scans?|episodes?)\s*[:=]\s*(\{[\s\S]*?\})"#,
            #"<select[^>]*>(?:[\s\S]*?(?:chapitre|chapter|\b\d+\b)[\s\S]*?)</select>"#
        ]

        for pat in blockPatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                let matches = rx.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
                for m in matches {
                    guard m.numberOfRanges >= 2, let r = Range(m.range(at: 1), in: html) else { continue }
                    let block = String(html[r])
                    if let pairRx = try? NSRegularExpression(pattern: #"["']?(\d+(?:\.\d+)?)["']?\s*[:=>]\s*["']?(\d+)["']?"#) {
                        let pairMatches = pairRx.matches(in: block, range: NSRange(block.startIndex..<block.endIndex, in: block))
                        for pm in pairMatches {
                            if pm.numberOfRanges >= 3,
                               let r1 = Range(pm.range(at: 1), in: block),
                               let r2 = Range(pm.range(at: 2), in: block) {
                                let chap = String(block[r1])
                                let pages = Int(block[r2]) ?? 0
                                if pages > 0 && pages < 500, let num = Double(chap), num > 0, num < 5000 {
                                    result[chap] = max(result[chap] ?? 0, pages)
                                }
                            }
                        }
                    }
                }
            }
            if !result.isEmpty { return result }
        }

        // Extraction des numéros de chapitres explicites (ex. "Chapitre 1", "Ch. 12", valeur <option value="1">)
        let explicitPatterns = [
            #"(?:chapitre|chapter|ch\.?)\s*[:#-]?\s*(\d+(?:\.\d+)?)"#,
            #"<option[^>]*value\s*=\s*["']?(\d+(?:\.\d+)?)["']?[^>]*>"#
        ]
        for pat in explicitPatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                let matches = rx.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
                for m in matches {
                    if m.numberOfRanges >= 2, let r1 = Range(m.range(at: 1), in: html) {
                        let chap = String(html[r1])
                        if let num = Double(chap), num > 0, num < 5000 {
                            result[chap] = max(result[chap] ?? 0, 20)
                        }
                    }
                }
            }
            if !result.isEmpty { return result }
        }

        return result
    }

    private func callLegacyAPI(noms: [String], idx: Int, slug: String, baseURL: URL, completion: @escaping (String?, [String: Int]?) -> Void) {
        guard idx < noms.count else {
            completion(nil, nil)
            return
        }
        let nom = noms[idx]
        var comps = URLComponents(url: baseURL.appendingPathComponent("s2/scans/get_nb_chap_et_img.php"), resolvingAgainstBaseURL: false)
        comps?.queryItems = [URLQueryItem(name: "oeuvre", value: nom)]
        guard let apiURL = comps?.url else {
            callLegacyAPI(noms: noms, idx: idx + 1, slug: slug, baseURL: baseURL, completion: completion)
            return
        }

        let referer = baseURL.appendingPathComponent("catalogue/\(slug)/scan/vf/")
        let req = makeRequest(url: apiURL, baseURL: baseURL, referer: referer, ajaxJSON: true)

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, _ in
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let rawObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  rawObj["error"] == nil else {
                self?.callLegacyAPI(noms: noms, idx: idx + 1, slug: slug, baseURL: baseURL, completion: completion)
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
            if parsed.isEmpty {
                self?.callLegacyAPI(noms: noms, idx: idx + 1, slug: slug, baseURL: baseURL, completion: completion)
            } else {
                completion(nom, parsed)
            }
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

    func pageURLs(for chapter: AnimeSamaChapter, mangaID: String, baseURL: URL? = nil) -> [(url: URL, referer: URL)] {
        let root = normalizedRoot(from: baseURL)
        let cleanSlug = mangaID.components(separatedBy: "#").first ?? mangaID
        let cached = mangaDataCache[mangaID]
        let nom = cached?.nom ?? cleanSlug.replacingOccurrences(of: "-", with: " ").capitalized
        let scanPath = cached?.scanPath ?? "scan/vf"
        let encodedNom = nom.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? nom
        let referer = root.appendingPathComponent("catalogue/\(cleanSlug)/\(scanPath)/")
        let baseRootStr = root.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        var result: [(URL, URL)] = []
        let pageTotal = max(0, chapter.pageCount)
        guard pageTotal > 0 else { return result }

        for p in 1...pageTotal {
            if let tpl = cached?.imageTemplate,
               let rx = try? NSRegularExpression(pattern: #"^(.*)/(\d+)/(\d+)(\.(?:jpg|jpeg|png|webp))$"#, options: .caseInsensitive),
               let m = rx.firstMatch(in: tpl, range: NSRange(tpl.startIndex..<tpl.endIndex, in: tpl)),
               m.numberOfRanges >= 5,
               let rPrefix = Range(m.range(at: 1), in: tpl),
               let rExt = Range(m.range(at: 4), in: tpl) {
                let prefix = String(tpl[rPrefix])
                let ext = String(tpl[rExt])
                if let imgURL = URL(string: "\(prefix)/\(chapter.number)/\(p)\(ext)") {
                    result.append((imgURL, referer))
                    continue
                }
            }

            if let imgURL = URL(string: "\(baseRootStr)/s2/scans/\(encodedNom)/\(chapter.number)/\(p).jpg") {
                result.append((imgURL, referer))
            }
        }
        return result
    }
}
