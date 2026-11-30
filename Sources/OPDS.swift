import Foundation
import Compression
import Security

// MARK: - Sources personnalisées

struct CustomSource: Codable, Equatable {
    let id: String
    var name: String
    var url: String
    var username: String?

    var password: String? { return Keychain.get("src-\(id)") }

    var authHeader: String? {
        guard let u = username, !u.isEmpty else { return nil }
        let token = Data("\(u):\(password ?? "")".utf8).base64EncodedString()
        return "Basic \(token)"
    }
}

final class SourceStore {
    static let shared = SourceStore()
    static let changed = Notification.Name("TachiPadSourcesChanged")
    private let key = "tachipad.sources.v1"
    private(set) var sources: [CustomSource] = []

    private init() {
        if let raw = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([CustomSource].self, from: raw) {
            sources = list
        }
        registerAuth()
    }

    func find(_ id: String) -> CustomSource? {
        return sources.first(where: { $0.id == id })
    }

    func add(_ s: CustomSource, password: String?) {
        Keychain.set(password, for: "src-\(s.id)")
        sources.append(s)
        save()
    }

    func remove(id: String) {
        Keychain.set(nil, for: "src-\(id)")
        sources.removeAll { $0.id == id }
        save()
    }

    private func save() {
        if let raw = try? JSONEncoder().encode(sources) {
            UserDefaults.standard.set(raw, forKey: key)
        }
        registerAuth()
        NotificationCenter.default.post(name: SourceStore.changed, object: nil)
    }

    /// Les images (couvertures, pages) d'une source protégée ont aussi besoin de l'identifiant.
    func registerAuth() {
        for s in sources {
            if let h = s.authHeader, let host = URL(string: s.url)?.host {
                ImageLoader.shared.authHeaders[host] = h
            }
        }
    }
}

enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "TachiPad",
                kSecAttrAccount as String: key]
    }

    static func set(_ value: String?, for key: String) {
        SecItemDelete(query(key) as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "kc.\(key)")
        guard let v = value, !v.isEmpty else { return }
        var q = query(key)
        q[kSecValueData as String] = Data(v.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
            // Repli si le trousseau n'est pas disponible (certaines signatures gratuites)
            UserDefaults.standard.set(v, forKey: "kc.\(key)")
        }
    }

    static func get(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data {
            return String(data: d, encoding: .utf8)
        }
        return UserDefaults.standard.string(forKey: "kc.\(key)")
    }
}

// MARK: - Modèles OPDS

struct OPDSEntry {
    var id = ""
    var title = ""
    var author: String?
    var summary: String?
    var coverURL: URL?
    var navURL: URL?
    var pseTemplate: String?
    var pseCount = 0
    var acquisitions: [(url: URL, type: String)] = []

    var isBook: Bool { return (pseTemplate != nil && pseCount > 0) || !acquisitions.isEmpty }

    var cbzURL: URL? {
        return acquisitions.first(where: { a in
            let t = a.type.lowercased()
            let ext = a.url.pathExtension.lowercased()
            return t.contains("cbz") || t.contains("comicbook+zip") || t.contains("application/zip")
                || ext == "cbz" || ext == "zip"
        })?.url
    }

    var formatText: String {
        if pseTemplate != nil && pseCount > 0 { return "\(pseCount) pages" }
        if cbzURL != nil { return "CBZ" }
        let t = acquisitions.first?.type.lowercased() ?? ""
        if t.contains("pdf") { return "PDF (non pris en charge)" }
        if t.contains("epub") { return "EPUB (non pris en charge)" }
        return "Format inconnu"
    }
}

struct OPDSFeed {
    var title = ""
    var entries: [OPDSEntry] = []
    var nextURL: URL?
    var searchHref: String?
}

enum OPDSError: LocalizedError {
    case invalidURL, http(Int), parse, unsupported(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Adresse invalide."
        case .http(401), .http(403): return "Identifiant ou mot de passe incorrect."
        case .http(let c): return "Erreur du serveur (\(c))."
        case .parse: return "Ce n'est pas un catalogue OPDS valide."
        case .unsupported(let s): return "Format non pris en charge : \(s). TachiPad lit le streaming OPDS-PSE et les fichiers CBZ."
        }
    }
}

// MARK: - Analyse XML

final class OPDSParser: NSObject, XMLParserDelegate {
    private let base: URL
    private var feed = OPDSFeed()
    private var entry: OPDSEntry?
    private var text = ""
    private var inAuthor = false
    private var feedTitleSet = false

    init(base: URL) { self.base = base }

    func parse(_ data: Data) -> OPDSFeed? {
        let p = XMLParser(data: data)
        p.delegate = self
        let ok = p.parse()
        if !ok && feed.entries.isEmpty && !feedTitleSet { return nil }
        return feed
    }

    /// Résout une adresse relative en gardant les {modèles} intacts.
    static func resolve(_ href: String, base: URL) -> String? {
        let enc = href.replacingOccurrences(of: "{", with: "%7B")
            .replacingOccurrences(of: "}", with: "%7D")
            .replacingOccurrences(of: " ", with: "%20")
        guard let u = URL(string: enc, relativeTo: base) else { return nil }
        return u.absoluteString.replacingOccurrences(of: "%7B", with: "{").replacingOccurrences(of: "%7D", with: "}")
    }

    private func local(_ name: String) -> String {
        return name.split(separator: ":").last.map(String.init) ?? name
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        switch local(elementName) {
        case "entry": entry = OPDSEntry()
        case "author": inAuthor = true
        case "link": handleLink(attributeDict)
        default: break
        }
    }

    private func handleLink(_ a: [String: String]) {
        guard let raw = a["href"], let href = OPDSParser.resolve(raw, base: base) else { return }
        let rel = a["rel"] ?? ""
        let type = (a["type"] ?? "").lowercased()
        let countKey = a.keys.first(where: { $0 == "count" || $0.hasSuffix(":count") })
        let count = countKey.flatMap { Int(a[$0] ?? "") } ?? 0

        if var e = entry {
            if rel.contains("opds-pse/stream") {
                e.pseTemplate = href
                e.pseCount = count
            } else if rel.hasPrefix("http://opds-spec.org/acquisition") {
                if let u = URL(string: href) { e.acquisitions.append((url: u, type: type)) }
            } else if rel == "http://opds-spec.org/image/thumbnail" || rel == "x-stanza-cover-image-thumbnail" {
                e.coverURL = URL(string: href)
            } else if rel == "http://opds-spec.org/image" || rel == "x-stanza-cover-image" {
                if e.coverURL == nil { e.coverURL = URL(string: href) }
            } else if type.contains("atom+xml") || rel == "subsection" {
                if e.navURL == nil { e.navURL = URL(string: href) }
            }
            entry = e
        } else {
            if rel == "next" { feed.nextURL = URL(string: href) }
            else if rel == "search" && feed.searchHref == nil { feed.searchHref = href }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = local(elementName)
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        if name == "author" { inAuthor = false; return }

        if entry != nil {
            switch name {
            case "title" where !inAuthor:
                entry?.title = t
            case "name" where inAuthor:
                entry?.author = t
            case "id":
                entry?.id = t
            case "summary", "content":
                if !t.isEmpty && entry?.summary == nil { entry?.summary = OPDSParser.stripHTML(t) }
            case "entry":
                if var e = entry {
                    if e.id.isEmpty { e.id = e.pseTemplate ?? e.navURL?.absoluteString ?? e.title }
                    feed.entries.append(e)
                }
                entry = nil
            default:
                break
            }
        } else if name == "title" && !feedTitleSet {
            feed.title = t
            feedTitleSet = true
        }
    }

    static func stripHTML(_ s: String) -> String {
        return s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Lit le modèle de recherche d'un document OpenSearch.
final class OpenSearchParser: NSObject, XMLParserDelegate {
    private var template: String?

    func parse(_ data: Data) -> String? {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
        return template
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        guard template == nil, elementName.hasSuffix("Url"),
              let t = attributeDict["template"] else { return }
        let type = attributeDict["type"]?.lowercased() ?? ""
        if type.contains("atom") || type.isEmpty { template = t }
    }
}

// MARK: - Client

final class OPDSClient {
    static let shared = OPDSClient()
    let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        session = URLSession(configuration: cfg)
    }

    func request(_ url: URL, source: CustomSource) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("application/atom+xml, application/xml;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")
        if let h = source.authHeader { r.setValue(h, forHTTPHeaderField: "Authorization") }
        return r
    }

    func fetchFeed(_ url: URL, source: CustomSource, completion: @escaping (Result<OPDSFeed, Error>) -> Void) {
        session.dataTask(with: request(url, source: source)) { data, resp, err in
            var result: Result<OPDSFeed, Error>
            if let err = err {
                result = .failure(err)
            } else if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                result = .failure(OPDSError.http(http.statusCode))
            } else if let data = data, let feed = OPDSParser(base: resp?.url ?? url).parse(data) {
                result = .success(feed)
            } else {
                result = .failure(OPDSError.parse)
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    func searchURL(href: String, source: CustomSource, query: String, completion: @escaping (URL?) -> Void) {
        func fill(_ template: String) -> URL? {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            let q = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
            var s = template.replacingOccurrences(of: "{searchTerms}", with: q)
            s = s.replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
            return URL(string: s)
        }
        if href.contains("{searchTerms}") { completion(fill(href)); return }
        guard let u = URL(string: href) else { completion(nil); return }
        session.dataTask(with: request(u, source: source)) { data, resp, _ in
            var template: String?
            if let d = data, let t = OpenSearchParser().parse(d) {
                template = OPDSParser.resolve(t, base: resp?.url ?? u)
            }
            DispatchQueue.main.async { completion(template.flatMap { fill($0) }) }
        }.resume()
    }

    /// Adresses des pages d'un livre : streaming OPDS-PSE, sinon téléchargement du CBZ.
    func pages(for e: OPDSEntry, source: CustomSource, completion: @escaping (Result<[URL], Error>) -> Void) {
        if let t = e.pseTemplate, e.pseCount > 0 {
            let urls: [URL] = (0..<e.pseCount).compactMap { i in
                var s = t.replacingOccurrences(of: "{pageNumber}", with: "\(i)")
                    .replacingOccurrences(of: "{maxWidth}", with: "2048")
                s = s.replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
                return URL(string: s)
            }
            completion(.success(urls))
            return
        }
        guard let cbz = e.cbzURL else {
            completion(.failure(OPDSError.unsupported(e.formatText)))
            return
        }
        CBZ.open(url: cbz, request: request(cbz, source: source), session: session, completion: completion)
    }
}

// MARK: - Fichiers CBZ (ZIP)

enum CBZ {
    static var cacheDir: URL {
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("opds-cbz", isDirectory: true)
    }

    private static func key(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    static func isImage(_ name: String) -> Bool {
        return ["jpg", "jpeg", "png", "gif", "bmp", "webp"].contains((name as NSString).pathExtension.lowercased())
    }

    static func open(url: URL, request: URLRequest, session: URLSession,
                     completion: @escaping (Result<[URL], Error>) -> Void) {
        let dir = cacheDir.appendingPathComponent(key(url.absoluteString), isDirectory: true)
        if let existing = listImages(dir), !existing.isEmpty {
            completion(.success(existing))
            return
        }
        session.downloadTask(with: request) { tmp, resp, err in
            var result: Result<[URL], Error>
            if let err = err {
                result = .failure(err)
            } else if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                result = .failure(OPDSError.http(http.statusCode))
            } else if let tmp = tmp {
                do { result = .success(try extract(tmp, to: dir)) } catch { result = .failure(error) }
            } else {
                result = .failure(OPDSError.parse)
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private static func listImages(_ dir: URL) -> [URL]? {
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return nil }
        return files.filter { isImage($0.lastPathComponent) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func extract(_ file: URL, to dir: URL) throws -> [URL] {
        let data = try Data(contentsOf: file, options: .alwaysMapped)
        let entries = try ZipReader.entries(data)
        let images = entries.filter { e in
            let last = (e.name as NSString).lastPathComponent
            return isImage(e.name) && !e.name.hasPrefix("__MACOSX") && !last.hasPrefix(".")
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !images.isEmpty else { throw OPDSError.unsupported("archive sans images") }

        let fm = FileManager.default
        try? fm.removeItem(at: dir)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        var out: [URL] = []
        for (i, e) in images.enumerated() {
            try autoreleasepool {
                let bytes = try ZipReader.data(for: e, in: data)
                let ext = (e.name as NSString).pathExtension.lowercased()
                let dest = dir.appendingPathComponent(String(format: "%05d.", i) + ext)
                try bytes.write(to: dest)
                out.append(dest)
            }
        }
        prune(keeping: dir)
        return out
    }

    /// Garde seulement les 8 derniers livres décompressés.
    private static func prune(keeping current: URL) {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let sorted = dirs.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da > db
        }
        for d in sorted.dropFirst(8) where d.standardizedFileURL != current.standardizedFileURL {
            try? fm.removeItem(at: d)
        }
    }

    static func clearCache() {
        try? FileManager.default.removeItem(at: cacheDir)
    }
}

struct ZipEntry {
    let name: String
    let method: Int
    let compSize: Int
    let size: Int
    let localOffset: Int
}

enum ZipReader {
    private static func u16(_ d: Data, _ o: Int) -> Int {
        let i = d.startIndex + o
        return Int(d[i]) | (Int(d[i + 1]) << 8)
    }

    private static func u32(_ d: Data, _ o: Int) -> Int {
        return u16(d, o) | (u16(d, o + 2) << 16)
    }

    static func entries(_ d: Data) throws -> [ZipEntry] {
        let n = d.count
        guard n >= 22 else { throw OPDSError.unsupported("archive ZIP invalide") }
        var eocd = -1
        var i = n - 22
        let stop = max(0, n - 22 - 65535)
        while i >= stop {
            if u32(d, i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw OPDSError.unsupported("archive ZIP invalide") }

        let count = u16(d, eocd + 10)
        var p = u32(d, eocd + 16)
        var result: [ZipEntry] = []
        for _ in 0..<count {
            guard p + 46 <= n, u32(d, p) == 0x02014b50 else { break }
            let nl = u16(d, p + 28), el = u16(d, p + 30), cl = u16(d, p + 32)
            guard p + 46 + nl <= n else { break }
            let nameData = d.subdata(in: (d.startIndex + p + 46)..<(d.startIndex + p + 46 + nl))
            let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) ?? ""
            result.append(ZipEntry(name: name, method: u16(d, p + 10), compSize: u32(d, p + 20),
                                   size: u32(d, p + 24), localOffset: u32(d, p + 42)))
            p += 46 + nl + el + cl
        }
        return result
    }

    static func data(for e: ZipEntry, in d: Data) throws -> Data {
        let lh = e.localOffset
        guard lh + 30 <= d.count, u32(d, lh) == 0x04034b50 else { throw OPDSError.unsupported("archive ZIP abîmée") }
        let start = lh + 30 + u16(d, lh + 26) + u16(d, lh + 28)
        guard start + e.compSize <= d.count else { throw OPDSError.unsupported("archive ZIP abîmée") }
        let comp = d.subdata(in: (d.startIndex + start)..<(d.startIndex + start + e.compSize))
        switch e.method {
        case 0: return comp
        case 8: return try inflate(comp, size: e.size)
        default: throw OPDSError.unsupported("compression ZIP \(e.method)")
        }
    }

    private static func inflate(_ src: Data, size: Int) throws -> Data {
        guard size > 0, !src.isEmpty else { return Data() }
        var dst = Data(count: size)
        let written = dst.withUnsafeMutableBytes { (dp: UnsafeMutableRawBufferPointer) -> Int in
            return src.withUnsafeBytes { (sp: UnsafeRawBufferPointer) -> Int in
                guard let dBase = dp.bindMemory(to: UInt8.self).baseAddress,
                      let sBase = sp.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dBase, size, sBase, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { throw OPDSError.unsupported("décompression impossible") }
        return written == size ? dst : dst.prefix(written)
    }
}
