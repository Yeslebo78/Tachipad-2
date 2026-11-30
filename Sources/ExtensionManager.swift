import Foundation

struct RemoteExtension: Codable, Hashable {
    let id: String
    let name: String
    let type: String
    let baseURL: String
    let enabled: Bool?

    var isEnabled: Bool {
        return enabled ?? true
    }
}

struct ExtensionRepository: Codable {
    let name: String?
    let extensions: [RemoteExtension]
}

final class ExtensionManager {
    static let shared = ExtensionManager()

    private let repoURLKey = "tachipad.extension.repo.url"
    private let installedKey = "tachipad.extension.installed.v1"

    private init() {
        if installedExtensions().isEmpty {
            let defaults: [RemoteExtension] = [
                RemoteExtension(
                    id: "anime-sama-fr",
                    name: "Anime-Sama (Scans VF)",
                    type: "anime-sama",
                    baseURL: "https://anime-sama.to",
                    enabled: true
                )
            ]
            saveInstalled(defaults)
        }
    }

    var savedRepoURL: String? {
        get { return UserDefaults.standard.string(forKey: repoURLKey) }
        set { UserDefaults.standard.set(newValue, forKey: repoURLKey) }
    }

    func installedExtensions() -> [RemoteExtension] {
        guard let data = UserDefaults.standard.data(forKey: installedKey),
              let list = try? JSONDecoder().decode([RemoteExtension].self, from: data) else {
            return []
        }
        return list
    }

    func saveInstalled(_ list: [RemoteExtension]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: installedKey)
    }

    func toggleExtension(id: String) {
        var list = installedExtensions()
        for i in list.indices where list[i].id == id {
            let current = list[i].isEnabled
            list[i] = RemoteExtension(
                id: list[i].id,
                name: list[i].name,
                type: list[i].type,
                baseURL: list[i].baseURL,
                enabled: !current
            )
        }
        saveInstalled(list)
    }

    func syncRepository(from urlString: String, completion: @escaping (Result<Int, Error>) -> Void) {
        var cleaned = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.lowercased().hasPrefix("http://") && !cleaned.lowercased().hasPrefix("https://") {
            cleaned = "https://" + cleaned
        }
        guard let url = URL(string: cleaned), url.host != nil else {
            completion(.failure(NSError(domain: "ExtensionManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "URL de dépôt invalide"])))
            return
        }

        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("TachiPad-iOS", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "ExtensionManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "Réponse vide"])))
                }
                return
            }

            // Supporte soit { "extensions": [...] } soit { "sources": [...] }
            if let repo = try? JSONDecoder().decode(ExtensionRepository.self, from: data), !repo.extensions.isEmpty {
                DispatchQueue.main.async {
                    self?.savedRepoURL = cleaned
                    var current = self?.installedExtensions() ?? []
                    for ext in repo.extensions {
                        current.removeAll { $0.id == ext.id }
                        current.append(ext)
                    }
                    self?.saveInstalled(current)
                    completion(.success(repo.extensions.count))
                }
                return
            }

            if let manifest = try? JSONDecoder().decode(RepoManifest.self, from: data), !manifest.sources.isEmpty {
                DispatchQueue.main.async {
                    self?.savedRepoURL = cleaned
                    var current = self?.installedExtensions() ?? []
                    for (idx, item) in manifest.sources.enumerated() {
                        let extID = "repo-\(idx)-\(item.name.lowercased().replacingOccurrences(of: " ", with: "-"))"
                        let extType = (item.type?.lowercased() == "anime-sama" || item.url.lowercased().contains("anime-sama"))
                            ? "anime-sama"
                            : "opds"
                        current.removeAll { $0.id == extID }
                        current.append(RemoteExtension(id: extID, name: item.name, type: extType, baseURL: item.url, enabled: true))
                    }
                    self?.saveInstalled(current)
                    completion(.success(manifest.sources.count))
                }
                return
            }

            DispatchQueue.main.async {
                completion(.failure(NSError(domain: "ExtensionManager", code: -3, userInfo: [NSLocalizedDescriptionKey: "Format JSON non reconnu"])))
            }
        }.resume()
    }
}
