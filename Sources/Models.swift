import Foundation

// MARK: - Modèles de l'app

struct MangaSummary: Codable, Equatable {
    let id: String
    var title: String
    var coverURL: String?
}

struct Manga {
    let id: String
    let title: String
    let altTitle: String?
    let description: String
    let status: String?
    let year: Int?
    let authors: [String]
    let tags: [String]
    let coverFileName: String?

    func coverURL(size: Int) -> String? {
        guard let f = coverFileName else { return nil }
        return "https://uploads.mangadex.org/covers/\(id)/\(f).\(size).jpg"
    }

    var summary: MangaSummary {
        return MangaSummary(id: id, title: title, coverURL: coverURL(size: 256))
    }

    var statusText: String? {
        switch status {
        case "ongoing"?: return "En cours"
        case "completed"?: return "Terminé"
        case "hiatus"?: return "En pause"
        case "cancelled"?: return "Annulé"
        default: return nil
        }
    }
}

struct Chapter: Codable, Equatable {
    let id: String
    let volume: String?
    let number: String?
    let title: String?
    let language: String
    let pages: Int
    let publishAt: Date?
    let group: String?

    var shortLabel: String {
        var parts: [String] = []
        if let v = volume, !v.isEmpty { parts.append("Vol. \(v)") }
        if let n = number, !n.isEmpty { parts.append("Ch. \(n)") }
        if parts.isEmpty {
            if let t = title, !t.isEmpty { return t }
            return "Oneshot"
        }
        return parts.joined(separator: " ")
    }

    var label: String {
        let hasNumber = (volume?.isEmpty == false) || (number?.isEmpty == false)
        if hasNumber, let t = title, !t.isEmpty { return "\(shortLabel) – \(t)" }
        return shortLabel
    }

    var sortKey: Double {
        return Double(number ?? "") ?? -1
    }
}

// MARK: - Réponses JSON de MangaDex

/// MangaDex renvoie `[]` au lieu de `{}` quand une chaîne localisée est vide.
struct LocalizedString: Decodable {
    let values: [String: String]

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        values = (try? c.decode([String: String].self)) ?? [:]
    }

    func best(_ prefs: [String]) -> String? {
        for p in prefs {
            if let v = values[p], !v.isEmpty { return v }
        }
        return values.values.first(where: { !$0.isEmpty })
    }
}

struct MDResponse<T: Decodable>: Decodable {
    let data: T
    let total: Int?
}

struct MDRelationship: Decodable {
    let id: String
    let type: String
    let attributes: Attr?

    struct Attr: Decodable {
        let fileName: String?
        let name: String?

        enum CodingKeys: String, CodingKey { case fileName, name }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            fileName = try? c.decode(String.self, forKey: .fileName)
            name = try? c.decode(String.self, forKey: .name)
        }
    }
}

struct MDTag: Decodable {
    let attributes: Attr
    struct Attr: Decodable {
        let name: LocalizedString?
    }
}

struct MDManga: Decodable {
    let id: String
    let attributes: Attributes
    let relationships: [MDRelationship]?

    struct Attributes: Decodable {
        let title: LocalizedString?
        let altTitles: [LocalizedString]?
        let description: LocalizedString?
        let status: String?
        let year: Int?
        let tags: [MDTag]?
    }
}

struct MDChapter: Decodable {
    let id: String
    let attributes: Attributes
    let relationships: [MDRelationship]?

    struct Attributes: Decodable {
        let volume: String?
        let chapter: String?
        let title: String?
        let translatedLanguage: String?
        let pages: Int?
        let publishAt: String?
        let externalUrl: String?
    }
}

struct MDAtHome: Decodable {
    let baseUrl: String
    let chapter: Ch

    struct Ch: Decodable {
        let hash: String
        let data: [String]
        let dataSaver: [String]
    }
}
