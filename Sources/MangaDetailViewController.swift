import UIKit

final class MangaDetailViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private var summary: MangaSummary
    private var chapters: [Chapter] = []   // du plus ancien au plus récent
    private var descending = true
    private var readSet = Set<String>()

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let headerView = UIView()
    private let coverView = RemoteImageView()
    private let titleLabel = UILabel()
    private let authorLabel = UILabel()
    private let infoLabel = UILabel()
    private let descLabel = UILabel()
    private let tagsLabel = UILabel()
    private let chaptersLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .white)
    private let libraryButton = Theme.styledButton("Ajouter à la bibliothèque")
    private let readButton = Theme.styledButton("Commencer", primary: true)
    private let sortButton = UIButton(type: .system)

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateStyle = .short
        return f
    }()

    init(summary: MangaSummary) {
        self.summary = summary
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = false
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
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 58
        tableView.tableFooterView = UIView()
        let rc = UIRefreshControl()
        rc.tintColor = Theme.secondaryText
        rc.addTarget(self, action: #selector(load), for: .valueChanged)
        tableView.refreshControl = rc
        view.addSubview(tableView)

        buildHeader()
        applySummary()
        readSet = Store.shared.readChapters(summary.id)
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: Store.changed, object: nil)
        load()
    }

    // MARK: En-tête

    private func buildHeader() {
        headerView.backgroundColor = Theme.background
        coverView.contentMode = .scaleAspectFill
        coverView.clipsToBounds = true
        coverView.layer.cornerRadius = 8

        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = Theme.text
        titleLabel.numberOfLines = 0
        authorLabel.font = UIFont.systemFont(ofSize: 15)
        authorLabel.textColor = Theme.secondaryText
        authorLabel.numberOfLines = 2
        infoLabel.font = UIFont.systemFont(ofSize: 14)
        infoLabel.textColor = Theme.secondaryText
        descLabel.font = UIFont.systemFont(ofSize: 15)
        descLabel.textColor = UIColor(white: 0.85, alpha: 1)
        descLabel.numberOfLines = 4
        descLabel.isUserInteractionEnabled = true
        descLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(toggleDescription)))
        tagsLabel.font = UIFont.systemFont(ofSize: 13)
        tagsLabel.textColor = Theme.accent
        tagsLabel.numberOfLines = 2
        chaptersLabel.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        chaptersLabel.textColor = Theme.text
        chaptersLabel.numberOfLines = 0
        spinner.hidesWhenStopped = true
        sortButton.setTitle("↓ Récents", for: .normal)
        sortButton.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        sortButton.addTarget(self, action: #selector(toggleSort), for: .touchUpInside)
        sortButton.setContentHuggingPriority(.required, for: .horizontal)
        libraryButton.addTarget(self, action: #selector(libraryTapped), for: .touchUpInside)
        readButton.addTarget(self, action: #selector(readTapped), for: .touchUpInside)
        readButton.isEnabled = false

        let info = UIStackView(arrangedSubviews: [titleLabel, authorLabel, infoLabel])
        info.axis = .vertical
        info.spacing = 6
        let buttons = UIStackView(arrangedSubviews: [libraryButton, readButton])
        buttons.axis = .horizontal
        buttons.spacing = 10
        buttons.distribution = .fillEqually
        let chapterRow = UIStackView(arrangedSubviews: [chaptersLabel, spinner, sortButton])
        chapterRow.axis = .horizontal
        chapterRow.spacing = 8
        chapterRow.alignment = .center

        for v in [coverView, info, buttons, descLabel, tagsLabel, chapterRow] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            headerView.addSubview(v)
        }

        let buttonsTopLow = buttons.topAnchor.constraint(equalTo: coverView.bottomAnchor, constant: 16)
        buttonsTopLow.priority = .defaultLow

        NSLayoutConstraint.activate([
            coverView.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            coverView.topAnchor.constraint(equalTo: headerView.topAnchor, constant: 16),
            coverView.widthAnchor.constraint(equalToConstant: 120),
            coverView.heightAnchor.constraint(equalToConstant: 174),

            info.leadingAnchor.constraint(equalTo: coverView.trailingAnchor, constant: 16),
            info.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -16),
            info.topAnchor.constraint(equalTo: headerView.topAnchor, constant: 16),

            buttons.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -16),
            buttons.topAnchor.constraint(greaterThanOrEqualTo: coverView.bottomAnchor, constant: 16),
            buttons.topAnchor.constraint(greaterThanOrEqualTo: info.bottomAnchor, constant: 16),
            buttonsTopLow,
            buttons.heightAnchor.constraint(equalToConstant: 44),

            descLabel.topAnchor.constraint(equalTo: buttons.bottomAnchor, constant: 16),
            descLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            descLabel.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -16),

            tagsLabel.topAnchor.constraint(equalTo: descLabel.bottomAnchor, constant: 10),
            tagsLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            tagsLabel.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -16),

            chapterRow.topAnchor.constraint(equalTo: tagsLabel.bottomAnchor, constant: 18),
            chapterRow.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 16),
            chapterRow.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -16),
            chapterRow.bottomAnchor.constraint(equalTo: headerView.bottomAnchor, constant: -10)
        ])
        tableView.tableHeaderView = headerView
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutHeader()
    }

    private func layoutHeader() {
        let w = tableView.bounds.width
        guard w > 0 else { return }
        titleLabel.preferredMaxLayoutWidth = w - 16 - 120 - 16 - 16
        authorLabel.preferredMaxLayoutWidth = titleLabel.preferredMaxLayoutWidth
        descLabel.preferredMaxLayoutWidth = w - 32
        tagsLabel.preferredMaxLayoutWidth = w - 32
        chaptersLabel.preferredMaxLayoutWidth = w - 32 - 120
        let size = headerView.systemLayoutSizeFitting(
            CGSize(width: w, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        let h = ceil(size.height)
        if headerView.frame.width != w || abs(headerView.frame.height - h) > 0.5 {
            headerView.frame = CGRect(x: 0, y: 0, width: w, height: h)
            tableView.tableHeaderView = headerView
        }
    }

    private func applySummary() {
        titleLabel.text = summary.title
        if coverView.url?.absoluteString != summary.coverURL {
            coverView.setImage(url: summary.coverURL.flatMap { URL(string: $0) }, targetWidth: 512)
        }
        updateLibraryButton()
    }

    private func applyManga(_ m: Manga) {
        let old = summary
        summary = m.summary
        if summary.coverURL == nil { summary.coverURL = old.coverURL }
        Store.shared.updateSummary(summary)
        applySummary()
        var authorText = m.authors.joined(separator: ", ")
        if let alt = m.altTitle, alt != m.title { authorText = alt + (authorText.isEmpty ? "" : "\n" + authorText) }
        authorLabel.text = authorText
        infoLabel.text = [m.statusText, m.year.map { String($0) }].compactMap { $0 }.joined(separator: " · ")
        descLabel.text = m.description.isEmpty ? "Pas de description." : m.description
        tagsLabel.text = m.tags.prefix(10).joined(separator: " • ")
        view.setNeedsLayout()
    }

    @objc private func toggleDescription() {
        descLabel.numberOfLines = descLabel.numberOfLines == 0 ? 4 : 0
        layoutHeader()
    }

    // MARK: Chargement

    @objc private func load() {
        spinner.startAnimating()
        if chapters.isEmpty { chaptersLabel.text = "Chargement des chapitres…" }

        MangaDexAPI.shared.manga(id: summary.id) { [weak self] result in
            if case .success(let m) = result { self?.applyManga(m) }
        }
        MangaDexAPI.shared.chapters(mangaId: summary.id) { [weak self] result in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.tableView.refreshControl?.endRefreshing()
            switch result {
            case .success(let list):
                self.chapters = list
                self.updateChapterHeader()
            case .failure(let e):
                self.chaptersLabel.text = "Erreur : \(e.localizedDescription)\nTire vers le bas pour réessayer."
            }
            self.tableView.reloadData()
            self.updateReadButton()
            self.view.setNeedsLayout()
        }
    }

    private func updateChapterHeader() {
        if chapters.isEmpty {
            chaptersLabel.text = "Aucun chapitre en \(Settings.languageName(Settings.shared.language)).\nChange la langue dans Réglages."
        } else {
            chaptersLabel.text = "\(chapters.count) chapitre\(chapters.count > 1 ? "s" : "")"
        }
        sortButton.setTitle(descending ? "↓ Récents" : "↑ Anciens", for: .normal)
        sortButton.isHidden = chapters.isEmpty
    }

    @objc private func storeChanged() {
        readSet = Store.shared.readChapters(summary.id)
        tableView.reloadData()
        updateReadButton()
        updateLibraryButton()
    }

    private func updateLibraryButton() {
        let inLib = Store.shared.isInLibrary(summary.id)
        libraryButton.setTitle(inLib ? "★ Dans la bibliothèque" : "☆ Ajouter à la bibliothèque", for: .normal)
    }

    private func updateReadButton() {
        readButton.isEnabled = !chapters.isEmpty
        readButton.alpha = chapters.isEmpty ? 0.5 : 1
        if let target = continueTarget(), Store.shared.progress(summary.id) != nil || !readSet.isEmpty {
            readButton.setTitle("Continuer · \(chapters[target.index].shortLabel)", for: .normal)
        } else {
            readButton.setTitle("Commencer", for: .normal)
        }
    }

    private func continueTarget() -> (index: Int, page: Int)? {
        guard !chapters.isEmpty else { return nil }
        if let p = Store.shared.progress(summary.id),
           let i = chapters.firstIndex(where: { $0.id == p.chapterId }) {
            if readSet.contains(p.chapterId) {
                if i + 1 < chapters.count { return (i + 1, 0) }
                return (i, 0)
            }
            return (i, p.page)
        }
        if let i = chapters.firstIndex(where: { !readSet.contains($0.id) }) { return (i, 0) }
        return (0, 0)
    }

    // MARK: Actions

    @objc private func libraryTapped() {
        Store.shared.toggleLibrary(summary)
    }

    @objc private func readTapped() {
        guard let t = continueTarget() else { return }
        openReader(index: t.index, page: t.page)
    }

    @objc private func toggleSort() {
        descending.toggle()
        updateChapterHeader()
        tableView.reloadData()
    }

    private func openReader(index: Int, page: Int) {
        let reader = ReaderViewController(manga: summary, chapters: chapters, index: index, startPage: page)
        reader.modalPresentationStyle = .fullScreen
        present(reader, animated: true)
    }

    private func chapterIndex(forRow row: Int) -> Int {
        return descending ? chapters.count - 1 - row : row
    }

    // MARK: Table

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return chapters.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "chapter")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "chapter")
        let ch = chapters[chapterIndex(forRow: indexPath.row)]
        let read = readSet.contains(ch.id)
        cell.backgroundColor = Theme.background
        let sel = UIView()
        sel.backgroundColor = Theme.surface2
        cell.selectedBackgroundView = sel
        cell.textLabel?.text = ch.label
        cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: read ? .regular : .medium)
        cell.textLabel?.textColor = read ? Theme.readText : Theme.text

        var parts: [String] = []
        if let d = ch.publishAt { parts.append(MangaDetailViewController.dateFormatter.string(from: d)) }
        if let g = ch.group { parts.append(g) }
        if let p = Store.shared.progress(summary.id), p.chapterId == ch.id, !read, p.page > 0 {
            parts.append("Page \(p.page + 1)")
        }
        cell.detailTextLabel?.text = parts.joined(separator: " · ")
        cell.detailTextLabel?.textColor = read ? Theme.readText : Theme.secondaryText
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let i = chapterIndex(forRow: indexPath.row)
        var page = 0
        if let p = Store.shared.progress(summary.id), p.chapterId == chapters[i].id, !readSet.contains(p.chapterId) {
            page = p.page
        }
        openReader(index: i, page: page)
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let ch = chapters[chapterIndex(forRow: indexPath.row)]
        let read = readSet.contains(ch.id)
        let mangaId = summary.id
        let action = UIContextualAction(style: .normal, title: read ? "Non lu" : "Lu") { _, _, done in
            Store.shared.setRead(ch.id, mangaId: mangaId, read: !read)
            done(true)
        }
        action.backgroundColor = Theme.accent
        return UISwipeActionsConfiguration(actions: [action])
    }
}
