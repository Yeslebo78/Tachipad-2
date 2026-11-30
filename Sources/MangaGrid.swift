import UIKit

final class MangaCell: UICollectionViewCell {
    static let reuseId = "MangaCell"

    let cover = RemoteImageView()
    let titleLabel = UILabel()
    let badge = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 6
        titleLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        titleLabel.textColor = Theme.text
        titleLabel.numberOfLines = 2
        badge.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        badge.textColor = .white
        badge.backgroundColor = Theme.accent
        badge.textAlignment = .center
        badge.layer.cornerRadius = 4
        badge.clipsToBounds = true
        badge.isHidden = true
        contentView.addSubview(cover)
        contentView.addSubview(titleLabel)
        contentView.addSubview(badge)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = contentView.bounds.width
        let ch = round(w * 1.45)
        cover.frame = CGRect(x: 0, y: 0, width: w, height: ch)
        let s = titleLabel.sizeThatFits(CGSize(width: w, height: 40))
        titleLabel.frame = CGRect(x: 0, y: ch + 4, width: w, height: min(s.height, 34))
        let bw = badge.intrinsicContentSize.width + 10
        badge.frame = CGRect(x: 6, y: 6, width: bw, height: 18)
    }

    func configure(_ m: MangaSummary, badge text: String?) {
        titleLabel.text = m.title
        badge.text = text
        badge.isHidden = (text == nil)
        cover.setImage(url: m.coverURL.flatMap { URL(string: $0) }, targetWidth: 512)
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cover.cancel()
    }
}

/// Base commune : grille de couvertures responsive (portrait / paysage).
class MangaGridViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    var items: [MangaSummary] = []
    let layout = UICollectionViewFlowLayout()
    private(set) var collectionView: UICollectionView!
    let messageLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background

        layout.minimumInteritemSpacing = Grid.spacing
        layout.minimumLineSpacing = 18
        layout.sectionInset = UIEdgeInsets(top: Grid.inset, left: Grid.inset, bottom: Grid.inset, right: Grid.inset)

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = Theme.background
        collectionView.alwaysBounceVertical = true
        collectionView.register(MangaCell.self, forCellWithReuseIdentifier: MangaCell.reuseId)
        collectionView.dataSource = self
        collectionView.delegate = self
        view.addSubview(collectionView)

        messageLabel.textColor = Theme.secondaryText
        messageLabel.font = UIFont.systemFont(ofSize: 16)
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.isHidden = true
        view.addSubview(messageLabel)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let size = Grid.itemSize(for: collectionView.bounds.width)
        if layout.itemSize != size {
            layout.itemSize = size
            layout.invalidateLayout()
        }
        messageLabel.frame = view.bounds.insetBy(dx: 32, dy: 40)
    }

    func showMessage(_ text: String?) {
        messageLabel.text = text
        messageLabel.isHidden = (text == nil)
    }

    func badge(for m: MangaSummary) -> String? { return nil }

    func openDetail(_ m: MangaSummary) {
        navigationController?.pushViewController(MangaDetailViewController(summary: m), animated: true)
    }

    // MARK: Data source / delegate

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: MangaCell.reuseId, for: indexPath) as! MangaCell
        let m = items[indexPath.item]
        cell.configure(m, badge: badge(for: m))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        openDetail(items[indexPath.item])
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        // surchargée par l'explorateur pour le défilement infini
    }
}

// MARK: - Bibliothèque

final class LibraryViewController: MangaGridViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: Store.changed, object: nil)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        collectionView.addGestureRecognizer(press)
        reload()
    }

    @objc func reload() {
        items = Store.shared.library
        collectionView.reloadData()
        showMessage(items.isEmpty
            ? "Ta bibliothèque est vide.\n\nVa dans « Explorer », ouvre un manga et touche « Ajouter à la bibliothèque »."
            : nil)
    }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began,
              let ip = collectionView.indexPathForItem(at: g.location(in: collectionView)),
              let cell = collectionView.cellForItem(at: ip) else { return }
        let m = items[ip.item]
        let sheet = Theme.actionSheet(title: m.title, from: cell, options: [
            ("Retirer de la bibliothèque", { _ = Store.shared.toggleLibrary(m) })
        ])
        present(sheet, animated: true)
    }
}

// MARK: - Explorer (MangaDex)

final class BrowseViewController: MangaGridViewController, UISearchBarDelegate {
    private let segmented = UISegmentedControl(items: ["Populaires", "Récents", "Nouveautés"])
    private let searchController = UISearchController(searchResultsController: nil)
    private var order: BrowseOrder = .popular
    private var query: String?
    private var total = 0
    private var loading = false
    private var generation = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "MangaDex"
        navigationItem.largeTitleDisplayMode = .never

        segmented.selectedSegmentIndex = 0
        segmented.addTarget(self, action: #selector(orderChanged), for: .valueChanged)
        navigationItem.titleView = segmented

        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchBar.delegate = self
        searchController.searchBar.placeholder = "Rechercher sur MangaDex"
        searchController.searchBar.barStyle = .black
        searchController.searchBar.keyboardAppearance = .dark
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true

        let rc = UIRefreshControl()
        rc.tintColor = Theme.secondaryText
        rc.addTarget(self, action: #selector(reset), for: .valueChanged)
        collectionView.refreshControl = rc
        collectionView.keyboardDismissMode = .onDrag

        NotificationCenter.default.addObserver(self, selector: #selector(reset), name: Settings.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged), name: Store.changed, object: nil)
        reset()
    }

    override func badge(for m: MangaSummary) -> String? {
        return Store.shared.isInLibrary(m.id) ? "★" : nil
    }

    @objc private func storeChanged() {
        collectionView.reloadData()
    }

    @objc private func orderChanged() {
        order = BrowseOrder(rawValue: segmented.selectedSegmentIndex) ?? .popular
        query = nil
        searchController.searchBar.text = ""
        searchController.isActive = false
        reset()
    }

    @objc private func reset() {
        generation += 1
        loading = false
        total = 0
        items = []
        collectionView.reloadData()
        loadMore()
    }

    private func loadMore() {
        guard !loading else { return }
        if !items.isEmpty && items.count >= total { return }
        if items.count + MangaDexAPI.pageSize > 10000 { return }
        loading = true
        generation += 1
        let gen = generation
        if items.isEmpty { showMessage("Chargement…") }

        let q = query
        let ord: BrowseOrder = (q?.isEmpty == false) ? .relevance : order
        MangaDexAPI.shared.searchManga(query: q, order: ord, offset: items.count) { [weak self] result in
            guard let self = self, gen == self.generation else { return }
            self.loading = false
            self.collectionView.refreshControl?.endRefreshing()
            switch result {
            case .success(let r):
                let start = self.items.count
                let existing = Set(self.items.map { $0.id })
                let fresh = r.items.filter { !existing.contains($0.id) }
                self.items += fresh
                self.total = r.items.isEmpty ? self.items.count : r.total
                if start == 0 {
                    self.collectionView.reloadData()
                } else if !fresh.isEmpty {
                    let paths = (start..<self.items.count).map { IndexPath(item: $0, section: 0) }
                    self.collectionView.insertItems(at: paths)
                }
                self.showMessage(self.items.isEmpty ? "Aucun résultat en \(Settings.languageName(Settings.shared.language))." : nil)
            case .failure(let e):
                if self.items.isEmpty {
                    self.showMessage("Impossible de charger MangaDex.\n\(e.localizedDescription)\n\nTire vers le bas pour réessayer.")
                }
            }
        }
    }

    override func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        if indexPath.item >= items.count - 8 { loadMore() }
    }

    // MARK: Recherche

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        query = searchBar.text?.trimmingCharacters(in: .whitespaces)
        searchBar.resignFirstResponder()
        reset()
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        guard query != nil else { return }
        query = nil
        reset()
    }
}
