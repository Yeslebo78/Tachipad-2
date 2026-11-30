import UIKit

/// Fichier « dépôt » (façon CloudStream) : une liste de sources à ajouter d'un coup.
/// { "name": "Mon dépôt", "sources": [ { "name": "Anime-Sama", "type": "anime-sama", "url": "https://anime-sama.to" } ] }
struct RepoManifest: Decodable {
    struct Item: Decodable {
        let name: String
        let url: String
        let type: String?
        let username: String?
    }
    let name: String?
    let sources: [Item]
}

// MARK: - Liste des sources

final class SourcesViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.surface2
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addSource))
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: SourceStore.changed, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func reload() {
        tableView.reloadData()
    }

    private var custom: [CustomSource] {
        return SourceStore.shared.sources
    }

    private func isAnimeSama(_ source: CustomSource) -> Bool {
        let n = source.name.lowercased()
        let u = source.url.lowercased()
        return n.contains("anime-sama") || n.contains("animesama") || u.contains("anime-sama")
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? 2 : custom.count + 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? "Intégrées" : "Mes sources"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 1 else { return nil }
        return "Colle l'adresse d'un dépôt JSON (façon CloudStream), d'Anime-Sama ou d'un catalogue OPDS (Komga, Kavita, Calibre-Web). Glisse vers la gauche pour supprimer."
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = Theme.surface
        cell.textLabel?.textColor = Theme.text
        cell.detailTextLabel?.textColor = Theme.secondaryText
        let sel = UIView()
        sel.backgroundColor = Theme.surface2
        cell.selectedBackgroundView = sel

        if indexPath.section == 0 {
            if indexPath.row == 0 {
                cell.textLabel?.text = "MangaDex"
                cell.detailTextLabel?.text = "Catalogue en ligne · \(Settings.languageName(Settings.shared.language))"
            } else {
                cell.textLabel?.text = "Anime-Sama"
                cell.detailTextLabel?.text = "Scans VF · Catalogue & chapitres"
            }
            cell.accessoryType = .disclosureIndicator
        } else if indexPath.row < custom.count {
            let s = custom[indexPath.row]
            cell.textLabel?.text = s.name
            cell.detailTextLabel?.text = s.url
            cell.accessoryType = .disclosureIndicator
        } else {
            cell.textLabel?.text = "＋ Ajouter une source ou un dépôt"
            cell.textLabel?.textColor = Theme.accent
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                navigationController?.pushViewController(BrowseViewController(), animated: true)
            } else {
                let vc = AnimeSamaBrowseViewController(baseURL: AnimeSamaSource.shared.defaultBaseURL, title: "Anime-Sama")
                navigationController?.pushViewController(vc, animated: true)
            }
        } else if indexPath.row < custom.count {
            let s = custom[indexPath.row]
            guard let url = URL(string: s.url) else { return }
            if isAnimeSama(s) {
                let root = AnimeSamaSource.shared.normalizedRoot(from: url)
                let vc = AnimeSamaBrowseViewController(baseURL: root, title: s.name)
                navigationController?.pushViewController(vc, animated: true)
            } else {
                navigationController?.pushViewController(OPDSFeedViewController(source: s, url: url, title: s.name), animated: true)
            }
        } else {
            addSource()
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 1 && indexPath.row < custom.count
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete {
            SourceStore.shared.remove(id: custom[indexPath.row].id)
        }
    }

    func tableView(_ tableView: UITableView, titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? {
        return "Supprimer"
    }

    // MARK: Ajout

    @objc private func addSource() {
        let a = UIAlertController(
            title: "Ajouter une source",
            message: "Adresse d'un dépôt JSON, d'Anime-Sama ou d'un catalogue OPDS.",
            preferredStyle: .alert
        )
        a.addTextField {
            $0.placeholder = "Adresse (https://…)"
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        a.addTextField { $0.placeholder = "Nom (facultatif)" }
        a.addTextField {
            $0.placeholder = "Identifiant (facultatif)"
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        a.addTextField {
            $0.placeholder = "Mot de passe (facultatif)"
            $0.isSecureTextEntry = true
        }
        for tf in a.textFields ?? [] { tf.keyboardAppearance = .dark }
        a.addAction(UIAlertAction(title: "Annuler", style: .cancel, handler: nil))
        a.addAction(UIAlertAction(title: "Ajouter", style: .default) { [weak self, weak a] _ in
            let f = a?.textFields ?? []
            func text(_ i: Int) -> String {
                return f.count > i ? (f[i].text ?? "").trimmingCharacters(in: .whitespaces) : ""
            }
            self?.add(urlText: text(0), name: text(1), user: text(2), password: text(3))
        })
        present(a, animated: true)
    }

    private func add(urlText: String, name: String, user: String, password: String) {
        var s = urlText
        if s.isEmpty { return }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        guard let rawURL = URL(string: s), rawURL.host != nil else {
            showAlert("Adresse invalide", nil)
            return
        }

        let isAS = rawURL.absoluteString.lowercased().contains("anime-sama") || name.lowercased().contains("anime-sama")
        let cleanURL = isAS ? AnimeSamaSource.shared.normalizedRoot(from: rawURL) : rawURL

        let wait = UIAlertController(title: "Connexion…", message: nil, preferredStyle: .alert)
        present(wait, animated: true)

        let defaultName = name.isEmpty ? (cleanURL.host ?? "Source") : name
        let src = CustomSource(
            id: UUID().uuidString,
            name: defaultName,
            url: cleanURL.absoluteString,
            username: user.isEmpty ? nil : user
        )
        SourceStore.shared.add(src, password: password)

        // 1) Dépôt JSON ?
        OPDSClient.shared.session.dataTask(with: OPDSClient.shared.request(cleanURL, source: src)) { [weak self] data, _, _ in
            let manifest = data.flatMap { try? JSONDecoder().decode(RepoManifest.self, from: $0) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let m = manifest, !m.sources.isEmpty {
                    SourceStore.shared.remove(id: src.id)
                    for item in m.sources {
                        let baseTitle = m.name.map { "\($0) · \(item.name)" } ?? item.name
                        let itemIsAS = item.type?.lowercased() == "anime-sama" || item.url.lowercased().contains("anime-sama")
                        let finalName = (itemIsAS && !baseTitle.lowercased().contains("anime-sama"))
                            ? "\(baseTitle) (Anime-Sama)"
                            : baseTitle
                        let itemURLString: String = {
                            if itemIsAS, let u = URL(string: item.url) {
                                return AnimeSamaSource.shared.normalizedRoot(from: u).absoluteString
                            }
                            return item.url
                        }()
                        SourceStore.shared.add(
                            CustomSource(
                                id: UUID().uuidString,
                                name: finalName,
                                url: itemURLString,
                                username: item.username ?? (user.isEmpty ? nil : user)
                            ),
                            password: password
                        )
                    }
                    wait.dismiss(animated: true) {
                        self.showAlert("Dépôt ajouté", "\(m.sources.count) source(s) ajoutée(s).")
                    }
                    return
                }

                // 2) Source Anime-Sama directe
                if self.isAnimeSama(src) {
                    wait.dismiss(animated: true) {
                        self.showAlert("Source ajoutée", "\(src.name) prête à l'emploi.")
                    }
                    return
                }

                // 3) Sinon, catalogue OPDS
                OPDSClient.shared.fetchFeed(cleanURL, source: src) { result in
                    wait.dismiss(animated: true) {
                        if case .failure(let e) = result {
                            let a = UIAlertController(title: "Source injoignable", message: e.localizedDescription, preferredStyle: .alert)
                            a.addAction(UIAlertAction(title: "Garder quand même", style: .default, handler: nil))
                            a.addAction(UIAlertAction(title: "Supprimer", style: .destructive) { _ in
                                SourceStore.shared.remove(id: src.id)
                            })
                            self.present(a, animated: true)
                        }
                    }
                }
            }
        }.resume()
    }

    private func showAlert(_ title: String, _ msg: String?) {
        let a = UIAlertController(title: title, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
        present(a, animated: true)
    }
}

// MARK: - Catalogue Anime-Sama

final class AnimeSamaBrowseViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating {
    private let baseURL: URL
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let messageLabel = UILabel()
    private var allMangas: [AnimeSamaManga] = []
    private var filteredMangas: [AnimeSamaManga] = []
    private var searchController: UISearchController?

    init(baseURL: URL, title: String) {
        self.baseURL = baseURL
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.surface2
        tableView.rowHeight = 92
        tableView.tableFooterView = UIView()
        tableView.register(OPDSEntryCell.self, forCellReuseIdentifier: "m")
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)

        messageLabel.textColor = Theme.secondaryText
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.frame = view.bounds.insetBy(dx: 32, dy: 40)
        messageLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(messageLabel)

        let sc = UISearchController(searchResultsController: nil)
        sc.obscuresBackgroundDuringPresentation = false
        sc.hidesNavigationBarDuringPresentation = false
        sc.searchResultsUpdater = self
        sc.searchBar.placeholder = "Rechercher un manga…"
        sc.searchBar.barStyle = .black
        sc.searchBar.keyboardAppearance = .dark
        navigationItem.searchController = sc
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        searchController = sc

        loadCatalog()
    }

    private func loadCatalog() {
        messageLabel.text = "Chargement du catalogue…"
        messageLabel.isHidden = false
        AnimeSamaSource.shared.loadSitemap(baseURL: baseURL) { [weak self] items in
            guard let self = self else { return }
            self.allMangas = items
            self.filteredMangas = items
            self.messageLabel.isHidden = !items.isEmpty
            if items.isEmpty {
                self.messageLabel.text = "Catalogue indisponible ou bloqué."
            }
            self.tableView.reloadData()
        }
    }

    func updateSearchResults(for searchController: UISearchController) {
        let q = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty {
            filteredMangas = allMangas
            tableView.reloadData()
            return
        }
        AnimeSamaSource.shared.search(query: q, baseURL: baseURL) { [weak self] results in
            guard let self = self else { return }
            self.filteredMangas = results
            self.tableView.reloadData()
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return filteredMangas.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "m", for: indexPath) as! OPDSEntryCell
        let m = filteredMangas[indexPath.row]
        cell.titleLabel.text = m.title
        cell.subtitleLabel.text = "Anime-Sama · Scans VF"
        cell.showsCover = m.coverURL != nil
        cell.cover.setImage(url: m.coverURL, targetWidth: 200)
        cell.accessoryType = .disclosureIndicator
        cell.setNeedsLayout()
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let m = filteredMangas[indexPath.row]
        let vc = AnimeSamaChaptersViewController(manga: m, baseURL: baseURL)
        navigationController?.pushViewController(vc, animated: true)
    }
}

final class AnimeSamaChaptersViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let manga: AnimeSamaManga
    private let baseURL: URL
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let messageLabel = UILabel()
    private var chapters: [AnimeSamaChapter] = []

    private var seriesKey: String {
        return "animesama:\(manga.id)"
    }

    init(manga: AnimeSamaManga, baseURL: URL) {
        self.manga = manga
        self.baseURL = baseURL
        super.init(nibName: nil, bundle: nil)
        self.title = manga.title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.surface2
        tableView.rowHeight = 56
        tableView.tableFooterView = UIView()
        tableView.dataSource = self
        tableView.delegate = self
        view.addSubview(tableView)

        messageLabel.textColor = Theme.secondaryText
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.frame = view.bounds.insetBy(dx: 32, dy: 40)
        messageLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(messageLabel)

        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: Store.changed, object: nil)
        loadChapters()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func reload() {
        tableView.reloadData()
    }

    private func loadChapters() {
        messageLabel.text = "Chargement des chapitres…"
        messageLabel.isHidden = false
        AnimeSamaSource.shared.getChapters(for: manga, baseURL: baseURL) { [weak self] list in
            guard let self = self else { return }
            self.chapters = list.reversed()
            self.messageLabel.isHidden = !self.chapters.isEmpty
            if self.chapters.isEmpty {
                self.messageLabel.text = "Aucun chapitre trouvé."
            }
            self.tableView.reloadData()
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return chapters.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let ch = chapters[indexPath.row]
        cell.backgroundColor = Theme.background
        cell.textLabel?.textColor = Theme.text
        cell.detailTextLabel?.textColor = Theme.secondaryText
        cell.textLabel?.text = ch.title
        var sub = "\(ch.pageCount) pages"
        if Store.shared.readChapters(seriesKey).contains(ch.id) {
            sub += " · ✓ Lu"
        }
        cell.detailTextLabel?.text = sub
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let ordered = Array(chapters.reversed())
        guard let idx = ordered.firstIndex(where: { $0.id == chapters[indexPath.row].id }) else { return }

        let modelChapters = ordered.map {
            Chapter(
                id: $0.id,
                volume: nil,
                number: $0.number,
                title: $0.title,
                language: "fr",
                pages: $0.pageCount,
                publishAt: nil,
                group: "Anime-Sama"
            )
        }
        let byId = Dictionary(ordered.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let summary = MangaSummary(id: seriesKey, title: manga.title, coverURL: manga.coverURL?.absoluteString)
        let mangaIDCopy = manga.id
        let rootURLCopy = baseURL

        let reader = ReaderViewController(
            manga: summary,
            chapters: modelChapters,
            index: idx,
            startPage: 0,
            pageLoader: { ch, done in
                guard let item = byId[ch.id] else {
                    done(.failure(NSError(domain: "AnimeSama", code: -1)))
                    return
                }
                let pagePairs = AnimeSamaSource.shared.pageURLs(for: item, mangaID: mangaIDCopy, baseURL: rootURLCopy)
                let urls = pagePairs.map { $0.url }
                done(.success(urls))
            },
            pageRefererProvider: { ch in
                guard let item = byId[ch.id] else { return nil }
                return AnimeSamaSource.shared.pageURLs(for: item, mangaID: mangaIDCopy, baseURL: rootURLCopy).first?.referer
            }
        )
        reader.modalPresentationStyle = .fullScreen
        present(reader, animated: true)
    }
}

// MARK: - Contenu d'un catalogue OPDS

final class OPDSEntryCell: UITableViewCell {
    let cover = RemoteImageView()
    let titleLabel = UILabel()
    let subtitleLabel = UILabel()
    var showsCover = true

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        let sel = UIView()
        sel.backgroundColor = Theme.surface2
        selectedBackgroundView = sel
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 4
        titleLabel.textColor = Theme.text
        titleLabel.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        titleLabel.numberOfLines = 2
        subtitleLabel.textColor = Theme.secondaryText
        subtitleLabel.font = UIFont.systemFont(ofSize: 13)
        subtitleLabel.numberOfLines = 2
        contentView.addSubview(cover)
        contentView.addSubview(titleLabel)
        contentView.addSubview(subtitleLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        var x: CGFloat = 16
        cover.isHidden = !showsCover
        if showsCover {
            cover.frame = CGRect(x: 16, y: 8, width: 52, height: b.height - 16)
            x = 80
        }
        let w = b.width - x - 12
        let th = min(titleLabel.sizeThatFits(CGSize(width: w, height: 44)).height, 40)
        let sh = min(subtitleLabel.sizeThatFits(CGSize(width: w, height: 36)).height, 34)
        let y = (b.height - th - sh - 4) / 2
        titleLabel.frame = CGRect(x: x, y: y, width: w, height: th)
        subtitleLabel.frame = CGRect(x: x, y: y + th + 4, width: w, height: sh)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cover.cancel()
    }
}

final class OPDSFeedViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private let source: CustomSource
    private let url: URL
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let messageLabel = UILabel()
    private var feed = OPDSFeed()
    private var entries: [OPDSEntry] = []
    private var nextURL: URL?
    private var loadingMore = false
    private var searchController: UISearchController?

    private var seriesKey: String {
        return "opds:\(source.id):\(url.absoluteString)"
    }

    init(source: CustomSource, url: URL, title: String) {
        self.source = source
        self.url = url
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .never
        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.surface2
        tableView.rowHeight = 92
        tableView.tableFooterView = UIView()
        tableView.register(OPDSEntryCell.self, forCellReuseIdentifier: "e")
        tableView.dataSource = self
        tableView.delegate = self
        let rc = UIRefreshControl()
        rc.tintColor = Theme.secondaryText
        rc.addTarget(self, action: #selector(load), for: .valueChanged)
        tableView.refreshControl = rc
        view.addSubview(tableView)

        messageLabel.textColor = Theme.secondaryText
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.frame = view.bounds.insetBy(dx: 32, dy: 40)
        messageLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(messageLabel)

        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: Store.changed, object: nil)
        load()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func storeChanged() {
        tableView.reloadData()
    }

    @objc private func load() {
        if entries.isEmpty {
            messageLabel.text = "Chargement…"
            messageLabel.isHidden = false
        }
        OPDSClient.shared.fetchFeed(url, source: source) { [weak self] result in
            guard let self = self else { return }
            self.tableView.refreshControl?.endRefreshing()
            switch result {
            case .success(let f):
                self.feed = f
                self.entries = f.entries
                self.nextURL = f.nextURL
                if (self.title ?? "").isEmpty { self.title = f.title }
                self.messageLabel.isHidden = !f.entries.isEmpty
                self.messageLabel.text = "Dossier vide."
                self.setupSearchIfNeeded()
            case .failure(let e):
                self.messageLabel.text = "Impossible de charger.\n\(e.localizedDescription)\n\nTire vers le bas pour réessayer."
                self.messageLabel.isHidden = false
            }
            self.tableView.reloadData()
        }
    }

    private func loadMore() {
        guard let next = nextURL, !loadingMore else { return }
        loadingMore = true
        OPDSClient.shared.fetchFeed(next, source: source) { [weak self] result in
            guard let self = self else { return }
            self.loadingMore = false
            if case .success(let f) = result {
                self.entries += f.entries
                self.nextURL = (f.nextURL == next) ? nil : f.nextURL
                self.tableView.reloadData()
            }
        }
    }

    private func setupSearchIfNeeded() {
        guard feed.searchHref != nil, searchController == nil else { return }
        let sc = UISearchController(searchResultsController: nil)
        sc.obscuresBackgroundDuringPresentation = false
        sc.hidesNavigationBarDuringPresentation = false
        sc.searchBar.placeholder = "Rechercher dans \(source.name)"
        sc.searchBar.barStyle = .black
        sc.searchBar.keyboardAppearance = .dark
        sc.searchBar.delegate = self
        navigationItem.searchController = sc
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        searchController = sc
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        guard let href = feed.searchHref, let q = searchBar.text, !q.isEmpty else { return }
        searchBar.resignFirstResponder()
        OPDSClient.shared.searchURL(href: href, source: source, query: q) { [weak self] u in
            guard let self = self else { return }
            guard let u = u else {
                let a = UIAlertController(title: "Recherche indisponible", message: nil, preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
                self.present(a, animated: true)
                return
            }
            self.searchController?.isActive = false
            self.navigationController?.pushViewController(
                OPDSFeedViewController(source: self.source, url: u, title: "« \(q) »"), animated: true
            )
        }
    }

    // MARK: Table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return entries.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "e", for: indexPath) as! OPDSEntryCell
        let e = entries[indexPath.row]
        cell.titleLabel.text = e.title
        cell.showsCover = e.coverURL != nil || e.isBook
        cell.cover.setImage(url: e.coverURL, targetWidth: 200)
        if e.isBook {
            var parts: [String] = []
            if let a = e.author, !a.isEmpty { parts.append(a) }
            parts.append(e.formatText)
            if Store.shared.readChapters(seriesKey).contains(e.id) {
                parts.append("✓ Lu")
            } else if let p = Store.shared.progress(seriesKey), p.chapterId == e.id, p.page > 0 {
                parts.append("Page \(p.page + 1)")
            }
            cell.subtitleLabel.text = parts.joined(separator: " · ")
            cell.accessoryType = .none
        } else {
            cell.subtitleLabel.text = e.summary ?? "Dossier"
            cell.accessoryType = .disclosureIndicator
        }
        cell.setNeedsLayout()
        return cell
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if indexPath.row >= entries.count - 5 { loadMore() }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let e = entries[indexPath.row]
        if e.isBook {
            openReader(e)
        } else if let nav = e.navURL {
            navigationController?.pushViewController(OPDSFeedViewController(source: source, url: nav, title: e.title), animated: true)
        }
    }

    private func openReader(_ entry: OPDSEntry) {
        let books = entries.filter { $0.isBook }
        guard let idx = books.firstIndex(where: { $0.id == entry.id }) else { return }
        let chapters = books.map {
            Chapter(
                id: $0.id,
                volume: nil,
                number: nil,
                title: $0.title,
                language: "",
                pages: $0.pseCount,
                publishAt: nil,
                group: $0.author
            )
        }
        let byId = Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let src = source
        let key = seriesKey
        var page = 0
        if let p = Store.shared.progress(key), p.chapterId == entry.id, !Store.shared.readChapters(key).contains(entry.id) {
            page = p.page
        }
        let manga = MangaSummary(id: key, title: title ?? feed.title, coverURL: entry.coverURL?.absoluteString)
        let ref = OPDSHistoryRef(sourceId: source.id, feedURL: url.absoluteString, feedTitle: title ?? feed.title)
        let reader = ReaderViewController(
            manga: manga,
            chapters: chapters,
            index: idx,
            startPage: page,
            pageLoader: { ch, done in
                guard let e = byId[ch.id] else {
                    done(.failure(OPDSError.parse))
                    return
                }
                OPDSClient.shared.pages(for: e, source: src, completion: done)
            },
            opdsRef: ref
        )
        reader.modalPresentationStyle = .fullScreen
        present(reader, animated: true)
    }
}
